import Foundation

/// Read access to finance data, plus the writes the UI makes (tags, tag groups, account settings).
/// `MockFinanceRepository` serves previews and the unconnected demo; `SwiftDataFinanceRepository` serves
/// real synced data. Views never talk to a repository directly: they go through `FinanceStore`.
protocol FinanceRepository: Sendable {
    func categories() async throws -> [Category]
    func accounts() async throws -> [Account]
    /// All transactions, or only one account's. Order is not guaranteed; callers sort/group.
    func transactions(accountID: AccountID?) async throws -> [Transaction]
    /// Daily net-worth series, ascending by date.
    func netWorthHistory() async throws -> [BalancePoint]
    /// Persists this transaction’s tag set only. An empty manual set locks the choice of “No tags”.
    func setTags(_ ids: [CategoryID], source: CategorySource, for id: TransactionID) async throws

    func setNotes(_ notes: String?, for id: TransactionID) async throws
    func setTransactionKind(_ kind: TransactionKind, for id: TransactionID) async throws
    /// Deletes locally and prevents future reimport of the same bank transaction.
    func deleteTransaction(_ id: TransactionID) async throws

    // MARK: Tags and groups (local; never from a provider)

    func groups() async throws -> [TagGroup]
    /// Creates or updates a tag by id.
    func saveTag(_ tag: Category) async throws
    /// Deletes the tag and removes it from every transaction, merchant memory and rule.
    func deleteTag(_ id: CategoryID) async throws
    /// Creates or renames a group by id.
    func saveGroup(_ group: TagGroup) async throws
    /// Deletes the group; its tags become ungrouped.
    func deleteGroup(_ id: TagGroupID) async throws
    func reorderGroups(_ ids: [TagGroupID]) async throws

    // MARK: Budgets (local; a monthly limit per tag, per tag group, and an optional overall one)

    func budgets() async throws -> [Budget]
    /// Creates the budget, or updates the one with the same id. Throws `BudgetValidationError` when invalid.
    /// Returns the stored value.
    @discardableResult func saveBudget(_ budget: Budget) async throws -> Budget
    func deleteBudget(_ id: BudgetID) async throws

    // MARK: Tagging rules

    func rules() async throws -> [CategorizationRule]
    func saveRule(_ rule: CategorizationRule, applyToExisting: Bool) async throws
    func deleteRule(_ id: String) async throws
    func reorderRules(_ ids: [String]) async throws

    // MARK: Account settings (user overrides; sync never overwrites them)

    func setAccountName(_ name: String, for id: AccountID) async throws
    func resetAccountName(for id: AccountID) async throws
    /// The user picks a type. Crossing the liability boundary re-signs the stored balance.
    func setAccountType(_ type: AccountType, for id: AccountID) async throws
    func setAccountHidden(_ hidden: Bool, for id: AccountID) async throws

    // MARK: Splitwise links (local; the expense itself lives in Splitwise)

    func splitwiseLinks() async throws -> [SplitwiseLink]
    /// Creates the link, or replaces the transaction's existing one.
    func saveSplitwiseLink(_ link: SplitwiseLink) async throws
    func deleteSplitwiseLink(for id: TransactionID) async throws
}

extension FinanceRepository {
    func transactions() async throws -> [Transaction] {
        try await transactions(accountID: nil)
    }

    // Budget defaults for repositories without budget storage (the in-memory demo repository): nothing is stored,
    // and writes are accepted and dropped like the demo's other writes. `SwiftDataFinanceRepository` overrides all three.
    func budgets() async throws -> [Budget] { [] }
    @discardableResult func saveBudget(_ budget: Budget) async throws -> Budget { budget }
    func deleteBudget(_ id: BudgetID) async throws {}

    /// Single-tag spelling of `setTags` (`nil` = no tags).
    func setCategory(_ categoryID: CategoryID?, source: CategorySource, for id: TransactionID) async throws {
        try await setTags(categoryID.map { [$0] } ?? [], source: source, for: id)
    }
}
