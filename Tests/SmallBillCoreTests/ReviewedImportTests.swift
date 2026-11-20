import Foundation
import SmallBillCore
import Testing

private enum CommitFailure: Error { case original, ledger }

@Test func retryingReviewedImportCommitsOneRecordAndOriginal() throws {
    let data = Data("synthetic original".utf8)
    let original = Attachment(name: "synthetic.pdf", mediaType: "com.adobe.pdf", sha256: "fixture",
                              source: .share, size: data.count)
    var ledger = Ledger()
    var persisted = ledger
    var files: [UUID: Data] = [:]
    let firstDue = try #require(LocalDate(year: 2026, month: 12, day: 5))
    var bill = Bill(provider: "Ecogas", amount: Money(2_916_965, .ars), categoryID: Category.defaults[0].id)
    bill.firstDue = firstDue
    bill.remindersEnabled = false
    bill.reviewed = true
    let reviewed = bill

    func apply(_ next: inout Ledger) throws {
        try next.checkImport(of: reviewed, hash: original.sha256, anyKind: true)
        try next.save(reviewed, attachment: original)
    }

    #expect(throws: CommitFailure.original) {
        try ledger.commitChange(apply, writeOriginal: { throw CommitFailure.original }, commit: { persisted = $0 })
    }
    #expect(throws: CommitFailure.ledger) {
        try ledger.commitChange(apply, writeOriginal: { files[original.id] = data }, commit: { _ in throw CommitFailure.ledger })
    }
    #expect(ledger.bills.isEmpty)
    #expect(persisted.bills.isEmpty)

    try ledger.commitChange(apply, writeOriginal: { files[original.id] = data }, commit: { persisted = $0 })
    #expect(persisted.bills.map(\.id) == [reviewed.id])
    #expect(persisted.bills.first?.attachmentID == original.id)
    #expect(persisted.bills.first?.amount == Money(2_916_965, .ars))
    #expect(persisted.bills.first?.firstDue == firstDue)
    #expect(persisted.bills.first?.remindersEnabled == false)
    #expect(persisted.attachments.map(\.id) == [original.id])
    #expect(files == [original.id: data])

    #expect(throws: ImportDuplicate.bill(reviewed.id)) {
        try ledger.commitChange(apply, writeOriginal: { Issue.record("Duplicate staged an original") },
                                commit: { _ in Issue.record("Duplicate attempted a commit") })
    }
    #expect(throws: ImportDuplicate.bill(reviewed.id)) {
        try ledger.checkReceiptImport(hash: original.sha256, anyKind: true)
    }
}

@Test func reviewedUSDReceiptIsDetectedEvenIfReimportedAsABill() throws {
    var ledger = Ledger()
    let attachment = Attachment(name: "synthetic.png", mediaType: "public.png", sha256: "receipt",
                                source: .share, size: 12)
    var expense = Expense(payee: "Comercio", amount: Money(1_234, .usd), date: try #require(LocalDate(year: 2026, month: 1, day: 1)),
                          categoryID: Category.defaults.last!.id)
    expense.source = .scannedReceipt
    try ledger.save(expense, attachment: attachment)
    let bill = Bill(provider: expense.payee, amount: expense.amount, categoryID: expense.categoryID)

    #expect(ledger.expenses.first?.amount == Money(1_234, .usd))
    #expect(throws: ImportDuplicate.expense(expense.id)) {
        try ledger.checkReceiptImport(hash: attachment.sha256, anyKind: true)
    }
    #expect(throws: ImportDuplicate.expense(expense.id)) {
        try ledger.checkImport(of: bill, hash: attachment.sha256, anyKind: true)
    }
    try ledger.checkImport(of: bill, hash: attachment.sha256, anyKind: false)
}
