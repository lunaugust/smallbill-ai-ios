import Foundation
import SmallBillCore
import Testing

private let stamp = "2026-11-20T16:17:51.412839422"
private func ticker(bid: String = "1756.2877500000", date: String = stamp, book: String = "usdc_ars") -> String {
    #"{"book":"\#(book)","bid":"\#(bid)","ask":"1900.0000000000","date":"\#(date)"}"#
}

private func quote(_ tickers: String...) throws -> ARQQuote {
    try ARQQuote.decode(Data(("[" + tickers.joined(separator: ",") + "]").utf8))
}

@Test func tickerUsesFullPrecisionSellBidAndRoundsUpOnce() throws {
    let arq = try quote(ticker(bid: "1", book: "usdc_mxn"), ticker())
    #expect(arq.bid == Decimal(string: "1756.28775"))
    #expect(arq.usdcNeeded(forPesos: 100_000) == Decimal(string: "56.94"))
    #expect(arq.usdcNeeded(forPesos: arq.bid * 2) == 2)
    #expect(arq.usdcNeeded(forPesos: Decimal(string: "0.01")!) == Decimal(string: "0.01"))
    #expect(arq.usdcNeeded(forPesos: 0) == nil)
    #expect(arq.usdcNeeded(forPesos: -1) == nil)
}

@Test func quoteTimeUsesProviderTimestampAndDetectsStaleness() throws {
    let arq = try quote(ticker())
    let base = try #require(ISO8601DateFormatter().date(from: "2026-11-20T16:17:51Z"))
    #expect(abs(arq.date.timeIntervalSince(base) - 0.412839422) < 0.000001)
    #expect(!arq.isStale(at: arq.date.addingTimeInterval(60)))
    #expect(arq.isStale(at: arq.date.addingTimeInterval(61)))
    #expect(try quote(ticker(date: "2026-11-20T13:17:51-03:00")).date == base)
}

@Test func rejectsUnusableTickers() {
    for row in [ticker(book: "usdc_brl"), ticker(bid: "0"), ticker(bid: "-2"), ticker(bid: "1.2junk"),
                ticker(bid: "1,5"), ticker(date: "invalid"), #"{"book":"usdc_ars","ask":"900"}"#, ""] {
        #expect(throws: (any Error).self) { try quote(row) }
    }
}

@Test func conversionUsesTheCurrentlyPayablePesos() throws {
    let first = LocalDate(year: 2026, month: 11, day: 20)!
    let second = LocalDate(year: 2026, month: 11, day: 25)!
    let after = LocalDate(year: 2026, month: 11, day: 26)!
    var bill = Bill(provider: "Agua de prueba", amount: Money(18_001, .ars), categoryID: Category.defaults[0].id)
    #expect(bill.payablePesos(on: first) == bill.amount)
    bill.firstDue = first
    bill.secondDue = second
    #expect(bill.payablePesos(on: second) == nil)
    bill.secondAmount = Money(19_001, .ars)
    #expect(bill.payablePesos(on: first) == bill.amount)
    #expect(bill.payablePesos(on: second) == bill.secondAmount)
    #expect(bill.payablePesos(on: after) == nil)
    var ledger = Ledger()
    try ledger.save(bill)
    try ledger.markPaid(bill.id, date: first, today: first)
    #expect(ledger.bills[0].payablePesos(on: first) == nil)
}

@Test func monthlyEstimateRoundsAggregatedUnpaidPesoBalances() throws {
    let month = LocalDate(year: 2026, month: 11, day: 20)!
    let next = LocalDate(year: 2026, month: 12, day: 1)!
    let quote = try quote(ticker(bid: "2000"))
    let pesos = Money(1, .ars)
    var ledger = Ledger()
    var statement = Bill(provider: "Banco de prueba", amount: Money(5_000, .usd), categoryID: Category.defaults[0].id)
    statement.firstDue = month
    #expect(statement.payablePesos(on: month) == nil)
    statement.cardStatement = CardStatement(additionalAmount: pesos)
    try ledger.save(statement)
    #expect(statement.payablePesos(on: month) == pesos)
    var bill = Bill(provider: "Servicio de prueba", amount: pesos, categoryID: Category.defaults[0].id)
    bill.firstDue = month
    try ledger.save(bill)

    func estimate(_ selected: LocalDate) -> Decimal? {
        quote.usdcNeeded(forPesos: MonthlyReport(ledger: ledger, month: selected, currency: .ars, today: month).pending)
    }
    #expect(estimate(month) == Decimal(string: "0.01"))
    #expect(estimate(next) == nil)
    try ledger.recordStatementPayment(statement.id, currencies: [.ars], date: month, today: month)
    #expect(ledger.bills[0].payablePesos(on: month) == nil)
    try ledger.markPaid(bill.id, date: month, today: month)
    #expect(estimate(month) == nil)
}

@Test func confirmedFundingSurvivesEditsAndDoesNotDuplicateSpending() throws {
    var ledger = Ledger()
    let day = LocalDate()
    var bill = Bill(provider: "Servicio", amount: Money(12345, .ars), categoryID: Category.defaults[0].id)
    try ledger.save(bill)
    try ledger.markPaid(bill.id, date: day, usdcMicros: 98765)
    ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    bill = ledger.bills[0]
    bill.notes = "Pago confirmado"
    try ledger.save(bill)
    #expect(ledger.bills[0].payment?.usdcMicros == 98765)
    #expect(ledger.bills[0].payment?.actualMinor == 12345)
    #expect(ledger.expenses.map(\.amount) == [bill.amount])
    ledger.markUnpaid(bill.id)
    #expect(ledger.bills[0].payment == nil)
}

@Test func monthlyAmountsValueBothCurrenciesWithOneFullPrecisionBid() throws {
    let arq = try quote(ticker(bid: "100.001"))
    let usdc = Income(date: LocalDate(), currency: .usdc, minor: 1_234_567)
    let native = MonthlyAmounts(income: usdc)
    #expect(native.usdc == Decimal(string: "1.234567"))
    let mixed = MonthlyAmounts(pesos: arq.bid * 2, usdc: native.usdc)
    let totals = mixed.equivalents(at: arq)
    #expect(totals.pesos == mixed.pesos + native.usdc * arq.bid)
    #expect(totals.usdc == native.usdc + 2)
    #expect(MonthlyAmounts(pesos: 1).equivalents(at: arq).usdc == 1 / arq.bid)
    #expect(MonthlyAmounts(pesos: 1).equivalents(at: arq, coveringPayment: true).usdc == Decimal(string: "0.01"))
}

@Test func monthlyAmountsWithoutQuoteKeepOnlyCompleteTotals() {
    let pesos = MonthlyAmounts(pesos: 123).equivalents(at: nil)
    #expect(pesos.pesos == 123 && pesos.usdc == nil)
    let usdc = MonthlyAmounts(usdc: 5).equivalents(at: nil)
    #expect(usdc.pesos == nil && usdc.usdc == 5)
    let mixed = MonthlyAmounts(pesos: 123, usdc: 5).equivalents(at: nil)
    #expect(mixed.pesos == nil && mixed.usdc == nil)
    let zero = MonthlyAmounts().equivalents(at: nil)
    #expect(zero.pesos == 0 && zero.usdc == 0)
}
