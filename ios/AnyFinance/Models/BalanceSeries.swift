import Foundation

/// One point of a balance / net-worth series. Later backed by per-sync balance snapshots.
struct BalancePoint: Identifiable, Hashable, Sendable {
    let date: Date
    let value: Decimal

    var id: Date { date }
    var doubleValue: Double { Double(truncating: value as NSDecimalNumber) }
}

/// Chart timeframe chips: `1W 1M 3M YTD 1Y ALL` (design-spec §6.3).
enum Timeframe: String, CaseIterable, Identifiable, Hashable, Sendable {
    case week
    case month
    case threeMonths
    case ytd
    case year
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .week: "1W"
        case .month: "1M"
        case .threeMonths: "3M"
        case .ytd: "YTD"
        case .year: "1Y"
        case .all: "ALL"
        }
    }

    var spokenTitle: String {
        switch self {
        case .week: "1 week"
        case .month: "1 month"
        case .threeMonths: "3 months"
        case .ytd: "year to date"
        case .year: "1 year"
        case .all: "all time"
        }
    }

    /// Points within the timeframe, measured back from the newest point (series sorted ascending).
    func filter(_ points: [BalancePoint], calendar: Calendar = .current) -> [BalancePoint] {
        guard let end = points.last?.date else { return [] }
        let start: Date?
        switch self {
        case .week: start = calendar.date(byAdding: .day, value: -7, to: end)
        case .month: start = calendar.date(byAdding: .month, value: -1, to: end)
        case .threeMonths: start = calendar.date(byAdding: .month, value: -3, to: end)
        case .ytd: start = calendar.date(from: calendar.dateComponents([.year], from: end))
        case .year: start = calendar.date(byAdding: .year, value: -1, to: end)
        case .all: start = nil
        }
        guard let start else { return points }
        return points.filter { $0.date >= start }
    }
}

/// Change across a series: first point → last point.
struct BalanceChange: Hashable, Sendable {
    let amount: Decimal
    /// nil when the starting value is zero.
    let fraction: Double?

    var isIncrease: Bool { amount >= 0 }

    init(points: [BalancePoint]) {
        guard let first = points.first, let last = points.last else {
            amount = 0
            fraction = nil
            return
        }
        amount = last.value - first.value
        if first.value == 0 {
            fraction = nil
        } else {
            let base = first.value < 0 ? -first.value : first.value
            fraction = Double(truncating: (amount / base) as NSDecimalNumber)
        }
    }
}
