import SwiftUI

/// A name with its current and comparison amounts in two trailing columns. Every line of the list proposes the same
/// ideal width, so when large text or long amounts do not fit, all of them stack together, each amount with its month.
struct TagMonthLine<Name: View>: View {
    let columns: TagMonthColumns
    let current: Decimal
    let comparison: Decimal
    var size: AmountText.Size = .regular
    var mutesZero = true
    /// Month bars follow the line and share its row height.
    var showsBars = false
    @ViewBuilder let name: Name

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    TagMonthColumnsLayout(columns: columns) {
                        name
                    } current: {
                        currentAmount
                    } comparison: {
                        comparisonAmount
                    }
                    stacked
                }
            }
        }
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }

    private var minHeight: CGFloat {
        if dynamicTypeSize.isAccessibilitySize { return AFSpace.rowMinHeight }
        let hasBars = showsBars && SpendingBars.isVisible(current: current, comparison: comparison)
        return hasBars ? AFSpace.tagListLabelHeight : AFSpace.tagListRowHeight
    }

    private var currentAmount: some View {
        AmountText(amount: columns.metric.signedAmount(current), size: size, isMuted: mutesZero && current == 0,
                   fractionDigits: 0, mutedInk: AFColor.inkDetail)
    }

    private var comparisonAmount: some View {
        AmountText(amount: columns.metric.signedAmount(comparison), size: size, isMuted: true,
                   fractionDigits: 0, mutedInk: AFColor.inkDetail)
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            name
                .frame(maxWidth: .infinity, alignment: .leading)
            stackedAmount(columns.currentHeading) { currentAmount }
            stackedAmount(columns.comparisonHeading) { comparisonAmount }
        }
        .padding(.vertical, AFSpace.s4)
    }

    private func stackedAmount(_ month: String, @ViewBuilder amount: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
            Text(month)
                .font(AFFont.footnote)
                .foregroundStyle(AFColor.inkDetail)
            Spacer(minLength: 0)
            amount()
        }
    }
}

/// The month headings above the columns, each with a swatch of its bar. Stacked lines name their own months, so the headings leave with the columns.
/// VoiceOver hears the months on every line instead.
struct TagMonthHeadings: View {
    let columns: TagMonthColumns
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if !dynamicTypeSize.isAccessibilitySize {
            ViewThatFits(in: .horizontal) {
                TagMonthColumnsLayout(columns: columns) {
                    Color.clear.frame(height: 0)
                } current: {
                    heading(columns.currentHeading, comparisonOpacity: nil)
                } comparison: {
                    heading(columns.comparisonHeading, comparisonOpacity: AFColor.neutralComparisonBarOpacity)
                }
                Color.clear.frame(height: 0)
            }
            .accessibilityHidden(true)
        }
    }

    private func heading(_ title: String, comparisonOpacity: Double?) -> some View {
        HStack(spacing: AFSpace.s4) {
            SpendingBarMark(color: AFColor.inkDetail, comparisonOpacity: comparisonOpacity)
                .frame(width: AFSpace.comparisonSwatchWidth)
            CapsHeader(title, ink: AFColor.inkDetail).minimumScaleFactor(0.6)
        }
    }
}

/// One set of column widths for the headings, groups and tags, whatever font each of them uses.
private struct TagMonthColumnsLayout<Name: View, Current: View, Comparison: View>: View {
    let columns: TagMonthColumns
    @ViewBuilder let name: Name
    @ViewBuilder let current: Current
    @ViewBuilder let comparison: Comparison

    @ScaledMetric(relativeTo: .body) private var nameWidth = AFLayout.tagNameMinWidth

    var body: some View {
        HStack(spacing: AFSpace.s12) {
            // The ideal width is fixed: a long name truncates rather than deciding on its own whether its line fits.
            name.frame(minWidth: nameWidth, idealWidth: nameWidth, maxWidth: .infinity, alignment: .leading)
            column(current)
            column(comparison)
        }
    }

    private func column(_ content: some View) -> some View {
        // The plus sign and semibold inflow weight make this the widest form an amount can take.
        AmountText(amount: columns.widestAmount, fractionDigits: 0)
            .fixedSize()
            .hidden()
            .overlay(alignment: .trailing) { content }
    }
}
