#if os(iOS)
import SmallBillCore
import SmallBillImport
import SwiftUI

struct MonthlyAmountRow: View {
    @Environment(ARQQuoteStore.self) private var rates
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let amounts: MonthlyAmounts
    var dollars: Decimal = 0
    var pending = false

    var body: some View {
        let totals = amounts.equivalents(at: rates.quote, coveringPayment: pending)
        // When a mixed income total can't be converted, retain both original subtotals.
        let originalsOnly = totals.pesos == nil && totals.usdc == nil
        let ars = amountText(originalsOnly ? amounts.pesos : totals.pesos, unit: .ars,
                             estimated: !originalsOnly && amounts.usdc != 0)
        let usdc = amountText(originalsOnly ? amounts.usdc : totals.usdc, unit: .usdc,
                              estimated: !originalsOnly && amounts.pesos != 0)
        let stacked = VStack(alignment: .leading, spacing: 3) {
            ars
            usdc
        }
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Group {
                if typeSize.isAccessibilitySize {
                    stacked
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            ars.fixedSize()
                            Spacer(minLength: 0)
                            usdc.fixedSize()
                        }
                        stacked
                    }
                }
            }
            .font(pending ? .title3.weight(.semibold) : .body)
            .monospacedDigit()
            if originalsOnly {
                Text(tr("Importes originales sin convertir")).font(.footnote).foregroundStyle(.secondary)
            }
            if dollars != 0 {
                Text(String(format: tr("+ %@ sin convertir"), formatted(dollars, currency: .usd)))
                    .font(.footnote).monospacedDigit()
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func amountText(_ amount: Decimal?, unit: IncomeCurrency, estimated: Bool) -> some View {
        let value: String
        if let amount {
            // Native USDC income retains up to six decimals. Estimates display two.
            let number = estimated ? IncomeCurrency.ars.format(amount) : unit.format(amount)
            value = unit.rawValue + " " + number
        } else {
            value = unit.rawValue + " —"
        }
        let spoken = if amount == nil {
            String(format: tr("%@ sin cotización"), unit.rawValue)
        } else if estimated {
            String(format: tr("Aproximadamente %@"), value)
        } else {
            value
        }
        return Text((estimated && amount != nil ? "≈ " : "") + value)
            .accessibilityLabel(spoken)
    }
}
#endif
