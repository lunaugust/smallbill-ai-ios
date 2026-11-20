#if os(iOS)
import SmallBillCore
import SwiftUI

package struct ReviewedDocument {
    let capture: CapturedDocument
    let extracted: ExtractedDocument
    let draft: ImportDraft

    var file: (Attachment, Data) { (extracted.attachment, capture.data) }
}

package struct RecordEditor: View {
    @Environment(\.dismiss) private var dismiss

    let kind: DocumentKind
    let ledger: Ledger
    let change: ((inout Ledger) throws -> Void, (Attachment, Data)?) throws -> Void
    let onOpenDuplicate: ((ImportDuplicate) -> Void)?
    let requestNotifications: (() async -> Void)?
    let bill: Bill?
    let expense: Expense?
    let review: ReviewedDocument?
    let didSave: (() -> Void)?
    let onCancel: (() -> Void)?
    let onChangeKind: (() -> Void)?
    @State private var currency: Currency
    @State private var name: String
    @State private var amount: String
    @State private var category: UUID?
    @State private var firstDue: LocalDate?
    @State private var secondDue: LocalDate?
    @State private var secondAmount: String
    @State private var issue: LocalDate?
    @State private var purchase: LocalDate?
    @State private var paymentDate: LocalDate?
    @State private var actualAmount: String
    @State private var period: String
    @State private var invoiceNumber: String
    @State private var reference: String
    @State private var notes: String
    @State private var remindersEnabled: Bool
    @State private var includeInSpending: Bool
    @State private var showsOriginal = false
    @State private var changeKindPrompt = false
    @State private var remember = false
    @State private var problem: String?
    @State private var duplicate: ImportDuplicate?
    @State private var duplicatePrompt = false
    @State private var savedReminderNotice = false

    package init(kind: DocumentKind, currency: Currency, ledger: Ledger,
         change: @escaping ((inout Ledger) throws -> Void, (Attachment, Data)?) throws -> Void,
         bill: Bill? = nil, expense: Expense? = nil,
         review: ReviewedDocument? = nil, didSave: (() -> Void)? = nil,
         onCancel: (() -> Void)? = nil, onChangeKind: (() -> Void)? = nil,
         onOpenDuplicate: ((ImportDuplicate) -> Void)? = nil, requestNotifications: (() async -> Void)? = nil) {
        self.kind = kind
        self.ledger = ledger
        self.change = change
        self.onOpenDuplicate = onOpenDuplicate
        self.requestNotifications = requestNotifications
        self.bill = bill
        self.expense = expense
        self.review = review
        self.didSave = didSave
        self.onCancel = onCancel
        self.onChangeKind = onChangeKind
        let draft = review?.draft
        let proposed = bill?.amount ?? expense?.amount ?? draft?.amount.suggested
        _currency = State(initialValue: proposed?.currency ?? currency)
        _name = State(initialValue: bill?.provider ?? expense?.payee ?? draft?.provider.suggested ?? "")
        _amount = State(initialValue: proposed?.entryText ?? "")
        _category = State(initialValue: bill?.categoryID ?? expense?.categoryID)
        _firstDue = State(initialValue: bill?.firstDue ?? draft?.firstDue.suggested)
        _secondDue = State(initialValue: bill?.secondDue ?? draft?.secondDue.suggested)
        _secondAmount = State(initialValue: bill?.secondAmount?.entryText
                              ?? (draft?.secondAmount.suggested?.currency == proposed?.currency ? draft?.secondAmount.suggested?.entryText : nil) ?? "")
        _issue = State(initialValue: bill?.issueDate ?? draft?.issueDate.suggested)
        _purchase = State(initialValue: expense?.date ?? (review == nil ? LocalDate() : draft?.purchaseDate.suggested))
        _paymentDate = State(initialValue: bill?.payment?.date)
        _actualAmount = State(initialValue: bill?.payment?.actualMinor.map { Money($0, proposed?.currency ?? currency).entryText } ?? "")
        _period = State(initialValue: bill?.period ?? draft?.period ?? "")
        _invoiceNumber = State(initialValue: bill?.invoiceNumber ?? draft?.invoiceNumber ?? "")
        _reference = State(initialValue: bill?.reference ?? draft?.reference ?? "")
        _notes = State(initialValue: bill?.notes ?? expense?.details ?? "")
        _remindersEnabled = State(initialValue: bill?.remindersEnabled ?? true)
        _includeInSpending = State(initialValue: bill?.includeInSpending ?? expense?.includeInSpending ?? true)
    }

    private var isBill: Bool { kind == .bill }
    private var categoryID: UUID { category ?? ledger.category(for: name, details: notes) }

    package var body: some View {
        Form {
            if let review {
                Section {
                    DisclosureGroup(isExpanded: $showsOriginal) {
                        if showsOriginal {
                            if review.extracted.isPDF {
                                Text(review.extracted.pages == 1 ? tr("1 página procesada") :
                                     String.localizedStringWithFormat(tr("%lld páginas procesadas"), Int64(review.extracted.pages)))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            DocumentPreview(data: review.capture.data, isPDF: review.extracted.isPDF)
                        }
                    } label: {
                        Label(tr("Documento original"), systemImage: "doc.text")
                    }
                    if onChangeKind != nil {
                        Picker(tr("Tipo de documento"), selection: Binding(get: { kind }, set: {
                            if $0 != kind { changeKindPrompt = true }
                        })) {
                            Text(tr("Factura")).tag(DocumentKind.bill)
                            Text(tr("Ticket")).tag(DocumentKind.receipt)
                        }
                        .confirmationDialog(alternateKindAction, isPresented: $changeKindPrompt, titleVisibility: .visible) {
                            Button(alternateKindAction) { onChangeKind?() }
                            Button(tr("Cancelar"), role: .cancel) {}
                        } message: {
                            Text(tr("Al cambiar el tipo de documento, se perderán los cambios que hiciste en esta revisión."))
                        }
                    }
                    let usedModel = !review.extracted.modelEvidence.isEmpty
                    Label(usedModel ? tr("Análisis local con Apple Intelligence") : tr("Lectura local del documento"),
                          systemImage: usedModel ? "sparkles" : "doc.text.viewfinder")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if !review.draft.hasRecognizedText {
                        Notice(text: tr("No pudimos leer texto. Podés completar los datos a mano."))
                    }
                } footer: {
                    Text(tr("Revisá los datos antes de guardar"))
                }
            }
            Section(tr("Datos")) {
                TextField(isBill ? tr("Proveedor") : tr("Comercio"), text: $name)
                    .textContentType(.organizationName)
                if let draft = review?.draft {
                    CandidateMenu(title: isBill ? tr("Proveedor") : tr("Comercio"), field: draft.provider, display: { $0 }) { name = $0 }
                }
                Picker(tr("Moneda"), selection: $currency) {
                    ForEach(Currency.allCases) { Text($0.rawValue).tag($0) }
                }
                .disabled(bill?.isPaid == true)
                AmountField(title: isBill ? tr("Importe a pagar") : tr("Importe"), amount: $amount)
                if let draft = review?.draft {
                    CandidateMenu(title: isBill ? tr("Importe a pagar") : tr("Importe"), field: draft.amount, display: \.formatted) {
                        currency = $0.currency
                        amount = $0.entryText
                    }
                }
                Picker(tr("Categoría"), selection: Binding(get: { categoryID }, set: { category = $0 })) {
                    ForEach(ledger.categories) { Label($0.name, systemImage: $0.icon).tag($0.id) }
                }
                if !name.trimmed.isEmpty { Toggle(tr("Recordar categoría para este comercio"), isOn: $remember) }
            }
            if isBill { billFields }
            else { purchaseFields }
            Section(tr("Detalle")) {
                TextField(tr("Notas"), text: $notes, axis: .vertical)
                Toggle(tr("Incluir en gastos"), isOn: $includeInSpending)
                Text(tr("Desactivá esta opción si ya registraste las compras de un resumen de tarjeta."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(review != nil ? tr("Revisar datos") : (isBill ? tr("Factura") : tr("Gasto")))
        .navigationBarTitleDisplayMode(review != nil ? .inline : .automatic)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(tr("Cancelar")) {
                    if let onCancel { onCancel() }
                    else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(tr("Guardar")) { save() }
                    .fontWeight(.semibold)
            }
        }
        .problemAlert($problem)
        .confirmationDialog(tr("El documento podría estar cargado"), isPresented: $duplicatePrompt, titleVisibility: .visible) {
            if let duplicate, let onOpenDuplicate {
                Button(tr("Abrir registro existente")) { onOpenDuplicate(duplicate) }
                Button(tr("Guardar otra copia")) { save(allowDuplicate: true) }
            }
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .alert(tr("Factura guardada"), isPresented: $savedReminderNotice) {
            if let requestNotifications {
                Button(tr("Activar notificaciones")) {
                    Task { await requestNotifications(); finish() }
                }
            }
            Button(tr("Cerrar"), role: .cancel, action: finish)
        } message: {
            Text(tr("Los recordatorios están desactivados. Podés activarlos cuando quieras."))
        }
    }

    private var alternateKindAction: String {
        isBill ? tr("Cambiar a ticket") : tr("Cambiar a factura")
    }

    private var billFields: some View {
        Group {
            Section(tr("Vencimientos")) {
                OptionalDateField(title: tr("Primer vencimiento"), date: $firstDue)
                if let draft = review?.draft {
                    CandidateMenu(title: tr("Primer vencimiento"), field: draft.firstDue, display: \.formatted) { firstDue = $0 }
                }
                if firstDue == nil {
                    Notice(text: tr("Sin fecha confirmada. Esta factura no tendrá recordatorios."))
                }
                OptionalDateField(title: tr("Segundo vencimiento"), date: $secondDue)
                if let draft = review?.draft {
                    CandidateMenu(title: tr("Segundo vencimiento"), field: draft.secondDue, display: \.formatted) { secondDue = $0 }
                }
                AmountField(title: tr("Importe del segundo vencimiento"), amount: $secondAmount)
                if let draft = review?.draft {
                    CandidateMenu(title: tr("Importe del segundo vencimiento"), field: draft.secondAmount, display: \.formatted) {
                        if $0.currency == currency { secondAmount = $0.entryText }
                        else { problem = message(for: LedgerError.currency) }
                    }
                }
                Toggle(tr("Recordatorios"), isOn: $remindersEnabled)
                if review != nil, firstDue != nil, remindersEnabled, let requestNotifications {
                    Button(tr("Activar notificaciones")) {
                        Task { await requestNotifications() }
                    }
                }
            }
            Section(tr("Datos de la factura")) {
                OptionalDateField(title: tr("Fecha de emisión"), date: $issue)
                if let draft = review?.draft {
                    CandidateMenu(title: tr("Fecha de emisión"), field: draft.issueDate, display: \.formatted) { issue = $0 }
                }
                TextField(tr("Período facturado"), text: $period)
                TextField(tr("Número de factura"), text: $invoiceNumber)
                TextField(tr("Referencia de pago"), text: $reference)
            }
            if let paidDate = paymentDate {
                Section(tr("Pago")) {
                    DatePicker(tr("Fecha de pago"), selection: Binding(get: { paymentDate?.date() ?? paidDate.date() },
                               set: { paymentDate = LocalDate($0) }), displayedComponents: .date)
                    AmountField(title: firstDue.map { paidDate > $0 } == true ? tr("Importe pagado") : tr("Importe pagado (opcional)"),
                                amount: $actualAmount)
                }
            }
        }
    }

    private var purchaseFields: some View {
        Section(tr("Compra")) {
            OptionalDateField(title: tr("Fecha de compra"), date: $purchase)
            if let draft = review?.draft {
                CandidateMenu(title: tr("Fecha de compra"), field: draft.purchaseDate, display: \.formatted) { purchase = $0 }
            }
        }
    }

    private func enteredMoney(_ text: String) throws -> Money {
        guard let money = MoneyParser.parse(text, currency: currency), money.minor > 0 else { throw LedgerError.amount }
        guard money.currency == currency else { throw LedgerError.currency }
        return money
    }

    private func save(allowDuplicate: Bool = false) {
        do {
            let money = try enteredMoney(amount)
            if isBill {
                var next = bill ?? Bill(provider: name.trimmed, amount: money, categoryID: categoryID)
                next.provider = name.trimmed
                next.categoryID = categoryID
                next.amount = money
                next.firstDue = firstDue
                next.secondDue = secondDue
                next.secondAmount = secondAmount.trimmed.isEmpty ? nil : try enteredMoney(secondAmount)
                next.issueDate = issue
                next.period = period.trimmed
                next.invoiceNumber = invoiceNumber.trimmed
                next.reference = reference.trimmed
                next.notes = notes
                next.reviewed = true
                next.remindersEnabled = remindersEnabled
                next.includeInSpending = includeInSpending
                if let review { next.source = review.capture.source }
                if let paymentDate {
                    if let firstDue, paymentDate > firstDue, actualAmount.trimmed.isEmpty {
                        problem = tr("Pasó el primer vencimiento. Ingresá el importe que pagaste.")
                        return
                    }
                    next.payment?.date = paymentDate
                    next.payment?.actualMinor = actualAmount.trimmed.isEmpty ? nil : try enteredMoney(actualAmount).minor
                }
                try change({ ledger in
                    if bill == nil, let review, !allowDuplicate {
                        try ledger.checkImport(of: next, hash: review.extracted.attachment.sha256,
                                               anyKind: onOpenDuplicate == nil)
                    }
                    try ledger.save(next, attachment: review?.extracted.attachment)
                    if remember { ledger.learn(next.provider, categoryID: next.categoryID) }
                }, review?.file)
                if review == nil, next.firstDue != nil, next.remindersEnabled, !next.isPaid,
                   requestNotifications != nil {
                    savedReminderNotice = true
                    return
                }
            } else {
                guard let purchase else { problem = tr("Ingresá la fecha de compra."); return }
                var next = expense ?? Expense(payee: name.trimmed, amount: money, date: purchase, categoryID: categoryID)
                next.payee = name.trimmed
                next.categoryID = categoryID
                next.amount = money
                next.date = purchase
                next.details = notes
                next.includeInSpending = includeInSpending
                if review != nil { next.source = .scannedReceipt }
                try change({ ledger in
                    if expense == nil, let review, !allowDuplicate {
                        try ledger.checkReceiptImport(hash: review.extracted.attachment.sha256,
                                                      anyKind: onOpenDuplicate == nil)
                    }
                    try ledger.save(next, attachment: review?.extracted.attachment)
                    if remember { ledger.learn(next.payee, categoryID: next.categoryID) }
                }, review?.file)
            }
            finish()
        } catch let match as ImportDuplicate {
            if onOpenDuplicate != nil {
                duplicate = match
                duplicatePrompt = true
            } else {
                problem = tr("Este documento ya está guardado en SmallBill AI.")
            }
        } catch { problem = message(for: error) }
    }

    private func finish() {
        if let didSave { didSave() }
        else { dismiss() }
    }
}

private struct CandidateMenu<Value: Hashable & Sendable>: View {
    let title: String
    let field: Field<Value>
    let display: (Value) -> String
    let choose: (Value) -> Void

    var body: some View {
        if !field.candidates.isEmpty && (field.suggested == nil || field.candidates.count > 1) {
            Menu {
                ForEach(field.candidates, id: \.value) { candidate in
                    Button { choose(candidate.value) } label: {
                        Text(display(candidate.value))
                        Text(candidate.evidence)
                    }
                }
            } label: {
                Label((field.suggested == nil ? tr("Revisar") : tr("Sugerido")) + " · " + title,
                      systemImage: "text.magnifyingglass")
                    .font(.body)
                    .frame(minHeight: 44)
            }
        }
    }
}
#endif
