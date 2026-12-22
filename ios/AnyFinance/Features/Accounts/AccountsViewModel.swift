import Foundation
import Observation

/// One "Credit cards" / "Depository" / ... group.
struct AccountGroupModel: Identifiable, Hashable, Sendable {
    let type: AccountType
    let title: String
    let total: Decimal
    let rows: [AccountRowModel]

    var id: AccountType { type }
}

/// Account detail, ready to render.
struct AccountDetailModel: Identifiable, Hashable, Sendable {
    let id: AccountID
    let name: String
    /// The provider's name, shown small under a custom name; nil when it is the same.
    let originalName: String?
    let subtitle: String
    /// Hidden from net worth (still listed under Hidden on the Accounts screen).
    let isHidden: Bool
    let balance: Decimal
    let currencyCode: String
    /// "Updated 2 hours ago".
    let updatedText: String
    let available: Decimal?
    let creditLimit: Decimal?
    /// 0...n for credit cards with a limit.
    let utilization: Double?
    let utilizationText: String?
    let typeTitle: String
    let recent: [TransactionSection]
}

/// One option in the account type picker.
struct AccountTypeChoice: Identifiable, Hashable, Sendable {
    let type: AccountType
    let title: String
    let isSelected: Bool

    var id: AccountType { type }
}

/// The account settings sheet, ready to render.
struct AccountSettingsModel: Identifiable, Hashable, Sendable {
    let id: AccountID
    /// The name to edit (the display name).
    let name: String
    /// The provider's own name, shown small under the field when a custom name is set.
    let originalName: String?
    /// "Reset to original" is offered.
    let canResetName: Bool
    let type: AccountType
    let typeChoices: [AccountTypeChoice]
    let isHidden: Bool
    /// One line under the type picker when changing it would re-sign the balance; nil otherwise.
    let typeFootnote: String
    let subtitle: String
}

/// Accounts: net worth for the overview, accounts grouped by type, and one account's detail. The regular sidebar's
/// "MY ACCOUNTS" uses the same groups.
@MainActor
@Observable
final class AccountsViewModel {
    static let recentLimit = 10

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

    var isLoading: Bool { store.loadState == .loading && store.allAccounts.isEmpty }
    /// No accounts at all (hidden ones count: they are still listed).
    var isEmpty: Bool { store.allAccounts.isEmpty }

    // MARK: Net worth

    var timeframe: Timeframe {
        get { appState.netWorthTimeframe }
        set { appState.netWorthTimeframe = newValue }
    }

    var netWorth: NetWorthSummary {
        NetWorthSummary(value: store.netWorth, history: store.netWorthHistory, timeframe: timeframe, calendar: calendar)
    }

    // MARK: Groups

    var groups: [AccountGroupModel] {
        store.accountGroups.map { group in
            AccountGroupModel(
                type: group.type, title: group.type.groupTitle, total: group.total,
                rows: group.accounts.map(AccountRowModel.init)
            )
        }
    }

    /// Hidden accounts, for the Hidden section at the bottom of the Accounts screen.
    var hiddenRows: [AccountRowModel] { store.hiddenAccounts.map(AccountRowModel.init) }

    func isCollapsed(_ type: AccountType) -> Bool { appState.collapsedAccountGroups.contains(type) }
    func toggleGroup(_ type: AccountType) { appState.toggleAccountGroup(type) }
    func open(_ id: AccountID) { appState.openAccount(id) }

    // MARK: Detail

    func detail(for id: AccountID) -> AccountDetailModel? {
        guard let account = store.account(id) else { return nil }
        let utilization = account.utilization
        let sectioner = TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale))
        return AccountDetailModel(
            id: account.id,
            name: account.name,
            originalName: account.originalName,
            subtitle: AccountRowModel(account).subtitle,
            isHidden: account.isHidden,
            balance: account.balance,
            currencyCode: account.currencyCode,
            updatedText: "Updated \(account.balanceDate.formatted(.relative(presentation: .named)))",
            available: account.availableBalance,
            creditLimit: account.creditLimit,
            utilization: utilization,
            utilizationText: utilization.map { $0.formatted(.percent.precision(.fractionLength(0))) },
            typeTitle: account.type.singularTitle,
            recent: sectioner.sections(
                from: store.accountTransactions(account.id),
                categories: store.categoryLookup, accountNames: store.accountNameLookup,
                showsAccount: false, limit: Self.recentLimit, splitwiseLinked: store.splitwiseLinkedIDs
            )
        )
    }

    // MARK: Account settings

    func settings(for id: AccountID) -> AccountSettingsModel? {
        guard let account = store.account(id) else { return nil }
        // The picker offers the six types; a generic Depository account shows as its own option until the user picks.
        var types = AccountType.pickerCases
        if !types.contains(account.type) { types.insert(account.type, at: 0) }
        return AccountSettingsModel(
            id: account.id,
            name: account.name,
            originalName: account.originalName,
            canResetName: account.nameIsUserSet,
            type: account.type,
            typeChoices: types.map { AccountTypeChoice(type: $0, title: $0.singularTitle, isSelected: $0 == account.type) },
            isHidden: account.isHidden,
            typeFootnote: "Credit cards and loans count as money you owe. Changing the type adjusts how the balance is displayed.",
            subtitle: AccountRowModel(account).subtitle
        )
    }

    /// Commits a typed name. Blank (or the provider's own name) is the same as "Reset to original".
    func rename(_ name: String, for id: AccountID) { store.setAccountName(name, for: id) }
    func resetName(for id: AccountID) { store.resetAccountName(for: id) }
    func setType(_ type: AccountType, for id: AccountID) {
        guard store.account(id)?.type != type else { return }
        store.setAccountType(type, for: id)
    }
    func setHidden(_ hidden: Bool, for id: AccountID) { store.setAccountHidden(hidden, for: id) }

    func openSettings(_ id: AccountID) { appState.openAccountSettings(id) }
}
