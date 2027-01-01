import Foundation
import Observation

/// App-wide, observable view of finance data. Views read from here; it loads through a
/// `FinanceRepository`, so swapping mock data for SwiftData later does not touch any view.
/// Lives above the size-class switch (owned by the App), so folding never reloads or resets it.
@MainActor
@Observable
final class FinanceStore {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    /// Where the data on screen comes from. Settings reports this honestly.
    enum DataSource: Equatable {
        /// Built-in demo data (nothing connected, nothing synced).
        case demo
        /// SwiftData: whatever SimpleFIN synced (possibly empty right after connecting).
        case synced
    }

    private(set) var loadState: LoadState = .idle
    private(set) var dataSource: DataSource
    /// Invalidate derived payment patterns after imports and local edits.
    private(set) var activityRevision: UInt = 0
    private(set) var categories: [Category] = [] { didSet { activityRevision &+= 1 } }
    private(set) var groups: [TagGroup] = []
    private(set) var rules: [CategorizationRule] = []
    /// Monthly budgets (overall, per group, per tag), in `Budget.ordered` order. Measure them with `BudgetCalculator`
    /// over `transactions`, which already leaves hidden accounts out.
    private(set) var budgets: [Budget] = []
    /// Every owned account, hidden ones included. Net worth and the default lists use `accounts`.
    private(set) var allAccounts: [Account] = [] { didSet { activityRevision &+= 1 } }
    /// Keep hidden-account history in memory for edits, sync and immediate unhiding.
    private(set) var allTransactions: [Transaction] = [] { didSet { activityRevision &+= 1 } }
    private(set) var netWorthHistory: [BalancePoint] = []
    /// Transactions already added to Splitwise (one link per transaction). Kept after a Splitwise Disconnect.
    private(set) var splitwiseLinks: [TransactionID: SplitwiseLink] = [:]

    @ObservationIgnored private var repository: any FinanceRepository

    init(repository: any FinanceRepository, source: DataSource = .demo) {
        self.repository = repository
        self.dataSource = source
    }

    /// A store that is already loaded from a snapshot (no async hop). For previews and view-model tests, which use
    /// the same `MockData` the demo mode does.
    convenience init(snapshot: MockData.Snapshot, source: DataSource = .demo) {
        self.init(repository: MockFinanceRepository(), source: source)
        categories = snapshot.categories
        groups = snapshot.groups
        allAccounts = snapshot.accounts
        allTransactions = snapshot.transactions
        netWorthHistory = snapshot.netWorthHistory
        splitwiseLinks = Dictionary(snapshot.splitwiseLinks.map { ($0.transactionID, $0) }, uniquingKeysWith: { _, last in last })
        loadState = .loaded
    }

    /// Switches the backing repository (demo ⇄ synced) and reloads.
    func use(_ repository: any FinanceRepository, source: DataSource) async {
        self.repository = repository
        dataSource = source
        loadState = .idle
        await load(force: true)
    }

    // MARK: Loading

    /// Loads once; pass `force: true` to reload (e.g. after a sync).
    func load(force: Bool = false) async {
        if loadState == .loading { return }
        if loadState == .loaded, !force { return }
        loadState = .loading
        let repository = self.repository
        let source = dataSource
        do {
            async let loadedCategories = repository.categories()
            async let loadedGroups = repository.groups()
            async let loadedAccounts = repository.accounts()
            async let loadedTransactions = repository.transactions(accountID: nil)
            async let loadedHistory = repository.netWorthHistory()
            async let loadedRules = repository.rules()
            // Links are a side table: if they can't be read the rest of the data still loads.
            async let loadedLinks = (try? await repository.splitwiseLinks()) ?? []
            // Budgets are a side table too.
            async let loadedBudgets = (try? await repository.budgets()) ?? []
            let (c, g, a, t, h, r) = try await (loadedCategories, loadedGroups, loadedAccounts, loadedTransactions, loadedHistory, loadedRules)
            let links = await loadedLinks
            let loadedBudgetList = await loadedBudgets
            // The source may have been switched while loading; drop a stale result.
            guard source == dataSource else { return }
            categories = c
            groups = g
            rules = RuleEngine.ordered(r)
            budgets = Budget.ordered(loadedBudgetList)
            allAccounts = a
            allTransactions = t
            netWorthHistory = h
            splitwiseLinks = Dictionary(links.map { ($0.transactionID, $0) }, uniquingKeysWith: { _, last in last })
            loadState = .loaded
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    // MARK: Lookups

    func transaction(_ id: TransactionID) -> Transaction? {
        allTransactions.first { $0.id == id }
    }

    /// Looks through hidden accounts too: a hidden account still has a detail and settings.
    func account(_ id: AccountID) -> Account? {
        allAccounts.first { $0.id == id }
    }

    func category(_ id: CategoryID?) -> Category? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    /// Id → category / account name maps, for building rows without a linear search per row.
    var categoryLookup: [CategoryID: Category] {
        Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var accountNameLookup: [AccountID: String] {
        Dictionary(allAccounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    }

    /// One account's transactions, newest first.
    func accountTransactions(_ accountID: AccountID) -> [Transaction] {
        transactions
            .filter { $0.accountID == accountID }
            .sorted { $0.postedDate > $1.postedDate }
    }

    // MARK: Derived


    /// Accounts that count: everything not hidden.
    var accounts: [Account] { allAccounts.filter { !$0.isHidden } }

    /// The shared source for transaction lists, search and spending. Hiding never deletes imported history.
    var transactions: [Transaction] {
        let hidden = Set(allAccounts.lazy.filter(\.isHidden).map(\.id))
        guard !hidden.isEmpty else { return allTransactions }
        return allTransactions.filter { !hidden.contains($0.accountID) }
    }

    /// Hidden accounts, for the Hidden section on the Accounts screen.
    var hiddenAccounts: [Account] { allAccounts.filter(\.isHidden) }

    var accountGroups: [AccountGroup] { AccountGroup.group(accounts) }

    /// Sum of signed balances (liabilities are negative). Hidden accounts are not counted.
    var netWorth: Decimal {
        accounts.reduce(Decimal.zero) { $0 + $1.balance }
    }

    func group(_ id: TagGroupID?) -> TagGroup? {
        guard let id else { return nil }
        return groups.first { $0.id == id }
    }

    // MARK: Splitwise links

    func splitwiseLink(for id: TransactionID) -> SplitwiseLink? { splitwiseLinks[id] }

    /// Transactions with a Splitwise link: rows draw the marker for these.
    var splitwiseLinkedIDs: Set<TransactionID> { Set(splitwiseLinks.keys) }

    /// Records (or replaces) the link, then persists it. Demo data ignores the write, like the other edits.
    func setSplitwiseLink(_ link: SplitwiseLink) {
        splitwiseLinks[link.transactionID] = link
        let repository = self.repository
        Task { try? await repository.saveSplitwiseLink(link) }
    }

    func clearSplitwiseLink(for id: TransactionID) {
        splitwiseLinks[id] = nil
        let repository = self.repository
        Task { try? await repository.deleteSplitwiseLink(for: id) }
    }

    // MARK: Mutations

    /// Publish only after the deletion and sync marker have saved successfully.
    func deleteTransaction(_ id: TransactionID) async throws {
        let source = dataSource
        try await repository.deleteTransaction(id)
        guard source == dataSource else { return }
        allTransactions.removeAll { $0.id == id }
        splitwiseLinks[id] = nil
    }

    /// Updates the list immediately, then persists through the repository (demo data ignores the write).

    /// A manual edit affects exactly this transaction. Reusable behavior belongs in an explicit rule.
    /// Persist first; a failed save leaves both the original note and the editor draft intact.
    func setNotes(_ text: String, for id: TransactionID) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let notes = trimmed.isEmpty ? nil : trimmed
        let source = dataSource
        try await repository.setNotes(notes, for: id)
        guard source == dataSource, let index = allTransactions.firstIndex(where: { $0.id == id }) else { return }
        allTransactions[index].notes = notes
    }

    /// Persist before publishing. Changing type never changes the signed amount or tag assignments.
    func setTransactionKind(_ kind: TransactionKind, for id: TransactionID) async throws {
        let source = dataSource
        try await repository.setTransactionKind(kind, for: id)
        guard source == dataSource, let index = allTransactions.firstIndex(where: { $0.id == id }) else { return }
        allTransactions[index].setKind(kind)
    }

    func setTags(_ ids: [CategoryID], for id: TransactionID) {
        guard let index = allTransactions.firstIndex(where: { $0.id == id }) else { return }
        allTransactions[index].setManualTags(ids)
        let repository = self.repository
        let unique = Transaction.unique(ids)
        Task { try? await repository.setTags(unique, source: .manual, for: id) }
    }

    /// Single-tag spelling (`nil` = No tags).
    func setCategory(_ categoryID: CategoryID?, for id: TransactionID) {
        setTags(categoryID.map { [$0] } ?? [], for: id)
    }


    // MARK: Tags and groups

    /// Creates a tag (a tag with the same name, ignoring case, is returned instead of duplicated). The default color
    /// cycles through the palette; the user can edit it on the Tags screen.
    @discardableResult
    func createTag(name: String, emoji: String? = nil, color: TagColor? = nil, groupID: TagGroupID? = nil, includesInSpending: Bool = true) -> Category? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let existing = categories.first(where: { $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame }) {
            return existing
        }
        let palette = TagColor.allCases
        let tag = Category(
            id: CategoryID("CAT-\(UUID().uuidString)"), name: trimmed,
            color: color ?? palette[categories.count % palette.count], emoji: emoji, groupID: groupID,
            includesInSpending: includesInSpending
        )
        categories.append(tag)
        let repository = self.repository
        Task { try? await repository.saveTag(tag) }
        return tag
    }

    func updateTag(_ tag: Category) {
        guard let index = categories.firstIndex(where: { $0.id == tag.id }) else { return }
        let trimmed = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = tag
        updated.name = trimmed.isEmpty ? categories[index].name : trimmed
        categories[index] = updated
        let repository = self.repository
        Task { try? await repository.saveTag(updated) }
    }

    /// Removes the tag from the list and from every transaction (an emptied set is unlocked: the user did not choose
    /// "No tags"). The store does the same to merchant memory and rules.
    func deleteTag(_ id: CategoryID) {
        categories.removeAll { $0.id == id }
        for index in rules.indices { rules[index].categoryIDs.removeAll { $0 == id.rawValue } }
        rules.removeAll { !$0.hasAction }
        budgets.removeAll { $0.target == .tag(id) }
        for index in allTransactions.indices where allTransactions[index].tags.contains(where: { $0.tagID == id }) {
            allTransactions[index].tags.removeAll { $0.tagID == id }
            if allTransactions[index].tags.isEmpty { allTransactions[index].tagsAreUserSet = false }
        }
        let repository = self.repository
        Task { try? await repository.deleteTag(id) }
    }

    @discardableResult
    func createGroup(name: String) -> TagGroup? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let group = TagGroup(
            id: TagGroupID("GRP-\(UUID().uuidString)"), name: trimmed, sortOrder: (groups.map(\.sortOrder).max() ?? -1) + 1
        )
        groups.append(group)
        let repository = self.repository
        Task { try? await repository.saveGroup(group) }
        return group
    }

    func renameGroup(_ id: TagGroupID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].name = trimmed
        let group = groups[index]
        let repository = self.repository
        Task { try? await repository.saveGroup(group) }
    }

    /// Deleting a group never deletes its tags: they become ungrouped.
    func deleteGroup(_ id: TagGroupID) {
        groups.removeAll { $0.id == id }
        budgets.removeAll { $0.target == .group(id) }
        for index in categories.indices where categories[index].groupID == id { categories[index].groupID = nil }
        let repository = self.repository
        Task { try? await repository.deleteGroup(id) }
    }

    // MARK: Rules (persist before publishing, so write failures never look successful)

    func saveRule(_ rule: CategorizationRule, applyToExisting: Bool) async throws {
        var rule = try rule.validated(knownTags: Set(categories.map(\.id)))
        let source = dataSource
        try await repository.saveRule(rule, applyToExisting: applyToExisting)
        guard source == dataSource else { return }
        // An edit never changes priority, including when another scene reordered its stale draft.
        rule.priority = rules.first { $0.id == rule.id }?.priority
        rules = RuleEngine.ordered(rules.filter { $0.id != rule.id } + [rule])
        if applyToExisting {
            for index in allTransactions.indices {
                guard let actions = RuleEngine.applicableActions(of: rule, to: allTransactions[index], rules: rules) else { continue }
                if let kind = actions.kind { allTransactions[index].setKind(kind, rule: rule) }
                if !actions.categoryIDs.isEmpty {
                    allTransactions[index].setAutomaticTags(actions.tagIDs, source: .rule, rule: rule)
                }
            }
        }
    }

    func deleteRule(_ id: String) async throws {
        let source = dataSource
        try await repository.deleteRule(id)
        guard source == dataSource else { return }
        rules.removeAll { $0.id == id }
    }

    func reorderRules(_ ids: [String]) async throws {
        guard RuleEngine.reordered(rules, ids: ids) != nil else { throw RuleValidationError.changedRules }
        let source = dataSource
        try await repository.reorderRules(ids)
        guard source == dataSource else { return }
        if let ordered = RuleEngine.reordered(rules, ids: ids) {
            rules = ordered
        } else {
            rules = RuleEngine.ordered(try await repository.rules())
        }
    }

    // MARK: Budgets (persist before publishing, like rules)

    /// Creates or updates a budget by id. Validation runs here and again in the data store; a failed save leaves
    /// the published budgets unchanged.
    func saveBudget(_ budget: Budget) async throws {
        try budget.validate(existing: budgets, tagIDs: Set(categories.map(\.id)), groupIDs: Set(groups.map(\.id)))
        let source = dataSource
        let saved = try await repository.saveBudget(budget)
        guard source == dataSource else { return }
        budgets = Budget.ordered(budgets.filter { $0.id != saved.id } + [saved])
    }

    func deleteBudget(_ id: BudgetID) async throws {
        let source = dataSource
        try await repository.deleteBudget(id)
        guard source == dataSource else { return }
        budgets.removeAll { $0.id == id }
    }

    /// New display order for groups (ids listed first, in order).
    func reorderGroups(_ ids: [TagGroupID]) {
        let position = Dictionary(ids.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let ordered = groups.sorted { (position[$0.id] ?? Int.max, $0.sortOrder) < (position[$1.id] ?? Int.max, $1.sortOrder) }
        groups = ordered.enumerated().map { index, group in
            var group = group
            group.sortOrder = index
            return group
        }
        let repository = self.repository
        Task { try? await repository.reorderGroups(ids) }
    }

    // MARK: Account settings

    /// Sets a display name; blank means "back to the provider's name". Updates the list now, then persists.
    func setAccountName(_ name: String, for id: AccountID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return resetAccountName(for: id) }
        guard let index = allAccounts.firstIndex(where: { $0.id == id }) else { return }
        if allAccounts[index].providerName.isEmpty { allAccounts[index].providerName = allAccounts[index].name }
        allAccounts[index].name = trimmed
        allAccounts[index].nameIsUserSet = trimmed != allAccounts[index].providerName
        let repository = self.repository
        Task { try? await repository.setAccountName(trimmed, for: id) }
    }

    func resetAccountName(for id: AccountID) {
        guard let index = allAccounts.firstIndex(where: { $0.id == id }) else { return }
        allAccounts[index].nameIsUserSet = false
        if !allAccounts[index].providerName.isEmpty { allAccounts[index].name = allAccounts[index].providerName }
        let repository = self.repository
        Task { try? await repository.resetAccountName(for: id) }
    }

    /// The user picks a type: regroups at once and, across the liability boundary, re-signs the balance so net worth
    /// follows. The history series is reloaded afterwards (the store re-signs this account's snapshots too).
    func setAccountType(_ type: AccountType, for id: AccountID) {
        guard let index = allAccounts.firstIndex(where: { $0.id == id }) else { return }
        let old = allAccounts[index].type
        allAccounts[index].balance = AccountSign.rebalanced(allAccounts[index].balance, from: old, to: type)
        allAccounts[index].type = type
        allAccounts[index].typeIsUserSet = true
        let repository = self.repository
        Task {
            try? await repository.setAccountType(type, for: id)
            await reloadNetWorthHistory()
        }
    }

    /// Hides or unhides an account and its transactions across lists and totals; nothing is deleted.
    func setAccountHidden(_ hidden: Bool, for id: AccountID) {
        guard let index = allAccounts.firstIndex(where: { $0.id == id }) else { return }
        allAccounts[index].isHidden = hidden
        let repository = self.repository
        Task {
            try? await repository.setAccountHidden(hidden, for: id)
            await reloadNetWorthHistory()
        }
    }

    private func reloadNetWorthHistory() async {
        let source = dataSource
        if let history = try? await repository.netWorthHistory(), source == dataSource {
            netWorthHistory = history
        }
    }
}
