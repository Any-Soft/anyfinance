import Foundation

/// "Monthly spending" card, ready to render.
struct MonthlySpendingCardModel: Hashable, Sendable {
    struct Month: Hashable, Identifiable, Sendable {
        let id: Date
        let name: String
    }

    /// "November".
    let monthName: String
    let totals: ActivityTotals
    let metric: SpendingMetric
    var total: Decimal { totals[metric] }
    var spent: Decimal { totals.spending }
    /// "spent in November".
    let caption: String
    /// "$88 (9.5%) more than last month so far", or a plain-words fallback.
    let comparison: String
    let points: [BalancePoint]
    let comparisonPoints: [BalancePoint]
    let comparisonMonths: [Month]
    let comparisonMonth: Month
    var previousMonthName: String { comparisonMonth.name }
    let lastMonthToDate: Decimal
    let today: Int
    let days: [SpendingChartDay]

    func menuTitle(for metric: SpendingMetric, locale: Locale = .current) -> String {
        let amount = totals[metric]
        let formatted = AmountFormat.string(metric.signedAmount(amount), kind: .transaction, locale: locale)
        return "\(metric.title)   \(formatted)"
    }

    /// Snap chart coordinates to whole days, including drags outside the plot.
    func inspection(at day: Double) -> SpendingChartDay? {
        guard day.isFinite, !days.isEmpty else { return nil }
        let index = Int(min(max(day.rounded(), 1), Double(days.count))) - 1
        return days[index]
    }

    /// The dashed line remains inspectable past today. Never extrapolate the solid line.
    func selection(at coordinate: Double) -> SpendingChartSelection? {
        guard coordinate.isFinite, let last = days.last else { return nil }
        let position = min(max(coordinate, 1), Double(last.day))
        let lowerDay = floor(position)
        guard let lower = inspection(at: lowerDay), let upper = inspection(at: ceil(position)) else { return nil }
        let fraction = Decimal(position - lowerDay)
        let current = lower.currentTotal.flatMap { start in
            upper.currentTotal.map { end in start + (end - start) * fraction }
        }
        let label = position - lowerDay < 0.5 ? lower : upper
        return SpendingChartSelection(
            position: position,
            currentTotal: current,
            previousTotal: lower.previousTotal + (upper.previousTotal - lower.previousTotal) * fraction,
            currentDateLabel: label.currentDateLabel,
            previousDateLabel: label.previousDateLabel,
            isInterpolated: fraction != 0, metric: metric
        )
    }

    var hasData: Bool { total != 0 || !comparisonPoints.isEmpty }

    static func make(transactions: [Transaction], now: Date, calendar: Calendar, locale: Locale,
                     categories: [Category] = [], comparisonMonth: Date? = nil, historyStart: Date? = nil,
                     metric: SpendingMetric = .spending) -> Self {
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? now
        let previous = calendar.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let oldest = historyStart ?? transactions.lazy.map(\.postedDate).min() ?? previous
        let earliest = calendar.dateInterval(of: .month, for: oldest)?.start ?? previous
        let monthCount = max(1, calendar.dateComponents([.month], from: earliest, to: monthStart).month ?? 1)
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMM")
        let monthName = formatter.string(from: now)
        let fullMonth = DateFormatter()
        fullMonth.locale = locale
        fullMonth.calendar = calendar
        fullMonth.timeZone = calendar.timeZone
        fullMonth.setLocalizedDateFormatFromTemplate("yMMMM")
        let choices = (1...monthCount).map { offset in
            let start = calendar.date(byAdding: .month, value: -offset, to: monthStart) ?? previous
            let format = calendar.isDate(start, equalTo: now, toGranularity: .year) ? formatter : fullMonth
            return Month(id: start, name: format.string(from: start))
        }
        let selected = choices.first { $0.id == comparisonMonth } ?? choices[0]
        let math = MonthlySpending(transactions: transactions, now: now, calendar: calendar,
                                   categories: categories, comparisonMonth: selected.id, metric: metric)
        let dayCount = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        let previousDayCount = math.comparison.count
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        fullMonth.setLocalizedDateFormatFromTemplate("yMMMd")
        let comparisonDate = calendar.isDate(selected.id, equalTo: now, toGranularity: .year) ? formatter : fullMonth
        let days = (1...max(dayCount, previousDayCount)).map { day in
            let date = calendar.date(byAdding: .day, value: min(day, dayCount) - 1, to: monthStart) ?? monthStart
            let previousPoint = math.comparison[min(day, previousDayCount) - 1]
            return SpendingChartDay(
                day: day,
                currentDateLabel: formatter.string(from: date),
                previousDateLabel: comparisonDate.string(from: previousPoint.date),
                currentTotal: day <= math.series.count ? math.series[day - 1].value : nil,
                previousTotal: previousPoint.value
            )
        }
        return MonthlySpendingCardModel(
            monthName: monthName,
            totals: math.totals,
            metric: metric,
            caption: metric == .spending ? "spent in \(monthName)" : "\(metric.label(for: math.total)) in \(monthName)",
            comparison: Self.comparisonText(math, reference: selected.id == previous ? "last month" : selected.name),
            points: math.series,
            comparisonPoints: math.comparison,
            comparisonMonths: choices,
            comparisonMonth: selected,
            lastMonthToDate: math.lastMonthToDate,
            today: calendar.component(.day, from: now),
            days: days
        )
    }

    static func comparisonText(_ math: MonthlySpending, reference: String = "last month") -> String {
        guard math.lastMonthToDate != 0 else { return "No \(math.metric.title.lowercased()) \(reference) to compare" }
        let amount = AmountFormat.string(math.delta.magnitude, kind: .balance, fractionDigits: 0)
        guard math.delta != 0 else { return "Same as \(reference) so far" }
        let direction = math.delta > 0 ? "more" : "less"
        let percent = math.percentChange.map { " (\(abs($0).formatted(.percent.precision(.fractionLength(0)))))" } ?? ""
        return "\(amount)\(percent) \(direction) than \(reference) so far"
    }
}
