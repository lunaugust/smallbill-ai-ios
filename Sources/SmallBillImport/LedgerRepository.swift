#if os(iOS)
import CryptoKit
import Darwin
import Foundation
import Observation
import SmallBillCore
import SwiftData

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
        let backingData: any BackingData<LedgerRecord> = Self.createBackingData()
        // Match the @Model initialization path before the record belongs to a ModelContext.
        backingData.setValue(forKey: \LedgerRecord.version, to: version)
        backingData.setValue(forKey: \LedgerRecord.payload, to: payload)
        self.init(backingData: backingData)
    }
}

package enum StorageError: Error {
    case incompatible, multipleRecords, notReady, busy, migrationVerification
}

@MainActor
package struct SwiftDataRepository {
    private let directory: URL
    private let sharedDefaults: UserDefaults?
    private var attachments: URL { directory.appending(path: "Attachments", directoryHint: .isDirectory) }
    private var ready: URL { directory.appending(path: "Ready-v1") }
    private static let protection: [FileAttributeKey: Any] = [
        .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
    ]

    private init() throws {
        directory = try SharedImportInbox.groupContainer().appending(path: "Ledger", directoryHint: .isDirectory)
        sharedDefaults = UserDefaults(suiteName: try SharedImportInbox.groupIdentifier())
    }

    package var preferredCurrency: Currency {
        get { Currency(rawValue: sharedDefaults?.string(forKey: "currency") ?? "") ?? .ars }
        nonmutating set { sharedDefaults?.set(newValue.rawValue, forKey: "currency") }
    }

    package static func openForApp() throws -> Self {
        let repository = try Self()
        try repository.prepare()
        return repository
    }

    package static func openForAction() throws -> Self {
        let repository = try Self()
        try repository.requireReady()
        return repository
    }

    package func load() throws -> Ledger {
        try requireReady()
        return try withLock { try LedgerSession(directory: directory).load(requireRecord: true) }
    }

    @discardableResult
    package func change(
        _ change: (inout Ledger) throws -> Void, file: (Attachment, Data)?
    ) throws -> (ledger: Ledger, cleanupFailed: Bool) {
        try requireReady()
        return try withLock {
            let session = try LedgerSession(directory: directory)
            var ledger = try session.load(requireRecord: true)
            try ledger.commitChange(change, writeOriginal: {
                if let (attachment, data) = file { try write(data, for: attachment) }
            }, commit: session.save)
            // A process can exit between staging an original and committing the record.
            // Remove orphaned files only after confirming the current committed references.
            do {
                try removeOrphans(keeping: ledger.attachments)
                return (ledger, false)
            } catch {
                return (ledger, true)
            }
        }
    }

    package func attachmentURL(_ attachment: Attachment) -> URL { attachments.appending(path: attachment.path) }

    private func write(_ data: Data, for attachment: Attachment) throws {
        try data.write(to: attachmentURL(attachment), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func requireReady() throws {
        guard FileManager.default.fileExists(atPath: ready.path) else { throw StorageError.notReady }
    }

    private func withLock<T>(_ operation: () throws -> T) throws -> T {
        let lock = directory.appending(path: "ledger.lock")
        let descriptor = open(lock.path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        // An iOS process can be suspended while holding the lock.
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw StorageError.busy }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { flock(descriptor, LOCK_UN) }
        return try operation()
    }

    private func prepare() throws {
        let files = FileManager.default
        let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let legacy = support.appending(path: "SmallBillAI", directoryHint: .isDirectory)
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: Self.protection)
        try withLock {
            if !files.fileExists(atPath: ready.path) {
                try files.createDirectory(at: attachments, withIntermediateDirectories: true, attributes: Self.protection)
                try initialize(from: legacy)
            }
            let ledger = try LedgerSession(directory: directory).load(requireRecord: true)
            // If removal is interrupted, the next app launch can finish it.
            try? files.removeItem(at: legacy)
            try? removeOrphans(keeping: ledger.attachments)
        }
    }

    private func initialize(from legacy: URL) throws {
        let legacyStore = legacy.appending(path: "ledger.store")
        let source = FileManager.default.fileExists(atPath: legacyStore.path)
            ? try LedgerSession(directory: legacy).load() : Ledger()
        let known = Set(source.attachments.map(\.id))
        let references = source.bills.compactMap(\.attachmentID) + source.expenses.compactMap(\.attachmentID)
        guard known.count == source.attachments.count, references.allSatisfy(known.contains) else {
            throw StorageError.migrationVerification
        }

        let originals = legacy.appending(path: "Attachments", directoryHint: .isDirectory)
        for attachment in source.attachments {
            let data = try SharedImportInbox.read(originals.appending(path: attachment.path))
            guard data.count == attachment.size else { throw StorageError.migrationVerification }
            try write(data, for: attachment)
            let saved = try SharedImportInbox.read(attachmentURL(attachment))
            let hash = SHA256.hash(data: saved).map { String(format: "%02x", $0) }.joined()
            guard saved == data, hash == attachment.sha256 else { throw StorageError.migrationVerification }
        }

        try LedgerSession(directory: directory).save(source)
        let saved = try LedgerSession(directory: directory).load(requireRecord: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard try encoder.encode(source) == encoder.encode(saved) else { throw StorageError.migrationVerification }
        try Data().write(to: ready, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func removeOrphans(keeping attachments: [Attachment]) throws {
        let keep = Set(attachments.map(\.path))
        let files = FileManager.default
        for file in try files.contentsOfDirectory(at: self.attachments, includingPropertiesForKeys: nil)
            where !keep.contains(file.lastPathComponent) {
            try files.removeItem(at: file)
        }
    }
}

// Each lock holder creates a fresh container and context to avoid process-local SwiftData caches.
@MainActor
private final class LedgerSession {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init(directory: URL) throws {
        let schema = Schema([LedgerRecord.self])
        let configuration = ModelConfiguration(schema: schema, url: directory.appending(path: "ledger.store"), cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [configuration])
        context.autosaveEnabled = false
    }

    func load(requireRecord: Bool = false) throws -> Ledger {
        guard let record = try record() else {
            if requireRecord { throw StorageError.incompatible }
            return Ledger()
        }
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
}
#endif
