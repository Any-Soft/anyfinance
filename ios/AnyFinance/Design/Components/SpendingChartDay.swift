import Foundation

/// Cumulative totals through the same day in two months, with display labels prepared by the view model.
struct SpendingChartDay: Identifiable, Hashable, Sendable {
    let day: Int
    let currentDateLabel: String
    let previousDateLabel: String
    /// Future dates have no current-month value, rather than a forecast or a misleading zero.
    let currentTotal: Decimal?
    let previousTotal: Decimal
    var id: Int { day }
    var currentValue: Double? { currentTotal.map { Double(truncating: $0 as NSDecimalNumber) } }
    var previousValue: Double { Double(truncating: previousTotal as NSDecimalNumber) }

    var accessibilitySummary: String {
        let current = currentTotal.map { AmountFormat.string($0, kind: .balance) } ?? "Not yet"
        let previous = AmountFormat.string(previousTotal, kind: .balance)
        return "Through \(currentDateLabel): \(current). Through \(previousDateLabel): \(previous)."
    }
}
