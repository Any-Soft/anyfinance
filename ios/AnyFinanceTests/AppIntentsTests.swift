import AppIntents
import Foundation
import SwiftData
import Testing
@testable import AnyFinance

// Siri, Spotlight and Shortcuts. The wording and numbers are pure (`IntentSummaries.swift`), so these run without the
// App Intents runtime: fixed calendar (UTC), locale (en_US) and "now" (Thursday, November 12, 2026, 15:00).

@MainActor
@Suite("App Intents: spending this month")
struct SpendingSummaryTests {
    typealias F = VMFixture

    private func summary(_ transactions: [Transaction], categories: [AnyFinance.Category] = [F.dining, F.groceries, F.income],
                         now: Date = F.now, isDemoData: Bool = false) -> SpendingSummary {
        SpendingSummary(transactions: transactions, categories: categories, now: now, calendar: F.calendar,
                        isDemoData: isDemoData)
    }

    private func text(_ summary: SpendingSummary) -> String {
        summary.text(calendar: F.calendar, locale: F.locale)
    }

    @Test func comparesMonthToDateSpendingWithTheSamePointLastMonth() {
        let result = summary(F.transactions)
        // November: 100 + 50 + 25 (pending) + 10. October through the 12th: 40 + 60 + 20.
        #expect(result.spent == 185)
        #expect(result.previousToDate == 120)
        #expect(result.difference == 65)
        #expect(result.transactionCount == 6)
        #expect(result.monthStart == F.date(2026, 11, 1, 0))
        #expect(result.previousMonthStart == F.date(2026, 10, 1, 0))
        #expect(text(result)
            == "You've spent $185.00 so far in November. That's $65.00 more than at this point in October.")
    }

    @Test func monthBoundariesIncludeAllOfTodayAndNothingOutsideTheMonth() {
        let result = summary([
            F.tx("first", F.date(2026, 11, 1, 0), dollars: -10),        // midnight on the 1st: in
            F.tx("late", F.date(2026, 11, 12, 23), dollars: -5),        // later today: in
            F.tx("tomorrow", F.date(2026, 11, 13, 0), dollars: -40),    // midnight tomorrow: out
            F.tx("halloween", F.date(2026, 10, 31, 23), dollars: -20),  // last month, after the 12th: out of both
            F.tx("o12", F.date(2026, 10, 12, 23), dollars: -7),         // last month's same day: compared
            F.tx("o13", F.date(2026, 10, 13, 0), dollars: -9)           // a day later: not compared
        ])
        #expect(result.spent == 15)
        #expect(result.previousToDate == 7)
        #expect(result.transactionCount == 2)
    }

    @Test func januaryComparesWithDecember() {
        let result = summary([F.tx("dec", F.date(2026, 12, 3), dollars: -30), F.tx("jan", F.date(2027, 1, 2), dollars: -10)],
                             now: F.date(2027, 1, 5))
        #expect(result.previousMonthStart == F.date(2026, 12, 1, 0))
        #expect(text(result)
            == "You've spent $10.00 so far in January. That's $20.00 less than at this point in December.")
    }

    @Test func pendingCountsWhileTransfersIncomeAndRefundsDoNot() {
        let result = summary([
            F.tx("pending", F.date(2026, 11, 10), dollars: -25, pending: true),
            F.tx("transfer", F.date(2026, 11, 3), dollars: -500, kind: .transfer),
            F.tx("pay", F.date(2026, 11, 2), dollars: 2000, kind: .income),
            F.tx("refund", F.date(2026, 11, 4), dollars: 30)
        ])
        #expect(result.spent == 25)
        #expect(result.transactionCount == 4)
        #expect(text(result) == "You've spent $25.00 so far in November. You had no spending by this point in October.")
    }

    @Test func tagsLeftOutOfSpendingAreExcludedFromBothMonths() {
        var dining = F.dining
        dining.includesInSpending = false
        let result = summary(F.transactions, categories: [dining, F.groceries, F.income])
        #expect(result.spent == 35)
        #expect(result.previousToDate == 40)
        #expect(text(result)
            == "You've spent $35.00 so far in November. That's $5.00 less than at this point in October.")
    }

    @Test func hiddenAccountsAreLeftOutThroughTheStore() {
        var hidden = F.card
        hidden.isHidden = true
        let store = F.store(
            transactions: [F.tx("shown", F.date(2026, 11, 2), dollars: -10),
                           F.tx("hidden", F.date(2026, 11, 3), dollars: -90, account: F.card)],
            accounts: [F.checking, hidden]
        )
        let result = summary(store.transactions, categories: store.categories)
        #expect(result.spent == 10)
        #expect(result.transactionCount == 1)
    }

    @Test func comparisonWordingCoversEveryCase() {
        func comparison(_ spent: Decimal, _ previous: Decimal) -> String? {
            SpendingSummary(spent: spent, previousToDate: previous, transactionCount: 1,
                            monthStart: F.date(2026, 11, 1, 0), previousMonthStart: F.date(2026, 10, 1, 0))
                .comparison(calendar: F.calendar, locale: F.locale)
        }
        #expect(comparison(100, 40) == "That's $60.00 more than at this point in October.")
        #expect(comparison(40, 100) == "That's $60.00 less than at this point in October.")
        #expect(comparison(100, 100) == "That's the same as at this point in October.")
        #expect(comparison(100, 0) == "You had no spending by this point in October.")
        #expect(comparison(0, 50) == "By this point in October you had spent $50.00.")
        #expect(comparison(0, 0) == nil)
    }

    @Test func emptyStatesSayWhatIsMissing() {
        #expect(text(summary([])) == "There are no transactions so far in November.")
        // Activity, but nothing that counts as spending.
        let incomeOnly = summary([F.tx("pay", F.date(2026, 11, 2), dollars: 2000, kind: .income),
                                  F.tx("o1", F.date(2026, 10, 2), dollars: -50)])
        #expect(text(incomeOnly)
            == "You have no spending so far in November. By this point in October you had spent $50.00.")
    }

    @Test func sampleDataIsAlwaysDisclosedFirst() {
        let demo = text(summary(F.transactions, isDemoData: true))
        #expect(demo.hasPrefix(IntentText.demoNotice + " You've spent $185.00"))
        #expect(text(summary([], isDemoData: true))
            == IntentText.demoNotice + " There are no transactions so far in November.")
        #expect(!text(summary(F.transactions)).contains(IntentText.demoNotice))
    }

    @Test func amountsUseTheAppCurrencyFormatWithAFixedLocale() {
        #expect(IntentText.money(Decimal(string: "1234.5") ?? 0, locale: F.locale) == "$1,234.50")
        #expect(IntentText.money(-20, locale: F.locale) == "$20.00")
        #expect(IntentText.money(20, currencyCode: "EUR", locale: F.locale) == "€20.00")
        let large = summary([F.tx("big", F.date(2026, 11, 2), dollars: -1234)])
        #expect(large.headline(calendar: F.calendar, locale: F.locale) == "You've spent $1,234.00 so far in November.")
    }
}

@MainActor
@Suite("App Intents: upcoming recurring expenses")
struct UpcomingRecurringTests {
    typealias F = VMFixture

    /// A tracked schedule whose only charge posted in October 2026 on `day` (June for a yearly one).
    private func series(_ name: String, day: Int, dollars: Int, frequency: PaymentSchedule.Frequency = .monthly,
                        currency: String = "USD", tracked: Bool = true) -> RecurringSeries {
        let month = frequency == .yearly ? 6 : 10
        var charge = F.tx(name, F.date(2026, month, day), dollars: -dollars, merchant: name)
        charge.currencyCode = currency
        return RecurringSeries(
            key: RecurringKey(charge), name: name, accountName: F.checking.name,
            schedule: PaymentSchedule(frequency: frequency, anchor: charge.postedDate),
            posted: [F.date(2026, month, day, 0): charge], history: [charge],
            firstChargeDate: charge.postedDate, isTracked: tracked
        )
    }

    private var bills: [RecurringSeries] {
        [series("Netflix", day: 20, dollars: 15), series("Spotify", day: 15, dollars: 11),
         series("Rent", day: 28, dollars: 1500), series("Gym", day: 5, dollars: 40)]
    }

    private func upcoming(_ series: [RecurringSeries], limit: Int = UpcomingRecurring.defaultLimit) -> UpcomingRecurring {
        UpcomingRecurring(series: series, today: F.now, calendar: F.calendar, limit: limit)
    }

    private func text(_ upcoming: UpcomingRecurring, isDemoData: Bool = false) -> String {
        upcoming.text(calendar: F.calendar, locale: F.locale, isDemoData: isDemoData)
    }

    @Test func listsTheSoonestPaymentsInDateOrderAcrossThisMonthAndNext() {
        let result = upcoming(bills)
        #expect(result.items.map(\.name) == ["Spotify", "Netflix", "Rent"])
        #expect(result.items.map(\.date) == [F.date(2026, 11, 15, 0), F.date(2026, 11, 20, 0), F.date(2026, 11, 28, 0)])
        #expect(result.items.map(\.amount) == [11, 15, 1500])
        // Three more this month's bills repeat in December, plus the gym on December 5.
        #expect(result.totalCount == 7)
        // The gym was expected on November 5 and has not posted.
        #expect(result.overdueCount == 1)
        #expect(result.hasTrackedSchedules)
        #expect(text(result) == "Your next 3 recurring expenses are Spotify, $11.00, on November 15; "
            + "Netflix, $15.00, on November 20; Rent, $1,500.00, on November 28. "
            + "4 more are due by the end of December. 1 payment expected earlier this month hasn't posted yet.")
    }

    @Test func theLimitCapsTheListAndReachesIntoNextMonth() {
        let one = upcoming(bills, limit: 1)
        #expect(one.items.map(\.name) == ["Spotify"])
        #expect(one.totalCount == 7)
        #expect(text(one).hasPrefix("Your next recurring expense is Spotify, $11.00, on November 15. 6 more are due"))
        let five = upcoming(bills, limit: 5)
        #expect(five.items.map(\.name) == ["Spotify", "Netflix", "Rent", "Gym", "Spotify"])
        #expect(five.items[3].date == F.date(2026, 12, 5, 0))
        // A nonsensical limit still answers with the next payment.
        #expect(upcoming(bills, limit: 0).items.count == 1)
    }

    @Test func todayAndTomorrowAreSpokenAsWords() {
        let result = upcoming([series("Power", day: 13, dollars: 50), series("Water", day: 12, dollars: 30)], limit: 2)
        #expect(result.overdueCount == 0)
        #expect(text(result)
            == "Your next 2 recurring expenses are Water, $30.00, today; Power, $50.00, tomorrow. "
            + "2 more are due by the end of December.")
    }

    @Test func untrackedSuggestionsNeverCount() {
        let result = upcoming([series("Netflix", day: 20, dollars: 15, tracked: false)])
        #expect(!result.hasTrackedSchedules)
        #expect(result.items.isEmpty)
        #expect(text(result)
            == "You aren't tracking any recurring expenses yet. Open Recurring in AnyFinance to track a bill.")
        #expect(text(upcoming([])) == text(result))
    }

    @Test func aTrackedScheduleWithNothingDueSaysSo() {
        let result = upcoming([series("Insurance", day: 1, dollars: 900, frequency: .yearly)])
        #expect(result.hasTrackedSchedules)
        #expect(result.items.isEmpty)
        #expect(result.totalCount == 0)
        #expect(text(result) == "No recurring expenses are due through the end of December.")
    }

    @Test func currenciesStaySeparatePerPayment() {
        let result = upcoming([series("Hosting", day: 20, dollars: 20, currency: "CAD"),
                               series("Netflix", day: 21, dollars: 15)], limit: 2)
        #expect(result.items.map(\.currencyCode) == ["CAD", "USD"])
        #expect(result.phrase(for: result.items[0], calendar: F.calendar, locale: F.locale)
            == "Hosting, CA$20.00, on November 20")
    }

    @Test func sampleDataIsDisclosedInEveryState() {
        #expect(text(upcoming(bills), isDemoData: true).hasPrefix(IntentText.demoNotice + " Your next 3"))
        #expect(text(upcoming([]), isDemoData: true).hasPrefix(IntentText.demoNotice + " You aren't tracking"))
    }

    @Test func theRecurringModelSuppliesTrackedSchedulesAndIgnoresThePageSelections() throws {
        let charges = [F.tx("oct", F.date(2026, 10, 22), dollars: -137, merchant: "Water Utility"),
                       F.tx("sep", F.date(2026, 9, 22), dollars: -129, merchant: "Water Utility"),
                       F.tx("aug", F.date(2026, 8, 22), dollars: -112, merchant: "Water Utility")]
        let model = RecurringViewModel(store: F.store(transactions: charges), calendar: F.calendar, now: { F.now })
        // A suggestion is not a schedule until the user tracks it.
        #expect(!model.upcoming().hasTrackedSchedules)
        let suggestion = try #require(model.month().suggestions.first)
        model.save(suggestion, schedule: suggestion.schedule)
        model.selectedAccount = F.card.id
        model.selectedMonth = F.date(2026, 10, 1)
        let result = model.upcoming()
        #expect(result.items.map(\.date) == [F.date(2026, 11, 22, 0), F.date(2026, 12, 22, 0)])
        #expect(result.items.allSatisfy { $0.amount == 126 && $0.isEstimated })
        #expect(text(result) == "Your next 2 recurring expenses are Water Utility, about $126.00, on November 22; "
            + "Water Utility, about $126.00, on December 22.")
    }

    @Test func closingRecurringSheetsReportsWhetherOneWasShowing() {
        let model = RecurringViewModel(store: F.store(), calendar: F.calendar, now: { F.now })
        #expect(!model.dismissPresentations())
        model.showSuggestions = true
        #expect(model.dismissPresentations())
        #expect(!model.showSuggestions)
    }
}

@MainActor
@Suite("App Intents: search transactions")
struct TransactionSearchSummaryTests {
    typealias F = VMFixture

    private func summary(_ query: String, store: FinanceStore? = nil, isDemoData: Bool = false) -> TransactionSearchSummary {
        let store = store ?? F.store()
        return TransactionSearchSummary(
            query: query, transactions: store.transactions, categories: store.categoryLookup,
            accountNames: store.accountNameLookup, isDemoData: isDemoData
        )
    }

    @Test func matchesLikeTheTransactionsListByMerchantTagAndAccount() {
        let byTag = summary("  dining ")
        #expect(byTag.query == "dining")
        #expect(byTag.matchCount == 5)
        #expect(byTag.text == "5 transactions match \u{201C}dining\u{201D}.")
        #expect(summary("n3").text == "1 transaction matches \u{201C}n3\u{201D}.")
        #expect(summary("everyday").matchCount == F.transactions.count)
        #expect(summary("ORIGINAL o5").matchCount == 1)
    }

    @Test func noMatchesAndEmptyQueriesAreHandled() {
        #expect(summary("zzz-no-match").text == "No transactions match \u{201C}zzz-no-match\u{201D}.")
        let empty = summary("  \n ", isDemoData: true)
        #expect(empty.query.isEmpty)
        #expect(empty.matchCount == 0)
        #expect(empty.text == "Opening Search in AnyFinance.")
    }

    @Test func hiddenAccountsAreNotSearchedAndSampleDataIsDisclosed() {
        var hidden = F.checking
        hidden.isHidden = true
        #expect(summary("dining", store: F.store(accounts: [hidden, F.card])).matchCount == 0)
        #expect(summary("dining", isDemoData: true).text
            == IntentText.demoNotice + " 5 transactions match \u{201C}dining\u{201D}.")
    }
}

@MainActor
@Suite("App Intents: navigation")
struct AppIntentRouteTests {
    @Test func everyPageOpensAtItsRoot() {
        #expect(IntentDestination.allCases.map(\.destination) == Destination.pages)
        for page in IntentDestination.allCases {
            let state = AppState()
            state.select(.accounts)
            state.openAccount("ACT-1")
            let route = AppIntentRoute.page(page.destination)
            #expect(!route.presentsSearch)
            #expect(!route.prepare(state))
            route.present(state)
            #expect(state.destination == page.destination)
            #expect(state.navigationPath.isEmpty)
            #expect(!state.isSearchPresented)
            #expect(state.searchText.isEmpty)
        }
    }

    @Test func openingAPageClosesWhateverCoversItAndKeepsFilters() {
        let state = AppState()
        state.transactionFilter = .pending
        state.openTag("TAG-1")
        state.isSettingsPresented = true
        state.selectedTransactionID = "TRN-1"
        state.accountSettingsID = "ACT-1"
        state.transactionTagEditorID = "TRN-1"
        state.isTransactionFilterPresented = true
        state.isManagingGroups = true
        state.groupEditor = .new
        #expect(AppIntentRoute.page(.recurring).prepare(state))
        #expect(state.destination == .recurring)
        #expect(state.navigationPath.isEmpty)
        #expect(!state.isSettingsPresented)
        #expect(state.selectedTransactionID == nil)
        #expect(state.accountSettingsID == nil)
        #expect(state.transactionTagEditorID == nil)
        #expect(!state.isTransactionFilterPresented)
        #expect(!state.isManagingGroups)
        #expect(state.groupEditor == nil)
        #expect(state.transactionFilter == .pending)
        // Nothing left to close.
        #expect(!state.dismissPresentations())
    }

    @Test func aResultChosenInSearchIsNotReopenedAfterARoute() {
        let state = AppState()
        state.isSearchPresented = true
        state.openTransaction("TRN-1")
        _ = AppIntentRoute.page(.dashboard).prepare(state)
        state.completeSearchDismissal()
        #expect(state.selectedTransactionID == nil)
    }

    @Test func searchOpensAboveTransactionsWithTheTrimmedQuery() {
        let route = AppIntentRoute.search("  coffee \n")
        #expect(route == AppIntentRoute(destination: .transactions, searchQuery: "coffee"))
        #expect(route.presentsSearch)
        let state = AppState()
        state.select(.tags)
        state.openTag("TAG-1")
        #expect(!route.prepare(state))
        #expect(state.destination == .transactions)
        #expect(state.navigationPath.isEmpty)
        // The sheet is presented in the second step, after anything that was showing has gone.
        #expect(!state.isSearchPresented)
        route.present(state)
        #expect(state.isSearchPresented)
        #expect(state.searchText == "coffee")
        // Global search takes the text once; it does not keep filtering the list underneath.
        #expect(state.consumeSearchText() == "coffee")
        #expect(state.searchText.isEmpty)
        #expect(state.consumeSearchText().isEmpty)
    }

    @Test func anEmptySearchJustOpensSearch() {
        let route = AppIntentRoute.search("   ")
        #expect(route.searchQuery == "")
        let state = AppState()
        state.isSettingsPresented = true
        #expect(route.prepare(state))
        route.present(state)
        #expect(state.destination == .transactions)
        #expect(state.isSearchPresented)
        #expect(state.searchText.isEmpty)
    }

    @Test func aColdLaunchHoldsTheRouteUntilLaunchRoutingHasRun() {
        let router = AppIntentRouter()
        #expect(router.take(afterLaunchRouting: true) == nil)
        router.open(.page(.recurring))
        #expect(router.requestCount == 1)
        // The scene is still bootstrapping (or demo mode has not picked its screen yet).
        #expect(router.take(afterLaunchRouting: false) == nil)
        #expect(router.pending == AppIntentRoute.page(.recurring))
        // Launch routing chose a page; the intent's route is applied after it and wins.
        let state = AppState()
        state.select(.tags)
        let route = router.take(afterLaunchRouting: true)
        #expect(route == AppIntentRoute.page(.recurring))
        _ = route?.prepare(state)
        #expect(state.destination == .recurring)
        // Taken once.
        #expect(router.pending == nil)
        #expect(router.take(afterLaunchRouting: true) == nil)
    }

    @Test func aRunningAppFollowsEachRequestAndTheNewestWins() {
        let router = AppIntentRouter()
        router.open(.page(.transactions))
        router.open(.search("rent"))
        #expect(router.requestCount == 2)
        #expect(router.take(afterLaunchRouting: true) == AppIntentRoute.search("rent"))
        // Asking for the same page again is a new request.
        router.open(.search("rent"))
        #expect(router.requestCount == 3)
        #expect(router.take(afterLaunchRouting: true) == AppIntentRoute.search("rent"))
    }
}

@MainActor
@Suite("App Intents: data access and shortcuts")
struct AppIntentServicesTests {
    typealias F = VMFixture

    /// Nothing connected, in memory, offline: the app's first-launch state, with demo data pinned to the fixture clock.
    private func makeServices() throws -> (environment: AppEnvironment, services: AppIntentServices) {
        let environment = AppEnvironment.make(
            container: try AppSchema.makeContainer(inMemory: true),
            credentials: InMemorySimpleFINCredentialStore(),
            http: OfflineHTTPClient(),
            logStorage: InMemoryRequestLogStorage(),
            demoRepository: MockFinanceRepository(now: F.now, calendar: F.calendar)
        )
        let services = AppIntentServices(
            store: environment.store, connection: environment.connection, recurringDefaults: nil,
            now: { F.now }, calendar: F.calendar, locale: F.locale
        )
        return (environment, services)
    }

    @Test func anIntentLoadsTheStoreItselfWhenNoSceneHasLaunched() async throws {
        let (environment, services) = try makeServices()
        #expect(environment.store.loadState == .idle)
        let text = await services.spendingText()
        #expect(environment.store.loadState == .loaded)
        #expect(environment.store.dataSource == .demo)
        #expect(!environment.store.transactions.isEmpty)
        // Nothing is connected, so the numbers are the built-in sample data and the answer says so.
        let expected = SpendingSummary(
            transactions: environment.store.transactions, categories: environment.store.categories, now: F.now,
            calendar: F.calendar, isDemoData: true
        ).text(calendar: F.calendar, locale: F.locale)
        #expect(text == expected)
        #expect(text.hasPrefix(IntentText.demoNotice))
        #expect(text.contains("$"))
    }

    @Test func launchAndAnIntentShareOneBootstrap() async throws {
        let (environment, services) = try makeServices()
        let connection = environment.connection
        async let launch: Void = connection.bootstrap()
        async let loaded = services.loadedStore()
        let store = await loaded
        await launch
        #expect(store != nil)
        #expect(environment.store.loadState == .loaded)
        #expect(!environment.store.accounts.isEmpty)
        // A second call returns at once with the same data.
        await environment.connection.bootstrap()
        #expect(environment.store.loadState == .loaded)
    }

    @Test func recurringUsesTheScenesModelOnceThereIsOne() async throws {
        let (environment, services) = try makeServices()
        let before = await services.upcomingRecurringText()
        #expect(before.hasPrefix(IntentText.demoNotice))
        #expect(before.contains("aren't tracking"))
        // The Recurring page's model holds this session's demo choices (in memory).
        let model = RecurringViewModel(store: environment.store, calendar: F.calendar, now: { F.now })
        let trackable = environment.store.transactions.first(where: { model.canTrack($0.id) })
        let charge = try #require(trackable)
        let item = try #require(model.editor(for: charge.id))
        model.save(item, schedule: item.schedule)
        services.attach(recurring: model)
        let after = await services.upcomingRecurringText()
        #expect(after.hasPrefix(IntentText.demoNotice))
        #expect(!after.contains("aren't tracking"))
        #expect(model.upcoming().hasTrackedSchedules)
    }

    @Test func searchCountsComeFromTheLoadedStore() async throws {
        let (_, services) = try makeServices()
        let emptyResult = await services.searchSummary(for: "   ")
        let empty = try #require(emptyResult)
        #expect(empty.query.isEmpty)
        #expect(empty.text == "Opening Search in AnyFinance.")
        let noneResult = await services.searchSummary(for: "zzz-no-such-merchant")
        let none = try #require(noneResult)
        #expect(none.matchCount == 0)
        #expect(none.isDemoData)
    }

    @Test func theProviderListsTheFourShortcuts() {
        #expect(AnyFinanceShortcuts.appShortcuts.count == 4)
        #expect(String(localized: SpendingThisMonthIntent.title) == "Spending This Month")
        #expect(String(localized: UpcomingRecurringIntent.title) == "Upcoming Recurring Expenses")
        #expect(String(localized: OpenPageIntent.title) == "Open Page")
        #expect(String(localized: SearchTransactionsIntent.title) == "Search Transactions")
    }

    @Test func onlyNavigationIntentsOpenTheApp() {
        #expect(!SpendingThisMonthIntent.openAppWhenRun)
        #expect(!UpcomingRecurringIntent.openAppWhenRun)
        #expect(OpenPageIntent.openAppWhenRun)
        #expect(SearchTransactionsIntent.openAppWhenRun)
    }

    @Test func everyPageHasADisplayName() {
        #expect(Set(IntentDestination.caseDisplayRepresentations.keys) == Set(IntentDestination.allCases))
        #expect(IntentDestination.allCases.map(\.rawValue) == Destination.pages.map(\.rawValue))
    }
}
