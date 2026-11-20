import Foundation
import SmallBillCore
import Testing

@Test func incomePreservesCurrencyPrecisionAndSurvivesLedgerUpdates() throws {
    #expect(IncomeCurrency.ars.minorUnits("1.234,56") == 123456)
    #expect(IncomeCurrency.ars.minorUnits("1,234") == nil)
    #expect(IncomeCurrency.usdc.minorUnits("0,000001") == 1)
    #expect(IncomeCurrency.usdc.minorUnits("0,0000001") == nil)
    var ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(Ledger()))
    #expect(ledger.incomes.isEmpty)
    var entry = Income(date: LocalDate(), currency: .usdc, minor: 1)
    try ledger.save(entry)
    ledger = try JSONDecoder().decode(Ledger.self, from: JSONEncoder().encode(ledger))
    #expect(ledger.incomes.first?.minor == 1)
    entry.currency = .ars
    entry.minor = 150
    try ledger.save(entry)
    #expect(ledger.incomes.count == 1 && ledger.incomes.first?.currency == .ars)
    ledger.deleteIncome(entry.id)
    #expect(ledger.incomes.isEmpty && ledger.expenses.isEmpty)
}
