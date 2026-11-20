#if os(iOS)
import SwiftUI
import SmallBillCore
import SmallBillImport

struct MonthlyIncomeView: View {
    let month: LocalDate
    let entries: [Income]
    @State private var editing: Income?

    var body: some View {
        let totals = entries.reduce(into: MonthlyAmounts()) { sum, income in
            let entry = MonthlyAmounts(income: income)
            sum.pesos += entry.pesos
            sum.usdc += entry.usdc
        }
        DisclosureGroup {
            ForEach(entries) { income in
                Button {
                    editing = income
                } label: {
                    VStack(alignment: .leading) {
                        MonthlyAmountRow(title: income.source.isEmpty ? tr("Ingreso") : income.source,
                                         amounts: MonthlyAmounts(income: income))
                        Text(income.date.formatted).font(.caption)
                    }
                }
            }
            Button(tr("Agregar ingreso"), systemImage: "plus") {
                editing = Income(date: LocalDate().isInMonth(of: month) ? LocalDate() : LocalDate(year: month.year, month: month.month, day: 1)!)
            }
        } label: {
            MonthlyAmountRow(title: tr("Ingresos"), amounts: totals)
        }
        .sheet(item: $editing) { income in
            NavigationStack { IncomeEditor(income: income) }
        }
    }
}

private struct IncomeEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let income: Income
    @State private var date: Date
    @State private var unit: IncomeCurrency
    @State private var source: String
    @State private var amount: String
    @State private var problem: String?
    @State private var deleting = false

    init(income: Income) {
        self.income = income
        _date = State(initialValue: income.date.date())
        _unit = State(initialValue: income.currency)
        _source = State(initialValue: income.source)
        _amount = State(initialValue: income.minor > 0 ? income.currency.format(income.currency.amount(income.minor)) : "")
    }

    var body: some View {
        Form {
            DatePicker(tr("Fecha"), selection: $date, displayedComponents: .date)
            TextField(tr("Origen (opcional)"), text: $source)
            Picker(tr("Moneda"), selection: $unit) {
                ForEach(IncomeCurrency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            AmountField(title: tr("Importe"), amount: $amount)
            if income.minor > 0 {
                Button(tr("Eliminar ingreso"), role: .destructive) { deleting = true }
            }
        }
        .navigationTitle(tr("Ingreso"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Guardar")) {
                    do {
                        guard let minor = unit.minorUnits(amount) else { throw LedgerError.amount }
                        try store.change { try $0.save(Income(id: income.id, date: LocalDate(date), currency: unit, minor: minor, source: source.trimmed)) }
                        dismiss()
                    } catch { problem = message(for: error) }
                }
            }
        }
        .confirmationDialog(tr("¿Eliminar ingreso?"), isPresented: $deleting) {
            Button(tr("Eliminar ingreso"), role: .destructive) {
                do { try store.change { $0.deleteIncome(income.id) }; dismiss() }
                catch { problem = message(for: error) }
            }
        }
        .problemAlert($problem)
    }
}
#endif
