#if os(iOS)
import SmallBillCore
import SwiftUI

package func tr(_ key: String) -> String {
    Bundle.module.localizedString(forKey: key, value: key, table: nil)
}

package extension DocumentKind {
    var title: String {
        switch self {
        case .bill: tr("Factura")
        case .receipt: tr("Ticket")
        case .cardStatement: tr("Resumen de tarjeta")
        }
    }
}

package extension Currency {
    var balanceTitle: String { self == .ars ? tr("Saldo en pesos") : tr("Saldo en dólares") }
    var payTitle: String { self == .ars ? tr("Pagar pesos") : tr("Pagar dólares") }
}

package func formatted(_ decimal: Decimal, currency: Currency) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "es_AR")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    return currency.rawValue + " " + (formatter.string(from: NSDecimalNumber(decimal: decimal)) ?? "\(decimal)")
}

package func message(for error: Error) -> String {
    switch error {
    case StorageError.notReady: tr("Abrí SmallBill AI una vez para habilitar la importación.")
    case StorageError.busy: tr("SmallBill AI está guardando otros cambios. Volvé a intentar.")
    case SharedImportError.unavailable: tr("El acceso compartido no está disponible con esta instalación.")
    case SharedImportError.multipleDocuments: tr("Compartí un documento por vez.")
    case SharedImportError.tooLarge: tr("El documento supera los 20 MB.")
    case SharedImportError.unsupported, SharedImportError.empty: tr("No pudimos recibir el documento. Probá con un PDF, JPEG, PNG o HEIC.")
    case LedgerError.name: tr("Ingresá un proveedor o comercio.")
    case LedgerError.amount: tr("Ingresá un importe válido mayor que cero.")
    case LedgerError.date: tr("La fecha del gasto o pago no puede estar en el futuro.")
    case LedgerError.secondDeadline: tr("El segundo vencimiento debe ser igual o posterior al primero.")
    case LedgerError.currency: tr("Revisá que los importes usen la misma moneda.")
    case LedgerError.linked: tr("Editá este gasto desde la factura vinculada.")
    case DocumentError.unsupported: tr("Elegí un archivo PDF, JPEG, PNG o HEIC.")
    case DocumentError.unreadable: tr("No pudimos abrir el documento. Probá con otra copia o cargalo a mano.")
    case DocumentError.encrypted: tr("El PDF está protegido. Elegí una copia sin contraseña.")
    case DocumentError.tooLarge: tr("El documento supera los 20 MB.")
    case DocumentError.tooManyPages: tr("Elegí un documento de hasta 10 páginas.")
    case DocumentError.cameraUnavailable: tr("El escáner no está disponible. Podés usar Fotos, Archivos o la carga manual.")
    case DocumentError.cameraDenied: tr("La cámara está desactivada. Podés habilitarla en Ajustes del iPhone.")
    default: tr("No pudimos completar la operación. Volvé a intentarlo.")
    }
}

package struct Notice: View {
    let text: String
    var symbol = "exclamationmark.circle"
    var color: Color = .orange

    package init(text: String, symbol: String = "exclamationmark.circle", color: Color = .orange) {
        self.text = text
        self.symbol = symbol
        self.color = color
    }

    package var body: some View {
        Label(text, systemImage: symbol)
            .font(.footnote)
            .foregroundStyle(.primary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
    }
}

package struct OptionalDateField: View {
    let title: String
    @Binding var date: LocalDate?
    @State private var choosing = false
    @State private var proposed = Date.now

    package init(title: String, date: Binding<LocalDate?>) {
        self.title = title
        _date = date
    }

    package var body: some View {
        Button {
            proposed = date?.date() ?? .now
            choosing = true
        } label: {
            LabeledContent(title, value: date?.formatted ?? tr("Elegir fecha"))
        }
        .sheet(isPresented: $choosing) {
            datePicker
        }
        if date != nil {
            Button(tr("Quitar fecha") + " · " + title, role: .destructive) { date = nil }
        }
    }

    private var datePicker: some View {
        NavigationStack {
            Form { DatePicker(title, selection: $proposed, displayedComponents: .date) }
                .navigationTitle(title)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(tr("Cancelar")) { choosing = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Usar fecha")) { date = LocalDate(proposed); choosing = false }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

package struct AmountField: View {
    let title: String
    @Binding var amount: String

    package init(title: String, amount: Binding<String>) {
        self.title = title
        _amount = amount
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(tr("Ingresá el importe"), text: $amount)
                .font(.body.monospacedDigit())
                .keyboardType(.decimalPad)
                .accessibilityLabel(title)
        }
    }
}

package extension View {
    func problemAlert(_ problem: Binding<String?>) -> some View {
        alert(tr("Atención"), isPresented: Binding(get: { problem.wrappedValue != nil }, set: {
            if !$0 { problem.wrappedValue = nil }
        })) {
            Button(tr("Aceptar"), role: .cancel) {}
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}
#endif
