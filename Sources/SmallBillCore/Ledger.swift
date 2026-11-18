import Foundation

public enum ImportSource: String, Codable, Sendable { case manual, camera, photos, file, share }
public enum DocumentKind: String, CaseIterable, Codable, Sendable { case bill, receipt }

public struct Category: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var icon: String
    public var color: String
    public var isSystem: Bool

    public init(id: UUID = UUID(), name: String, icon: String = "tag", color: String = "teal", isSystem: Bool = false) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.isSystem = isSystem
    }

    public static let defaults: [Category] = [
        ("Suministros", "bolt", "teal"), ("Vivienda", "house", "indigo"), ("Tarjeta", "creditcard", "blue"),
        ("Salud", "cross.case", "red"), ("Monotributo", "building.columns", "indigo"),
        ("Administrativo", "folder", "gray"), ("Supermercado", "cart", "green"),
        ("Restaurantes", "fork.knife", "orange"), ("Transporte", "bus", "blue"),
        ("Entretenimiento", "ticket", "purple"), ("Compras", "bag", "pink"), ("Otros", "tag", "gray")
    ].enumerated().map { index, item in
        let id = UUID(uuidString: "52E52FF6-6937-4847-ADE5-" + String(format: "%012d", index + 1))!
        return Category(id: id, name: item.0, icon: item.1, color: item.2, isSystem: true)
    }
}

public struct Merchant: Codable, Sendable {
    public var id = UUID()
    public var displayName: String
    public var normalizedName: String
    public var categoryID: UUID
    public var updatedAt = Date.now
}

public struct Attachment: Codable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var mediaType: String
    public var sha256: String
    public var source: ImportSource
    public var size: Int
    public var createdAt = Date.now

    public init(id: UUID = UUID(), name: String, mediaType: String, sha256: String, source: ImportSource, size: Int) {
        self.id = id
        self.name = name
        self.mediaType = mediaType
        self.sha256 = sha256
        self.source = source
        self.size = size
    }

    public var path: String { id.uuidString }
}

public struct Bill: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var provider: String
    public var amount: Money
    public var categoryID: UUID
    public var firstDue: LocalDate?
    public var secondDue: LocalDate?
    public var secondAmount: Money?
    public var issueDate: LocalDate?
    public var period = ""
    public var invoiceNumber = ""
    public var reference = ""
    public var notes = ""
    public var attachmentID: UUID?
    public var source: ImportSource = .manual
    public var remindersEnabled = true
    public var reviewed = false
    public var includeInSpending = true
    public var payment: Payment?
    public var createdAt = Date.now
    public var updatedAt = Date.now

    public init(provider: String, amount: Money, categoryID: UUID) {
        self.provider = provider
        self.amount = amount
        self.categoryID = categoryID
    }

    public var linkedExpenseID: UUID? { payment?.expenseID }
    public var isPaid: Bool { payment != nil }

    public enum Status { case paid, overdue, today, pending, undated }

    public func status(on day: LocalDate) -> Status {
        if isPaid { return .paid }
        guard let due = firstDue else { return .undated }
        if due == day { return .today }
        return due < day ? .overdue : .pending
    }
}

public struct Payment: Codable, Sendable {
    public var date: LocalDate
    public var actualMinor: Int64?
    public var expenseID = UUID()
}

public struct Expense: Codable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable { case manual, scannedReceipt, paidBill }

    public var id = UUID()
    public var payee: String
    public var details = ""
    public var amount: Money
    public var date: LocalDate
    public var categoryID: UUID
    public var source: Source = .manual
    public var linkedBillID: UUID?
    public var attachmentID: UUID?
    public var includeInSpending = true
    public var createdAt = Date.now
    public var updatedAt = Date.now

    public init(payee: String, amount: Money, date: LocalDate, categoryID: UUID) {
        self.payee = payee
        self.amount = amount
        self.date = date
        self.categoryID = categoryID
    }
}

public enum LedgerError: Error, Equatable {
    case name, amount, date, secondDeadline, linked, missing, category, currency
}

public struct Ledger: Codable, Sendable {
    public var categories = Category.defaults
    public private(set) var merchants: [Merchant] = []
    public private(set) var bills: [Bill] = []
    public private(set) var expenses: [Expense] = []
    public private(set) var attachments: [Attachment] = []

    public init() {}

    public func category(for name: String, details: String = "") -> UUID {
        let key = name.merchantKey
        if let merchant = merchants.first(where: { $0.normalizedName == key }) {
            return merchant.categoryID
        }
        let rules: [(Int, [String])] = [
            (0, ["ecogas", "metrogas", "epec", "edenor", "edesur", "aysa", "aguas cordobesas", "naturgy", "internet", "electricidad", "gas natural"]),
            (3, ["osde", "swiss medical", "farmacia", "prepaga"]),
            (6, ["supermercado", "carrefour", "coto", "jumbo", "disco", "almacen", "dia supermercado"]),
            (1, ["alquiler", "expensas"]), (7, ["restaurante", "cafeteria", "pizzeria"]),
            (8, ["transporte", "colectivo", "sube", "uber"]), (4, ["monotributo"])
        ]
        for input in [key, details.merchantKey] {
            if let rule = rules.first(where: { rule in
                rule.1.contains { (" " + input + " ").contains(" " + $0 + " ") }
            }) {
                return Category.defaults[rule.0].id
            }
        }
        return Category.defaults.last!.id
    }

    public mutating func learn(_ name: String, categoryID: UUID) {
        let key = name.merchantKey
        guard !key.isEmpty else { return }
        if let index = merchants.firstIndex(where: { $0.normalizedName == key }) {
            merchants[index].categoryID = categoryID
            merchants[index].updatedAt = .now
        } else {
            merchants.append(Merchant(displayName: name, normalizedName: key, categoryID: categoryID))
        }
    }

    public mutating func save(_ input: Bill, attachment: Attachment? = nil, today: LocalDate = LocalDate()) throws {
        var bill = input
        let existing = bills.first { $0.id == bill.id }
        guard !bill.provider.trimmed.isEmpty else { throw LedgerError.name }
        guard bill.amount.minor > 0, bill.secondAmount.map({ $0.minor > 0 }) ?? true else { throw LedgerError.amount }
        guard categories.contains(where: { $0.id == bill.categoryID }) else { throw LedgerError.category }
        if let second = bill.secondDue, let first = bill.firstDue, second < first {
            throw LedgerError.secondDeadline
        }
        if let amount = bill.secondAmount, amount.currency != bill.amount.currency { throw LedgerError.currency }
        if let payment = existing?.payment {
            guard bill.amount.currency == existing?.amount.currency else { throw LedgerError.currency }
            if let editedPayment = bill.payment {
                guard editedPayment.date <= today else { throw LedgerError.date }
                guard editedPayment.actualMinor.map({ $0 > 0 }) ?? true else { throw LedgerError.amount }
                bill.payment = Payment(date: editedPayment.date, actualMinor: editedPayment.actualMinor, expenseID: payment.expenseID)
            } else {
                bill.payment = payment
            }
        } else {
            bill.payment = nil
        }
        if let attachment { bill.attachmentID = attachment.id; attachments.append(attachment) }
        bill.updatedAt = .now
        store(bill)
    }

    public mutating func save(_ input: Expense, attachment: Attachment? = nil, today: LocalDate = LocalDate()) throws {
        var expense = input
        guard expense.linkedBillID == nil, !expenses.contains(where: { $0.id == expense.id && $0.linkedBillID != nil }) else { throw LedgerError.linked }
        guard !expense.payee.trimmed.isEmpty else { throw LedgerError.name }
        guard expense.amount.minor > 0 else { throw LedgerError.amount }
        guard expense.date <= today else { throw LedgerError.date }
        guard categories.contains(where: { $0.id == expense.categoryID }) else { throw LedgerError.category }
        if let attachment { expense.attachmentID = attachment.id; attachments.append(attachment) }
        expense.updatedAt = .now
        replaceExpense(expense)
    }

    public mutating func markPaid(_ id: UUID, date: LocalDate, actualMinor: Int64? = nil, today: LocalDate = LocalDate()) throws {
        guard var bill = bills.first(where: { $0.id == id }) else { throw LedgerError.missing }
        guard !bill.isPaid else { return }
        guard date <= today else { throw LedgerError.date }
        guard actualMinor.map({ $0 > 0 }) ?? true else { throw LedgerError.amount }
        bill.payment = Payment(date: date, actualMinor: actualMinor)
        bill.updatedAt = .now
        store(bill)
    }

    public mutating func markUnpaid(_ id: UUID) {
        guard let index = bills.firstIndex(where: { $0.id == id }), let payment = bills[index].payment else { return }
        expenses.removeAll { $0.id == payment.expenseID }
        bills[index].payment = nil
        bills[index].updatedAt = .now
    }

    public mutating func deleteBill(_ id: UUID, keepExpense: Bool) {
        bills.removeAll { $0.id == id }
        if keepExpense, let index = expenses.firstIndex(where: { $0.linkedBillID == id }) {
            expenses[index].linkedBillID = nil
            expenses[index].source = .manual
            expenses[index].updatedAt = .now
        } else {
            expenses.removeAll { $0.linkedBillID == id }
        }
    }

    public mutating func deleteExpense(_ id: UUID) throws {
        guard !expenses.contains(where: { $0.id == id && $0.linkedBillID != nil }) else { throw LedgerError.linked }
        expenses.removeAll { $0.id == id }
    }

    public mutating func pruneAttachments() {
        let referenced = Set(bills.compactMap(\.attachmentID) + expenses.compactMap(\.attachmentID))
        attachments.removeAll { !referenced.contains($0.id) }
    }

    public func duplicate(of bill: Bill, hash: String?) -> Bill? {
        let matchingFiles = Set(attachments.filter { $0.sha256 == hash }.map(\.id))
        return bills.first { existing in
            if let id = existing.attachmentID, matchingFiles.contains(id) { return true }
            guard !bill.invoiceNumber.merchantKey.isEmpty,
                  bill.invoiceNumber.merchantKey == existing.invoiceNumber.merchantKey,
                  bill.provider.merchantKey == existing.provider.merchantKey else { return false }
            return (bill.issueDate != nil && bill.issueDate == existing.issueDate)
                || (!bill.period.merchantKey.isEmpty && bill.period.merchantKey == existing.period.merchantKey)
        }
    }

    public func duplicateReceipt(hash: String) -> Expense? {
        let matchingFiles = Set(attachments.filter { $0.sha256 == hash }.map(\.id))
        return expenses.first { expense in
            expense.source == .scannedReceipt && expense.attachmentID.map(matchingFiles.contains) == true
        }
    }

    private mutating func store(_ bill: Bill) {
        if let index = bills.firstIndex(where: { $0.id == bill.id }) {
            bills[index] = bill
        } else {
            bills.append(bill)
        }
        guard let payment = bill.payment else { return }
        let amount = Money(payment.actualMinor ?? bill.amount.minor, bill.amount.currency)
        var expense = Expense(payee: bill.provider, amount: amount, date: payment.date, categoryID: bill.categoryID)
        expense.id = payment.expenseID
        expense.details = bill.notes
        expense.source = .paidBill
        expense.linkedBillID = bill.id
        expense.attachmentID = bill.attachmentID
        expense.includeInSpending = bill.includeInSpending
        expense.createdAt = expenses.first { $0.id == expense.id }?.createdAt ?? expense.createdAt
        replaceExpense(expense)
    }

    private mutating func replaceExpense(_ expense: Expense) {
        if let index = expenses.firstIndex(where: { $0.id == expense.id }) {
            expenses[index] = expense
        } else {
            expenses.append(expense)
        }
    }
}
