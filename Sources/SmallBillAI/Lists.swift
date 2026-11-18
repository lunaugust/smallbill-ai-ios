#if os(iOS)
import Charts
import SmallBillCore
import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    let open: (SheetRoute) -> Void
    @State private var month = LocalDate()
    @State private var currency: Currency?
    @State private var scanMenu = false

    private var selection: Currency { currency ?? store.currency }

    var body: some View {
        let report = MonthlyReport(ledger: store.ledger, month: month, currency: selection, today: LocalDate())
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Button { moveMonth(-1) } label: { Image(systemName: "chevron.left").padding(8) }
                        .accessibilityLabel(tr("Mes anterior"))
                    Spacer()
                    Text(month.date().formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "es_AR"))).capitalized)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Spacer()
                    Button { moveMonth(1) } label: { Image(systemName: "chevron.right").padding(8) }
                        .accessibilityLabel(tr("Mes siguiente"))
                }
                Picker(tr("Moneda"), selection: Binding(get: { selection }, set: { currency = $0 })) {
                    ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                spendingCard(report)
                VStack(alignment: .leading, spacing: 14) {
                    metric(tr("Pendiente de pago"), value: report.pending, symbol: "clock", tint: .orange)
                    metric(tr("Facturas vencidas") + " (\(report.overdue.count))", value: report.overdueAmount, symbol: "exclamationmark.circle", tint: .red)
                    metric(tr("Facturas pagadas del mes"), value: report.paidObligations, symbol: "checkmark.circle", tint: .green)
                    if !report.undated.isEmpty {
                        metric(tr("Sin vencimiento") + " (\(report.undated.count))",
                               value: report.undated.reduce(.zero) { $0 + $1.amount.decimal },
                               symbol: "calendar.badge.exclamationmark", tint: .orange)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 18))
                billGroup(tr("Próximos vencimientos"), bills: Array(report.upcoming.prefix(8)))
                if !report.overdue.isEmpty { billGroup(tr("Facturas vencidas"), bills: report.overdue) }
                if !report.undated.isEmpty { billGroup(tr("Sin vencimiento"), bills: report.undated) }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(tr("Inicio"))
        .safeAreaInset(edge: .bottom) {
            Button { scanMenu = true } label: {
                Label(tr("Escanear"), systemImage: "viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
        .confirmationDialog(tr("Escanear"), isPresented: $scanMenu, titleVisibility: .visible) {
            Button(tr("Factura")) { open(.importDocument(.bill)) }
            Button(tr("Ticket")) { open(.importDocument(.receipt)) }
            Button(tr("Gasto manual")) { open(.manualExpense) }
        }
    }

    private func spendingCard(_ report: MonthlyReport) -> some View {
        let categories = store.ledger.categories.filter { report.categoryTotals[$0.id] != nil }
        return VStack(alignment: .leading, spacing: 12) {
            Label(tr("Gastado (pagado)"), systemImage: "wallet.bifold")
                .font(.headline)
            Text(formatted(report.spent, currency: selection))
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .monospacedDigit()
            if report.spent == 0 {
                Text(tr("Todavía no hay gastos para este mes y moneda."))
                    .foregroundStyle(.secondary)
            } else {
                Chart(categories) { category in
                    if let total = report.categoryTotals[category.id] {
                        SectorMark(angle: .value(tr("Importe"), NSDecimalNumber(decimal: total).doubleValue),
                                   innerRadius: .ratio(0.72), angularInset: 2)
                            .foregroundStyle(category.tint)
                            .accessibilityLabel(category.name)
                            .accessibilityValue(formatted(total, currency: selection))
                    }
                }
                .frame(height: 156)
                ForEach(categories) { category in
                    if let total = report.categoryTotals[category.id] {
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                Label(category.name, systemImage: category.icon).foregroundStyle(category.tint)
                                Spacer()
                                spendingShare(total, spent: report.spent)
                            }
                            VStack(alignment: .leading) {
                                Label(category.name, systemImage: category.icon).foregroundStyle(category.tint)
                                spendingShare(total, spent: report.spent)
                            }
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func spendingShare(_ total: Decimal, spent: Decimal) -> some View {
        let share = total / spent
        let percent = share.formatted(.percent.locale(Locale(identifier: "es_AR")).precision(.fractionLength(0...1)))
        return Text(formatted(total, currency: selection) + " · " + percent)
            .font(.subheadline.monospacedDigit())
    }

    private func metric(_ label: String, value: Decimal, symbol: String, tint: Color) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Label(label, systemImage: symbol).symbolRenderingMode(.hierarchical)
                Spacer()
                Text(formatted(value, currency: selection)).fontWeight(.semibold).monospacedDigit()
            }
            VStack(alignment: .leading, spacing: 4) {
                Label(label, systemImage: symbol)
                Text(formatted(value, currency: selection)).fontWeight(.semibold).monospacedDigit()
            }
        }
        .foregroundStyle(tint)
    }

    private func billGroup(_ title: String, bills: [Bill]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            if bills.isEmpty {
                Text(tr("No hay facturas próximas.")).foregroundStyle(.secondary)
            }
            ForEach(bills) { bill in
                NavigationLink(value: RecordRoute.bill(bill.id)) { BillRow(bill: bill) }
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
    }

    private func moveMonth(_ change: Int) {
        let calendar = LocalDate.calendar()
        guard let next = calendar.date(byAdding: .month, value: change, to: month.date(calendar: calendar)) else { return }
        month = LocalDate(next, calendar: calendar)
    }
}

struct BillRow: View {
    @Environment(AppStore.self) private var store
    let bill: Bill
    private var today: LocalDate { LocalDate() }

    var body: some View {
        let status = bill.status(on: today)
        VStack(alignment: .leading, spacing: 5) {
            Text(bill.provider).font(.headline)
            Text(status == .overdue ? tr("Importe original") + " · " + bill.amount.formatted : bill.amount.formatted)
                .font(.subheadline.monospacedDigit())
            Text(status.title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(status.tint.opacity(0.15), in: Capsule())
            if let due = bill.firstDue {
                Text(tr("Primer vencimiento") + " · " + due.formatted)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if status == .pending {
                    let calendar = LocalDate.calendar()
                    let days = calendar.dateComponents([.day], from: today.date(calendar: calendar), to: due.date(calendar: calendar)).day ?? 0
                    Text(String.localizedStringWithFormat(tr("Vence en %lld días"), Int64(days)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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

    var body: some View {
        List {
            Picker(tr("Estado"), selection: $scope) {
                ForEach(Scope.allCases, id: \.self) { Text(tr($0.rawValue)).tag($0) }
            }
            .pickerStyle(.segmented)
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
            Menu {
                Button(tr("Importar factura"), systemImage: "doc.viewfinder") { open(.importDocument(.bill)) }
                Button(tr("Factura manual"), systemImage: "square.and.pencil") { open(.manualBill) }
            } label: { Image(systemName: "plus") }
            .accessibilityLabel(tr("Agregar factura"))
        }
    }
}

struct ExpenseRow: View {
    let expense: Expense
    let category: SmallBillCore.Category?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(expense.payee).font(.headline)
                    Spacer()
                    Text(expense.amount.formatted).font(.subheadline.monospacedDigit())
                }
                VStack(alignment: .leading) {
                    Text(expense.payee).font(.headline)
                    Text(expense.amount.formatted).font(.subheadline.monospacedDigit())
                }
            }
            Text(expense.date.formatted + " · " + (category?.name ?? tr("Otros")))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

struct ExpensesView: View {
    @Environment(AppStore.self) private var store
    let open: (SheetRoute) -> Void
    @State private var search = ""
    @State private var currency: Currency?
    @State private var category: UUID?
    @State private var month: LocalDate?

    private var months: [LocalDate] {
        Set(store.ledger.expenses.map { LocalDate(year: $0.date.year, month: $0.date.month, day: 1)! }).sorted(by: >)
    }

    private var results: [Expense] {
        store.ledger.expenses.filter { expense in
            (currency == nil || expense.amount.currency == currency) &&
            (category == nil || expense.categoryID == category) &&
            (month.map { period in expense.date.isInMonth(of: period) } ?? true) &&
            (search.merchantKey.isEmpty || "\(expense.payee) \(expense.details)".merchantKey.contains(search.merchantKey))
        }.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
    }

    var body: some View {
        List {
            Section(tr("Filtros")) {
                Picker(tr("Mes"), selection: $month) {
                    Text(tr("Todos")).tag(nil as LocalDate?)
                    ForEach(months, id: \.self) { date in
                        Text(date.date().formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "es_AR"))))
                            .tag(Optional(date))
                    }
                }
                Picker(tr("Categoría"), selection: $category) {
                    Text(tr("Todas")).tag(nil as UUID?)
                    ForEach(store.ledger.categories) { Text($0.name).tag(Optional($0.id)) }
                }
                Picker(tr("Moneda"), selection: $currency) {
                    Text(tr("Todas")).tag(nil as Currency?)
                    ForEach(Currency.allCases) { Text($0.rawValue).tag(Optional($0)) }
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
            Menu {
                Button(tr("Escanear ticket"), systemImage: "doc.viewfinder") { open(.importDocument(.receipt)) }
                Button(tr("Gasto manual"), systemImage: "square.and.pencil") { open(.manualExpense) }
            } label: { Image(systemName: "plus") }
            .accessibilityLabel(tr("Agregar gasto"))
        }
    }
}
#endif
