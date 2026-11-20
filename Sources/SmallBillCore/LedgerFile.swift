import Foundation

package struct LedgerFile {
    package enum FormatError: Error {
        case unsupportedVersion
    }

    private struct Snapshot: Codable {
        let version: Int
        let ledger: Ledger
    }

    private let url: URL

    package init(url: URL) {
        self.url = url
    }

    package func load() throws -> Ledger {
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: url))
        guard snapshot.version == 1 else { throw FormatError.unsupportedVersion }
        return snapshot.ledger
    }

    package func save(_ ledger: Ledger) throws {
        let data = try JSONEncoder().encode(Snapshot(version: 1, ledger: ledger))
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
