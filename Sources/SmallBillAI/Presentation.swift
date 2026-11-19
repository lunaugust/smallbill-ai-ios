#if os(iOS)
import SmallBillCore
import SwiftUI

func tr(_ key: String) -> String {
    Bundle.module.localizedString(forKey: key, value: key, table: nil)
}

func formatted(_ decimal: Decimal, currency: Currency) -> String {
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "es_AR")
    formatter.numberStyle = .decimal
    formatter.minimumFractionDigits = 2
    formatter.maximumFractionDigits = 2
    return currency.rawValue + " " + (formatter.string(from: NSDecimalNumber(decimal: decimal)) ?? "\(decimal)")
}

func message(for error: Error) -> String {
    switch error {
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

extension Color {
    static let ledgerAccent = Color(uiColor: UIColor { traits in
        if traits.userInterfaceStyle == .dark {
            return UIColor(red: 98 / 255, green: 217 / 255, blue: 189 / 255, alpha: 1)
        }
        return UIColor(red: 0, green: 107 / 255, blue: 93 / 255, alpha: 1)
    })
}

extension LocalDate {
    var monthTitle: String {
        date().formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "es_AR")))
    }

    func deadlineLabel(relativeTo today: LocalDate) -> String {
        let calendar = Self.calendar()
        let days = calendar.dateComponents([.day], from: today.date(calendar: calendar), to: date(calendar: calendar)).day ?? 0
        if days == 1 { return tr("Vence mañana") }
        return String.localizedStringWithFormat(tr("Vence en %lld días"), Int64(days))
    }
}

extension SmallBillCore.Category {
    var tint: Color {
        switch color {
        case "red": .red
        case "green": .green
        case "blue": .blue
        case "indigo": .indigo
        case "orange": .orange
        case "purple": .purple
        case "pink": .pink
        case "gray": .gray
        default: .teal
        }
    }
}

extension Bill.Status {
    var title: String {
        switch self {
        case .paid: tr("Pagada")
        case .overdue: tr("Vencida")
        case .today: tr("Vence hoy")
        case .pending: tr("Pendiente")
        case .undated: tr("Sin vencimiento")
        }
    }

    var symbol: String {
        switch self {
        case .paid: "checkmark.circle"
        case .overdue: "exclamationmark.circle"
        case .today: "calendar.badge.clock"
        case .pending: "clock"
        case .undated: "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .paid: .green
        case .overdue: .red
        case .today, .undated: .orange
        case .pending: .ledgerAccent
        }
    }
}

struct BillStatusLabel: View {
    let status: Bill.Status

    var body: some View {
        Label {
            Text(status.title)
        } icon: {
            Image(systemName: status.symbol).foregroundStyle(status.tint)
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
    }
}

/// Keep currency and digits together when the label or the amount needs more room.
struct LedgerLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let value: String

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(title).fixedSize()
                        Spacer(minLength: 12)
                        amount.fixedSize()
                    }
                    stacked
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.primary)
        .accessibilityElement(children: .combine)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            amount
        }
    }

    private var amount: some View {
        Text(value).monospacedDigit().fontWeight(.semibold)
    }
}

struct Notice: View {
    let text: String
    var symbol = "exclamationmark.circle"
    var color: Color = .orange

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.footnote)
            .foregroundStyle(.primary)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct OptionalDateField: View {
    let title: String
    @Binding var date: LocalDate?
    @State private var choosing = false
    @State private var proposed = Date.now

    var body: some View {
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

struct AmountField: View {
    let title: String
    @Binding var amount: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(tr("Ingresá el importe"), text: $amount)
                .font(.body.monospacedDigit())
                .keyboardType(.decimalPad)
                .accessibilityLabel(title)
        }
    }
}

extension View {
    func problemAlert(_ problem: Binding<String?>, openSettings: OpenURLAction? = nil) -> some View {
        alert(tr("Atención"), isPresented: Binding(get: { problem.wrappedValue != nil }, set: {
            if !$0 { problem.wrappedValue = nil }
        })) {
            if let openSettings {
                Button(tr("Abrir Ajustes del iPhone")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openSettings(url) }
                }
            }
            Button(tr("Aceptar"), role: .cancel) {}
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}
#endif
