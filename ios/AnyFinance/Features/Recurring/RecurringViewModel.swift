import Foundation
import Observation

@MainActor
@Observable
final class RecurringViewModel {
    private struct Preferences: Codable {
        var schedules: [String: PaymentSchedule] = [:]
        var ignored: Set<String> = []
    }

    private let store: FinanceStore
    private let defaults: UserDefaults?
    private let calendar: Calendar
    /// The clock behind "today". Injectable so tests and snapshots can pin the day.
    private let now: () -> Date
    private static let storageKey = "recurringSchedules.v1"
    private var live = Preferences()
    private var demo = Preferences()
    private var preferences: Preferences { store.dataSource == .demo ? demo : live }

    // The calendar and every transaction list share one pass over bank history.
    private struct MatchIndex {
        let revision: UInt
        let day: Date
        let source: FinanceStore.DataSource
        let series: [RecurringSeries]
        let postedIDs: Set<TransactionID>
    }

    @ObservationIgnored private var cache: MatchIndex?

    var selectedMonth: Date?
    var selectedCurrency: String?
    var selectedAccount: AccountID?
    var showPaid = true
    var showCalendar: Bool?
    var selectedPayment: RecurringPayment?
    var showSuggestions = false
    var suggestedEditor: RecurringSeries?

    init(
        store: FinanceStore, defaults: UserDefaults? = nil, calendar: Calendar = .current,
        now: @escaping () -> Date = { Date() }
    ) {
        self.store = store
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        if let data = defaults?.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(Preferences.self, from: data) {
            live = decoded
        }
    }

    /// Where saved schedules live: local defaults, or memory only in demo mode. Shared with App Intents.
    static var savedPreferences: UserDefaults? { DemoMode.isEnabled ? nil : .standard }

    var accounts: [Account] { store.accounts }
    var currentAccount: AccountID? {
        selectedAccount.flatMap { id in accounts.contains { $0.id == id } ? id : nil }
    }

    func monthOptions(today: Date) -> [Date] {
        let base = calendar.dateInterval(of: .month, for: today)?.start ?? today
        return (-12...12).compactMap { calendar.date(byAdding: .month, value: $0, to: base) }
    }

    func monthLabel(_ date: Date, today: Date) -> String {
        calendar.isDate(date, equalTo: today, toGranularity: .year)
            ? date.formatted(.dateTime.month(.wide)) : date.formatted(.dateTime.month(.wide).year())
    }

    /// The current moment on the injected clock.
    var today: Date { now() }

    func month(today: Date? = nil) -> RecurringMonth {
        let today = today ?? now()
        let month = calendar.dateInterval(of: .month, for: selectedMonth ?? today)
            ?? DateInterval(start: today, duration: 0)
        let filter = currentAccount
        let series = matches(today: today).series.filter { filter == nil || filter == $0.key.account }
        return RecurringMonth(series: series, month: month, selectedCurrency: selectedCurrency,
                              today: today, calendar: calendar, categories: store.categoryLookup)
    }

    /// Siri and Shortcuts: the next tracked payments across every account and currency, on this model's clock.
    /// Independent of the month, currency and account selected on the Recurring page.
    func upcoming(limit: Int = UpcomingRecurring.defaultLimit) -> UpcomingRecurring {
        let today = now()
        return UpcomingRecurring(series: matches(today: today).series, today: today, calendar: calendar, limit: limit)
    }

    /// The payment, schedule or suggestion sheet is showing.
    var isPresenting: Bool { selectedPayment != nil || suggestedEditor != nil || showSuggestions }

    /// Closes the payment, schedule and suggestion sheets. Returns whether one was showing.
    @discardableResult
    func dismissPresentations() -> Bool {
        let wasPresenting = isPresenting
        selectedPayment = nil
        suggestedEditor = nil
        showSuggestions = false
        return wasPresenting
    }

    /// Only confirmed charges, independent of the selected month, currency or account.
    func isRecurring(_ id: TransactionID, today: Date? = nil) -> Bool {
        matches(today: today ?? now()).postedIDs.contains(id)
    }

    private func matches(today: Date) -> MatchIndex {
        let revision = store.activityRevision
        let source = store.dataSource
        let day = calendar.startOfDay(for: today)
        let settings = preferences
        if let cache, cache.revision == revision, cache.day == day, cache.source == source {
            return cache
        }
        let names = store.accountNameLookup
        let series = groups().compactMap { key, charges -> RecurringSeries? in
            guard let name = names[key.account] else { return nil }
            if charges.count < 3, settings.schedules.isEmpty, source == .synced { return nil }
            return seriesFor(key, charges: charges, account: name, today: today)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var postedIDs = Set<TransactionID>()
        for item in series where item.isTracked {
            postedIDs.formUnion(item.posted.values.lazy.map(\.id))
        }
        let index = MatchIndex(revision: revision, day: day, source: source, series: series, postedIDs: postedIDs)
        cache = index
        return index
    }

    /// Group only posted, visible spending. Never add synthetic records to the ledger.
    private func groups() -> [RecurringKey: [Transaction]] {
        let excluded = SpendingMath.excludedTagIDs(in: store.categories)
        let eligible = store.transactions.filter {
            !$0.isPending && SpendingMath.outflow($0, excluding: excluded) > 0
        }
        return Dictionary(grouping: eligible, by: RecurringKey.init)
    }

    private func seriesFor(_ key: RecurringKey, charges: [Transaction], account: String, today: Date,
                           manual: Transaction? = nil) -> RecurringSeries? {
        guard !key.merchant.isEmpty else { return nil }
        let id = key.fingerprint
        let prefs = preferences
        let dismissed = prefs.ignored.contains(id)
        guard !dismissed || manual != nil else { return nil }
        let sorted = charges.sorted { $0.postedDate > $1.postedDate }
        guard let newest = sorted.first else { return nil }
        var saved = prefs.schedules[id]
        if !dismissed, saved == nil, store.dataSource == .demo, DemoMode.isEnabled,
           ["Spotify", "Netflix", "Comcast", "Apple iCloud", "Water Utility", "PG&E"].contains(newest.merchant) {
            saved = PaymentSchedule(frequency: .monthly, anchor: newest.postedDate)
        }
        guard let rule = saved ?? PaymentSchedule.suggest(sorted, today: today, calendar: calendar)
            ?? manual.map({ PaymentSchedule(frequency: .monthly, anchor: $0.postedDate) }) else { return nil }
        // When two purchases post in the same window, only one can be a bill.
        // Use that same set for Paid and for estimating the next payment.
        var matches: [Date: Transaction] = [:]
        for charge in sorted {
            guard let due = rule.dueDate(matching: charge.postedDate, calendar: calendar) else { continue }
            if let prior = matches[due] {
                let previous = calendar.startOfDay(for: prior.postedDate)
                let current = calendar.startOfDay(for: charge.postedDate)
                if abs(previous.timeIntervalSince(due)) <= abs(current.timeIntervalSince(due)) { continue }
            }
            matches[due] = charge
        }
        let history = matches.isEmpty ? sorted : matches.values.sorted { $0.postedDate > $1.postedDate }
        return RecurringSeries(key: key, name: newest.merchant, accountName: account, schedule: rule,
                               posted: matches, history: Array(history.prefix(3)),
                               firstChargeDate: history.last?.postedDate ?? newest.postedDate, isTracked: saved != nil)
    }

    func canTrack(_ id: TransactionID) -> Bool {
        guard let transaction = store.transaction(id), !transaction.isPending,
              store.account(transaction.accountID)?.isHidden == false,
              !RecurringKey(transaction).merchant.isEmpty else { return false }
        return SpendingMath.outflow(transaction, excluding: SpendingMath.excludedTagIDs(in: store.categories)) > 0
    }

    /// Manual creation works from a single charge, including after dismissing a suggestion.
    func editor(for id: TransactionID) -> RecurringSeries? {
        guard canTrack(id), let transaction = store.transaction(id),
              let account = store.account(transaction.accountID) else { return nil }
        let key = RecurringKey(transaction)
        guard let charges = groups()[key] else { return nil }
        return seriesFor(key, charges: charges, account: account.name, today: now(), manual: transaction)
    }

    func save(_ series: RecurringSeries, schedule: PaymentSchedule?) {
        cache = nil
        let id = series.key.fingerprint
        var next = preferences
        next.schedules[id] = schedule
        if schedule == nil { next.ignored.insert(id) } else { next.ignored.remove(id) }
        if store.dataSource == .demo {
            demo = next
        } else {
            live = next
            if let encoded = try? JSONEncoder().encode(next) {
                defaults?.set(encoded, forKey: Self.storageKey)
            }
        }
    }
}
