#if os(iOS)
import CryptoKit
import Darwin
import Foundation
import SmallBillCore

package enum StorageError: Error {
    case notReady, busy, migrationVerification
}

@MainActor
package struct SharedLedgerRepository {
    private let directory: URL
    private let sharedDefaults: UserDefaults?
    private var attachments: URL { directory.appending(path: "Attachments", directoryHint: .isDirectory) }
    private var ready: URL { directory.appending(path: "Ready-v2") }
    private var legacyReady: URL { directory.appending(path: "Ready-v1") }
    private var ledgerFile: LedgerFile { LedgerFile(url: directory.appending(path: "ledger-v1.json")) }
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
        return try withLock { try ledgerFile.load() }
    }

    @discardableResult
    package func change(
        _ change: (inout Ledger) throws -> Void, file: (Attachment, Data)?
    ) throws -> (ledger: Ledger, cleanupFailed: Bool) {
        try requireReady()
        return try withLock {
            var ledger = try ledgerFile.load()
            try ledger.commitChange(change, writeOriginal: {
                if let (attachment, data) = file { try write(data, for: attachment) }
            }, commit: ledgerFile.save)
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
            let ledger = try ledgerFile.load()
            // Readiness is published after verification. Cleanup can be retried on launch.
            try? files.removeItem(at: legacy)
            for name in ["ledger.store", "ledger.store-shm", "ledger.store-wal", "Ready-v1"] {
                try? files.removeItem(at: directory.appending(path: name))
            }
            try? removeOrphans(keeping: ledger.attachments)
        }
    }

    private func initialize(from legacy: URL) throws {
        let files = FileManager.default
        let source: Ledger
        let originals: URL
        if files.fileExists(atPath: legacyReady.path) {
            guard let saved = try LegacyLedgerReader.load(from: directory.appending(path: "ledger.store")) else {
                throw StorageError.migrationVerification
            }
            source = saved
            originals = attachments
        } else {
            // The shared SQLite store was never writable by either UI before Ready-v1.
            // A failed setup may have left one behind, while the private store is intact.
            let legacyStore = legacy.appending(path: "ledger.store")
            source = files.fileExists(atPath: legacyStore.path)
                ? try LegacyLedgerReader.load(from: legacyStore) ?? Ledger() : Ledger()
            originals = legacy.appending(path: "Attachments", directoryHint: .isDirectory)
        }
        let known = Set(source.attachments.map(\.id))
        let references = source.bills.compactMap(\.attachmentID) + source.expenses.compactMap(\.attachmentID)
        guard known.count == source.attachments.count, references.allSatisfy(known.contains) else {
            throw StorageError.migrationVerification
        }

        for attachment in source.attachments {
            let original = originals.appending(path: attachment.path)
            let destination = attachmentURL(attachment)
            let data = try SharedImportInbox.read(original)
            guard data.count == attachment.size else { throw StorageError.migrationVerification }
            if original != destination { try write(data, for: attachment) }
            let saved = try SharedImportInbox.read(destination)
            let hash = SHA256.hash(data: saved).map { String(format: "%02x", $0) }.joined()
            guard saved == data, hash == attachment.sha256 else { throw StorageError.migrationVerification }
        }

        try ledgerFile.save(source)
        let saved = try ledgerFile.load()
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
#endif
