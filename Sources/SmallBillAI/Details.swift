#if os(iOS)
import SmallBillImport
import SmallBillCore
import SwiftUI

struct BillDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let id: UUID
    @State private var edit = false
    @State private var pay = false
    @State private var showUndo = false
    @State private var showDelete = false
    @State private var problem: String?

    var body: some View {
        if let bill = store.ledger.bills.first(where: { $0.id == id }) {
            let status = bill.status(on: LocalDate())
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(bill.provider).font(.title2.bold())
                        BillStatusLabel(status: status)
                    }
                    .accessibilityElement(children: .combine)
                    let original = bill.isPaid || status == .overdue
                    LedgerLine(title: original ? tr("Importe original") : tr("Importe a pagar"), value: bill.amount.formatted)
                    if let due = bill.firstDue {
                        LabeledContent(tr("Primer vencimiento"), value: due.formatted)
                    }
                    if let due = bill.secondDue {
                        LabeledContent(tr("Segundo vencimiento"), value: due.formatted)
                        LedgerLine(title: tr("Importe del segundo vencimiento"),
                                   value: bill.secondAmount?.formatted ?? tr("Sin confirmar"))
                    }
                    if status == .overdue {
                        Notice(text: tr("Pasó el primer vencimiento. Revisá el segundo importe o consultá al proveedor antes de pagar."))
                    }
                    if bill.firstDue == nil, !bill.isPaid {
                        Notice(text: tr("Sin fecha confirmada. Esta factura no tendrá recordatorios."))
                    }
                }
                Section(tr("Pago")) {
                    if let payment = bill.payment {
                        LabeledContent(tr("Fecha de pago"), value: payment.date.formatted)
                        LabeledContent(tr("Importe pagado"), value: Money(payment.actualMinor ?? bill.amount.minor, bill.amount.currency).formatted)
                        NavigationLink(tr("Ver gasto vinculado"), value: RecordRoute.expense(payment.expenseID))
                        Button(tr("Volver a pendiente")) { showUndo = true }
                    } else {
                        Button(tr("Marcar como pagada"), systemImage: "checkmark.circle") { pay = true }
                    }
                }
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
            .navigationTitle(tr("Factura"))
            .toolbar { Button(tr("Editar")) { edit = true } }
            .sheet(isPresented: $edit) {
                NavigationStack { BillEditor(original: bill, currency: bill.amount.currency) }
            }
            .sheet(isPresented: $pay) { NavigationStack { PaymentEditor(bill: bill) } }
            .confirmationDialog(tr("¿Volver a pendiente?"), isPresented: $showUndo, titleVisibility: .visible) {
                Button(tr("Volver a pendiente"), role: .destructive) { update { $0.markUnpaid(id) } }
            } message: {
                Text(tr("Se eliminará el gasto vinculado y se actualizarán los recordatorios."))
            }
            .confirmationDialog(tr("¿Eliminar factura?"), isPresented: $showDelete, titleVisibility: .visible) {
                if bill.isPaid {
                    Button(tr("Eliminar factura y gasto"), role: .destructive) { delete(keepExpense: false) }
                    Button(tr("Eliminar factura y conservar gasto"), role: .destructive) { delete(keepExpense: true) }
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

private struct PaymentEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let bill: Bill
    @State private var date = Date.now
    @State private var amount = ""
    @State private var problem: String?

    var body: some View {
        Form {
            DatePicker(tr("Fecha de pago"), selection: $date, in: ...Date.now, displayedComponents: .date)
            let amountTitle = latePayment ? tr("Importe pagado") : tr("Importe pagado (opcional)")
            AmountField(title: amountTitle + " · " + bill.amount.currency.rawValue, amount: $amount)
            if latePayment {
                Notice(text: tr("Pasó el primer vencimiento. Ingresá el importe que pagaste."))
                if let second = bill.secondAmount, let secondDue = bill.secondDue, LocalDate(date) <= secondDue {
                    Button(tr("Usar importe del segundo vencimiento") + " · " + second.formatted) {
                        amount = second.entryText
                    }
                }
            } else {
                Text(tr("Si dejás el importe vacío, se usará el importe confirmado de la factura.") + " " + bill.amount.formatted)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(tr("Marcar como pagada"))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button(tr("Confirmar pago"), action: pay) }
        }
        .problemAlert($problem)
    }

    private var latePayment: Bool { bill.firstDue.map { LocalDate(date) > $0 } ?? false }

    private func pay() {
        do {
            var actual: Int64?
            if !amount.trimmed.isEmpty {
                guard let value = MoneyParser.parse(amount, currency: bill.amount.currency), value.minor > 0 else { throw LedgerError.amount }
                guard value.currency == bill.amount.currency else { throw LedgerError.currency }
                actual = value.minor
            }
            if actual == nil, latePayment {
                problem = tr("Pasó el primer vencimiento. Ingresá el importe que pagaste.")
                return
            }
            try store.change { try $0.markPaid(bill.id, date: LocalDate(date), actualMinor: actual) }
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
