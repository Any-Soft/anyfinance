import Charts
import SwiftUI

/// Monochrome line + soft area chart (design-spec §9.3: 2 pt primary stroke, 12% fade under the area
/// in the same ink). No axes, no color. An optional `comparison` series draws as a thin dotted line
/// (e.g. last month's spending pace behind this month's).
///
/// Fold note: this chart fills whatever width its container gives it. It must not be placed across an
/// active `.division` reserved region (iphone-duo-notes §6). Inside a `List` column or a `NavigationSplitView`
/// column the system already keeps it on one side; query `reservedRegions(kind: .division)` only if it is
/// ever used full-width in a custom overlay.
struct MonoAreaChart: View {
    let points: [BalancePoint]
    var comparison: [BalancePoint] = []
    var accessibilityTitle: String = "Chart"

    var body: some View {
        let values = (points + comparison).map(\.doubleValue)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = max((high - low) * 0.1, 1)
        let floor = low - pad

        Chart {
            ForEach(comparison) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.doubleValue),
                    series: .value("Series", "comparison")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(AFColor.chartComparison)
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 4]))
            }
            ForEach(points) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Floor", floor),
                    yEnd: .value("Value", point.doubleValue),
                    series: .value("Series", "area")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [AFColor.inkPrimary.opacity(0.12), AFColor.inkPrimary.opacity(0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.doubleValue),
                    series: .value("Series", "main")
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(AFColor.chart)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
        }
        .chartYScale(domain: floor...(high + pad))
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityLabel(accessibilityTitle)
        .accessibilityValue(descriptor.accessibilityValueSummary)
        .accessibilityChartDescriptor(descriptor)
    }

    private var descriptor: MonoAreaChartDescriptor {
        MonoAreaChartDescriptor(points: points, comparison: comparison, title: accessibilityTitle)
    }
}

#Preview("Chart") {
    MonoAreaChart(
        points: Timeframe.threeMonths.filter(PreviewData.snapshot.netWorthHistory),
        accessibilityTitle: "Net worth"
    )
    .frame(height: 120)
    .padding()
}
