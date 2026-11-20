#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI

struct BillDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: UUID
    @Environment(\.scenePhase) private var phase
    @State private var today = LocalDate()
    @State private var edit = false
    @State private var paymentSelection: PaymentSelection?
    @State private var undoCurrency: Currency?
    @State private var showUndo = false
    @State private var showDelete = false
    @State private var problem: String?

    var body: some View {
        if let bill = store.ledger.bills.first(where: { $0.id == id }) {
            let status = bill.status(on: today)
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(bill.provider).font(.title2.bold())
                        BillStatusLabel(status: status)
                    }
                    .accessibilityElement(children: .combine)
                    let original = bill.isPaid || status == .overdue
                    if bill.cardStatement == nil {
                        LedgerLine(title: original ? tr("Importe original") : tr("Importe a pagar"), value: bill.amount.formatted)
                    }
                    if let due = bill.firstDue {
                        LabeledContent(bill.cardStatement == nil ? tr("Primer vencimiento") : tr("Vencimiento"), value: due.formatted)
                    }
                    if let due = bill.secondDue {
                        LabeledContent(tr("Segundo vencimiento"), value: due.formatted)
                        LedgerLine(title: tr("Importe del segundo vencimiento"),
                                   value: bill.secondAmount?.formatted ?? tr("Sin confirmar"))
                    }
                    if status == .overdue, bill.cardStatement == nil {
                        Notice(text: tr("Pasó el primer vencimiento. Revisá el segundo importe o consultá al proveedor antes de pagar."))
                    }
                    if bill.firstDue == nil, !bill.isPaid {
                        Notice(text: tr("Sin fecha confirmada. Esta factura no tendrá recordatorios."))
                    }
                }
                paymentSections(bill)
                Section(tr("Datos de la factura")) {
                    if let category = store.ledger.categories.first(where: { $0.id == bill.categoryID }) {
                        LabeledContent(tr("Categoría"), value: category.name)
                    }
                    if let issue = bill.issueDate { LabeledContent(tr("Fecha de emisión"), value: issue.formatted) }
                    if !bill.period.isEmpty { LabeledContent(tr("Período facturado"), value: bill.period) }
                    if !bill.invoiceNumber.isEmpty { LabeledContent(tr("Número de factura"), value: bill.invoiceNumber) }
                    if !bill.reference.isEmpty { LabeledContent(tr("Referencia de pago"), value: bill.reference) }
                    if !bill.notes.isEmpty { LabeledContent(tr("Notas"), value: bill.notes) }
                }
                if !bill.isPaid {
                    Section(tr("Recordatorios")) {
                        if store.notificationError {
                            Notice(text: tr("No pudimos actualizar los recordatorios. Se volverá a intentar al abrir la app."))
                        } else if !store.reminders.enabled || !bill.remindersEnabled || !store.canNotify {
                            Text(tr("Los recordatorios están desactivados."))
                            if store.authorization == .denied {
                                Button(tr("Abrir Ajustes del iPhone")) {
                                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                                }
                            } else if store.authorization == .notDetermined, store.reminders.enabled, bill.remindersEnabled, bill.firstDue != nil {
                                Button(tr("Activar notificaciones")) { Task { await store.requestNotifications() } }
                            }
                        } else if !store.scheduled.contains(id) {
                            Text(tr("No hay recordatorios pendientes para esta factura."))
                        } else {
                            Label(tr("Recordatorios programados"), systemImage: "bell")
                        }
                    }
                }
                if let attachment = bill.attachmentID { AttachmentSection(id: attachment) }
                Section { Button(tr("Eliminar factura"), role: .destructive) { showDelete = true } }
            }
            .navigationTitle(bill.cardStatement == nil ? tr("Factura") : tr("Resumen de tarjeta"))
            .onChange(of: phase, initial: true) { if phase == .active { today = LocalDate() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in today = LocalDate() }
            .toolbar { Button(tr("Editar")) { edit = true } }
            .sheet(isPresented: $edit) {
                NavigationStack { BillEditor(original: bill, currency: bill.amount.currency) }
            }
            .sheet(item: $paymentSelection) { selection in
                NavigationStack { PaymentEditor(bill: bill, selection: selection) }
            }
            .confirmationDialog(tr("¿Volver a pendiente?"), isPresented: $showUndo, titleVisibility: .visible) {
                Button(tr("Volver a pendiente"), role: .destructive) { update { $0.markUnpaid(id, currency: undoCurrency) } }
            } message: {
                Text(tr("Se eliminará el gasto vinculado y se actualizarán los recordatorios."))
            }
            .confirmationDialog(tr("¿Eliminar factura?"), isPresented: $showDelete, titleVisibility: .visible) {
                if bill.balances.contains(where: { $0.payment != nil }) {
                    Button(bill.cardStatement == nil ? tr("Eliminar factura y gasto") : tr("Eliminar resumen y sus gastos"), role: .destructive) { delete(keepExpense: false) }
                    Button(bill.cardStatement == nil ? tr("Eliminar factura y conservar gasto") : tr("Eliminar resumen y conservar sus gastos"), role: .destructive) { delete(keepExpense: true) }
                } else {
                    Button(tr("Eliminar factura"), role: .destructive) { delete(keepExpense: false) }
                }
            } message: {
                Text(tr("El documento se elimina cuando ya no está vinculado a ningún registro."))
            }
            .problemAlert($problem)
        } else {
            ContentUnavailableView(tr("La factura ya no está disponible"), systemImage: "doc.text")
        }
    }

    @ViewBuilder private func paymentSections(_ bill: Bill) -> some View {
        let statement = bill.cardStatement != nil
        ForEach(bill.balances) { balance in
            Section(statement ? balance.id.balanceTitle : tr("Pago")) {
                if statement {
                    LedgerLine(title: balance.payment == nil ? tr("Pendiente") : tr("Importe original"),
                               value: balance.amount.formatted)
                }
                if let payment = balance.payment {
                    LabeledContent(tr("Fecha de pago"), value: payment.date.formatted)
                    LabeledContent(tr("Importe pagado"), value: Money(payment.actualMinor ?? balance.amount.minor, balance.id).formatted)
                    if let micros = payment.usdcMicros {
                        LedgerLine(title: tr("USDC utilizados"), value: IncomeCurrency.usdc.format(IncomeCurrency.usdc.amount(micros)) + " USDC")
                    }
                    NavigationLink(tr("Ver gasto vinculado"), value: RecordRoute.expense(payment.expenseID))
                    if statement {
                        Button(tr("Editar pago") + " · " + balance.id.rawValue) {
                            paymentSelection = PaymentSelection(currencies: [balance.id], editing: true)
                        }
                    }
                    Button(statement ? tr("Volver a pendiente") + " · " + balance.id.rawValue : tr("Volver a pendiente")) {
                        undoCurrency = balance.id
                        showUndo = true
                    }
                } else {
                    if balance.id == .ars {
                        if let amount = bill.payablePesos(on: today) {
                            USDCConversion(pesos: amount.decimal)
                        } else {
                            OverdueConversion()
                        }
                    }
                    Button(statement ? balance.id.payTitle : tr("Marcar como pagada"), systemImage: "checkmark.circle") {
                        paymentSelection = PaymentSelection(currencies: [balance.id])
                    }
                }
            }
        }
        if bill.balances.count == 2, bill.balances.allSatisfy({ $0.payment == nil }) {
            Button(tr("Pagar ambos"), systemImage: "checkmark.circle") {
                paymentSelection = PaymentSelection(currencies: bill.balances.map(\.id))
            }
        }
    }

    private func update(_ operation: (inout Ledger) -> Void) {
        do { try store.change(operation) }
        catch { problem = message(for: error) }
    }

    private func delete(keepExpense: Bool) {
        do {
            try store.change { $0.deleteBill(id, keepExpense: keepExpense) }
            dismiss()
        } catch { problem = message(for: error) }
    }
}

private struct OverdueConversion: View {
    @State private var currentAmount = ""

    var body: some View {
        AmountField(title: tr("Importe vigente en ARS para estimar los USDC"), amount: $currentAmount)
        if let amount = MoneyParser.parse(currentAmount), amount.currency == .ars, amount.minor > 0 {
            USDCConversion(pesos: amount.decimal)
        }
    }
}

private struct PaymentSelection: Identifiable {
    let id = UUID()
    let currencies: [Currency]
    var editing = false
}

private struct PaymentEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let bill: Bill
    @State private var date = Date.now
    @Environment(ARQQuoteStore.self) private var rates
    @State private var usdcOverride: String?
    let selection: PaymentSelection
    @State private var amounts: [Currency: String]
    init(bill: Bill, selection: PaymentSelection) {
        self.bill = bill
        self.selection = selection
        _usdcOverride = State(initialValue: bill.balance(in: .ars)?.payment?.usdcMicros.map {
            IncomeCurrency.usdc.format(IncomeCurrency.usdc.amount($0))
        })
        let balance = selection.currencies.first.flatMap { bill.balance(in: $0) }
        _date = State(initialValue: min(balance?.payment?.date.date() ?? .now, .now))
        var values: [Currency: String] = [:]
        if let balance, let actual = balance.payment?.actualMinor {
            values[balance.id] = Money(actual, balance.id).entryText
        }
        _amounts = State(initialValue: values)
    }
    @State private var problem: String?

    var body: some View {
        Form {
            DatePicker(tr("Fecha de pago"), selection: $date, in: ...Date.now, displayedComponents: .date)
            let amountTitle = latePayment ? tr("Importe pagado") : tr("Importe pagado (opcional)")
            ForEach(selection.currencies) { currency in
                if let balance = bill.balance(in: currency) {
                    if bill.cardStatement != nil, !latePayment {
                        LedgerLine(title: currency.balanceTitle, value: balance.amount.formatted)
                    } else {
                        AmountField(title: amountTitle + " · " + currency.rawValue, amount: Binding(
                            get: { amounts[currency, default: ""] }, set: { amounts[currency] = $0 }
                        ))
                        if !latePayment {
                            Text(tr("Si dejás el importe vacío, se usará el importe confirmado de la factura.") + " " + balance.amount.formatted)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if let amount = pesosToConvert {
                USDCConversion(pesos: amount.decimal)
            }
            if selection.currencies.contains(.ars) {
                AmountField(title: tr("USDC utilizados"), amount: Binding(
                    get: { paymentUSDC }, set: { usdcOverride = $0 }
                ))
                Text(tr("Ingresá 0 si pagaste con pesos que ya tenías.")).foregroundStyle(.secondary)
            }
            if latePayment {
                Notice(text: tr("Pasó el primer vencimiento. Ingresá el importe que pagaste."))
                if let second = bill.secondAmount, let secondDue = bill.secondDue, LocalDate(date) <= secondDue {
                    Button(tr("Usar importe del segundo vencimiento") + " · " + second.formatted) {
                        amounts[second.currency] = second.entryText
                    }
                }
            }
        }
        .navigationTitle(selection.editing ? tr("Editar pago") : tr("Confirmar pago"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button(tr("Confirmar pago"), action: pay) }
        }
        .problemAlert($problem)
    }

    private var latePayment: Bool { bill.firstDue.map { LocalDate(date) > $0 } ?? false }

    private var paymentUSDC: String {
        if let usdcOverride { return usdcOverride }
        guard LocalDate(date) == LocalDate(), let pesos = pesosToConvert,
              let quote = rates.quote, !rates.failed, !quote.isStale(at: .now),
              let estimate = quote.usdcNeeded(forPesos: pesos.decimal) else { return "" }
        return IncomeCurrency.usdc.format(estimate)
    }

    private var pesosToConvert: Money? {
        guard selection.currencies.contains(.ars), let balance = bill.balance(in: .ars),
              balance.payment == nil else { return nil }
        if bill.cardStatement != nil, !latePayment { return balance.amount }
        let input = amounts[.ars, default: ""].trimmed
        if input.isEmpty { return latePayment ? nil : balance.amount }
        guard let parsed = MoneyParser.parse(input), parsed.currency == .ars, parsed.minor > 0 else { return nil }
        return parsed
    }

    private func pay() {
        do {
            var actual: [Currency: Int64] = [:]
            for unit in selection.currencies {
                if bill.cardStatement != nil, !latePayment { continue }
                let input = amounts[unit, default: ""].trimmed
                if !input.isEmpty {
                    guard let value = MoneyParser.parse(input, currency: unit), value.minor > 0 else { throw LedgerError.amount }
                    guard value.currency == unit else { throw LedgerError.currency }
                    actual[unit] = value.minor
                } else if latePayment {
                    problem = tr("Pasó el primer vencimiento. Ingresá el importe que pagaste.") + " " + unit.rawValue
                    return
                }
            }
            var micros: Int64?
            if selection.currencies.contains(.ars) {
                let input = paymentUSDC.trimmed
                if input.wholeMatch(of: /0+(?:,0{1,6})?/) != nil { micros = 0 }
                else { micros = IncomeCurrency.usdc.minorUnits(input) }
                guard micros != nil else {
                    problem = tr("Ingresá los USDC utilizados, con hasta seis decimales.")
                    return
                }
            }
            try store.change { ledger in
                if bill.cardStatement != nil {
                    try ledger.recordStatementPayment(bill.id, currencies: Set(selection.currencies), date: LocalDate(date),
                                                      actualAmounts: actual, usdcMicros: micros, editing: selection.editing)
                } else {
                    try ledger.markPaid(bill.id, date: LocalDate(date), actualMinor: actual[bill.amount.currency], usdcMicros: micros)
                }
            }
            dismiss()
        } catch { problem = message(for: error) }
    }
}

struct ExpenseDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var edit = false
    @State private var showDelete = false
    @State private var problem: String?

    var body: some View {
        if let expense = store.ledger.expenses.first(where: { $0.id == id }) {
            Form {
                Section {
                    ExpenseRow(expense: expense, category: store.ledger.categories.first { $0.id == expense.categoryID })
                    if !expense.details.isEmpty { LabeledContent(tr("Notas"), value: expense.details) }
                    if !expense.includeInSpending { Text(tr("Excluido del total de gastos")) }
                    if let linked = expense.linkedBillID {
                        NavigationLink(tr("Ver factura vinculada"), value: RecordRoute.bill(linked))
                    }
                }
                if let attachment = expense.attachmentID { AttachmentSection(id: attachment) }
                if expense.linkedBillID == nil {
                    Section { Button(tr("Eliminar gasto"), role: .destructive) { showDelete = true } }
                }
            }
            .navigationTitle(tr("Gasto"))
            .toolbar { if expense.linkedBillID == nil { Button(tr("Editar")) { edit = true } } }
            .sheet(isPresented: $edit) {
                NavigationStack { ExpenseEditor(original: expense, currency: expense.amount.currency) }
            }
            .confirmationDialog(tr("¿Eliminar gasto?"), isPresented: $showDelete, titleVisibility: .visible) {
                Button(tr("Eliminar gasto"), role: .destructive) {
                    do { try store.change { try $0.deleteExpense(id) }; dismiss() }
                    catch { problem = message(for: error) }
                }
            }
            .problemAlert($problem)
        } else {
            ContentUnavailableView(tr("El gasto ya no está disponible"), systemImage: "creditcard")
        }
    }
}

private struct AttachmentSection: View {
    @Environment(AppStore.self) private var store
    let id: UUID
    @State private var original: (Data, Bool)?
    @State private var loading = false
    @State private var failed = false

    var body: some View {
        Section(tr("Documento original")) {
            if let original { DocumentPreview(data: original.0, isPDF: original.1) }
            else if failed { Notice(text: tr("No pudimos abrir el documento guardado.")) }
            else if loading { ProgressView(tr("Leyendo el documento")) }
            else {
                Button(tr("Ver documento original"), systemImage: "doc") { loading = true }
            }
        }
        .task(id: loading) {
            guard loading else { return }
            do {
                let result = try await store.readAttachment(id)
                try Task.checkCancellation()
                original = result
                loading = false
            } catch {
                if !Task.isCancelled { failed = true; loading = false }
            }
        }
    }
}
#endif
