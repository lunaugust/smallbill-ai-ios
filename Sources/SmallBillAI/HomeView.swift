#if os(iOS)
import SmallBillImport
import Charts
import SmallBillCore
import SwiftUI

struct HomeView: View {
    @Environment(ARQQuoteStore.self) private var rates
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let sharedCount: Int
    let open: (SheetRoute) -> Void
    @State private var month = LocalDate()
    @State private var today = LocalDate()
    @State private var showsCategories = false

    var body: some View {
        let pesos = MonthlyReport(ledger: store.ledger, month: month, currency: .ars, today: today)
        let dollars = MonthlyReport(ledger: store.ledger, month: month, currency: .usd, today: today)
        let incomes = store.ledger.incomes.filter { $0.date.isInMonth(of: month) }.sorted { $0.date > $1.date }
        let needsQuote = !incomes.isEmpty || pesos.spent != 0 || pesos.pending != 0 || pesos.paidObligations != 0
        let watchQuote = phase == .active && needsQuote
        let unpaid = store.ledger.bills.filter { !$0.isPaid }
        let dated = unpaid.filter { $0.firstDue != nil }.sorted { $0.firstDue! < $1.firstDue! }
        let overdue = dated.prefix { $0.firstDue! < today }
        let remaining = dated.dropFirst(overdue.count)
        let dueToday = remaining.prefix { $0.firstDue == today }
        let upcoming = remaining.dropFirst(dueToday.count)
        let undated = unpaid.filter { $0.firstDue == nil }
        List {
            if !dueToday.isEmpty {
                Section(tr("Hoy")) {
                    billLinks(dueToday)
                    let total = dueToday.reduce(Decimal.zero) { $0 + ($1.payablePesos(on: today)?.decimal ?? .zero) }
                    LedgerLine(title: tr("Total en pesos"), value: formatted(total, currency: .ars))
                    if total > 0 { USDCConversion(pesos: total) }
                }
            }
            if !overdue.isEmpty {
                Section {
                    DisclosureGroup {
                        billLinks(overdue)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(tr("Facturas vencidas") + " (\(overdue.count))", systemImage: Bill.Status.overdue.symbol)
                                .font(.headline)
                            LedgerLine(title: tr("Importe original"), value: amounts(pesos.overdueAmount, dollars.overdueAmount))
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }

            Section(tr("Próximos vencimientos")) {
                if let next = upcoming.first, let due = next.firstDue {
                    NavigationLink(value: RecordRoute.bill(next.id)) {
                        NextBillRow(bill: next, due: due, today: today)
                    }
                    billLinks(upcoming.dropFirst().prefix(7))
                } else if store.ledger.bills.isEmpty && store.ledger.expenses.isEmpty {
                    Button(tr("Importar tu primera factura"), systemImage: "doc.badge.plus") { open(.importDocument(.bill)) }
                        .tint(.ledgerAccent)
                } else {
                    Text(tr("No hay próximos vencimientos."))
                        .foregroundStyle(.secondary)
                }
                if !undated.isEmpty {
                    DisclosureGroup {
                        billLinks(undated)
                    } label: {
                        LedgerLine(title: tr("Sin vencimiento") + " (\(undated.count))",
                                   value: amounts(undatedTotal(pesos, .ars), undatedTotal(dollars, .usd)))
                    }
                }
            }

            if sharedCount > 0 {
                Section {
                    Button {
                        open(.sharedInbox)
                    } label: {
                        LabeledContent {
                            Text(sharedCount, format: .number)
                        } label: {
                            Label(tr("Documentos compartidos"), systemImage: "tray.and.arrow.down")
                        }
                    }
                }
            }

            Section(tr("Resumen del mes")) {
                HStack {
                    monthButton(-1)
                    Spacer()
                    Text(month.monthTitle).font(.headline).multilineTextAlignment(.center)
                    Spacer()
                    monthButton(1)
                }
                VStack(alignment: .leading, spacing: 5) {
                    MonthlyAmountRow(title: tr("Pendiente de pago"), amounts: MonthlyAmounts(pesos: pesos.pending),
                                     dollars: dollars.pending, pending: true)
                    if pesos.overdue.contains(where: { $0.firstDue?.isInMonth(of: month) == true }) ||
                        dollars.overdue.contains(where: { $0.firstDue?.isInMonth(of: month) == true }) {
                        Text(tr("Incluye facturas vencidas por su importe original."))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                MonthlyIncomeView(month: month, entries: incomes)
                MonthlyAmountRow(title: tr("Gastos"), amounts: MonthlyAmounts(pesos: pesos.spent), dollars: dollars.spent)
                MonthlyAmountRow(title: tr("Facturas pagadas con vencimiento en el mes"),
                                 amounts: MonthlyAmounts(pesos: pesos.paidObligations), dollars: dollars.paidObligations)
                if needsQuote {
                    ARQQuoteCaption(compact: true)
                }
                DisclosureGroup(tr("Gastos por categoría"), isExpanded: $showsCategories) {
                    if pesos.spent == 0 && dollars.spent == 0 {
                        Text(tr("Todavía no hay gastos para este mes.")).foregroundStyle(.secondary)
                    }
                    categoryBreakdown(pesos, currency: .ars)
                    categoryBreakdown(dollars, currency: .usd)
                }
            }
        }
        .navigationTitle(tr("Inicio"))
        .task(id: watchQuote) {
            if watchQuote { await rates.watch() }
        }
        .onChange(of: phase, initial: true) { if phase == .active { today = LocalDate() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in today = LocalDate() }
    }

    private func amounts(_ pesos: Decimal, _ dollars: Decimal) -> String {
        [formatted(pesos, currency: .ars), formatted(dollars, currency: .usd)].joined(separator: "\n")
    }

    private func undatedTotal(_ report: MonthlyReport, _ currency: Currency) -> Decimal {
        report.undated.reduce(.zero) { $0 + ($1.balance(in: currency)?.amount.decimal ?? .zero) }
    }

    private func billLinks(_ bills: some RandomAccessCollection<Bill>) -> some View {
        ForEach(bills) { bill in
            NavigationLink(value: RecordRoute.bill(bill.id)) { BillRow(bill: bill, today: today) }
        }
    }

    private func monthButton(_ step: Int) -> some View {
        Button {
            let calendar = LocalDate.calendar()
            if let next = calendar.date(byAdding: .month, value: step, to: month.date(calendar: calendar)) {
                month = LocalDate(next, calendar: calendar)
            }
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(step < 0 ? tr("Mes anterior") : tr("Mes siguiente"))
    }

    @ViewBuilder private func categoryBreakdown(_ report: MonthlyReport, currency: Currency) -> some View {
        if report.spent > 0 {
            Text(currency.rawValue).font(.headline)
            let categories = store.ledger.categories.filter { report.categoryTotals[$0.id] != nil }
            Chart(categories) { category in
                if let total = report.categoryTotals[category.id] {
                    SectorMark(angle: .value(tr("Importe"), NSDecimalNumber(decimal: total).doubleValue),
                               innerRadius: .ratio(0.72), angularInset: 2)
                        .foregroundStyle(category.tint)
                }
            }
            .frame(height: 140)
            .accessibilityHidden(true) // Each slice is also presented as an accessible text row.
            ForEach(categories) { category in
                if let total = report.categoryTotals[category.id] {
                    let share = (total / report.spent).formatted(.percent.locale(Locale(identifier: "es_AR")).precision(.fractionLength(0...1)))
                    HStack {
                        Image(systemName: category.icon).foregroundStyle(category.tint).accessibilityHidden(true)
                        if currency == .ars {
                            MonthlyAmountRow(title: category.name + " · " + share, amounts: MonthlyAmounts(pesos: total))
                        } else {
                            LedgerLine(title: category.name + " · " + share,
                                       value: String(format: tr("%@ sin convertir"), formatted(total, currency: currency)))
                        }
                    }
                }
            }
        }
    }
}

private struct NextBillRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let bill: Bill
    let due: LocalDate
    let today: LocalDate

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        date.fixedSize()
                        provider.fixedSize()
                        Spacer(minLength: 0)
                        amount.fixedSize()
                    }
                    stacked
                }
            }
            if due > today {
                Label(due.deadlineLabel(relativeTo: today), systemImage: Bill.Status.pending.symbol)
                    .font(.subheadline)
            } else {
                BillStatusLabel(status: .today)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 4) {
            date
            provider
            amount
        }
    }

    private var date: some View {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let display = due.year == today.year ? format : format.year()
        return Text(due.date().formatted(display.locale(Locale(identifier: "es_AR"))))
            .font(.body)
            .accessibilityLabel(due.formatted)
    }

    private var provider: some View { Text(bill.provider).font(.headline) }
    private var amount: some View { Text(bill.balances.filter { $0.payment == nil }.map { $0.amount.formatted }.joined(separator: "\n")).font(.title.bold()).monospacedDigit() }
}
#endif
