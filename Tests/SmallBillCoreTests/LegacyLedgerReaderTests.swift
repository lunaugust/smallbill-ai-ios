#if canImport(SQLite3)
import Foundation
import SmallBillCore
import SmallBillImport
import SQLite3
import Testing

private enum FixtureError: Error { case sqlite }

@Test func legacyLedgerReaderLoadsCommittedWALAndRejectsMultipleRecords() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }

    let url = folder.appending(path: "ledger.store")
    var connection: OpaquePointer?
    defer { sqlite3_close(connection) }
    guard sqlite3_open(url.path, &connection) == SQLITE_OK else { throw FixtureError.sqlite }

    func execute(_ sql: String) throws {
        guard sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK else { throw FixtureError.sqlite }
    }

    try execute("PRAGMA journal_mode=WAL")
    try execute("CREATE TABLE ZLEDGERRECORD (Z_PK INTEGER PRIMARY KEY, Z_ENT INTEGER, Z_OPT INTEGER, ZVERSION INTEGER, ZPAYLOAD BLOB)")
    try execute("PRAGMA wal_checkpoint(TRUNCATE)")
    #expect(try LegacyLedgerReader.load(from: url) == nil)

    var ledger = Ledger()
    let bill = Bill(provider: "Comercio sintético", amount: Money(2500, .ars), categoryID: Category.defaults[0].id)
    try ledger.save(bill)
    let hexPayload = try JSONEncoder().encode(ledger).map { String(format: "%02x", $0) }.joined()
    let insert = "INSERT INTO ZLEDGERRECORD (ZVERSION, ZPAYLOAD) VALUES (1, X'\(hexPayload)')"
    try execute(insert)

    let migrated = try LegacyLedgerReader.load(from: url)
    let recovered = try #require(migrated)
    #expect(recovered.bills.map(\.id) == [bill.id])
    #expect(recovered.bills.first?.amount == bill.amount)

    try execute(insert)
    #expect(throws: LegacyLedgerReader.ReadError.multipleRecords) {
        try LegacyLedgerReader.load(from: url)
    }
}
#endif
