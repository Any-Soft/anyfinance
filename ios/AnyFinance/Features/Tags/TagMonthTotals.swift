import SwiftUI

/// This month so far beside the complete comparison month. Inspecting the chart replaces both with the running totals
/// through that day. Past today only the comparison month has a value, so the current side stays empty.
struct TagMonthTotals: View {
    let model: MonthlySpendingCardModel
    let selection: SpendingChartSelection?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    current
                    Spacer(minLength: AFSpace.s16)
                    comparison(alignment: .trailing)
                }
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: AFSpace.s8) {
            current
            comparison(alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var current: some View {
        if let resting = model.currentMonthTotal() {
            let shown = model.currentMonthTotal(at: selection)
            TagMonthTotalLabel(total: shown ?? resting, restingTitle: resting.title, widestAmount: model.widestDailyTotal)
                .opacity(shown == nil ? 0 : 1)
                .accessibilityHidden(shown == nil)
                .accessibilityIdentifier("tags-current-total")
        }
    }

    private func comparison(alignment: HorizontalAlignment) -> some View {
        TagMonthTotalLabel(total: model.comparisonMonthTotal(at: selection), restingTitle: model.comparisonMonthTotal().title,
                           widestAmount: model.widestDailyTotal, alignment: alignment, isMuted: true)
            .accessibilityIdentifier("tags-comparison-total")
    }
}

private struct TagMonthTotalLabel: View {
    let total: TagMonthTotal
    /// Hidden copies of the resting title and the widest amount hold the size while inspected values change.
    let restingTitle: String
    let widestAmount: Decimal
    var alignment: HorizontalAlignment = .leading
    var isMuted = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let edge = Alignment(horizontal: alignment, vertical: .firstTextBaseline)
        VStack(alignment: alignment, spacing: 0) {
            ZStack(alignment: edge) {
                Text(restingTitle).hidden()
                Text(total.title)
            }
            .font(AFFont.caption)
            .foregroundStyle(isMuted ? AFColor.inkDetail : AFColor.inkPrimary)
            .multilineTextAlignment(alignment == .trailing ? .trailing : .leading)
            ZStack(alignment: edge) {
                AmountText(amount: -widestAmount, kind: .balance, size: .title).hidden()
                AmountText(amount: total.signedAmount, kind: total.kind, size: .title, isMuted: isMuted)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(truncating: total.amount.magnitude as NSDecimalNumber)))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.16, extraBounce: 0), value: total.amount)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total.spoken())
    }
}
