import Foundation
import Observation

/// Dashboard: monthly spending, recent transactions, top tags. All numbers come from the store's
/// transactions and accounts; there are no budgets, so there is nothing to be "left" or "over".
@MainActor
@Observable
final class DashboardViewModel {
    static let recentRowLimit = 8
    static let topLimit = 6

    private let store: FinanceStore
    private let appState: AppState
    private let now: () -> Date
    private let calendar: Calendar
    private let locale: Locale

    init(
        store: FinanceStore, appState: AppState,
        now: @escaping () -> Date = { Date() }, calendar: Calendar = .current, locale: Locale = .current
    ) {
        self.store = store
        self.appState = appState
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    /// All dashboard sections use the same selection as the Transactions page.
    private var filteredTransactions: [Transaction] {
        let categories = store.categoryLookup
        return store.transactions.filter { appState.transactionFilter.matches($0, categories: categories, calendar: calendar) }
    }

    var hasActiveFilters: Bool { appState.transactionFilter.isActive }

    // MARK: Monthly spending

    var selectedSpendingDay: Double? {
        get { appState.selectedSpendingDay }
        set { appState.selectedSpendingDay = newValue }
    }

    var monthlySpending: MonthlySpendingCardModel {
        .make(transactions: filteredTransactions, now: now(), calendar: calendar, locale: locale, categories: store.categories,
              comparisonMonth: appState.spendingComparisonMonth, historyStart: store.transactions.lazy.map(\.postedDate).min(),
              metric: appState.spendingMetric)
    }

    nonisolated static func comparisonText(_ math: MonthlySpending) -> String {
        MonthlySpendingCardModel.comparisonText(math)
    }

    // MARK: Recent transactions

    /// The newest activity, including pending transactions, under caps date headers.
    var recentSections: [TransactionSection] {
        TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale)).sections(
            from: filteredTransactions,
            categories: store.categoryLookup,
            accountNames: store.accountNameLookup,
            limit: Self.recentRowLimit,
            splitwiseLinked: store.splitwiseLinkedIDs
        )
    }

    // MARK: Top tags / groups

    var topMode: TopSpendMode {
        get { appState.topSpendMode }
        set { appState.topSpendMode = newValue }
    }

    private var monthInterval: DateInterval {
        SpendingMath.monthToDate(now: now(), calendar: calendar)
    }

    /// This month's biggest tags by spend. A transaction counts in full under each of its tags, so these rows overlap
    /// and are not a breakdown of the monthly total.
    var topTags: [CategorySpendRow] {
        Array(
            CategorySpend.rows(
                transactions: filteredTransactions, categories: store.categories, in: monthInterval, includeEmpty: false,
                metric: appState.spendingMetric
            ).prefix(Self.topLimit)
        )
    }

    /// This month's biggest tag groups by spend; a transaction counts once per group (and in each group it touches).
    var topGroups: [GroupSpendRow] {
        Array(
            GroupSpend.rows(
                transactions: filteredTransactions, categories: store.categories, groups: store.groups, in: monthInterval,
                metric: appState.spendingMetric
            ).prefix(Self.topLimit)
        )
    }

    /// Groups only make sense once the user has some; the toggle is hidden before that.
    var canShowGroups: Bool { !store.groups.isEmpty }

    // MARK: Intents

    func openTransaction(_ id: TransactionID) { appState.openTransaction(id) }

    /// Keep the active selection when opening all matching recent transactions.
    func showTransactions() {
        appState.searchText = ""
        appState.selectedTransactionID = nil
        appState.select(.transactions)
    }

    /// "VIEW ALL ↗" on Top tags.
    func showTags() { appState.select(.tags) }

    func openTag(_ id: CategoryID?) {
        if let id { appState.openTag(id) } else { appState.openUntaggedTransactions() }
    }
}
