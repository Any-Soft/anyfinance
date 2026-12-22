import SwiftUI

/// A stable headline and difference row; scrubbing changes their values without replacing the layout.
struct MonthlySpendingContent: View {
    let model: MonthlySpendingCardModel
    @Binding var selectedDay: Double?
    @State private var contentWidth: CGFloat = 0

    private var chartHeight: CGFloat {
        guard contentWidth > 0 else { return AFLayout.dashboardChartHeight }
        return min(AFLayout.dashboardChartMaxHeight, max(AFLayout.dashboardChartMinHeight,
                   contentWidth * AFLayout.dashboardChartHeightToWidth))
    }

    var body: some View {
        let selected = selectedDay.flatMap { model.selection(at: $0) }
        let readout = selected ?? model.selection(at: Double(model.today))
        VStack(alignment: .leading, spacing: 0) {
            if let readout {
                VStack(alignment: .leading, spacing: AFSpace.s8) {
                    MonthlyAmount(amount: readout.displayTotal, metric: model.metric, size: .hero)

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: AFSpace.s8) {
                            SpendingDifference(selection: readout)
                            Text(selected == nil ? "Today" : readout.displayDateLabel).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: AFSpace.s4) {
                            SpendingDifference(selection: readout)
                            Text(selected == nil ? "Today" : readout.displayDateLabel)
                        }
                    }
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.inkPrimary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("spending-summary")
                .accessibilityLabel(model.metric.label(for: readout.displayTotal))
                .accessibilityValue(readout.accessibilitySummary)
                .padding(.bottom, AFSpace.s8)
            }

            MonthlySpendingChart(days: model.days, selected: selected, selectedDay: $selectedDay, metric: model.metric)
                .frame(height: chartHeight)

            SpendingLegend(model: model)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
    }
}

/// The active metric stays visible when the menu is closed and while inspecting a historical day.
struct MonthlyAmount: View {
    let amount: Decimal
    let metric: SpendingMetric
    let size: AmountText.Size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
            AmountText(amount: metric.signedAmount(amount), kind: .transaction, size: size, fractionDigits: 2)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(truncating: amount.magnitude as NSDecimalNumber)))
                .animation(reduceMotion ? nil : .snappy(duration: 0.16, extraBounce: 0), value: amount)
            Text(metric.label(for: amount))
                .font(AFFont.footnote.weight(.medium))
                .foregroundStyle(AFColor.inkDetail)
                .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metric.description(for: amount))
    }
}
