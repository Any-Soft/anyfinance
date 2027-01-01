import Foundation

/// Everything the Tags list draws, prepared in a fixed number of passes over the transactions rather than one per row.
struct TagsOverview: Hashable, Sendable {
    let trend: MonthlySpendingCardModel
    let columns: TagMonthColumns
    /// Every tag, biggest current-month amount first, then the unspent ones in their own order (flat, ignoring groups).
    let rows: [CategorySpendRow]
    let sections: [TagSectionModel]
    /// nil when every transaction has a tag.
    let untagged: CategorySpendRow?

    /// The largest amount in either month, so both months' bars share one scale. Tags and groups scale independently.
    /// Relative bar lengths compare individual tags; they never imply additive shares of a whole.
    var largestTagSpend: Decimal { rows.map { max($0.amount.magnitude, $0.comparisonAmount.magnitude) }.max() ?? 0 }
    var largestGroupSpend: Decimal { sections.map { max($0.spent.magnitude, $0.comparisonSpent.magnitude) }.max() ?? 0 }
}

/// The current and comparison month columns shared by every line of the Tags list.
struct TagMonthColumns: Hashable, Sendable {
    /// Short headings: "Dec" and "Nov", or "Nov 2025" in another year.
    let currentHeading: String
    let comparisonHeading: String
    /// Full names for VoiceOver: "December so far" and "November".
    let currentPeriod: String
    let comparisonPeriod: String
    let metric: SpendingMetric
    /// The widest amount in either column. Every line reserves its width, so the columns align down the list.
    let widestAmount: Decimal

    /// Columns hold at least this much, so ordinary amounts do not move them when the month or metric changes.
    static let minimumWidestAmount: Decimal = 1000

    func spoken(_ amount: Decimal, locale: Locale = .current) -> String {
        AmountFormat.spoken(metric.signedAmount(amount), kind: .transaction, fractionDigits: 0, locale: locale)
    }

    func spokenComparison(current: Decimal, comparison: Decimal, locale: Locale = .current) -> String {
        "\(currentPeriod), \(spoken(current, locale: locale)). \(comparisonPeriod), \(spoken(comparison, locale: locale))."
    }
}

/// One month's total above the Tags chart: "December so far · Surplus", "+$1,623.68".
struct TagMonthTotal: Hashable, Sendable {
    /// "December so far", "November", or the inspected date.
    let period: String
    let amount: Decimal
    let metric: SpendingMetric

    /// Two net totals side by side name their direction; a plain "Net spending" would hide which month fell short.
    private var direction: String {
        guard metric == .net else { return metric.title }
        return amount == 0 ? metric.title : amount < 0 ? "Surplus" : "Deficit"
    }

    var title: String { "\(period) · \(direction)" }
    var signedAmount: Decimal { metric.signedAmount(amount) }
    /// Net totals carry a sign both ways. Spending and income keep the transaction convention.
    var kind: AmountKind { metric == .net && amount > 0 ? .balance : .transaction }

    func spoken(locale: Locale = .current) -> String {
        "\(period), \(direction) of \(AmountFormat.string(amount.magnitude, kind: .balance, locale: locale))"
    }
}

extension MonthlySpendingCardModel {
    /// The month so far, or the inspected day. nil past today: the current month has no value there.
    func currentMonthTotal(at selection: SpendingChartSelection? = nil) -> TagMonthTotal? {
        guard let selection else {
            return TagMonthTotal(period: "\(monthName) so far", amount: total, metric: metric)
        }
        return selection.currentTotal.map {
            TagMonthTotal(period: selection.currentDateLabel, amount: $0, metric: metric)
        }
    }

    /// The complete comparison month, or its running total through the inspected day.
    func comparisonMonthTotal(at selection: SpendingChartSelection? = nil) -> TagMonthTotal {
        TagMonthTotal(period: selection?.previousDateLabel ?? comparisonMonth.name,
                      amount: selection?.previousTotal ?? comparisonPoints.last?.value ?? 0, metric: metric)
    }

    /// Reserving the widest daily total keeps the summary's layout still while the chart is inspected.
    var widestDailyTotal: Decimal {
        days.reduce(Decimal.zero) { max($0, $1.currentTotal?.magnitude ?? 0, $1.previousTotal.magnitude) }
    }
}
