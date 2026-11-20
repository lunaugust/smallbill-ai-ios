#if os(iOS)
import SmallBillImport
import Foundation
import Observation
import SmallBillCore
import UserNotifications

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
            let amounts = reminder.pendingAmounts.map(\.formatted).joined(separator: " · ")
            let body = String.localizedStringWithFormat(tr("%@ · Vence el %@"), amounts, reminder.due.formatted)
            if let previous = existing[reminder.id],
               let trigger = previous.trigger as? UNCalendarNotificationTrigger,
               trigger.dateComponents == components,
               previous.content.title == reminder.provider, previous.content.body == body { continue }
            let content = UNMutableNotificationContent()
            content.title = reminder.provider
            content.body = body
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
        didSet {
            defaults.set(currency.rawValue, forKey: "currency")
            repository.preferredCurrency = currency
        }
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
    private let repository: SharedLedgerRepository
    private let notifications: any ReminderScheduling
    private let defaults: UserDefaults

    init(repository: SharedLedgerRepository, notifications: any ReminderScheduling = LocalNotifications(), defaults: UserDefaults = .standard) throws {
        self.repository = repository
        self.notifications = notifications
        self.defaults = defaults
        ledger = try repository.load()
        currency = Currency(rawValue: defaults.string(forKey: "currency") ?? "") ?? .ars
        reminders = defaults.data(forKey: "reminders").flatMap { try? JSONDecoder().decode(ReminderSettings.self, from: $0) } ?? ReminderSettings()
        repository.preferredCurrency = currency
    }

    var canNotify: Bool { [.authorized, .provisional, .ephemeral].contains(authorization) }

    func change(_ operation: (inout Ledger) throws -> Void, file: (Attachment, Data)? = nil) throws {
        let result = try repository.change(operation, file: file)
        ledger = result.ledger
        attachmentCleanupError = result.cleanupFailed
        refreshReminders()
    }

    func reload() async throws {
        // The Action may still be finishing when the app becomes active.
        for attempt in 0..<10 {
            do {
                ledger = try repository.load()
                return
            } catch StorageError.busy where attempt < 9 {
                try await Task.sleep(for: .milliseconds(100))
            }
        }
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

}
#endif
