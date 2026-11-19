#if os(iOS)
import SmallBillCore
import SmallBillImport
import SwiftUI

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

#endif
