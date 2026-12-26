import Charts
import SwiftUI

/// Cumulative spending with a continuous crosshair and both series' points when inspecting.
struct MonthlySpendingChart: View {
    let days: [SpendingChartDay]
    let selected: SpendingChartSelection?
    @Binding var selectedDay: Double?
    var metric: SpendingMetric = .spending
    var accessibilityID = "monthly-spending-chart"

    @State private var plotFrame: CGRect = .zero
    @State private var isInspecting = false

    private var lastRecordedDay: Double { Double(days.last(where: { $0.currentTotal != nil })?.day ?? 1) }
    private var selectionRadius: Double { Double(AFSpace.s4 / max(plotFrame.width, 1)) * (lastDay - 1) }
    private var lastDay: Double { Double(max(days.count, 2)) }
    private var domain: ClosedRange<Double> {
        var low = 0.0, high = 0.0
        for day in days {
            low = min(low, day.currentValue ?? 0, day.previousValue)
            high = max(high, day.currentValue ?? 0, day.previousValue)
        }
        let padding = max(high - low, 1) * 0.15
        return (low < 0 ? low - padding : 0)...(high + padding)
    }

    var body: some View {
        let range = domain
        Chart {
            if range.lowerBound < 0 {
                RuleMark(y: .value("Break even", 0.0))
                    .foregroundStyle(AFColor.lineStrong)
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            if let selected {
                RectangleMark(
                    xStart: .value("Day", max(1, selected.position - selectionRadius)),
                    xEnd: .value("Day", min(lastDay, selected.position + selectionRadius)),
                    yStart: .value("Amount", range.lowerBound), yEnd: .value("Amount", range.upperBound)
                )
                .foregroundStyle(AFColor.paceTrack)
                RuleMark(x: .value("Day", selected.position))
                    .foregroundStyle(AFColor.lineStrong)
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(days) { day in
                LineMark(x: .value("Day", Double(day.day)), y: .value("Spending", day.previousValue), series: .value("Month", "Previous"))
                    .foregroundStyle(AFColor.chartComparison)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                if let value = day.currentValue {
                    AreaMark(x: .value("Day", Double(day.day)), yStart: .value("Spending", 0), yEnd: .value("Spending", value))
                        .foregroundStyle(LinearGradient(colors: [AFColor.chart.opacity(0.14), .clear], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Day", Double(day.day)), y: .value("Spending", value), series: .value("Month", "Current"))
                        .foregroundStyle(AFColor.chart)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            if let selected {
                PointMark(x: .value("Day", selected.position), y: .value("Spending", selected.previousValue))
                    .symbol(.square)
                    .symbolSize(55)
                    .foregroundStyle(AFColor.chartComparison)
                if let value = selected.currentValue {
                    PointMark(x: .value("Day", selected.position), y: .value("Spending", value))
                        .symbolSize(65)
                        .foregroundStyle(AFColor.chart)
                }
            }
        }
        .chartXScale(domain: 1...lastDay)
        .chartYScale(domain: range)
        .chartXAxis {
            AxisMarks(values: [1, 7, 14, 21, Int(lastDay)]) { value in
                AxisValueLabel(anchor: value.as(Int.self) == Int(lastDay) ? .topTrailing : .topLeading, collisionResolution: .disabled) {
                    if let day = value.as(Int.self) { Text(day, format: .number).font(AFFont.caption) }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartOverlay { proxy in
            let plotAnchor = proxy.plotFrame
            Color.clear
                .onGeometryChange(for: CGRect.self) { geometry in
                    plotAnchor.map { geometry[$0] } ?? .zero
                } action: { plotFrame = $0 }
                .contentShape(Rectangle())
                .gesture(ChartHoldGesture { location in
                    isInspecting = location != nil
                    guard let location, plotFrame.width > 0 else {
                        selectedDay = nil
                        return
                    }
                    let x = min(max(location.x - plotFrame.minX, 0), plotFrame.width)
                    selectedDay = proxy.value(atX: x, as: Double.self)
                })
        }
        .onDisappear {
            if isInspecting { selectedDay = nil }
            isInspecting = false
        }
        .sensoryFeedback(.selection, trigger: isInspecting) { wasInspecting, inspecting in
            !wasInspecting && inspecting
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Monthly \(metric.title.lowercased()) comparison")
        .accessibilityIdentifier(accessibilityID)
        .accessibilityValue(selected?.accessibilitySummary ?? "Current month shown with a solid line, comparison month with a dashed line")
        .accessibilityHint("Swipe up or down to compare another day")
        .accessibilityAdjustableAction { direction in
            let day = selected?.position ?? lastRecordedDay
            switch direction {
            case .increment: selectedDay = min(lastDay, floor(day) + 1)
            case .decrement: selectedDay = max(1, ceil(day) - 1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Show today's spending") { selectedDay = nil }
        .accessibilityChartDescriptor(MonthlySpendingChartDescriptor(days: days, metric: metric))
    }
}
