#if os(iOS)
import Foundation
import Observation
import SmallBillCore
import SwiftData
import UserNotifications

// The Linux xtool SDK does not ship the SwiftData @Model compiler plug-in.
final class LedgerRecord: PersistentModel {
    var persistentBackingData: any BackingData<LedgerRecord>
    private let observationRegistrar = ObservationRegistrar()

    static var schemaMetadata: [Schema.PropertyMetadata] {
        [
            .init(name: "version", keypath: \LedgerRecord.version),
            .init(name: "payload", keypath: \LedgerRecord.payload)
        ]
    }

    var version: Int {
        get {
            observationRegistrar.access(self, keyPath: \.version)
            return getValue(forKey: \.version)
        }
        set {
            observationRegistrar.withMutation(of: self, keyPath: \.version) {
                setValue(forKey: \.version, to: newValue)
            }
        }
    }

    var payload: Data {
        get {
            observationRegistrar.access(self, keyPath: \.payload)
            return getValue(forKey: \.payload)
        }
        set {
            observationRegistrar.withMutation(of: self, keyPath: \.payload) {
                setValue(forKey: \.payload, to: newValue)
            }
        }
    }

    init(backingData: any BackingData<LedgerRecord>) {
        persistentBackingData = backingData
    }

    convenience init(version: Int, payload: Data) {
        self.init(backingData: Self.createBackingData())
        self.version = version
        self.payload = payload
    }
}

enum StorageError: Error { case incompatible, multipleRecords }

@MainActor
protocol LedgerRepository {
    func load() throws -> Ledger
    func save(_ ledger: Ledger) throws
    func attachmentURL(_ attachment: Attachment) -> URL
    func write(_ data: Data, for attachment: Attachment) throws
    func removeOrphans(keeping attachments: [Attachment]) throws
}

@MainActor
final class SwiftDataRepository: LedgerRepository {
    private let container: ModelContainer
    private let attachments: URL
    private var context: ModelContext { container.mainContext }

    init() throws {
        let files = FileManager.default
        let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let directory = support.appending(path: "SmallBillAI", directoryHint: .isDirectory)
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        attachments = directory.appending(path: "Attachments", directoryHint: .isDirectory)
        try files.createDirectory(at: attachments, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let schema = Schema([LedgerRecord.self])
        let configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "ledger.store"), cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [configuration])
        context.autosaveEnabled = false
    }

    func load() throws -> Ledger {
        guard let record = try record() else { return Ledger() }
        guard record.version == 1 else { throw StorageError.incompatible }
        return try JSONDecoder().decode(Ledger.self, from: record.payload)
    }

    func save(_ ledger: Ledger) throws {
        let data = try JSONEncoder().encode(ledger)
        if let record = try record() { record.payload = data }
        else { context.insert(LedgerRecord(version: 1, payload: data)) }
        do { try context.save() }
        catch {
            context.rollback()
            throw error
        }
    }

    private func record() throws -> LedgerRecord? {
        var request = FetchDescriptor<LedgerRecord>()
        request.fetchLimit = 2
        let records = try context.fetch(request)
        guard records.count <= 1 else { throw StorageError.multipleRecords }
        return records.first
    }

    func attachmentURL(_ attachment: Attachment) -> URL { attachments.appending(path: attachment.path) }

    func write(_ data: Data, for attachment: Attachment) throws {
        try data.write(to: attachmentURL(attachment), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func removeOrphans(keeping attachments: [Attachment]) throws {
        let keep = Set(attachments.map(\.path))
        let files = FileManager.default
        for file in try files.contentsOfDirectory(at: self.attachments, includingPropertiesForKeys: nil)
            where !keep.contains(file.lastPathComponent) {
            try files.removeItem(at: file)
        }
    }
}

@MainActor
protocol ReminderScheduling {
    func authorization() async -> UNAuthorizationStatus
    func request() async throws
    func reconcile(_ desired: [Reminder], liveBillIDs: Set<UUID>) async throws
}

@MainActor
struct LocalNotifications: ReminderScheduling {
    private let center = UNUserNotificationCenter.current()

    func authorization() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func request() async throws {
        if await authorization() == .notDetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    func reconcile(_ desired: [Reminder], liveBillIDs: Set<UUID>) async throws {
        let requests = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("bill.") }
        let existing = Dictionary(uniqueKeysWithValues: requests.map { ($0.identifier, $0) })
        let targetIDs = Set(desired.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: Array(Set(existing.keys).subtracting(targetIDs)))

        let delivered = await center.deliveredNotifications()
        let discard = delivered.filter { notification in
            guard notification.request.identifier.hasPrefix("bill."),
                  let id = notification.request.content.userInfo["billID"] as? String, let uuid = UUID(uuidString: id) else { return false }
            return !liveBillIDs.contains(uuid)
        }
        center.removeDeliveredNotifications(withIdentifiers: discard.map { $0.request.identifier })

        let calendar = LocalDate.calendar()
        var schedulingFailure: Error?
        for reminder in desired where reminder.fireDate > .now {
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.fireDate)
            if let previous = existing[reminder.id]?.trigger as? UNCalendarNotificationTrigger,
               previous.dateComponents == components { continue }
            let content = UNMutableNotificationContent()
            content.title = tr("Tenés una factura próxima a vencer")
            content.body = tr("Revisá tus pagos en SmallBill AI")
            content.sound = .default
            content.userInfo = ["billID": reminder.billID.uuidString]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            do { try await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)) }
            catch { schedulingFailure = error }
        }
        if let schedulingFailure { throw schedulingFailure }
    }
}

@MainActor
@Observable
final class AppStore {
    private(set) var ledger: Ledger
    var currency: Currency {
        didSet { defaults.set(currency.rawValue, forKey: "currency") }
    }
    var reminders: ReminderSettings {
        didSet {
            if let data = try? JSONEncoder().encode(reminders) { defaults.set(data, forKey: "reminders") }
            refreshReminders()
        }
    }
    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var scheduled = Set<UUID>()
    private(set) var notificationError = false
    private(set) var attachmentCleanupError = false
    private var needsReconciliation = false
    private var isReconciling = false
    private let repository: any LedgerRepository
    private let notifications: any ReminderScheduling
    private let defaults: UserDefaults

    init(repository: any LedgerRepository, notifications: any ReminderScheduling = LocalNotifications(), defaults: UserDefaults = .standard) throws {
        self.repository = repository
        self.notifications = notifications
        self.defaults = defaults
        ledger = try repository.load()
        currency = Currency(rawValue: defaults.string(forKey: "currency") ?? "") ?? .ars
        reminders = defaults.data(forKey: "reminders").flatMap { try? JSONDecoder().decode(ReminderSettings.self, from: $0) } ?? ReminderSettings()
        cleanAttachments()
    }

    var canNotify: Bool { [.authorized, .provisional, .ephemeral].contains(authorization) }

    func change(_ operation: (inout Ledger) throws -> Void, file: (Attachment, Data)? = nil) throws {
        var next = ledger
        try operation(&next)
        next.pruneAttachments()
        if let file { try repository.write(file.1, for: file.0) }
        do { try repository.save(next) }
        catch {
            cleanAttachments()
            throw error
        }
        ledger = next
        cleanAttachments()
        refreshReminders()
    }

    func readAttachment(_ id: UUID) async throws -> (Data, Bool) {
        guard let attachment = ledger.attachments.first(where: { $0.id == id }) else { throw LedgerError.missing }
        let url = repository.attachmentURL(attachment)
        let data = try await Task.detached { try Data(contentsOf: url, options: .mappedIfSafe) }.value
        return (data, attachment.mediaType == "com.adobe.pdf")
    }

    func deleteAll() throws {
        if let inbox = try? SharedImportInbox.current() { try inbox.removeAll() }
        try change { $0 = Ledger() }
        currency = .ars
        reminders = ReminderSettings()
        defaults.removeObject(forKey: "currency")
        defaults.removeObject(forKey: "reminders")
    }

    func requestNotifications() async {
        do { try await notifications.request() }
        catch {
            refreshReminders()
            notificationError = true
            return
        }
        refreshReminders()
    }

    func refreshReminders() {
        needsReconciliation = true
        guard !isReconciling else { return }
        isReconciling = true
        Task {
            while needsReconciliation {
                needsReconciliation = false
                authorization = await notifications.authorization()
                let desired = canNotify ? ReminderPlanner.plan(bills: ledger.bills, settings: reminders, now: .now) : []
                let active = reminders.enabled && canNotify ? Set(ledger.bills.filter { !$0.isPaid && $0.remindersEnabled }.map(\.id)) : []
                do {
                    try await notifications.reconcile(desired, liveBillIDs: active)
                    scheduled = Set(desired.map(\.billID))
                    notificationError = false
                } catch {
                    scheduled = []
                    notificationError = true
                }
            }
            isReconciling = false
        }
    }

    private func cleanAttachments() {
        do {
            try repository.removeOrphans(keeping: ledger.attachments)
            attachmentCleanupError = false
        } catch {
            attachmentCleanupError = true
        }
    }
}
#endif
