import Foundation
import Observation

/// Per-scene UI state: selection, navigation, filters, sheets.
///
/// WHY this exists: the root view swaps between the compact (native pager) and regular (sidebar + split view)
/// shells when `horizontalSizeClass` changes, e.g. when iPhone Duo folds or unfolds. That destroys the
/// shell's view subtree, so anything that must survive a fold (HIG: "keep the state of elements the
/// same between displays") lives here, above the switch, and both shells bind to it. The view models
/// (`Features/*/…ViewModel`) read it too and are likewise owned above the switch.
///
/// - Selected transaction: a bottom sheet at either width. Selected account / tag: a pushed detail at both widths. The same values preserve the focused pane through folding.
/// - The destination (compact page / regular sidebar row) is one value, so fold keeps the same screen.
@MainActor
@Observable
final class AppState {
    // MARK: Navigation

    /// Selected primary destination: the compact page and the regular sidebar row.
    var destination: Destination = .dashboard

    var navigationPath: [DetailRoute] = []

    /// Modal selection lives above both shells so the sheet and its origin survive a fold.
    var selectedTransactionID: TransactionID?
    private var pendingSearchTransactionID: TransactionID?
    var selectedAccountID: AccountID? {
        get { if case .account(let id) = navigationPath.last { id } else { nil } }
        set { if let newValue { openAccount(newValue) } else { popDetail() } }
    }
    var selectedTagID: CategoryID? {
        get { if case .tag(let id) = navigationPath.last { id } else { nil } }
        set { if let newValue { openTag(newValue) } else { popDetail() } }
    }

    // MARK: Per-screen state that must survive a fold

    var transactionFilter: TransactionFilter = .all {
        didSet { selectedSavedFilterID = nil }
    }
    var selectedSavedFilterID: UUID?
    var netWorthTimeframe: Timeframe = .threeMonths
    var selectedSpendingDay: Double?
    /// Dashboard, tag list and tag details share the same metric across folds.
    var spendingMetric: SpendingMetric = .net {
        didSet { selectedSpendingDay = nil }
    }
    /// Shared by Dashboard and all tag charts. Nil follows the previous calendar month.
    var spendingComparisonMonth: Date? {
        didSet { selectedSpendingDay = nil }
    }
    /// The search field's text. Filters the Transactions list live; on other screens, submitting opens global search.
    var searchText = ""
    /// Start the sidebar closed. Keep disclosure choices across navigation and folds.
    var collapsedAccountGroups = Set(AccountType.sections)
    /// Tags group disclosure state, retained when folding or leaving the page.
    var collapsedTagGroups: Set<String> = []
    /// The Dashboard "Top tags" card shows tags or groups.
    var topSpendMode: TopSpendMode = .tags
    /// Regular width only: the sidebar is tucked away and content takes the full width. Compact never reads it, so
    /// folding and unfolding returns to the same choice. Saved locally so it also survives a relaunch.
    private(set) var isSidebarHidden = false
    var sidebarToggleTitle: String { isSidebarHidden ? "Show Sidebar" : "Hide Sidebar" }

    @ObservationIgnored private let defaults: UserDefaults?
    static let sidebarHiddenKey = "regularSidebarHidden.v1"

    /// Demo, previews and tests keep everything in memory (`defaults` nil); live scenes pass `.standard`.
    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        isSidebarHidden = defaults?.bool(forKey: Self.sidebarHiddenKey) ?? false
    }

    // MARK: Presentation

    var isTransactionFilterPresented = false
    var savedFilterEditorID: UUID?
    var isSettingsPresented = false
    var isSearchPresented = false
    var isHelpPresented = false
    /// Account settings sheet (from account detail, the sidebar and the Accounts list).
    var accountSettingsID: AccountID?
    /// Tag / group editor sheets (the Tags screen, the tag detail and the compact toolbar).
    var transactionTagEditorID: TransactionID?
    var tagEditor: TagEditorTarget?
    var groupEditor: GroupEditorTarget?
    var isManagingGroups = false

    // MARK: Navigation intents

    func applySavedFilter(_ saved: SavedTransactionFilter, openTransactions: Bool = false) {
        transactionFilter = saved.filter
        selectedSavedFilterID = saved.id
        selectedSpendingDay = nil
        if openTransactions {
            select(.transactions)
            navigationPath = []
            selectedTransactionID = nil
        }
    }

    /// Explicitly changing the primary screen starts at its root. Opening a detail never changes the screen.
    func select(_ destination: Destination) {
        if self.destination != destination {
            navigationPath = []
            selectedTransactionID = nil
            pendingSearchTransactionID = nil
        }
        self.destination = destination
    }

    func openTransaction(_ id: TransactionID) {
        if isSearchPresented {
            // Present after Search has fully dismissed, never two root sheets at once.
            pendingSearchTransactionID = id
            isSearchPresented = false
        } else {
            selectedTransactionID = id
        }
    }

    /// Global search takes its starting text once, so a query handed over by Siri or Shortcuts never keeps
    /// filtering the Transactions list after the sheet closes.
    func consumeSearchText() -> String {
        let text = searchText
        searchText = ""
        return text
    }

    /// A sheet or alert owned by this state covers the page (or Search is closing to hand over to a transaction).
    /// Keyboard commands wait for it to close.
    var isPresenting: Bool {
        isTransactionFilterPresented || isSettingsPresented || isSearchPresented || isHelpPresented
            || isManagingGroups || selectedTransactionID != nil || pendingSearchTransactionID != nil
            || accountSettingsID != nil || transactionTagEditorID != nil || tagEditor != nil || groupEditor != nil
    }

    /// Closes every sheet and alert this state presents, so an App Intent can show the page it was asked for.
    /// Returns whether anything was showing: a new sheet must wait for that dismissal to finish.
    @discardableResult
    func dismissPresentations() -> Bool {
        let wasPresenting = isPresenting
        isTransactionFilterPresented = false
        savedFilterEditorID = nil
        isSettingsPresented = false
        isSearchPresented = false
        isHelpPresented = false
        isManagingGroups = false
        selectedTransactionID = nil
        pendingSearchTransactionID = nil
        accountSettingsID = nil
        transactionTagEditorID = nil
        tagEditor = nil
        groupEditor = nil
        return wasPresenting
    }

    func completeSearchDismissal() {
        guard let id = pendingSearchTransactionID else { return }
        pendingSearchTransactionID = nil
        selectedTransactionID = id
    }

    func openAccount(_ id: AccountID) {
        selectedTransactionID = nil
        push(.account(id))
    }
    func openTag(_ id: CategoryID) { push(.tag(id)) }
    func openUntaggedTransactions() { push(.untaggedTransactions) }

    private func push(_ route: DetailRoute) {
        if navigationPath.last != route { navigationPath.append(route) }
    }

    private func popDetail() {
        if !navigationPath.isEmpty { navigationPath.removeLast() }
    }

    func openAccountSettings(_ id: AccountID) {
        accountSettingsID = id
    }

    func toggleSidebar() { setSidebarHidden(!isSidebarHidden) }

    func setSidebarHidden(_ hidden: Bool) {
        guard hidden != isSidebarHidden else { return }
        isSidebarHidden = hidden
        defaults?.set(hidden, forKey: Self.sidebarHiddenKey)
    }

    func toggleAccountGroup(_ type: AccountType) {
        if collapsedAccountGroups.contains(type) {
            collapsedAccountGroups.remove(type)
        } else {
            collapsedAccountGroups.insert(type)
        }
    }

    // MARK: Binding adapters

    var destinationSelection: Destination {
        get { destination }
        set { select(newValue) }
    }

}
