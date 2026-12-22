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

    init(store: FinanceStore, appState: AppState, splitwise: SplitwiseController? = nil) {
        dashboard = DashboardViewModel(store: store, appState: appState)
        transactions = TransactionsViewModel(
            store: store, appState: appState, splitwise: splitwise, handoff: UIKitSplitwiseHandoff()
        )
        accounts = AccountsViewModel(store: store, appState: appState)
        tags = TagsViewModel(store: store, appState: appState)
        recurring = RecurringViewModel(store: store, defaults: DemoMode.isEnabled ? nil : .standard)
        search = SearchViewModel(store: store, appState: appState)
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
