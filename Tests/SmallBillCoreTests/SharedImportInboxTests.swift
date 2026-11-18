import Foundation
import Testing
@testable import SmallBillCore

@Test func sharedImportQueueCanRecoverAndRemoveDocuments() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let inbox = SharedImportInbox(directory: root)
    let document = Data("Synthetic document".utf8)
    #expect(try inbox.entries().isEmpty)
    try inbox.enqueue(document, named: "../Example.pdf")
    try inbox.enqueue(document, named: "Screenshot.png")
    try FileManager.default.createDirectory(at: root.appending(path: "." + UUID().uuidString), withIntermediateDirectories: false)

    let entries = try SharedImportInbox(directory: root).entries()
    #expect(Set(entries.map(\.name)) == ["Example.pdf", "Screenshot.png"])
    let first = try #require(entries.first)
    #expect(try SharedImportInbox.read(first.url) == document)
    try inbox.remove(first.id)
    try inbox.remove(first.id)
    #expect(try inbox.entries().count == 1)
    try inbox.removeAll()
    #expect(try inbox.entries().isEmpty)
}

@Test func sharedImportLimitsLeaveNoIncompleteItem() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let inbox = SharedImportInbox(directory: root)
    #expect(throws: SharedImportError.empty) { try inbox.enqueue(Data(), named: "empty.pdf") }
    #expect(throws: SharedImportError.tooLarge) {
        try inbox.enqueue(Data(count: SharedImportInbox.maximumBytes + 1), named: "oversized.pdf")
    }
    #expect(try inbox.entries().isEmpty)
}
