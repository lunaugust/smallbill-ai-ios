#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI

struct BillRow: View {
    @Environment(AppStore.self) private var store
    let bill: Bill
    var today = LocalDate()

    var body: some View {
        let status = bill.status(on: today)
        VStack(alignment: .leading, spacing: 6) {
            if bill.cardStatement != nil {
                Text(bill.provider).font(.headline)
                ForEach(bill.balances) { balance in
                    LedgerLine(title: balance.amount.formatted,
                               value: balance.payment == nil ? tr("Pendiente") : tr("Pagado"))
                }
                if status == .overdue { BillStatusLabel(status: status) }
            } else {
                LedgerLine(title: bill.provider, value: status == .overdue
                           ? tr("Importe original") + " · " + bill.amount.formatted : bill.amount.formatted)
                    .font(.headline)
                BillStatusLabel(status: status)
            }
            if let due = bill.firstDue {
                let deadline = status == .pending ? due.deadlineLabel(relativeTo: today) : (bill.cardStatement == nil ? tr("Primer vencimiento") : tr("Vencimiento"))
                Text(deadline + " · " + due.formatted)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let second = bill.secondDue {
                Text(tr("Segundo vencimiento") + " · " + second.formatted + (bill.secondAmount.map { " · " + $0.formatted } ?? ""))
                    .font(.footnote.weight(status == .overdue ? .semibold : .regular))
            }
            if store.scheduled.contains(bill.id), !bill.isPaid {
                Label(tr("Recordatorios programados"), systemImage: "bell")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct BillsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppStore.self) private var store
    let open: (SheetRoute) -> Void
    @State private var scope = Scope.pending
    @State private var search = ""

    private enum Scope: String, CaseIterable {
        case pending = "Pendientes"
        case paid = "Pagadas"
        case all = "Todas"
    }

    private var results: [Bill] {
        store.ledger.bills.filter {
            (scope == .all || $0.isPaid == (scope == .paid))
                && (search.trimmed.isEmpty || "\($0.provider) \($0.notes) \($0.invoiceNumber)".merchantKey.contains(search.merchantKey))
        }.sorted {
            if let lhs = $0.firstDue, let rhs = $1.firstDue, lhs != rhs { return lhs < rhs }
            if ($0.firstDue == nil) != ($1.firstDue == nil) { return $0.firstDue != nil }
            return $0.createdAt > $1.createdAt
        }
    }

    private var statusPicker: some View {
        Picker(tr("Estado"), selection: $scope) {
            ForEach(Scope.allCases, id: \.self) { Text(tr($0.rawValue)).tag($0) }
        }
    }

    var body: some View {
        List {
            if typeSize.isAccessibilitySize {
                statusPicker.pickerStyle(.menu)
            } else {
                statusPicker.pickerStyle(.segmented)
            }
            if results.isEmpty {
                ContentUnavailableView(store.ledger.bills.isEmpty ? tr("Todavía no hay facturas") : tr("Sin resultados"), systemImage: "doc.text")
            } else {
                ForEach(results) { bill in
                    NavigationLink(value: RecordRoute.bill(bill.id)) { BillRow(bill: bill) }
                }
            }
        }
        .navigationTitle(tr("Facturas"))
        .searchable(text: $search, prompt: tr("Buscar facturas"))
        .toolbar {
            Button(tr("Agregar factura"), systemImage: "plus") { open(.importDocument(.bill)) }
        }
    }
}

struct ExpenseRow: View {
    let expense: Expense
    let category: SmallBillCore.Category?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            LedgerLine(title: expense.payee, value: expense.amount.formatted)
                .font(.headline)
            Text(expense.date.formatted + " · " + (category?.name ?? tr("Otros")))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

struct ExpenseFilters {
    var currency: Currency?
    var category: UUID?
    var month: LocalDate?

    func labels(in ledger: Ledger) -> [String] {
        [month?.monthTitle, ledger.categories.first { $0.id == category }?.name, currency?.rawValue].compactMap { $0 }
    }
}

struct ExpensesView: View {
    @Environment(AppStore.self) private var store
    let open: (SheetRoute) -> Void
    @State private var search = ""
    @Binding var filters: ExpenseFilters

    private var results: [Expense] {
        store.ledger.expenses.filter { expense in
            (filters.currency == nil || expense.amount.currency == filters.currency) &&
            (filters.category == nil || expense.categoryID == filters.category) &&
            (filters.month.map { period in expense.date.isInMonth(of: period) } ?? true) &&
            (search.merchantKey.isEmpty || "\(expense.payee) \(expense.details)".merchantKey.contains(search.merchantKey))
        }.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
    }

    var body: some View {
        let activeFilters = filters.labels(in: store.ledger)
        List {
            if !activeFilters.isEmpty {
                Section(tr("Filtros")) {
                    Text(activeFilters.joined(separator: " · "))
                    Button(tr("Quitar filtros")) { filters = ExpenseFilters() }
                }
            }
            if results.isEmpty {
                ContentUnavailableView(store.ledger.expenses.isEmpty ? tr("Todavía no hay gastos") : tr("Sin resultados"), systemImage: "creditcard")
            } else {
                ForEach(results) { expense in
                    NavigationLink(value: RecordRoute.expense(expense.id)) {
                        ExpenseRow(expense: expense, category: store.ledger.categories.first { $0.id == expense.categoryID })
                    }
                }
            }
        }
        .navigationTitle(tr("Gastos"))
        .searchable(text: $search, prompt: tr("Buscar gastos"))
        .toolbar {
            Button(tr("Filtros"), systemImage: "line.3.horizontal.decrease.circle") { open(.expenseFilters) }
            Menu {
                Button(tr("Escanear ticket"), systemImage: "doc.viewfinder") { open(.importDocument(.receipt)) }
                Button(tr("Gasto manual"), systemImage: "square.and.pencil") { open(.manualExpense) }
            } label: { Image(systemName: "plus") }
            .accessibilityLabel(tr("Agregar gasto"))
        }
    }
}

struct ExpenseFiltersView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var filters: ExpenseFilters

    private var months: [LocalDate] {
        Set(store.ledger.expenses.map { LocalDate(year: $0.date.year, month: $0.date.month, day: 1)! }).sorted(by: >)
    }

    var body: some View {
        Form {
            Picker(tr("Mes"), selection: $filters.month) {
                Text(tr("Todos")).tag(nil as LocalDate?)
                ForEach(months, id: \.self) { date in
                    Text(date.monthTitle)
                        .tag(Optional(date))
                }
            }
            Picker(tr("Categoría"), selection: $filters.category) {
                Text(tr("Todas")).tag(nil as UUID?)
                ForEach(store.ledger.categories) { Text($0.name).tag(Optional($0.id)) }
            }
            Picker(tr("Moneda"), selection: $filters.currency) {
                Text(tr("Todas")).tag(nil as Currency?)
                ForEach(Currency.allCases) { Text($0.rawValue).tag(Optional($0)) }
            }
            if !filters.labels(in: store.ledger).isEmpty {
                Button(tr("Quitar filtros")) { filters = ExpenseFilters() }
            }
        }
        .navigationTitle(tr("Filtros"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Listo")) { dismiss() }
            }
        }
    }
}
#endif
