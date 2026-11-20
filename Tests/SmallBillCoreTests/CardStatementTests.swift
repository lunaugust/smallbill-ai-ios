import Foundation
import SmallBillCore
import Testing

private let due = LocalDate(year: 2026, month: 11, day: 24)!
private let before = LocalDate(year: 2026, month: 11, day: 20)!
private let after = LocalDate(year: 2026, month: 12, day: 1)!
private let pesos = Money(12_000_000, .ars)
private let dollars = Money(3_500, .usd)

private func statement(extra: Money? = dollars) -> Bill {
    var bill = Bill(provider: "Banco de Prueba", amount: pesos, categoryID: Category.defaults[2].id)
    bill.cardStatement = CardStatement(additionalAmount: extra)
    bill.firstDue = due
    bill.reviewed = true
    return bill
}

@Test func importsPayableStatementBalancesAndSharedDeadline() {
    let text = """
    Banco de Prueba
    RESUMEN DE TARJETA DE CRÉDITO
    Fecha de cierre: 12/11/2026
    Vencimiento anterior: 24/10/2026
    Vencimiento: 24/11/2026
    Próximo vencimiento: 24/12/2026
    Vencimiento CESP: 30/11/2026
    Compra en librería: $ 200,00
    Total consumos en dólares: USD 6,00
    Pago mínimo: $ 12.000
    Saldo anterior: US$ 20
    Total a pagar: $ 120.000 y US$ 35
    """
    let parser = InvoiceParser()
    let draft = parser.parse(text, currency: .usd)
    #expect(draft.kind == .cardStatement)
    #expect(draft.provider.suggested == "Banco de Prueba")
    #expect(draft.firstDue.suggested == due)
    #expect(draft.statementBalance(in: .ars).suggested == pesos)
    #expect(draft.statementBalance(in: .usd).suggested == dollars)
    let conflict = parser.parse(text + "\nSaldo en dólares: 40,00")
    #expect(conflict.statementBalance(in: .ars).suggested == pesos)
    #expect(conflict.statementBalance(in: .usd).suggested == nil)
    #expect(conflict.statementBalance(in: .usd).candidates.count == 2)
    let labeled = parser.parse("Saldo en dólares:\n35,00\nTotal a pagar: 99,00", kind: .cardStatement)
    #expect(labeled.statementBalance(in: .usd).suggested == dollars)
    #expect(labeled.statementBalance(in: .ars).candidates.isEmpty)
    let model = draft.addingModelEvidence([InvoiceModelEvidence(excerpts: [.dollarsBalance: "Total a pagar: USD 4"])],
                                          sourceText: text, currency: .ars)
    #expect(model.statementBalance(in: .usd).suggested == nil)
    #expect(model.statementBalance(in: .ars).suggested == pesos)
    let modelOnly = parser.parse("", kind: .cardStatement).addingModelEvidence(
        [InvoiceModelEvidence(excerpts: [.pesosBalance: "Saldo en pesos: 100,00"])], sourceText: "", currency: .ars)
    #expect(modelOnly.statementBalance(in: .ars).suggested == nil)
    #expect(modelOnly.statementBalance(in: .ars).candidates.count == 1)
}

@Test func statementColumnsRequireCurrencyHeadingsAndModelExcerptsKeepContext() {
    let parser = InvoiceParser()
    let table = """
    Banco de Prueba
    Resumen de cuenta
    Pago mínimo: $ 12.000
    Vencimiento: 24/11/2026 · Cierre: 12/11/2026
    Dólares    Pesos
    Saldo actual    35,00     120.000,00
    """
    let draft = parser.parse(table)
    #expect(draft.kind == .cardStatement && draft.firstDue.suggested == due)
    #expect(draft.statementBalance(in: .usd).suggested == dollars)
    #expect(draft.statementBalance(in: .ars).suggested == pesos)
    #expect(parser.parse("Saldo actual 35,00 120.000,00", kind: .cardStatement).amount.candidates.isEmpty)
    let minimum = "Pago mínimo total a pagar: USD 5"
    let reviewed = parser.parse(minimum, kind: .cardStatement).addingModelEvidence(
        [InvoiceModelEvidence(excerpts: [.dollarsBalance: "total a pagar: USD 5"])], sourceText: minimum, currency: .ars)
    #expect(reviewed.statementBalance(in: .usd).suggested == nil)
}

@Test func separatePaymentsKeepReportsRemindersAndExpensesInSync() throws {
    var ledger = Ledger()
    let bill = statement()
    try ledger.save(bill)
    func report(_ currency: Currency, month: LocalDate = due) -> MonthlyReport {
        MonthlyReport(ledger: ledger, month: month, currency: currency, today: after)
    }
    func reminders() -> [Reminder] {
        ReminderPlanner.plan(bills: ledger.bills, settings: ReminderSettings(), now: before.date())
    }
    let scheduled = reminders().map(\.id)
    #expect(scheduled.count == 3)
    #expect(reminders().allSatisfy { $0.provider == bill.provider && $0.pendingAmounts == [pesos, dollars] && $0.due == due })
    try ledger.recordStatementPayment(bill.id, currencies: [.ars], date: before, today: after)
    #expect(reminders().first?.pendingAmounts == [dollars])
    let pesoExpense = try #require(ledger.expenses.first)
    #expect(report(.ars).pending == 0 && report(.ars).overdue.isEmpty)
    #expect(report(.ars).spent == 120_000 && report(.ars).paidObligations == 120_000)
    #expect(report(.usd).pending == 35 && report(.usd).overdueAmount == 35)
    #expect(reminders().map(\.id) == scheduled)
    #expect(ledger.bills.first?.isPaid == false)
    try ledger.recordStatementPayment(bill.id, currencies: [.usd], date: after, actualAmounts: [.usd: 3600], today: after)
    #expect(ledger.bills.first?.isPaid == true && reminders().isEmpty)
    #expect(report(.usd).paidObligations == 35 && report(.usd).spent == 0)
    #expect(report(.usd, month: after).spent == 36)
    let dollarID = try #require(ledger.bills.first?.balance(in: .usd)?.payment?.expenseID)
    try ledger.recordStatementPayment(bill.id, currencies: [.usd], date: due, editing: true, today: after)
    #expect(ledger.expenses.first { $0.id == dollarID }?.amount == dollars)
    #expect(ledger.expenses.first { $0.id == dollarID }?.date == due)
    #expect(ledger.expenses.first { $0.id == pesoExpense.id }?.updatedAt == pesoExpense.updatedAt)
    ledger.markUnpaid(bill.id, currency: .ars)
    #expect(ledger.expenses.map(\.id) == [dollarID])
    #expect(report(.ars).pending == 120_000 && report(.usd).pending == 0)
    #expect(reminders().map(\.id) == scheduled)
}

@Test func combinedPaymentIsAtomicAndRetriesKeepOneExpensePerCurrency() throws {
    var ledger = Ledger()
    let bill = statement()
    let attachment = Attachment(name: "resumen.pdf", mediaType: "com.adobe.pdf", sha256: "synthetic", source: .share, size: 5)
    try ledger.save(bill, attachment: attachment)
    #expect(throws: LedgerError.amount) {
        try ledger.recordStatementPayment(bill.id, currencies: [.ars, .usd], date: after, actualAmounts: [.ars: 30], today: after)
    }
    #expect(ledger.expenses.isEmpty && ledger.bills[0].balances.allSatisfy { $0.payment == nil })
    try ledger.recordStatementPayment(bill.id, currencies: [.ars, .usd], date: due, today: due)
    let ids = Set(ledger.expenses.map(\.id))
    #expect(ids.count == 2)
    ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    try ledger.recordStatementPayment(bill.id, currencies: [.ars, .usd], date: due, today: due)
    #expect(Set(ledger.expenses.map(\.id)) == ids && ledger.expenses.count == 2)
    #expect(ledger.expenses.allSatisfy { $0.date == due && $0.linkedBillID == bill.id && $0.attachmentID == attachment.id })
    #expect(throws: ImportDuplicate.bill(bill.id)) { try ledger.checkImport(of: statement(), hash: "synthetic", anyKind: true) }
    var remove = ledger
    remove.deleteBill(bill.id, keepExpense: false)
    remove.pruneAttachments()
    #expect(remove.expenses.isEmpty && remove.attachments.isEmpty)
    ledger.deleteBill(bill.id, keepExpense: true)
    ledger.pruneAttachments()
    #expect(ledger.expenses.count == 2 && ledger.expenses.allSatisfy { $0.linkedBillID == nil && $0.source == .manual })
    #expect(ledger.attachments.map(\.id) == [attachment.id])
}

@Test func singleCurrencyStatementCanGainAnotherBalanceAfterPayment() throws {
    var ledger = Ledger()
    var bill = statement(extra: nil)
    bill.amount = dollars
    try ledger.save(bill)
    #expect(throws: LedgerError.currency) {
        try ledger.recordStatementPayment(bill.id, currencies: [.ars, .usd], date: due, today: due)
    }
    #expect(ledger.expenses.isEmpty)
    try ledger.recordStatementPayment(bill.id, currencies: [.usd], date: due, today: due)
    let expense = try #require(ledger.expenses.first)
    #expect(ledger.bills[0].isPaid)
    bill.amount = pesos
    bill.cardStatement = CardStatement(additionalAmount: dollars)
    try ledger.save(bill)
    #expect(ledger.bills[0].balance(in: .usd)?.payment?.expenseID == expense.id)
    #expect(!ledger.bills[0].isPaid && ledger.expenses.count == 1)
    bill.cardStatement = CardStatement()
    #expect(throws: LedgerError.linked) { try ledger.save(bill) }
    bill.cardStatement = CardStatement(additionalAmount: pesos)
    #expect(throws: LedgerError.currency) { try ledger.save(bill) }
}

@Test func historicalCardCategoryBillKeepsOriginalKindAndLinks() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("ledger-v1.json")
    let bill = Bill(provider: "Banco de Prueba", amount: dollars, categoryID: Category.defaults[2].id)
    let attachment = Attachment(name: "viejo.pdf", mediaType: "com.adobe.pdf", sha256: "old", source: .file, size: 5)
    var legacy = Ledger()
    try legacy.save(bill, attachment: attachment)
    try legacy.markPaid(bill.id, date: due, today: due)
    let payload = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy))
    try JSONSerialization.data(withJSONObject: ["version": 1, "ledger": payload]).write(to: url)
    let file = LedgerFile(url: url)
    var ledger = try file.load()
    try ledger.save(statement())
    try file.save(ledger)
    let restored = try file.load()
    let old = try #require(restored.bills.first { $0.id == bill.id })
    #expect(old.cardStatement == nil && old.isPaid && old.attachmentID == attachment.id)
    #expect(old.linkedExpenseID == legacy.expenses.first?.id && restored.expenses.first?.linkedBillID == old.id)
    #expect(restored.bills.last?.balances.map(\.amount) == [pesos, dollars])
}
