import Foundation

/// In-memory repository backed by `MockData`. Used for milestone 1 screens and tests.
struct MockFinanceRepository: FinanceRepository {
    let now: Date
    /// Day arithmetic for the generated dates. Tests pin it with `now` so the data never depends on the machine's
    /// time zone.
    let calendar: Calendar
    /// Off except in the comparison-month UI test (`-DemoOlderTransaction`).
    let includesOlderTransaction: Bool

    init(now: Date = .now, calendar: Calendar = .current, includesOlderTransaction: Bool = false) {
        self.now = now
        self.calendar = calendar
        self.includesOlderTransaction = includesOlderTransaction
    }

    private var snapshot: MockData.Snapshot {
        MockData.snapshot(now: now, calendar: calendar, includesOlderTransaction: includesOlderTransaction)
    }

    func categories() async throws -> [Category] {
        snapshot.categories
    }

    func accounts() async throws -> [Account] {
        snapshot.accounts
    }

    func transactions(accountID: AccountID?) async throws -> [Transaction] {
        let all = snapshot.transactions
        guard let accountID else { return all }
        return all.filter { $0.accountID == accountID }
    }

    func groups() async throws -> [TagGroup] {
        snapshot.groups
    }

    func netWorthHistory() async throws -> [BalancePoint] {
        snapshot.netWorthHistory
    }

    /// Demo data is read-only; `FinanceStore` keeps every in-memory change for the session.
    func setTags(_ ids: [CategoryID], source: CategorySource, for id: TransactionID) async throws {}
    func setNotes(_ notes: String?, for id: TransactionID) async throws {}
    func setTransactionKind(_ kind: TransactionKind, for id: TransactionID) async throws {}
    func deleteTransaction(_ id: TransactionID) async throws {}
    func saveTag(_ tag: Category) async throws {}
    func deleteTag(_ id: CategoryID) async throws {}
    func saveGroup(_ group: TagGroup) async throws {}
    func deleteGroup(_ id: TagGroupID) async throws {}
    func reorderGroups(_ ids: [TagGroupID]) async throws {}
    func rules() async throws -> [CategorizationRule] { [] }
    func saveRule(_ rule: CategorizationRule, applyToExisting: Bool) async throws {}
    func deleteRule(_ id: String) async throws {}
    func reorderRules(_ ids: [String]) async throws {}
    func setAccountName(_ name: String, for id: AccountID) async throws {}
    func resetAccountName(for id: AccountID) async throws {}
    func setAccountType(_ type: AccountType, for id: AccountID) async throws {}
    func setAccountHidden(_ hidden: Bool, for id: AccountID) async throws {}

    func splitwiseLinks() async throws -> [SplitwiseLink] {
        snapshot.splitwiseLinks
    }
    func saveSplitwiseLink(_ link: SplitwiseLink) async throws {}
    func deleteSplitwiseLink(for id: TransactionID) async throws {}
}
