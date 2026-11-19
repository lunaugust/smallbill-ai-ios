import Foundation
import SmallBillCore
import Testing

@Test func sharedLedgerCreatesAnEmptySnapshotAndReopensSavedRecords() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }

    let url = directory.appending(path: "ledger-v1.json")
    let file = LedgerFile(url: url)
    try file.save(Ledger())
    var ledger = try LedgerFile(url: url).load()
    #expect(ledger.bills.isEmpty)
    #expect(ledger.categories == Category.defaults)

    let bill = Bill(provider: "Comercio sintético", amount: Money(2500, .usd), categoryID: Category.defaults[0].id)
    let attachment = Attachment(name: "ejemplo.pdf", mediaType: "com.adobe.pdf", sha256: "synthetic",
                                source: .share, size: 4)
    let original = directory.appending(path: attachment.path)
    let bytes = Data("%PDF".utf8)
    try ledger.commitChange({ try $0.save(bill, attachment: attachment) },
                            writeOriginal: { try bytes.write(to: original, options: .atomic) }, commit: file.save)

    let reopened = try LedgerFile(url: url).load()
    #expect(reopened.bills.map(\.id) == [bill.id])
    #expect(reopened.bills.first?.amount == bill.amount)
    #expect(reopened.bills.first?.attachmentID == attachment.id)
    #expect(reopened.attachments.map(\.id) == [attachment.id])
    #expect(try Data(contentsOf: original) == bytes)
}
