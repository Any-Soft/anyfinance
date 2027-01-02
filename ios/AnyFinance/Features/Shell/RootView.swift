import SwiftUI

/// Owns the per-scene `AppState` and the view models (built once, above the size-class switch), then hands off to
/// the adaptive shell.
struct RootView: View {
    @State private var appState: AppState
    @State private var models: FeatureModels
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ConnectionController.self) private var connection
    @Environment(SyncController.self) private var sync
    @Environment(FinanceStore.self) private var store
    @Environment(PlaidController.self) private var plaid
    @Environment(CategorizationController.self) private var categorization
    @Environment(WalletController.self) private var wallet
    /// Siri and Shortcuts. Absent in previews and snapshot tests.
    @Environment(AppIntentServices.self) private var intents: AppIntentServices?
    /// Demo routing and the debug start page run first; a route from an App Intent is applied after them.
    @State private var didRouteLaunch = false

    /// Runs before anything else (demo mode seeds its fake Plaid state here).
    var prepare: (@MainActor () async -> Void)?

    /// The trailing parameters exist for snapshot tests and default to the live behavior: `appState` lets a test own
    /// an in-memory state (destination, hidden sidebar) instead of the one saved in `UserDefaults`, and
    /// `now` / `calendar` / `locale` pin every view model to a fixed clock.
    init(
        store: FinanceStore, splitwise: SplitwiseController? = nil, prepare: (@MainActor () async -> Void)? = nil,
        appState: AppState? = nil,
        now: @escaping () -> Date = { Date() }, calendar: Calendar? = nil, locale: Locale = .current
    ) {
        // Demo mode stays in memory, like the other local preferences.
        let state = appState ?? AppState(defaults: DemoMode.isEnabled ? nil : .standard)
        _appState = State(initialValue: state)
        _models = State(initialValue: FeatureModels(
            store: store, appState: state, splitwise: splitwise, now: now, calendar: calendar, locale: locale
        ))
        self.prepare = prepare
    }

    var body: some View {
        AdaptiveShell()
            .environment(appState)
            .featureModels(models)
            // Menu-bar commands and keyboard shortcuts act on this scene while it is focused.
            .keyboardCommandScene(appState: appState, recurring: models.recurring, sync: sync)
            // System controls (links, toolbar buttons) stay monochrome.
            .tint(AFColor.inkPrimary)
            .background(AFColor.bgCanvas)
            // Launch: pick the data source and load it, then sync if connected (the sync service itself
            // skips when not connected, rate-limited, or recently synced). Stable identity across fold/unfold.
            .task {
                intents?.attach(recurring: models.recurring)
                await connection.bootstrap()
                await prepare?()
                await plaid.load()
                if DemoMode.isEnabled {
                    // Demo: fictional data only. No sync, no network.
                    DemoMode.route(appState, store: store)
                    finishLaunchRouting()
                    return
                }
                #if DEBUG
                // A device test can open a page once without changing data sources or the next launch.
                if let page = ProcessInfo.processInfo.environment["ANYFINANCE_START_PAGE"],
                   let destination = Destination(rawValue: page), Destination.pages.contains(destination) {
                    appState.select(destination)
                }
                #endif
                finishLaunchRouting()
                await wallet.load()
                // Finish only queued new imports; migrated historical rows are never automatically backfilled.
                if store.dataSource == .synced { Task { await categorization.afterSync() } }
                await sync.requestSync(trigger: .launch)
                if connection.hasAnyConnection { BackgroundRefresh.schedule() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background, connection.hasAnyConnection { BackgroundRefresh.schedule() }
                if phase == .active, !DemoMode.isEnabled {
                    Task {
                        await wallet.load()
                        await sync.requestSync(trigger: .launch)
                    }
                }
            }
            .onChange(of: intents?.router.requestCount) { _, _ in applyIntentRoute(launchRouted: didRouteLaunch) }
    }

    private func finishLaunchRouting() {
        didRouteLaunch = true
        applyIntentRoute(launchRouted: true)
    }

    /// Follows a route from Siri or Shortcuts through `AppState`, so both shells show it. The decisions are in
    /// `AppIntentRoute` and `AppIntentRouter`; this only applies them.
    private func applyIntentRoute(launchRouted: Bool) {
        guard let route = intents?.router.take(afterLaunchRouting: launchRouted) else { return }
        let closedRecurringSheet = models.recurring.dismissPresentations()
        let closedSheet = route.prepare(appState)
        guard route.presentsSearch else { return }
        Task {
            // Never two root sheets at once: let the one that was showing finish dismissing.
            if closedSheet || closedRecurringSheet { try? await Task.sleep(for: AppIntentRoute.sheetHandoff) }
            route.present(appState)
        }
    }
}

/// Switches chrome on `horizontalSizeClass` and nothing else: not device name, idiom, orientation,
/// hinge angle, or screen size (docs/iphone-duo-notes.md §3).
///
/// - compact (outer display, narrowed Split View): native pager, fixed headings and bottom-toolbar Search/Settings.
/// - regular (inner display, iPad): appearance-adaptive sidebar + one content column with pushed details.
///
/// Sheets hang off this view, outside the switch, so an open sheet survives a fold.
struct AdaptiveShell: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppState.self) private var appState
    @Environment(FinanceStore.self) private var store
    @Environment(RecurringViewModel.self) private var recurring
    @Environment(TagsViewModel.self) private var tags
    @Environment(TransactionsViewModel.self) private var transactions
    @Environment(SavedFilterStore.self) private var savedFilters

    var body: some View {
        @Bindable var appState = appState
        @Bindable var recurring = recurring
        // Debug/demo only: `-ForcedSizeClass` overrides the environment so every
        // child (Dashboard's layout, NavigationSplitView) sees the same class the
        // shell switched on. Nil in release builds.
        let resolved = DemoMode.forcedSizeClass ?? horizontalSizeClass
        Group {
            if resolved == .regular {
                RegularShell()
            } else {
                CompactShell()
            }
        }
        .environment(\.horizontalSizeClass, resolved)
        .sheet(isPresented: $appState.isTransactionFilterPresented, onDismiss: { appState.savedFilterEditorID = nil }) {
            TransactionFilterSheet(filter: appState.transactionFilter,
                                   savedFilter: filterEditorPreset, calendar: store.calendar)
        }
        .sheet(isPresented: $appState.isSearchPresented, onDismiss: appState.completeSearchDismissal) { GlobalSearchSheet() }
        .sheet(item: $recurring.selectedPayment) { RecurringPaymentSheet(payment: $0) }
        .sheet(item: $recurring.suggestedEditor) { PaymentScheduleEditor(series: $0) }
        .sheet(isPresented: $recurring.showSuggestions) { RecurringSuggestions() }
        .sheet(item: $appState.selectedTransactionID) { TransactionDetailSheet(id: $0) }
        .sheet(isPresented: $appState.isSettingsPresented) { SettingsSheet() }
        .sheet(item: $appState.accountSettingsID) { AccountSettingsView(id: $0) }
        .sheet(item: $appState.transactionTagEditorID) { id in
            TagPickerSheet(id: id, picker: transactions.tagPicker(for: id))
        }
        .sheet(item: $appState.tagEditor) { TagEditorSheet(target: $0) }
        .sheet(isPresented: $appState.isManagingGroups) { ManageGroupsSheet() }
        .groupNameAlert(
            title: appState.groupEditor == .new ? "New group" : "Rename group",
            isPresented: Binding(get: { appState.groupEditor != nil }, set: { if !$0 { appState.groupEditor = nil } }),
            initialName: renameInitialName
        ) { name in
            if let target = appState.groupEditor { tags.saveGroup(name: name, as: target) }
        }
    }

    private var renameInitialName: String {
        if case .rename(let id) = appState.groupEditor { tags.groupName(id) } else { "" }
    }

    private var filterEditorPreset: SavedTransactionFilter? {
        if let id = appState.savedFilterEditorID { return savedFilters.filter(id: id) }
        guard let saved = savedFilters.filter(id: appState.selectedSavedFilterID),
              saved.filter == appState.transactionFilter else { return nil }
        return saved
    }
}

#Preview("Root, compact") {
    let environment = AppEnvironment.preview()
    RootView(store: environment.store, splitwise: environment.splitwise)
        .appEnvironment(environment)
        .environment(\.horizontalSizeClass, .compact)
}

#Preview("Root, regular") {
    let environment = AppEnvironment.preview()
    RootView(store: environment.store, splitwise: environment.splitwise)
        .appEnvironment(environment)
        .environment(\.horizontalSizeClass, .regular)
}
