import SwiftUI

/// Money text. Tabular lining figures; grayscale only.
/// Expense vs income is shown by sign ("+" on inflows) and weight (inflows semibold), never by color.
struct AmountText: View {
    enum Size: Hashable, Sendable {
        case hero, title, regular, small
    }

    let amount: Decimal
    var kind: AmountKind = .transaction
    var size: Size = .regular
    var currencyCode: String = "USD"
    /// Secondary ink, e.g. for pending rows.
    var isMuted: Bool = false
    /// Defaults: 0 for `.hero`, 2 otherwise.
    var fractionDigits: Int?
    /// Ink while `isMuted`. Small amounts that need more contrast pass `inkDetail`.
    var mutedInk: Color = AFColor.inkSecondary

    private var font: Font {
        switch size {
        case .hero: AFFont.heroAmount
        case .title: AFFont.title2.monospacedDigit()
        case .regular: AFFont.amount
        case .small: AFFont.amountSmall
        }
    }

    private var digits: Int { fractionDigits ?? (size == .hero ? 0 : 2) }
    private var emphasizesInflow: Bool { kind == .transaction && amount > 0 }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AFSpace.s4) {
            if kind == .transfer {
                Image(systemName: AFSymbol.transfer)
                    .font(AFFont.caption)
                    .accessibilityHidden(true)
            }
            Text(verbatim: AmountFormat.string(amount, kind: kind, currencyCode: currencyCode, fractionDigits: digits))
                .font(font)
                .fontWeight(emphasizesInflow ? .semibold : nil)
                .lineLimit(1)
                // Hero amounts may scale down on a narrow canvas but must not truncate mid-digit.
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(isMuted ? mutedInk : AFColor.inkPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AmountFormat.spoken(amount, kind: kind, currencyCode: currencyCode, fractionDigits: digits))
    }
}
