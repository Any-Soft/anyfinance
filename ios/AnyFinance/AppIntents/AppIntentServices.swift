import AppIntents
import Foundation
import Observation

/// What the App Intents read: the same `FinanceStore` the screens show, the navigation router, and the Recurring
/// schedules. Created once by the App and registered with `AppDependencyManager`, so an intent the system runs in the
/// background, before any scene exists, still gets real data.
///
/// Reads only. It never syncs and never touches the network or the Keychain beyond what launch already does.
@MainActor
@Observable
final class AppIntentServices {
    let router = AppIntentRouter()

    @ObservationIgnored private let store: FinanceStore
    @ObservationIgnored private let connection: ConnectionController
    @ObservationIgnored private let recurringDefaults: UserDefaults?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let locale: Locale
    /// The scene's Recurring model, once a scene exists. It holds this session's demo choices, which live in memory.
    @ObservationIgnored private weak var sceneRecurring: RecurringViewModel?

    init(
        store: FinanceStore, connection: ConnectionController,
        recurringDefaults: UserDefaults? = RecurringViewModel.savedPreferences,
        now: @escaping () -> Date = { Date() }, calendar: Calendar? = nil, locale: Locale = .current
    ) {
        self.store = store
        self.connection = connection
        self.recurringDefaults = recurringDefaults
        self.now = now
        self.calendar = calendar ?? store.calendar
        self.locale = locale
    }

    /// Makes this object available to `@Dependency` in every intent. Called from the App's initializer.
    func register() {
        AppDependencyManager.shared.add(dependency: self)
    }

    /// `RootView` shares its Recurring model so answers match the Recurring page.
    func attach(recurring: RecurringViewModel) {
        sceneRecurring = recurring
    }

    // MARK: Data

    /// The store, once launch has chosen demo or synced data and loaded it. Nil if it could not be read.
    /// Safe to call before, during or after the UI's own launch: `bootstrap` runs once and every caller waits for it.
    func loadedStore() async -> FinanceStore? {
        await connection.bootstrap()
        if store.loadState != .loaded, store.loadState != .loading { await store.load() }
        // A reload (after a sync or an edit) may be in flight; wait for it, but not forever.
        var polls = 0
        while store.loadState == .loading, polls < 100 {
            try? await Task.sleep(for: .milliseconds(50))
            polls += 1
        }
        return store.loadState == .loaded ? store : nil
    }

    /// Without a scene, a fresh model reads the saved schedules; live and demo preferences stay separate either way.
    private func recurringModel(for store: FinanceStore) -> RecurringViewModel {
        sceneRecurring ?? RecurringViewModel(store: store, defaults: recurringDefaults, calendar: calendar, now: now)
    }

    // MARK: Answers

    func spendingText() async -> String {
        guard let store = await loadedStore() else { return IntentText.unavailable }
        return SpendingSummary(
            transactions: store.transactions, categories: store.categories, now: now(), calendar: calendar,
            isDemoData: store.dataSource == .demo
        ).text(calendar: calendar, locale: locale)
    }

    func upcomingRecurringText() async -> String {
        guard let store = await loadedStore() else { return IntentText.unavailable }
        return recurringModel(for: store).upcoming()
            .text(calendar: calendar, locale: locale, isDemoData: store.dataSource == .demo)
    }

    /// Nil when the data could not be read; Search still opens.
    func searchSummary(for query: String) async -> TransactionSearchSummary? {
        guard let store = await loadedStore() else { return nil }
        return TransactionSearchSummary(
            query: query, transactions: store.transactions, categories: store.categoryLookup,
            accountNames: store.accountNameLookup, isDemoData: store.dataSource == .demo
        )
    }
}
