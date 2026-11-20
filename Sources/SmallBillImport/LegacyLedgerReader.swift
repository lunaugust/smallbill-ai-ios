#if os(iOS) || canImport(SQLite3)
import Foundation
import SmallBillCore
import SQLite3

package enum LegacyLedgerReader {
    package enum ReadError: Error {
        case invalidStore, invalidRecord, multipleRecords
    }

    // SwiftData's SQLite store contains a single versioned JSON payload. Open it
    // read-only through SQLite so committed rows in the WAL are visible.
    package static func load(from url: URL) throws -> Ledger? {
        var connection: OpaquePointer?
        let opened = sqlite3_open_v2(url.path, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_PRIVATECACHE, nil)
        defer { sqlite3_close(connection) }
        guard opened == SQLITE_OK else { throw ReadError.invalidStore }

        var statement: OpaquePointer?
        let query = "SELECT ZVERSION, ZPAYLOAD FROM ZLEDGERRECORD LIMIT 2"
        guard sqlite3_prepare_v2(connection, query, -1, &statement, nil) == SQLITE_OK else {
            throw ReadError.invalidStore
        }
        defer { sqlite3_finalize(statement) }

        let first = sqlite3_step(statement)
        if first == SQLITE_DONE { return nil }
        guard first == SQLITE_ROW else { throw ReadError.invalidStore }
        guard sqlite3_column_type(statement, 0) == SQLITE_INTEGER,
              sqlite3_column_int64(statement, 0) == 1,
              sqlite3_column_type(statement, 1) == SQLITE_BLOB,
              let bytes = sqlite3_column_blob(statement, 1) else {
            throw ReadError.invalidRecord
        }
        let payload = Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 1)))

        let next = sqlite3_step(statement)
        if next == SQLITE_ROW { throw ReadError.multipleRecords }
        guard next == SQLITE_DONE else { throw ReadError.invalidStore }
        return try JSONDecoder().decode(Ledger.self, from: payload)
    }
}
#endif
