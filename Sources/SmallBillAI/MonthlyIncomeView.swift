#if os(iOS)
import SwiftUI
import SmallBillCore
import SmallBillImport

struct MonthlyIncomeView: View {
    @Environment(AppStore.self) private var store
    let month: LocalDate
    @State private var editing: Income?

    var body: some View {
        let entries = store.ledger.incomes.filter { $0.date.isInMonth(of: month) }.sorted { $0.date > $1.date }
        DisclosureGroup(tr("Ingresos del mes")) {
            ForEach(entries) { income in
                Button {
                    editing = income
                } label: {
                    VStack(alignment: .leading) {
                        LedgerLine(title: income.source.isEmpty ? tr("Ingreso") : income.source,
                                   value: income.currency.rawValue + " " + income.currency.format(income.currency.amount(income.minor)))
                        Text(income.date.formatted).font(.caption)
                    }
                }
            }
            Button(tr("Agregar ingreso"), systemImage: "plus") {
                editing = Income(date: LocalDate().isInMonth(of: month) ? LocalDate() : LocalDate(year: month.year, month: month.month, day: 1)!)
            }
        }
        .sheet(item: $editing) { income in
            NavigationStack { IncomeEditor(income: income) }
        }
        ForEach(IncomeCurrency.allCases, id: \.self) { unit in
            let total = entries.filter { $0.currency == unit }.reduce(Decimal.zero) { $0 + unit.amount($1.minor) }
            if total > 0 {
                LedgerLine(title: tr("Ingresos") + " · " + unit.rawValue, value: unit.format(total))
            }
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
