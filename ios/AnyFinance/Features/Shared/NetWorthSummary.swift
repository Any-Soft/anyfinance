import Foundation

/// Net worth for a chosen range: the value now, the chart points, and the change over the range. Shared by the
/// Dashboard and Accounts view models so both cards always agree.
struct NetWorthSummary: Hashable, Sendable {
    let value: Decimal
    let timeframe: Timeframe
    let points: [BalancePoint]
    let change: BalanceChange

    init(value: Decimal, history: [BalancePoint], timeframe: Timeframe, calendar: Calendar = .current) {
        self.value = value
        self.timeframe = timeframe
        points = timeframe.filter(history, calendar: calendar)
        change = BalanceChange(points: points)
    }

    var isIncrease: Bool { change.isIncrease }

    /// "7.07%" (magnitude; the arrow carries direction). nil while the range has no starting value to compare to.
    var percentText: String? {
        change.fraction.map { abs($0).formatted(.percent.precision(.fractionLength(2))) }
    }

    /// "$1,234" change over the range, magnitude only.
    var amountText: String {
        AmountFormat.string(change.amount.magnitude, kind: .balance, fractionDigits: 0)
    }

    /// The pill text: the percent if there is one, else the amount.
    var pillText: String { percentText ?? amountText }

    var accessibilitySummary: String {
        "Net worth \(AmountFormat.spoken(value, kind: .balance, fractionDigits: 0)), "
            + "\(isIncrease ? "up" : "down") \(pillText) over \(timeframe.spokenTitle)"
    }
}
