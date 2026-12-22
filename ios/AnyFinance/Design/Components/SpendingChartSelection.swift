import Foundation

/// A continuous position on the displayed daily curves, not an invented transaction timestamp.
struct SpendingChartSelection: Hashable, Sendable {
    let position: Double
    let currentTotal: Decimal?
    let previousTotal: Decimal
    let currentDateLabel: String
    let previousDateLabel: String
    let isInterpolated: Bool
    var metric: SpendingMetric = .spending

    var displayTotal: Decimal { currentTotal ?? previousTotal }
    var displayDateLabel: String { currentTotal == nil ? previousDateLabel : currentDateLabel }
    var currentValue: Double? { currentTotal.map { Double(truncating: $0 as NSDecimalNumber) } }
    var previousValue: Double { Double(truncating: previousTotal as NSDecimalNumber) }
    var delta: Decimal? { currentTotal.map { $0 - previousTotal } }
    /// A larger surplus is shown with an up arrow even though net spending fell.
    private var displayedChange: Decimal? {
        guard let delta else { return nil }
        return metric == .net && displayTotal < 0 ? -delta : delta
    }
    var deltaValue: Double? { delta.map { Double(truncating: $0 as NSDecimalNumber) } }
    var percentChange: Double? {
        currentTotal.flatMap { SpendingMetric.change(from: previousTotal, to: $0) }
    }

    var isImprovement: Bool {
        guard let delta else { return false }
        return metric == .income ? delta > 0 : delta < 0
    }

    var directionSymbol: String {
        guard let change = displayedChange else { return "minus" }
        return change > 0 ? "arrowtriangle.up.fill" : change < 0 ? "arrowtriangle.down.fill" : "minus"
    }

    func differenceText(locale: Locale = .current) -> String {
        guard let delta else { return "" }
        let amount = AmountFormat.string(delta.magnitude, kind: .balance, locale: locale)
        guard let percentChange else { return amount }
        let percent = abs(percentChange).formatted(.percent.precision(.fractionLength(2)).locale(locale))
        return "\(amount) (\(percent))"
    }

    var accessibilitySummary: String {
        let previous = metric.description(for: previousTotal)
        let interpolation = isInterpolated ? "Interpolated between daily totals. " : ""
        guard let currentTotal, let change = displayedChange else {
            return "\(interpolation)Through \(previousDateLabel), \(previous)."
        }
        let current = metric.description(for: currentTotal)
        let difference = change == 0 ? "Unchanged" : "\(differenceText()) \(change > 0 ? "more" : "less")"
        return "\(interpolation)Through \(currentDateLabel), \(current). Through \(previousDateLabel), \(previous). \(difference)."
    }
}
