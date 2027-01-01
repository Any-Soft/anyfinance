import Foundation

/// `FinanceRepository` over the SwiftData store. Everything goes through the `FinanceDataStore` actor.
struct SwiftDataFinanceRepository: FinanceRepository {
    let dataStore: FinanceDataStore

    func categories() async throws -> [Category] {
        try await dataStore.categories()
    }

    func accounts() async throws -> [Account] {
        try await dataStore.accounts()
    }

    func transactions(accountID: AccountID?) async throws -> [Transaction] {
        try await dataStore.transactions(accountID: accountID)
    }

    func groups() async throws -> [TagGroup] {
        try await dataStore.groups()
    }

    func netWorthHistory() async throws -> [BalancePoint] {
        try await dataStore.netWorthHistory()
    }


    func setTags(_ ids: [CategoryID], source: CategorySource, for id: TransactionID) async throws {
        try await dataStore.setTags(ids, source: source, forTransactionKey: id.rawValue)
    }


    func setNotes(_ notes: String?, for id: TransactionID) async throws {
        try await dataStore.setNotes(notes, forTransactionKey: id.rawValue)
    }

    func setTransactionKind(_ kind: TransactionKind, for id: TransactionID) async throws {
        try await dataStore.setTransactionKind(kind, forTransactionKey: id.rawValue)
    }

    func deleteTransaction(_ id: TransactionID) async throws {
        try await dataStore.deleteTransaction(forTransactionKey: id.rawValue)
    }

    func saveTag(_ tag: Category) async throws { try await dataStore.saveTag(tag) }
    func deleteTag(_ id: CategoryID) async throws { try await dataStore.deleteTag(id) }
    func saveGroup(_ group: TagGroup) async throws { try await dataStore.saveGroup(group) }
    func deleteGroup(_ id: TagGroupID) async throws { try await dataStore.deleteGroup(id) }
    func reorderGroups(_ ids: [TagGroupID]) async throws { try await dataStore.reorderGroups(ids) }
    func budgets() async throws -> [Budget] { try await dataStore.budgets() }
    func saveBudget(_ budget: Budget) async throws -> Budget { try await dataStore.saveBudget(budget) }
    func deleteBudget(_ id: BudgetID) async throws { try await dataStore.deleteBudget(id) }
    func rules() async throws -> [CategorizationRule] { try await dataStore.rules() }
    func saveRule(_ rule: CategorizationRule, applyToExisting: Bool) async throws {
        try await dataStore.saveRule(rule, applyToExisting: applyToExisting)
    }
    func deleteRule(_ id: String) async throws { try await dataStore.deleteRule(id) }
    func reorderRules(_ ids: [String]) async throws { try await dataStore.reorderRules(ids) }

    func setAccountName(_ name: String, for id: AccountID) async throws {
        try await dataStore.setAccountName(name, forAccountKey: id.rawValue)
    }

    func resetAccountName(for id: AccountID) async throws {
        try await dataStore.resetAccountName(forAccountKey: id.rawValue)
    }

    func setAccountType(_ type: AccountType, for id: AccountID) async throws {
        try await dataStore.setAccountType(type, forAccountKey: id.rawValue)
    }

    func setAccountHidden(_ hidden: Bool, for id: AccountID) async throws {
        try await dataStore.setAccountHidden(hidden, forAccountKey: id.rawValue)
    }

    func splitwiseLinks() async throws -> [SplitwiseLink] { try await dataStore.splitwiseLinks() }
    func saveSplitwiseLink(_ link: SplitwiseLink) async throws { try await dataStore.saveSplitwiseLink(link) }
    func deleteSplitwiseLink(for id: TransactionID) async throws {
        try await dataStore.deleteSplitwiseLink(forTransactionKey: id.rawValue)
    }
}
