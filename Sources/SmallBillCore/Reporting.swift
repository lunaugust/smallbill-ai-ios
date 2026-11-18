import Foundation

public struct MonthlyReport: Sendable {
    public let spent: Decimal
    public let pending: Decimal
    public let undated: [Bill]
    public let overdue: [Bill]
    public let overdueAmount: Decimal
    public let paidObligations: Decimal
    public let categoryTotals: [UUID: Decimal]
    public let upcoming: [Bill]

    public init(ledger: Ledger, month: LocalDate, currency: Currency, today: LocalDate) {
        let expenses = ledger.expenses.filter {
            $0.includeInSpending && $0.amount.currency == currency && $0.date.isInMonth(of: month)
        }
        categoryTotals = Dictionary(grouping: expenses, by: \.categoryID)
            .mapValues { $0.reduce(Decimal.zero) { $0 + $1.amount.decimal } }
        spent = categoryTotals.values.reduce(.zero, +)
        let bills = ledger.bills.filter { $0.amount.currency == currency }
        let unpaid = bills.filter { !$0.isPaid }
        let monthly = bills.filter { $0.firstDue?.isInMonth(of: month) == true }
        pending = monthly.filter { !$0.isPaid }.reduce(.zero) { $0 + $1.amount.decimal }
        paidObligations = monthly.filter(\.isPaid).reduce(.zero) { $0 + $1.amount.decimal }
        undated = unpaid.filter { $0.firstDue == nil }
        overdue = unpaid.filter { $0.status(on: today) == .overdue }.sorted { $0.firstDue! < $1.firstDue! }
        overdueAmount = overdue.reduce(.zero) { $0 + $1.amount.decimal }
        upcoming = unpaid.filter { $0.status(on: today) == .pending || $0.status(on: today) == .today }
            .sorted { $0.firstDue! < $1.firstDue! }
    }
}

public struct ReminderSettings: Codable, Equatable, Sendable {
    public var enabled = true
    public var offsets = [3, 1, 0]
    public var hour = 9
    public var minute = 0
    public init() {}
}

public struct Reminder: Identifiable, Equatable, Sendable {
    public let id: String
    public let billID: UUID
    public let fireDate: Date
}

public enum ReminderPlanner {
    public static func plan(bills: [Bill], settings: ReminderSettings, now: Date,
                            calendar: Calendar = LocalDate.calendar(), limit: Int = 48) -> [Reminder] {
        guard settings.enabled, (0...23).contains(settings.hour), (0...59).contains(settings.minute), limit > 0 else { return [] }
        let offsets = Set(settings.offsets.filter { (0...365).contains($0) })
        let reminders = bills.flatMap { bill -> [Reminder] in
            guard !bill.isPaid, bill.remindersEnabled, bill.reviewed, let due = bill.firstDue else { return [] }
            return offsets.compactMap { offset in
                guard let day = calendar.date(byAdding: .day, value: -offset, to: due.date(calendar: calendar)),
                      let fire = calendar.date(bySettingHour: settings.hour, minute: settings.minute, second: 0, of: day),
                      calendar.isDate(fire, inSameDayAs: day), fire > now else { return nil }
                return Reminder(id: "bill.\(bill.id.uuidString).d\(offset == 0 ? "0" : "-\(offset)")", billID: bill.id, fireDate: fire)
            }
        }
        return Array(reminders.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(limit))
    }
}
