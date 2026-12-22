import Foundation

enum SpendingMetric: String, CaseIterable, Identifiable, Sendable {
    case net, spending, income

    var id: Self { self }
    var title: String {
        switch self {
        case .net: "Net"
        case .spending: "Spending"
        case .income: "Income"
        }
    }

    func label(for amount: Decimal) -> String {
        if self == .net { return amount < 0 ? "Surplus" : "Net spending" }
        return title
    }

    /// Use the transaction list's sign convention for displaying amounts.
    func signedAmount(_ amount: Decimal) -> Decimal {
        self == .income ? amount : -amount
    }

    func description(for amount: Decimal) -> String {
        "\(label(for: amount)) of \(AmountFormat.string(amount.magnitude, kind: .balance))"
    }

    /// A percentage is misleading when the comparison crosses zero.
    static func change(from previous: Decimal, to current: Decimal) -> Double? {
        guard previous != 0, current == 0 || (current < 0) == (previous < 0) else { return nil }
        return Double(truncating: ((current - previous) / previous.magnitude) as NSDecimalNumber)
    }
}

/// Net spending falls on payday. A negative net amount is a surplus.
struct ActivityTotals: Hashable, Sendable {
    var spending: Decimal = 0
    var income: Decimal = 0

    subscript(_ metric: SpendingMetric) -> Decimal {
        switch metric {
        case .net: spending - income
        case .spending: spending
        case .income: income
        }
    }

    static func += (lhs: inout Self, rhs: Self) {
        lhs.spending += rhs.spending
        lhs.income += rhs.income
    }
}

enum SpendingMath {
    static func monthToDate(now: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        let end = calendar.dateInterval(of: .day, for: now)?.end ?? now
        return DateInterval(start: start, end: end)
    }

    static func excludedTagIDs(in categories: [Category]) -> Set<CategoryID> {
        Set(categories.filter { !$0.includesInSpending }.map(\.id))
    }

    /// Pending transactions count. Transfers and regular credits such as refunds contribute to neither total.
    static func contribution(_ transaction: Transaction, excluding excluded: Set<CategoryID>) -> ActivityTotals {
        guard !transaction.tags.contains(where: { excluded.contains($0.tagID) }) else { return ActivityTotals() }
        switch transaction.kind {
        case .regular: return ActivityTotals(spending: max(0, -transaction.amount))
        case .income: return ActivityTotals(income: max(0, transaction.amount))
        case .transfer: return ActivityTotals()
        }
    }

    static func outflow(_ transaction: Transaction, excluding excluded: Set<CategoryID> = []) -> Decimal {
        contribution(transaction, excluding: excluded).spending
    }

    static func total(_ transactions: [Transaction], in interval: DateInterval, categories: [Category] = [],
                      metric: SpendingMetric = .spending) -> Decimal {
        let excluded = excludedTagIDs(in: categories)
        return transactions.reduce(Decimal.zero) { sum, transaction in
            (interval.start..<interval.end).contains(transaction.postedDate)
                ? sum + contribution(transaction, excluding: excluded)[metric] : sum
        }
    }

    /// Each transaction counts once in each bucket. Rank spending and surpluses by magnitude.
    private static func ranked<ID: Hashable & RawRepresentable>(
        _ transactions: [Transaction], in interval: DateInterval, categories: [Category], metric: SpendingMetric,
        buckets: (Transaction) -> Set<ID?>
    ) -> [(ID?, Decimal)] where ID.RawValue == String {
        let excluded = excludedTagIDs(in: categories)
        var totals: [ID?: Decimal] = [:]
        for transaction in transactions where (interval.start..<interval.end).contains(transaction.postedDate) {
            let amount = contribution(transaction, excluding: excluded)[metric]
            guard amount != 0 else { continue }
            for bucket in buckets(transaction) { totals[bucket, default: 0] += amount }
        }
        return totals.filter { $0.value != 0 }.sorted {
            if $0.value.magnitude != $1.value.magnitude { return $0.value.magnitude > $1.value.magnitude }
            return ($0.key?.rawValue ?? "") < ($1.key?.rawValue ?? "")
        }.map { ($0.key, $0.value) }
    }

    /// Multiple tags can overlap. Always calculate the overall total from transactions.
    static func byTag(_ transactions: [Transaction], in interval: DateInterval, categories: [Category] = [],
                      metric: SpendingMetric = .spending) -> [(tagID: CategoryID?, amount: Decimal)] {
        ranked(transactions, in: interval, categories: categories, metric: metric) { transaction in
            transaction.tags.isEmpty ? [nil] : Set(transaction.tags.map { Optional($0.tagID) })
        }
    }

    static func byCategory(_ transactions: [Transaction], in interval: DateInterval, categories: [Category] = []) -> [(categoryID: CategoryID?, amount: Decimal)] {
        byTag(transactions, in: interval, categories: categories).map { (categoryID: $0.tagID, amount: $0.amount) }
    }

    /// Untagged transactions belong to no group. Nil groups represent ungrouped tags.
    static func byGroup(
        _ transactions: [Transaction], categories: [Category], in interval: DateInterval, metric: SpendingMetric = .spending
    ) -> [(groupID: TagGroupID?, amount: Decimal)] {
        let groupOfTag = Dictionary(categories.map { ($0.id, $0.groupID) }, uniquingKeysWith: { first, _ in first })
        return ranked(transactions, in: interval, categories: categories, metric: metric) { transaction in
            Set(transaction.tags.map { groupOfTag[$0.tagID] ?? nil })
        }
    }
}

/// Cumulative spending in the current and selected comparison months.
struct MonthlySpending: Hashable, Sendable {
    let metric: SpendingMetric
    let totals: ActivityTotals
    var spent: Decimal { totals.spending }
    var total: Decimal { totals[metric] }
    /// The comparison total through the same day, capped at that month's last day.
    let lastMonthToDate: Decimal
    let lastMonthTotal: Decimal
    /// Cumulative spend at the end of each day, day 1 through today (this month).
    let series: [BalancePoint]
    /// Keep the complete comparison month. The plot aligns these points by day number.
    let comparison: [BalancePoint]

    var delta: Decimal { total - lastMonthToDate }
    var percentChange: Double? {
        SpendingMetric.change(from: lastMonthToDate, to: total)
    }

    init(transactions: [Transaction], now: Date, calendar: Calendar, categories: [Category] = [],
         comparisonMonth: Date? = nil, metric: SpendingMetric = .spending) {
        self.metric = metric
        let excluded = SpendingMath.excludedTagIDs(in: categories)
        let interval = SpendingMath.monthToDate(now: now, calendar: calendar)
        let monthStart = interval.start
        let previous = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let comparisonInterval = calendar.dateInterval(of: .month, for: min(comparisonMonth ?? previous, previous))
        let lastMonthStart = comparisonInterval?.start ?? previous
        let today = calendar.component(.day, from: now)
        let daysLastMonth = calendar.range(of: .day, in: .month, for: lastMonthStart)?.count ?? 30

        func dailyTotals(from start: Date, to end: Date, days: Int) -> [ActivityTotals] {
            var perDay = [ActivityTotals](repeating: ActivityTotals(), count: days)
            for transaction in transactions where transaction.postedDate >= start && transaction.postedDate < end {
                let day = calendar.component(.day, from: transaction.postedDate)
                if (1...days).contains(day) { perDay[day - 1] += SpendingMath.contribution(transaction, excluding: excluded) }
            }
            var running = ActivityTotals()
            return perDay.map { value in
                running += value
                return running
            }
        }

        func date(day: Int) -> Date {
            calendar.date(byAdding: .day, value: day - 1, to: monthStart) ?? monthStart
        }

        // The upper bound is the start of tomorrow, so anything posted today is in.
        let thisMonth = dailyTotals(from: monthStart, to: interval.end, days: today)
        let lastMonth = dailyTotals(from: lastMonthStart, to: comparisonInterval?.end ?? monthStart, days: daysLastMonth)

        totals = thisMonth.last ?? ActivityTotals()
        lastMonthTotal = lastMonth.last?[metric] ?? 0
        lastMonthToDate = lastMonth[min(today, lastMonth.count) - 1][metric]
        series = thisMonth.enumerated().map { BalancePoint(date: date(day: $0.offset + 1), value: $0.element[metric]) }
        comparison = lastMonth.enumerated().map {
            BalancePoint(date: calendar.date(byAdding: .day, value: $0.offset, to: lastMonthStart) ?? lastMonthStart, value: $0.element[metric])
        }
    }
}
