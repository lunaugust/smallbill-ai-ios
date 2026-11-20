#if os(iOS)
import SmallBillImport
import Charts
import SmallBillCore
import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let sharedCount: Int
    let open: (SheetRoute) -> Void
    @State private var month = LocalDate()
    @State private var currency: Currency?
    @State private var today = LocalDate()
    @State private var showsCategories = false

    private var selection: Currency { currency ?? store.currency }

    var body: some View {
        let report = MonthlyReport(ledger: store.ledger, month: month, currency: selection, today: today)
        List {
            Picker(tr("Moneda"), selection: Binding(get: { selection }, set: { currency = $0 })) {
                ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if !report.overdue.isEmpty {
                Section {
                    DisclosureGroup {
                        billLinks(report.overdue)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(tr("Facturas vencidas") + " (\(report.overdue.count))", systemImage: Bill.Status.overdue.symbol)
                                .font(.headline)
                            LedgerLine(title: tr("Importe original"), value: formatted(report.overdueAmount, currency: selection))
                        }
                        .foregroundStyle(.primary)
                    }
                }
            }

            Section(tr("Próximos vencimientos")) {
                if let next = report.upcoming.first, let due = next.firstDue {
                    NavigationLink(value: RecordRoute.bill(next.id)) {
                        NextBillRow(bill: next, due: due, today: today)
                    }
                    billLinks(report.upcoming.dropFirst().prefix(7))
                } else if store.ledger.bills.isEmpty && store.ledger.expenses.isEmpty {
                    Button(tr("Importar tu primera factura"), systemImage: "doc.badge.plus") { open(.importDocument(.bill)) }
                        .tint(.ledgerAccent)
                } else {
                    Text(String.localizedStringWithFormat(tr("No hay próximos vencimientos en %@."), selection.rawValue))
                        .foregroundStyle(.secondary)
                }
                if !report.undated.isEmpty {
                    DisclosureGroup {
                        billLinks(report.undated)
                    } label: {
                        LedgerLine(title: tr("Sin vencimiento") + " (\(report.undated.count))",
                                   value: formatted(report.undated.reduce(.zero) { $0 + $1.amount.decimal }, currency: selection))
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
                LedgerLine(title: tr("Gastado (pagado)"), value: formatted(report.spent, currency: selection))
                LedgerLine(title: tr("Pendiente de pago"), value: formatted(report.pending, currency: selection))
                LedgerLine(title: tr("Facturas pagadas del mes"), value: formatted(report.paidObligations, currency: selection))
                DisclosureGroup(tr("Gastos por categoría"), isExpanded: $showsCategories) {
                    categoryBreakdown(report)
                }
            }
        }
        .navigationTitle(tr("Inicio"))
        .onChange(of: phase, initial: true) { if phase == .active { today = LocalDate() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in today = LocalDate() }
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

    @ViewBuilder private func categoryBreakdown(_ report: MonthlyReport) -> some View {
        if report.spent == 0 {
            Text(tr("Todavía no hay gastos para este mes y moneda.")).foregroundStyle(.secondary)
        } else {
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
                        LedgerLine(title: category.name, value: formatted(total, currency: selection) + " · " + share)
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
    private var amount: some View { Text(bill.amount.formatted).font(.title.bold()).monospacedDigit() }
}
#endif
