import Accessibility
import Foundation
import SwiftUI

/// VoiceOver Audio Graph descriptor for the monthly spending comparison chart.
struct MonthlySpendingChartDescriptor: AXChartDescriptorRepresentable, Sendable {
    let days: [SpendingChartDay]
    let metric: SpendingMetric
    var locale: Locale = .current

    nonisolated func makeChartDescriptor() -> AXChartDescriptor {
        let xAxis = AXNumericDataAxisDescriptor(
            title: "Day",
            range: 1...max(Double(days.count), 2),
            gridlinePositions: []
        ) { value in
            "Day \(Int(value.rounded()))"
        }

        let yValues = days.flatMap { day -> [Double] in
            var values = [day.previousValue]
            if let current = day.currentValue { values.append(current) }
            return values
        }
        let yAxis = AXNumericDataAxisDescriptor(
            title: metric.title,
            range: ChartAudioGraph.safeRange(yValues),
            gridlinePositions: []
        ) { [locale] value in
            AmountFormat.string(Decimal(value), kind: .balance, locale: locale)
        }

        let currentPoints = days.compactMap { day -> AXDataPoint? in
            guard let value = day.currentValue else { return nil }
            return AXDataPoint(x: Double(day.day), y: value, label: day.currentDateLabel)
        }
        let previousPoints = days.map { day in
            AXDataPoint(x: Double(day.day), y: day.previousValue, label: day.previousDateLabel)
        }

        return AXChartDescriptor(
            title: "Monthly \(metric.title.lowercased()) comparison",
            summary: summary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: [
                AXDataSeriesDescriptor(name: "Current month", isContinuous: true, dataPoints: currentPoints),
                AXDataSeriesDescriptor(name: "Previous month", isContinuous: true, dataPoints: previousPoints),
            ]
        )
    }

    /// Concise VoiceOver takeaway: latest recorded current-month total against the same day last month.
    var summary: String {
        let metricName = metric.title.lowercased()
        guard !days.isEmpty else {
            return "No monthly \(metricName) data available."
        }
        guard let latest = days.last(where: { $0.currentTotal != nil }), let currentTotal = latest.currentTotal else {
            if let lastPrevious = days.last {
                let previous = AmountFormat.string(lastPrevious.previousTotal, kind: .balance, locale: locale)
                return "No current-month \(metricName) recorded. Previous month ended at \(previous)."
            }
            return "No current-month \(metricName) recorded."
        }

        let current = AmountFormat.string(currentTotal, kind: .balance, locale: locale)
        let previous = AmountFormat.string(latest.previousTotal, kind: .balance, locale: locale)
        let delta = currentTotal - latest.previousTotal
        let comparison: String
        if delta == 0 {
            comparison = "Same as the previous month."
        } else {
            let amount = AmountFormat.string(delta.magnitude, kind: .balance, locale: locale)
            comparison = "\(amount) \(delta > 0 ? "more" : "less") than the previous month."
        }
        return "Through \(latest.currentDateLabel), \(metricName) of \(current). Through \(latest.previousDateLabel), \(previous). \(comparison)"
    }
}

/// VoiceOver Audio Graph descriptor for the monochrome area / balance history chart.
struct MonoAreaChartDescriptor: AXChartDescriptorRepresentable, Sendable {
    let points: [BalancePoint]
    var comparison: [BalancePoint] = []
    let title: String
    var locale: Locale = .current

    /// Start-to-end VoiceOver summary, a single formatted value, or a clear empty fallback.
    var accessibilityValueSummary: String {
        guard let first = points.first else { return "No data available" }
        let startAmount = AmountFormat.string(first.value, kind: .balance, locale: locale)
        guard points.count > 1, let last = points.last else { return startAmount }

        let endAmount = AmountFormat.string(last.value, kind: .balance, locale: locale)
        let startDate = ChartAudioGraph.conciseDate(first.date, locale: locale)
        let endDate = ChartAudioGraph.conciseDate(last.date, locale: locale)
        if first.value == last.value {
            return "Unchanged at \(endAmount) from \(startDate) to \(endDate)"
        }
        let direction = last.value > first.value ? "Up" : "Down"
        return "\(direction) from \(startAmount) on \(startDate) to \(endAmount) on \(endDate)"
    }

    nonisolated func makeChartDescriptor() -> AXChartDescriptor {
        let timestamps = (points + comparison).map(\.date.timeIntervalSinceReferenceDate)
        let xAxis = AXNumericDataAxisDescriptor(
            title: "Date",
            range: ChartAudioGraph.safeTimeRange(timestamps),
            gridlinePositions: []
        ) { [locale] value in
            ChartAudioGraph.conciseDate(Date(timeIntervalSinceReferenceDate: value), locale: locale)
        }

        let yValues = (points + comparison).map(\.doubleValue)
        let yAxis = AXNumericDataAxisDescriptor(
            title: title,
            range: ChartAudioGraph.safeRange(yValues),
            gridlinePositions: []
        ) { [locale] value in
            AmountFormat.string(Decimal(value), kind: .balance, locale: locale)
        }

        var series = [
            AXDataSeriesDescriptor(
                name: title,
                isContinuous: true,
                dataPoints: points.map { point in
                    AXDataPoint(
                        x: point.date.timeIntervalSinceReferenceDate,
                        y: point.doubleValue,
                        label: ChartAudioGraph.conciseDate(point.date, locale: locale)
                    )
                }
            ),
        ]
        if !comparison.isEmpty {
            series.append(
                AXDataSeriesDescriptor(
                    name: "Comparison",
                    isContinuous: true,
                    dataPoints: comparison.map { point in
                        AXDataPoint(
                            x: point.date.timeIntervalSinceReferenceDate,
                            y: point.doubleValue,
                            label: ChartAudioGraph.conciseDate(point.date, locale: locale)
                        )
                    }
                )
            )
        }

        return AXChartDescriptor(
            title: title,
            summary: accessibilityValueSummary,
            xAxis: xAxis,
            yAxis: yAxis,
            additionalAxes: [],
            series: series
        )
    }
}

/// Shared axis-range and date helpers for Audio Graph descriptors.
enum ChartAudioGraph {
    /// Numeric range that stays non-degenerate when values are empty or all equal.
    static func safeRange(_ values: [Double], pad: Double = 1) -> ClosedRange<Double> {
        guard let low = values.min(), let high = values.max() else {
            return 0...pad
        }
        if low < high { return low...high }
        let padding = max(abs(low) * 0.1, pad)
        return (low - padding)...(high + padding)
    }

    /// Time range that stays non-degenerate when empty or every timestamp is identical.
    static func safeTimeRange(_ timestamps: [Double], pad: TimeInterval = 86_400) -> ClosedRange<Double> {
        guard let low = timestamps.min(), let high = timestamps.max() else {
            return 0...pad
        }
        if low < high { return low...high }
        return (low - pad)...(high + pad)
    }

    static func conciseDate(_ date: Date, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(locale))
    }
}
