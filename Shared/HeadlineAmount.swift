import SwiftUI
import WageDripCore

/// The headline amount: a large integer with small decimals beside it on the same baseline. The
/// currency is named in the caption above (see `HeadlineCaption`), not as a symbol, so the number
/// stands on its own.
///
/// The integer and the first two decimals roll like a counter; the finer decimals, a shade
/// lighter, just flicker the way a taxi meter's last digits do.
struct HeadlineAmount: View {
    let amount: Decimal
    let currency: String
    let fractionDigits: Int
    var integerSize: CGFloat = 64
    var fractionSize: CGFloat = 24

    var body: some View {
        let parts = MoneyFormatter.parts(amount, fractionDigits: fractionDigits)
        let coarse = parts.fraction.isEmpty ? "" : "." + String(parts.fraction.prefix(2))
        let fine = String(parts.fraction.dropFirst(2))

        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: parts.integer)
                .font(ReceiptTheme.font(size: integerSize, weight: .medium))
                .tracking(-integerSize * 0.03)
                .contentTransition(.numericText(countsDown: false))
                .animation(.snappy(duration: 0.25), value: parts.integer)
            if !coarse.isEmpty {
                Text(verbatim: coarse)
                    .font(ReceiptTheme.font(size: fractionSize))
                    .contentTransition(.numericText(countsDown: false))
                    .animation(.snappy(duration: 0.25), value: coarse)
            }
            if !fine.isEmpty {
                Text(verbatim: fine)
                    .font(ReceiptTheme.font(size: fractionSize))
                    .foregroundStyle(ReceiptTheme.inkSecondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(ReceiptTheme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MoneyFormatter.string(amount, currency: currency, fractionDigits: 2)))
    }
}

/// "今日实收 · USD": the period, and the currency the headline amount is in.
struct HeadlineCaption: View {
    let period: Period
    let currency: String

    var body: some View {
        Text(period.headlineLabel) + Text(verbatim: " · \(currency)")
    }
}
