import Foundation
import Testing
@testable import SmallBillCore

private func day(_ y: Int, _ m: Int, _ d: Int) -> LocalDate {
    LocalDate(year: y, month: m, day: d)!
}

private let utilities = Category.defaults[0].id
private let other = Category.defaults.last!.id
private let utc = LocalDate.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
private let november = day(2026, 11, 1)

@Test(arguments: [
    ("$29.169,65", Money(2_916_965, .ars)), ("$736.941,85", Money(73_694_185, .ars)),
    ("ARS 1.590,00", Money(159_000, .ars)), ("29 169,65", Money(2_916_965, .ars)),
    ("29\u{00A0}169,65", Money(2_916_965, .ars)), ("U$S 5,00", Money(500, .usd)),
    ("USD 5.00", Money(500, .usd)), ("USD 1,234.56", Money(123_456, .usd)),
    ("0", Money(0, .ars)), ("92233720368547758,07", Money(Int64.max, .ars))
])
func validAmounts(input: String, expected: Money) {
    #expect(MoneyParser.parse(input) == expected)
    #expect(MoneyParser.parse(expected.entryText, currency: expected.currency) == expected)
}

@Test(arguments: ["1,23,44", "5.00", "123.45,67", "$ -20,00", "ABC", "", "92233720368547758,08"])
func invalidAmounts(_ input: String) {
    #expect(MoneyParser.parse(input) == nil)
}

@Test func civilDatesAndTimeZones() {
    #expect(LocalDate.extract(from: "24/11/2026 · 03-12-2026") == [day(2026, 11, 24), day(2026, 12, 3)])
    #expect(LocalDate.extract(from: "31/02/2026 · 24/1I/2026 · 24/11-2026").isEmpty)
    #expect(LocalDate(year: 2024, month: 2, day: 29) != nil)
    #expect(LocalDate(year: 2026, month: 2, day: 29) == nil)
    let calendar = LocalDate.calendar(timeZone: TimeZone(identifier: "America/Argentina/Cordoba")!)
    let date = day(2026, 11, 24)
    let instant = date.date(calendar: utc, hour: 0)
    #expect(LocalDate(instant, calendar: calendar) == day(2026, 11, 23))
    #expect(LocalDate(date.date(calendar: calendar), calendar: calendar) == date)
}

@Test func gasInvoice() throws {
    let url = try #require(Bundle.module.url(forResource: "gas", withExtension: "txt", subdirectory: "Fixtures"))
    let draft = InvoiceParser().parse(try String(contentsOf: url, encoding: .utf8))
    #expect(draft.kind == .bill)
    #expect(draft.provider.suggested == "Ecogas")
    #expect(draft.amount.suggested == Money(2_916_965, .ars))
    #expect(draft.secondAmount.suggested == Money(3_025_000, .ars))
    #expect(draft.issueDate.suggested == day(2026, 11, 12))
    #expect(draft.firstDue.suggested == day(2026, 11, 24))
    #expect(draft.secondDue.suggested == day(2026, 12, 3))
    #expect(draft.amount.candidates.first?.evidence.contains("$29.169,65") == true)
    #expect(draft.invoiceNumber == "0001-00001234")
    #expect(draft.period == "Octubre 2026")
}

@Test func singleDueAndReferences() {
    let draft = InvoiceParser().parse("""
    EPEC
    Fecha de emisión: 10/11/2026
    Pagar hasta:
    26/11/2026
    Cuenta: 1234-5678
    Total factura: $1.590,00
    """, kind: .bill)
    #expect(draft.firstDue.suggested == day(2026, 11, 26))
    #expect(draft.amount.suggested == Money(159_000, .ars))
    #expect(draft.reference == "1234-5678")
    #expect(draft.secondDue.candidates.isEmpty)
    #expect(draft.secondAmount.candidates.isEmpty)
}

@Test func missingAndConflictingFields() {
    let parser = InvoiceParser()
    let missing = parser.parse("Factura\nFecha de emisión: 12/11/2026\nVencimiento: 24/1I/2026")
    #expect(missing.firstDue.candidates.isEmpty)
    #expect(missing.issueDate.suggested == day(2026, 11, 12))
    #expect(missing.amount.candidates.isEmpty)
    let conflict = parser.parse("""
    Factura
    Vencimiento: 01/12/2026
    Vencimiento: 02/12/2026
    Total a pagar: $300,00
    Total a pagar: $400,00
    Subtotal: $30,00
    """)
    #expect(conflict.firstDue.suggested == nil)
    #expect(conflict.firstDue.candidates.count == 2)
    #expect(conflict.amount.suggested == nil)
    #expect(conflict.amount.candidates.count == 2)
    #expect(parser.parse("Factura\nImporte a pagar: -$3,00").amount.suggested == nil)
}

@Test func receiptAndMerchantLearning() throws {
    let result = InvoiceParser().parse("""
    SUPERMERCADO DE PRUEBA
    FECHA 18/11/2026
    SUBTOTAL $40.000,00
    IVA $8.750,00
    TOTAL $48.750,00
    GRACIAS POR SU COMPRA
    """)
    #expect(result.kind == .receipt)
    #expect(result.purchaseDate.suggested == day(2026, 11, 18))
    #expect(result.firstDue.candidates.isEmpty)
    #expect(result.amount.suggested == Money(4_875_000, .ars))
    var ledger = Ledger()
    #expect(ledger.category(for: result.provider.suggested ?? "") == Category.defaults[6].id)
    #expect(ledger.category(for: "Ecogas") == utilities)
    #expect(ledger.category(for: "OSDE") == Category.defaults[3].id)
    #expect(ledger.category(for: "Negocio nuevo") == other)
    ledger.learn("Álmacén, del Barrio!", categoryID: other)
    let decoded = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    #expect(decoded.category(for: "almacen del barrio") == other)
    #expect(decoded.category(for: "almacen del barrio NORTE") == Category.defaults[6].id)
}

@Test func monthlyReportingIsolatesCurrenciesAndObligations() throws {
    var ledger = Ledger()
    let today = day(2026, 11, 30)
    try ledger.save(Expense(payee: "A", amount: Money(12_000, .ars), date: november, categoryID: utilities), today: today)
    try ledger.save(Expense(payee: "B", amount: Money(500, .usd), date: today, categoryID: other), today: today)
    try ledger.save(Expense(payee: "C", amount: Money(9_000, .ars), date: day(2026, 10, 31), categoryID: other), today: today)
    var excluded = Expense(payee: "D", amount: Money(30_000, .ars), date: today, categoryID: other)
    excluded.includeInSpending = false
    try ledger.save(excluded, today: today)
    var bill = Bill(provider: "Agua", amount: Money(20_000, .ars), categoryID: utilities)
    bill.firstDue = day(2026, 11, 22)
    try ledger.save(bill)
    var olderBill = Bill(provider: "Gas", amount: Money(10_000, .ars), categoryID: utilities)
    olderBill.firstDue = day(2026, 10, 31)
    try ledger.save(olderBill)
    try ledger.save(Bill(provider: "Luz", amount: Money(40_000, .ars), categoryID: utilities))

    let report = MonthlyReport(ledger: ledger, month: november, currency: .ars, today: today)
    #expect(report.spent == 120)
    #expect(report.categoryTotals == [utilities: 120])
    #expect(report.pending == 200)
    #expect(report.overdueAmount == 300)
    #expect(report.overdue.map(\.id) == [olderBill.id, bill.id])
    #expect(report.undated.count == 1)
    #expect(MonthlyReport(ledger: ledger, month: november, currency: .usd, today: today).spent == 5)
    let empty = MonthlyReport(ledger: Ledger(), month: november, currency: .ars, today: today)
    #expect(empty.spent == 0 && empty.categoryTotals.isEmpty && empty.pending == 0)
}

@Test func deadlinesFollowTodayWhileSpendingFollowsTheSelectedMonth() throws {
    let today = day(2026, 11, 30)
    let tomorrow = day(2026, 12, 1)
    var ledger = Ledger()

    func bill(_ provider: String, due: LocalDate?, currency: Currency = .ars) -> Bill {
        var bill = Bill(provider: provider, amount: Money(10_000, currency), categoryID: utilities)
        bill.firstDue = due
        return bill
    }

    let next = bill("Gas", due: today)
    let later = bill("Luz", due: tomorrow)
    let overdue = bill("Agua", due: november)
    let undated = bill("Teléfono", due: nil)
    let dollars = bill("Internet", due: today, currency: .usd)
    for item in [later, dollars, next, overdue, undated] { try ledger.save(item) }

    func report(_ month: LocalDate, currency: Currency = .ars) -> MonthlyReport {
        MonthlyReport(ledger: ledger, month: month, currency: currency, today: today)
    }

    for month in [today, tomorrow] {
        let summary = report(month)
        #expect(summary.upcoming.map(\.id) == [next.id, later.id])
        #expect(summary.overdue.map(\.id) == [overdue.id])
        #expect(summary.undated.map(\.id) == [undated.id])
    }
    #expect(report(today).pending == 200)
    #expect(report(tomorrow).pending == 100)
    #expect(report(today, currency: .usd).upcoming.map(\.id) == [dollars.id])

    try ledger.markPaid(next.id, date: today, actualMinor: 9_000, today: today)
    let paid = report(today)
    #expect(paid.upcoming.map(\.id) == [later.id])
    #expect(paid.pending == 100)
    #expect(paid.paidObligations == 100)
    #expect(paid.spent == 90)
    #expect(report(tomorrow).spent == 0)
    #expect(report(today, currency: .usd).spent == 0)
}

@Test func paymentTransitionsSurviveRoundTripAndKeepOneExpense() throws {
    var ledger = Ledger()
    let today = day(2026, 11, 25)
    var bill = Bill(provider: "Ecogas", amount: Money(30_000, .ars), categoryID: utilities)
    bill.firstDue = day(2026, 11, 26)
    try ledger.save(bill)
    #expect(ledger.expenses.isEmpty)
    try ledger.markPaid(bill.id, date: today, today: today)
    ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    let expense = try #require(ledger.expenses.first)
    try ledger.markPaid(bill.id, date: today, actualMinor: 50_000, today: today)
    #expect(ledger.expenses.count == 1)
    #expect(ledger.expenses[0].amount == bill.amount)
    var updated = try #require(ledger.bills.first)
    updated.provider = "Gas"
    updated.categoryID = other
    updated.amount = Money(31_000, .ars)
    updated.payment?.date = day(2026, 11, 24)
    try ledger.save(updated, today: today)
    #expect(ledger.expenses[0].payee == "Gas")
    #expect(ledger.expenses[0].id == expense.id)
    #expect(ledger.expenses[0].categoryID == other)
    #expect(ledger.expenses[0].date == day(2026, 11, 24))
    #expect(ledger.expenses[0].amount == Money(31_000, .ars))
    #expect(throws: LedgerError.linked) { try ledger.deleteExpense(expense.id) }
    ledger.markUnpaid(bill.id)
    #expect(ledger.expenses.isEmpty)
    #expect(ledger.bills.first?.linkedExpenseID == nil)
    try ledger.markPaid(bill.id, date: today, actualMinor: 32_000, today: today)
    ledger.deleteBill(bill.id, keepExpense: true)
    #expect(ledger.bills.isEmpty)
    #expect(ledger.expenses.first?.linkedBillID == nil)
    #expect(ledger.expenses.first?.amount == Money(32_000, .ars))
}

@Test func validationAndAttachmentLifecycle() throws {
    var ledger = Ledger()
    let today = day(2026, 11, 22)
    var bill = Bill(provider: "ECOGÁS", amount: Money(1_000, .ars), categoryID: utilities)
    bill.firstDue = day(2026, 11, 24)
    bill.secondDue = today
    #expect(throws: LedgerError.secondDeadline) { try ledger.save(bill) }
    bill.secondDue = nil
    bill.invoiceNumber = "A 123"
    bill.issueDate = day(2026, 11, 10)
    let attachment = Attachment(name: "gas.pdf", mediaType: "com.adobe.pdf", sha256: "synthetic", source: .file, size: 100)
    try ledger.save(bill, attachment: attachment)
    var candidate = bill
    candidate.id = UUID()
    candidate.provider = "Ecogas"
    #expect(ledger.duplicate(of: candidate, hash: "different")?.id == bill.id)
    candidate.invoiceNumber = ""
    #expect(ledger.duplicate(of: candidate, hash: "synthetic")?.id == bill.id)
    #expect(ledger.duplicate(of: candidate, hash: "different") == nil)
    #expect(throws: LedgerError.date) { try ledger.markPaid(bill.id, date: day(2026, 11, 23), today: today) }
    try ledger.markPaid(bill.id, date: today, today: today)
    ledger.deleteBill(bill.id, keepExpense: true)
    ledger.pruneAttachments()
    #expect(ledger.attachments.count == 1)
    try ledger.deleteExpense(try #require(ledger.expenses.first).id)
    ledger.pruneAttachments()
    #expect(ledger.attachments.isEmpty)
}

@Test func reminderPlanningCrossesMonthsAndKeepsStableIDs() throws {
    var ledger = Ledger()
    var bill = Bill(provider: "Ecogas", amount: Money(1_000, .ars), categoryID: utilities)
    bill.firstDue = day(2027, 1, 1)
    let settings = ReminderSettings()
    let now = day(2026, 12, 27).date(calendar: utc)
    #expect(ReminderPlanner.plan(bills: [bill], settings: settings, now: now, calendar: utc).isEmpty)
    bill.reviewed = true
    let plan = ReminderPlanner.plan(bills: [bill], settings: settings, now: now, calendar: utc)
    #expect(plan.map { LocalDate($0.fireDate, calendar: utc) } == [day(2026, 12, 29), day(2026, 12, 31), day(2027, 1, 1)])
    #expect(plan == ReminderPlanner.plan(bills: [bill], settings: settings, now: now, calendar: utc))
    #expect(ReminderPlanner.plan(bills: [bill], settings: settings,
                                 now: day(2027, 1, 1).date(calendar: utc, hour: 8), calendar: utc).count == 1)
    #expect(ReminderPlanner.plan(bills: [bill], settings: settings,
                                 now: day(2027, 1, 1).date(calendar: utc, hour: 9), calendar: utc).isEmpty)
    bill.firstDue = day(2027, 1, 2)
    let updated = ReminderPlanner.plan(bills: [bill], settings: settings, now: now, calendar: utc)
    #expect(updated.map(\.id) == plan.map(\.id))
    #expect(updated.map(\.fireDate) != plan.map(\.fireDate))
    #expect(ReminderPlanner.plan(bills: [bill], settings: settings, now: now, calendar: utc, limit: 1).count == 1)
    try ledger.save(bill)
    try ledger.markPaid(bill.id, date: day(2026, 12, 27), today: day(2026, 12, 27))
    #expect(ReminderPlanner.plan(bills: ledger.bills, settings: settings, now: now, calendar: utc).isEmpty)
}

@Test func utilityPaymentLineWithDecimalPoint() {
    let draft = InvoiceParser().parse("""
    ECOGAS
    Fecha de emisión: 12/11/2026    Total a pagar hasta el 24/11/2026    $ 29169.65
    """, currency: .usd)
    #expect(draft.kind == .bill)
    #expect(draft.firstDue.suggested == day(2026, 11, 24))
    #expect(draft.issueDate.suggested == day(2026, 11, 12))
    #expect(draft.amount.suggested == Money(2_916_965, .ars))
    #expect(draft.secondDue.candidates.isEmpty)
}

@Test func utilityBillWithProviderFooterAndFiscalDate() {
    let draft = InvoiceParser().parse("""
    F
    Factura de electricidad
    Fecha de emisión: 10/11/2026
    Período facturado: Octubre 2026
    Liquidación
    Datos del servicio
    Tarifa mensual
    Detalle del consumo
    Información al usuario
    Dudas y consultas
    Aviso anterior    VENCIMIENTO: 25/11/2026
    TOTAL FACTURADO: $139.800,00
    TOTAL A PAGAR: $139.801,00
    Intereses desde el vencimiento anterior al 01/11/2026
    www.epec.com.ar
    Fecha de vencimiento C.E.S.P.: 21/11/2026
    """)
    #expect(draft.provider.suggested == "EPEC")
    #expect(draft.amount.suggested == Money(13_980_100, .ars))
    #expect(draft.firstDue.suggested == day(2026, 11, 25))
    #expect(draft.firstDue.candidates.count == 1)
    #expect(draft.issueDate.suggested == day(2026, 11, 10))
    #expect(InvoiceParser().parse("F\nFactura").provider.suggested == nil)

    let model = InvoiceModelEvidence(excerpts: [.total: "TOTAL FACTURADO: $139.800,00"])
    let withModel = draft.addingModelEvidence([model], sourceText: "TOTAL FACTURADO: $139.800,00", currency: .ars)
    #expect(withModel.amount.suggested == Money(13_980_100, .ars))
}

@Test func modelOnlyEvidenceRequiresSelection() {
    let source = "F\nFactura\nFecha de Vto. CESP 21/11/2026"
    let draft = InvoiceParser().parse(source)
    let model = InvoiceModelEvidence(excerpts: [
        .provider: "EPEC", .total: "TOTAL A PAGAR: $139.801,00",
        .firstDue: "VENCIMIENTO: 25/11/2026", .secondDue: "Fecha de vencimiento C.E.S.P.: 21/11/2026",
        .secondTotal: "Importe segundo vencimiento: -$10,00"
    ])
    let reviewed = draft.addingModelEvidence([model], sourceText: source, currency: .ars)
    #expect(reviewed.provider.suggested == nil)
    #expect(reviewed.provider.candidates.first?.value == "EPEC")
    #expect(reviewed.amount.suggested == nil)
    #expect(reviewed.amount.candidates.first?.value == Money(13_980_100, .ars))
    #expect(reviewed.firstDue.suggested == nil)
    #expect(reviewed.firstDue.candidates.first?.value == day(2026, 11, 25))
    #expect(reviewed.secondDue.candidates.isEmpty)
    #expect(reviewed.secondAmount.candidates.isEmpty)
}

@Test func corroboratedModelEvidenceKeepsConflictsVisible() {
    let primary = """
    Compras de prueba
    Fecha: 18/11/2026
    TOTAL A PAGAR $139.801,00
    """
    let source = primary + "\nTOTAL A PAGAR $139.800,00"
    let draft = InvoiceParser().parse(primary, kind: .receipt)
    let model = InvoiceModelEvidence(excerpts: [
        .provider: "Compras de prueba", .total: "TOTAL A PAGAR $139.800,00",
        .purchaseDate: "Fecha: 18/11/2026", .firstDue: "VENCIMIENTO: 25/11/2026"
    ])
    let reviewed = draft.addingModelEvidence([model], sourceText: source, currency: .ars)
    #expect(reviewed.provider.suggested == "Compras de prueba")
    #expect(reviewed.amount.suggested == nil)
    #expect(Set(reviewed.amount.candidates.map(\.value)) == [Money(13_980_100, .ars), Money(13_980_000, .ars)])
    #expect(reviewed.purchaseDate.suggested == day(2026, 11, 18))
    #expect(reviewed.firstDue.candidates.isEmpty)
}
