import Foundation

struct RecurringSeries: Identifiable {
    let key: RecurringKey
    let name: String
    let accountName: String
    let schedule: PaymentSchedule
    let posted: [Date: Transaction]
    let history: [Transaction]
    let firstChargeDate: Date
    let isTracked: Bool

    var id: RecurringKey { key }

    var isVariable: Bool { Set(history.map(\.amount)).count > 1 }
    var estimate: Decimal {
        guard !history.isEmpty else { return 0 }
        var average = history.reduce(Decimal.zero) { $0 - $1.amount } / Decimal(history.count)
        var result = Decimal.zero
        NSDecimalRound(&result, &average, 2, .plain)
        return result
    }

    func relativeSize(of charge: Transaction) -> Double {
        guard let largest = history.map({ $0.amount.magnitude }).max(), largest > 0 else { return 0 }
        return NSDecimalNumber(decimal: charge.amount.magnitude / largest).doubleValue
    }

    func money(_ amount: Decimal) -> String {
        AmountFormat.string(amount.magnitude, kind: .balance, currencyCode: key.currency)
    }

    /// Only match one posted charge per due date, even if a merchant also has one-off purchases.
    func payments(in month: DateInterval, today: Date, calendar: Calendar,
                  categories: [CategoryID: Category]) -> [RecurringPayment] {
        var result: [RecurringPayment] = []
        for charge in posted.values {
            if charge.postedDate >= month.start, charge.postedDate < month.end {
                let row = TransactionRowModel(charge, categories: categories, accountName: accountName)
                result.append(RecurringPayment(series: self, date: charge.postedDate, transaction: charge, row: row, calendar: calendar))
            }
        }
        // Past months are actuals only. A charge posted just across a month boundary settles
        // the scheduled date but appears in Paid in the month the bank actually posted it.
        guard month.end > today, let latest = history.first else { return result }
        // Forecasts borrow the latest matching charge’s tags for display only. A forecast
        // has its own identity and never opens the original transaction or its tag editor.
        var forecast = TransactionRowModel(latest, categories: categories, accountName: accountName)
        forecast.merchant = name
        forecast.amount = estimate
        forecast.amountKind = .balance
        for due in schedule.dates(in: month, calendar: calendar) where posted[due] == nil {
            guard due >= calendar.startOfDay(for: firstChargeDate) else { continue }
            result.append(RecurringPayment(series: self, date: due, transaction: nil, row: forecast, calendar: calendar))
        }
        return result
    }
}

struct RecurringPayment: Identifiable {
    let series: RecurringSeries
    let date: Date
    let transaction: Transaction?
    let row: TransactionRowModel
    let calendar: Calendar

    struct ID: Hashable {
        let key: RecurringKey
        let date: Date
    }
    var id: ID { ID(key: series.key, date: date) }
    var amount: Decimal { row.amount.magnitude }
    var dateLabel: String { date.formatted(calendar.dateStyle.month(.abbreviated).day()) }
    var amountLabel: String { series.money(amount) }
    var fullDateLabel: String { date.formatted(calendar.dateStyle.weekday(.wide).month(.wide).day()) }
    var averageLabel: String {
        let count = series.history.count
        return series.schedule.frequency == .monthly
            ? "\(count)-month average  \(amountLabel)" : "\(count)-payment average  \(amountLabel)"
    }
    var isEstimated: Bool { transaction == nil && series.isVariable }
}

struct RecurringMonth {
    struct Day: Identifiable {
        let id: Int
        let date: Date?
        let isToday: Bool
        let hasPaid: Bool
        let hasUpcoming: Bool
        let calendar: Calendar
        var label: String { date?.formatted(calendar.dateStyle.day()) ?? "" }
        var fullDateLabel: String {
            date?.formatted(calendar.dateStyle.weekday(.wide).month(.wide).day().year()) ?? ""
        }
    }

    /// One calendar row: always seven days, blank before the 1st and after the last day of the month.
    struct Week: Identifiable {
        let id: Int
        let days: [Day]
    }

    let start: Date
    let isPast: Bool
    let hasSchedules: Bool
    let currency: String
    let currencies: [String]
    let upcoming: [RecurringPayment]
    let paid: [RecurringPayment]
    let suggestions: [RecurringSeries]
    let weekdays: [String]
    let days: [Day]
    private let calendar: Calendar

    var weeks: [Week] {
        stride(from: 0, to: days.count, by: 7).map { start in
            Week(id: start / 7, days: (start..<(start + 7)).map { index in
                index < days.count ? days[index]
                    : Day(id: index, date: nil, isToday: false, hasPaid: false, hasUpcoming: false, calendar: calendar)
            })
        }
    }

    var remaining: Decimal { upcoming.reduce(0) { $0 + $1.amount } }
    var spent: Decimal { paid.reduce(0) { $0 + $1.amount } }
    var total: Decimal { remaining + spent }
    var progress: Double { total == 0 ? 0 : NSDecimalNumber(decimal: spent / total).doubleValue }
    func money(_ amount: Decimal) -> String {
        AmountFormat.string(amount, kind: .balance, currencyCode: currency)
    }

    init(series: [RecurringSeries], month: DateInterval, selectedCurrency: String?, today: Date, calendar: Calendar,
         categories: [CategoryID: Category]) {
        self.calendar = calendar
        start = month.start
        isPast = month.end <= today
        let codes = Set(series.map(\.key.currency))
        currencies = codes.sorted()
        let code = selectedCurrency.flatMap { codes.contains($0) ? $0 : nil }
            ?? (codes.contains("USD") ? "USD" : currencies.first ?? "USD")
        currency = code
        let filtered = series.filter { $0.key.currency == code }
        hasSchedules = filtered.contains(where: \.isTracked)
        suggestions = filtered.filter { !$0.isTracked }
        let rows = filtered.filter(\.isTracked).flatMap {
            $0.payments(in: month, today: today, calendar: calendar, categories: categories)
        }
        let future = rows.filter { $0.transaction == nil }.sorted { $0.date < $1.date }
        let posted = rows.filter { $0.transaction != nil }.sorted { $0.date > $1.date }
        upcoming = future
        paid = posted

        let symbols = calendar.shortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        weekdays = Array(symbols.dropFirst(offset)) + Array(symbols.prefix(offset))
        let blanks = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month.start)?.count ?? 0
        let paidDates = Set(posted.map { calendar.startOfDay(for: $0.date) })
        let futureDates = Set(future.map { calendar.startOfDay(for: $0.date) })
        days = (0..<(blanks + count)).map { index in
            let date = index < blanks ? nil : calendar.date(byAdding: .day, value: index - blanks, to: month.start)
            return Day(id: index, date: date, isToday: date == calendar.startOfDay(for: today),
                       hasPaid: date.map(paidDates.contains) ?? false, hasUpcoming: date.map(futureDates.contains) ?? false,
                       calendar: calendar)
        }
    }
}

private extension Calendar {
    /// Formats dates on this calendar's days instead of the device's current time zone.
    var dateStyle: Date.FormatStyle { Date.FormatStyle(calendar: self, timeZone: timeZone) }
}
