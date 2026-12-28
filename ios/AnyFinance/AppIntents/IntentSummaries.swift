import Foundation

// What Siri, Spotlight and Shortcuts say. Everything here is pure: plain values in, text out, with the clock, calendar
// and locale passed in, so it is tested without the App Intents runtime.

enum IntentText {
    /// Until an account is connected the app shows built-in sample data. Every answer says so first, so fictional
    /// numbers are never presented as the user's own.
    static let demoNotice = "This is AnyFinance sample data, not your accounts."
    static let unavailable = "AnyFinance couldn't read your data. Open the app and try again."

    static func disclosing(_ text: String, isDemoData: Bool) -> String {
        isDemoData ? "\(demoNotice) \(text)" : text
    }

    static func money(_ amount: Decimal, currencyCode: String = "USD", locale: Locale) -> String {
        AmountFormat.string(amount.magnitude, kind: .balance, currencyCode: currencyCode, locale: locale)
    }

    static func monthName(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide))
    }

    static func monthAndDay(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide).day())
    }
}

// MARK: - Spending this month

/// Month-to-date spending against the same point last month, with the app's exclusions: transfers, income, regular
/// credits and tags left out of spending never count; pending transactions do. Pass `FinanceStore.transactions`, which
/// already leaves out hidden accounts.
struct SpendingSummary: Equatable, Sendable {
    let spent: Decimal
    /// Last month through the same day, capped at that month's last day.
    let previousToDate: Decimal
    /// Every visible transaction dated this month through today, whether or not it counts as spending.
    let transactionCount: Int
    let monthStart: Date
    let previousMonthStart: Date
    let isDemoData: Bool

    init(transactions: [Transaction], categories: [Category], now: Date, calendar: Calendar, isDemoData: Bool) {
        let spending = MonthlySpending(
            transactions: transactions, now: now, calendar: calendar, categories: categories, metric: .spending
        )
        let interval = SpendingMath.monthToDate(now: now, calendar: calendar)
        spent = spending.spent
        previousToDate = spending.lastMonthToDate
        transactionCount = transactions.filter { $0.postedDate >= interval.start && $0.postedDate < interval.end }.count
        monthStart = interval.start
        previousMonthStart = calendar.date(byAdding: .month, value: -1, to: interval.start) ?? interval.start
        self.isDemoData = isDemoData
    }

    init(spent: Decimal, previousToDate: Decimal, transactionCount: Int, monthStart: Date, previousMonthStart: Date,
         isDemoData: Bool = false) {
        self.spent = spent
        self.previousToDate = previousToDate
        self.transactionCount = transactionCount
        self.monthStart = monthStart
        self.previousMonthStart = previousMonthStart
        self.isDemoData = isDemoData
    }

    var difference: Decimal { spent - previousToDate }

    func headline(calendar: Calendar, locale: Locale, currencyCode: String = "USD") -> String {
        let month = IntentText.monthName(monthStart, calendar: calendar, locale: locale)
        if transactionCount == 0 { return "There are no transactions so far in \(month)." }
        if spent == 0 { return "You have no spending so far in \(month)." }
        return "You've spent \(IntentText.money(spent, currencyCode: currencyCode, locale: locale)) so far in \(month)."
    }

    /// Nil when neither month has spending to compare.
    func comparison(calendar: Calendar, locale: Locale, currencyCode: String = "USD") -> String? {
        let previous = IntentText.monthName(previousMonthStart, calendar: calendar, locale: locale)
        func money(_ amount: Decimal) -> String { IntentText.money(amount, currencyCode: currencyCode, locale: locale) }
        if previousToDate == 0 {
            return spent == 0 ? nil : "You had no spending by this point in \(previous)."
        }
        if spent == 0 { return "By this point in \(previous) you had spent \(money(previousToDate))." }
        if difference == 0 { return "That's the same as at this point in \(previous)." }
        return "That's \(money(difference)) \(difference > 0 ? "more" : "less") than at this point in \(previous)."
    }

    func text(calendar: Calendar, locale: Locale, currencyCode: String = "USD") -> String {
        let sentences = [
            headline(calendar: calendar, locale: locale, currencyCode: currencyCode),
            comparison(calendar: calendar, locale: locale, currencyCode: currencyCode)
        ].compactMap { $0 }
        return IntentText.disclosing(sentences.joined(separator: " "), isDemoData: isDemoData)
    }
}

// MARK: - Upcoming recurring expenses

/// The next expected payments from tracked schedules, across every account and currency. Forecast dates and estimates
/// come from `RecurringSeries.payments`, the same code the Recurring page uses; nothing is detected again here.
struct UpcomingRecurring: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let name: String
        let amount: Decimal
        let currencyCode: String
        let date: Date
        /// A variable bill: the amount is an average of recent charges.
        let isEstimated: Bool
    }

    static let defaultLimit = 3

    /// The soonest payments due today or later, at most the limit.
    let items: [Item]
    /// Every payment due from today through the end of next month.
    let totalCount: Int
    /// Expected earlier this month and not posted yet. The Recurring page still lists these as left to pay.
    let overdueCount: Int
    let hasTrackedSchedules: Bool
    let today: Date
    /// The last month looked at (next month).
    let lastMonthStart: Date

    init(series: [RecurringSeries], today: Date, calendar: Calendar, limit: Int = UpcomingRecurring.defaultLimit) {
        let tracked = series.filter(\.isTracked)
        let startOfToday = calendar.startOfDay(for: today)
        let thisMonth = calendar.dateInterval(of: .month, for: today) ?? DateInterval(start: startOfToday, duration: 0)
        let nextMonth = calendar.dateInterval(of: .month, for: thisMonth.end)
        var forecasts: [Item] = []
        for month in [thisMonth, nextMonth].compactMap({ $0 }) {
            for schedule in tracked {
                let payments = schedule.payments(in: month, today: today, calendar: calendar, categories: [:])
                forecasts += payments.filter { $0.transaction == nil }.map {
                    Item(name: schedule.name, amount: $0.amount, currencyCode: schedule.key.currency,
                         date: $0.date, isEstimated: $0.isEstimated)
                }
            }
        }
        let upcoming = forecasts.filter { $0.date >= startOfToday }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.amount < $1.amount
        }
        items = Array(upcoming.prefix(max(1, limit)))
        totalCount = upcoming.count
        overdueCount = forecasts.count - upcoming.count
        hasTrackedSchedules = !tracked.isEmpty
        self.today = today
        lastMonthStart = nextMonth?.start ?? thisMonth.start
    }

    func phrase(for item: Item, calendar: Calendar, locale: Locale) -> String {
        let amount = IntentText.money(item.amount, currencyCode: item.currencyCode, locale: locale)
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: item.date)
        ).day ?? Int.max
        let when: String
        switch days {
        case 0: when = "today"
        case 1: when = "tomorrow"
        default: when = "on \(IntentText.monthAndDay(item.date, calendar: calendar, locale: locale))"
        }
        return "\(item.name), \(item.isEstimated ? "about " : "")\(amount), \(when)"
    }

    func text(calendar: Calendar, locale: Locale, isDemoData: Bool) -> String {
        guard hasTrackedSchedules else {
            return IntentText.disclosing(
                "You aren't tracking any recurring expenses yet. Open Recurring in AnyFinance to track a bill.",
                isDemoData: isDemoData
            )
        }
        var sentences: [String] = []
        let phrases = items.map { phrase(for: $0, calendar: calendar, locale: locale) }
        let lastMonth = IntentText.monthName(lastMonthStart, calendar: calendar, locale: locale)
        if phrases.isEmpty {
            sentences.append("No recurring expenses are due through the end of \(lastMonth).")
        } else if phrases.count == 1 {
            sentences.append("Your next recurring expense is \(phrases[0]).")
        } else {
            sentences.append("Your next \(phrases.count) recurring expenses are \(phrases.joined(separator: "; ")).")
        }
        let more = totalCount - items.count
        if more > 0, !items.isEmpty {
            sentences.append("\(more) more \(more == 1 ? "is" : "are") due by the end of \(lastMonth).")
        }
        if overdueCount == 1 {
            sentences.append("1 payment expected earlier this month hasn't posted yet.")
        } else if overdueCount > 1 {
            sentences.append("\(overdueCount) payments expected earlier this month haven't posted yet.")
        }
        return IntentText.disclosing(sentences.joined(separator: " "), isDemoData: isDemoData)
    }
}

// MARK: - Search transactions

/// How many visible transactions match a query, using the same matching as the Transactions list and global search.
struct TransactionSearchSummary: Equatable, Sendable {
    /// Trimmed. Empty means "just open Search".
    let query: String
    let matchCount: Int
    let isDemoData: Bool

    static func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    init(query: String, transactions: [Transaction], categories: [CategoryID: Category],
         accountNames: [AccountID: String], isDemoData: Bool) {
        let trimmed = Self.normalized(query)
        self.query = trimmed
        self.isDemoData = isDemoData
        matchCount = trimmed.isEmpty ? 0 : transactions.filter { transaction in
            TransactionsViewModel.matches(
                transaction, query: trimmed,
                tagNames: TagPillModel.pills(for: transaction, categories: categories).map(\.name),
                accountName: accountNames[transaction.accountID]
            )
        }.count
    }

    var text: String {
        guard !query.isEmpty else { return "Opening Search in AnyFinance." }
        let body: String
        switch matchCount {
        case 0: body = "No transactions match \u{201C}\(query)\u{201D}."
        case 1: body = "1 transaction matches \u{201C}\(query)\u{201D}."
        default: body = "\(matchCount) transactions match \u{201C}\(query)\u{201D}."
        }
        return IntentText.disclosing(body, isDemoData: isDemoData)
    }
}
