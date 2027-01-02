import SwiftUI

/// The view models, built once per scene next to `AppState`, above the compact/regular switch, so a fold or unfold
/// never rebuilds or resets them. Views read them from the environment; nothing else creates one.
@MainActor
struct FeatureModels {
    let dashboard: DashboardViewModel
    let transactions: TransactionsViewModel
    let accounts: AccountsViewModel
    let tags: TagsViewModel
    let recurring: RecurringViewModel
    let search: SearchViewModel

    /// `now` and `locale` default to the device's, `calendar` to the store's, so days group where the store put them.
    /// Snapshot tests pass fixed ones so "this month", TODAY / YESTERDAY headers and month names never drift with the
    /// date, time zone or region.
    init(
        store: FinanceStore, appState: AppState, splitwise: SplitwiseController? = nil,
        now: @escaping () -> Date = { Date() }, calendar: Calendar? = nil, locale: Locale = .current
    ) {
        let calendar = calendar ?? store.calendar
        dashboard = DashboardViewModel(store: store, appState: appState, now: now, calendar: calendar, locale: locale)
        transactions = TransactionsViewModel(
            store: store, appState: appState, splitwise: splitwise, handoff: UIKitSplitwiseHandoff(),
            now: now, calendar: calendar, locale: locale
        )
        accounts = AccountsViewModel(store: store, appState: appState, now: now, calendar: calendar, locale: locale)
        tags = TagsViewModel(store: store, appState: appState, now: now, calendar: calendar, locale: locale)
        recurring = RecurringViewModel(
            store: store, defaults: RecurringViewModel.savedPreferences, calendar: calendar, now: now
        )
        search = SearchViewModel(store: store, appState: appState, now: now, calendar: calendar, locale: locale)
    }
}

extension View {
    func featureModels(_ models: FeatureModels) -> some View {
        self
            .environment(models.dashboard)
            .environment(models.transactions)
            .environment(models.accounts)
            .environment(models.tags)
            .environment(models.recurring)
            .environment(models.search)
    }
}
