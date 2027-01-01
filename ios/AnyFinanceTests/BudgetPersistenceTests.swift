import Foundation
import SwiftData
import Testing
@testable import AnyFinance

// Budgets, part 1 on disk: create / update / delete / reload, validation, the additive schema change, what tag and
// group deletion and the data resets do to budgets, and the repository + `FinanceStore` path. In-memory SwiftData
// (a temporary file where a real reopen matters); nothing touches the network or the Keychain.

private struct BudgetHarness {
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    static let dining = MockData.categoryID("dining")
    static let groceries = MockData.categoryID("groceries")
    static let food = TagGroupID("food")

    let container: ModelContainer
    let store: FinanceDataStore

    /// Seeds the default tags and one group ("food") holding Dining.
    init() async throws {
        container = try AppSchema.makeContainer(inMemory: true)
        store = FinanceDataStore(modelContainer: container)
        try await store.seedCategoriesIfNeeded()
        try await store.saveGroup(TagGroup(id: Self.food, name: "Food & drink"))
        try await store.setTagGroup(Self.food, forTag: Self.dining)
    }

    static func budget(_ id: BudgetID, _ target: BudgetTarget, _ amount: Decimal, rollsOver: Bool = false) -> Budget {
        Budget(id: id, target: target, amount: amount, rollsOver: rollsOver, createdAt: t0)
    }

    func recordCount() throws -> Int {
        try ModelContext(container).fetchCount(FetchDescriptor<BudgetRecord>())
    }
}

private typealias H = BudgetHarness

@Suite("Budget persistence")
struct BudgetPersistenceTests {
    @Test func theSchemaIncludesBudgets() {
        #expect(AppSchema.models.contains { ObjectIdentifier($0) == ObjectIdentifier(BudgetRecord.self) })
    }

    @Test func aNewStoreHasNoBudgets() async throws {
        let h = try await H()
        #expect(try await h.store.budgets().isEmpty)
    }

    @Test func createdBudgetsAreFetchedAndSurviveANewActorOnTheSameContainer() async throws {
        let h = try await H()
        let overall = H.budget("overall", .overall, 2_000)
        let group = H.budget("food", .group(H.food), 600)
        let tag = H.budget("dining", .tag(H.dining), Decimal(string: "250.50") ?? 0)
        for budget in [tag, overall, group] { try await h.store.saveBudget(budget, at: H.t0) }

        let loaded = try await h.store.budgets()
        #expect(loaded == [overall, group, tag])                 // overall, then groups, then tags
        #expect(loaded.allSatisfy { !$0.rollsOver })             // rollover is off by default
        #expect(loaded.last?.amount == Decimal(string: "250.50"))

        let reopened = FinanceDataStore(modelContainer: h.container)
        #expect(try await reopened.budgets() == [overall, group, tag])
        #expect(try h.recordCount() == 3)
    }

    @Test func budgetsSurviveClosingAndReopeningTheStoreFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AnyFinance-budget-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("budgets.store")
        let schema = Schema(AppSchema.models)
        let saved = H.budget("dining", .tag(H.dining), 120, rollsOver: true)

        func write() async throws {
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let store = FinanceDataStore(modelContainer: container)
            try await store.seedCategoriesIfNeeded()
            try await store.saveBudget(saved, at: H.t0)
            try await store.saveBudget(H.budget("overall", .overall, 900), at: H.t0)
        }
        try await write()

        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let budgets = try await FinanceDataStore(modelContainer: container).budgets()
        #expect(budgets.map(\.id) == ["overall", "dining"])
        #expect(budgets.last == saved)
        #expect(budgets.last?.rollsOver == true)
    }

    @Test func savingAnExistingIDUpdatesInPlaceAndKeepsTheCreationDate() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)

        var edited = H.budget("dining", .tag(H.dining), 175, rollsOver: true)
        edited.createdAt = H.t0 + 999                           // an edit can not move the creation date
        let later = H.t0 + 86_400
        let stored = try await h.store.saveBudget(edited, at: later)
        #expect(stored.amount == 175)
        #expect(stored.rollsOver)
        #expect(stored.createdAt == H.t0)
        #expect(stored.updatedAt == later)

        let budgets = try await h.store.budgets()
        #expect(budgets == [stored])
        #expect(try h.recordCount() == 1)
    }

    @Test func aBudgetCanMoveToAFreeTargetButNotOntoATakenOne() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("a", .tag(H.dining), 100), at: H.t0)
        try await h.store.saveBudget(H.budget("b", .tag(H.groceries), 300), at: H.t0)

        try await h.store.saveBudget(H.budget("a", .group(H.food), 100), at: H.t0)
        #expect(try await h.store.budgets().map(\.target) == [.group(H.food), .tag(H.groceries)])

        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await h.store.saveBudget(H.budget("a", .tag(H.groceries), 100), at: H.t0)
        }
        #expect(try await h.store.budgets().map(\.target) == [.group(H.food), .tag(H.groceries)])
    }

    @Test func deletingRemovesOnlyThatBudgetAndAMissingIDIsNotAnError() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)

        try await h.store.deleteBudget("dining")
        #expect(try await h.store.budgets().map(\.id) == ["overall"])
        try await h.store.deleteBudget("dining")
        try await h.store.deleteBudget("never-existed")
        #expect(try await h.store.budgets().map(\.id) == ["overall"])

        // The target is free again.
        try await h.store.saveBudget(H.budget("dining-2", .tag(H.dining), 80), at: H.t0)
        #expect(try await FinanceDataStore(modelContainer: h.container).budgets().map(\.id) == ["overall", "dining-2"])
        // Deleting a budget never touches the tag.
        #expect(try await h.store.categories().contains { $0.id == H.dining })
    }

    @Test func invalidBudgetsAreRejectedAndNothingIsWritten() async throws {
        let h = try await H()
        await #expect(throws: BudgetValidationError.invalidAmount) {
            try await h.store.saveBudget(H.budget("a", .overall, 0))
        }
        await #expect(throws: BudgetValidationError.invalidAmount) {
            try await h.store.saveBudget(H.budget("a", .tag(H.dining), -20))
        }
        await #expect(throws: BudgetValidationError.amountTooLarge) {
            try await h.store.saveBudget(H.budget("a", .overall, Budget.maximumAmount + 1))
        }
        await #expect(throws: BudgetValidationError.missingTag) {
            try await h.store.saveBudget(H.budget("a", .tag("no-such-tag"), 10))
        }
        await #expect(throws: BudgetValidationError.missingGroup) {
            try await h.store.saveBudget(H.budget("a", .group("no-such-group"), 10))
        }
        await #expect(throws: BudgetValidationError.emptyID) {
            try await h.store.saveBudget(H.budget("", .overall, 10))
        }
        #expect(try await h.store.budgets().isEmpty)
        #expect(try h.recordCount() == 0)
    }

    @Test func thereIsOneBudgetPerTargetIncludingOneOverall() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)
        try await h.store.saveBudget(H.budget("food", .group(H.food), 400), at: H.t0)

        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await h.store.saveBudget(H.budget("overall-2", .overall, 5))
        }
        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await h.store.saveBudget(H.budget("dining-2", .tag(H.dining), 5))
        }
        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await h.store.saveBudget(H.budget("food-2", .group(H.food), 5))
        }
        let budgets = try await h.store.budgets()
        #expect(budgets.map(\.id) == ["overall", "food", "dining"])
        #expect(budgets.map(\.amount) == [1_000, 400, 100])      // the originals are untouched
    }

    @Test func anInvalidUpdateLeavesTheStoredBudgetAlone() async throws {
        let h = try await H()
        let original = try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)
        await #expect(throws: BudgetValidationError.invalidAmount) {
            try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 0))
        }
        await #expect(throws: BudgetValidationError.missingTag) {
            try await h.store.saveBudget(H.budget("dining", .tag("gone"), 100))
        }
        #expect(try await h.store.budgets() == [original])
    }

    @Test func aRowWithAnUnknownTargetIsSkippedAndLeftInPlace() async throws {
        let h = try await H()
        let context = ModelContext(h.container)
        context.insert(BudgetRecord(id: "future", targetKey: "account:A1", amount: 10, rollsOver: false,
                                    createdAt: H.t0, updatedAt: H.t0))
        try context.save()
        try await h.store.saveBudget(H.budget("overall", .overall, 50), at: H.t0)
        #expect(try await h.store.budgets().map(\.id) == ["overall"])
        #expect(try h.recordCount() == 2)
    }
}

@Suite("Budgets when tags, groups and imports are removed")
struct BudgetLifecycleTests {
    @Test func deletingATagDeletesItsBudgetAndKeepsTheOthers() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)
        try await h.store.saveBudget(H.budget("food", .group(H.food), 400), at: H.t0)
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)
        try await h.store.saveBudget(H.budget("groceries", .tag(H.groceries), 300), at: H.t0)

        try await h.store.deleteTag(H.dining)
        #expect(try await h.store.budgets().map(\.id) == ["overall", "food", "groceries"])
        #expect(try await FinanceDataStore(modelContainer: h.container).budgets().map(\.id) == ["overall", "food", "groceries"])
        #expect(try h.recordCount() == 3)
        // A tag created later does not inherit the old budget.
        try await h.store.saveTag(AnyFinance.Category(id: H.dining, name: "Dining", color: .pink))
        #expect(try await h.store.budgets().map(\.id) == ["overall", "food", "groceries"])
    }

    @Test func deletingAGroupDeletesItsBudgetButNotItsTagsBudgets() async throws {
        let h = try await H()
        try await h.store.saveBudget(H.budget("food", .group(H.food), 400), at: H.t0)
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)
        try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)

        try await h.store.deleteGroup(H.food)
        #expect(try await h.store.budgets().map(\.id) == ["overall", "dining"])
        #expect(try await h.store.categories().first { $0.id == H.dining }?.groupID == nil)
    }

    @Test func aTagAndAGroupWithTheSameRawIDKeepSeparateBudgets() async throws {
        let h = try await H()
        let shared = "same-id"
        try await h.store.saveTag(AnyFinance.Category(id: CategoryID(shared), name: "Same", color: .blue))
        try await h.store.saveGroup(TagGroup(id: TagGroupID(shared), name: "Same"))
        try await h.store.saveBudget(H.budget("tag", .tag(CategoryID(shared)), 10), at: H.t0)
        try await h.store.saveBudget(H.budget("group", .group(TagGroupID(shared)), 20), at: H.t0)

        try await h.store.deleteGroup(TagGroupID(shared))
        #expect(try await h.store.budgets().map(\.id) == ["tag"])
    }

    @Test func clearingImportedDataAndRemovingSimpleFINKeepBudgets() async throws {
        let h = try await H()
        _ = try await h.store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: H.t0, fetchStart: .distantPast)
        try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)
        try await h.store.saveBudget(H.budget("dining", .tag(H.dining), 100), at: H.t0)
        let before = try await h.store.budgets()

        try await h.store.removeSimpleFINData()
        #expect(try await h.store.transactions(accountID: nil).isEmpty)
        #expect(try await h.store.budgets() == before)

        _ = try await h.store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: H.t0, fetchStart: .distantPast)
        try await h.store.eraseSyncedData()
        #expect(try await h.store.accounts().isEmpty)
        #expect(try await h.store.budgets() == before)
        #expect(try await h.store.categories().contains { $0.id == H.dining })
    }

    @Test func syncingNeverCreatesOrChangesBudgets() async throws {
        let h = try await H()
        _ = try await h.store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: H.t0, fetchStart: .distantPast)
        #expect(try await h.store.budgets().isEmpty)
        let saved = try await h.store.saveBudget(H.budget("overall", .overall, 1_000), at: H.t0)
        _ = try await h.store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: H.t0 + 3_600, fetchStart: .distantPast)
        #expect(try await h.store.budgets() == [saved])
    }
}

@Suite("Budget schema migration")
struct BudgetMigrationTests {
    @Test func addingBudgetStorageOpensAnExistingDatabaseWithoutLosingData() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AnyFinance-budget-migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("history.store")

        // The schema as it was before budgets: every model except `BudgetRecord`.
        func createPreviousStore() async throws -> (transactions: [Transaction], tags: [AnyFinance.Category], rules: [CategorizationRule], accounts: [Account]) {
            let schema = Schema(AppSchema.models.filter { ObjectIdentifier($0) != ObjectIdentifier(BudgetRecord.self) })
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let store = FinanceDataStore(modelContainer: container)
            try await store.seedCategoriesIfNeeded()
            try await store.saveGroup(TagGroup(id: H.food, name: "Food & drink"))
            try await store.setTagGroup(H.food, forTag: H.dining)
            _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: H.t0, fetchStart: .distantPast)
            let imported = try await store.transactions(accountID: nil)
            let first = try #require(imported.first)
            try await store.setTags([H.dining, H.groceries], source: .manual, forTransactionKey: first.id.rawValue)
            try await store.setNotes("kept", forTransactionKey: first.id.rawValue)
            try await store.addRule(name: "Coffee", pattern: "coffee", match: .contains, categoryID: H.dining.rawValue, at: H.t0)
            return (try await store.transactions(accountID: nil), try await store.categories(), try await store.rules(),
                    try await store.accounts())
        }
        let previous = try await createPreviousStore()
        #expect(previous.transactions.count == 4)

        let schema = Schema(AppSchema.models)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let store = FinanceDataStore(modelContainer: container)

        // Everything the user had is still there, unchanged.
        let sort: (Transaction, Transaction) -> Bool = { $0.id.rawValue < $1.id.rawValue }
        #expect(try await store.transactions(accountID: nil).sorted(by: sort) == previous.transactions.sorted(by: sort))
        #expect(try await store.categories() == previous.tags)
        #expect(try await store.rules() == previous.rules)
        #expect(try await store.groups().map(\.id) == [H.food])
        #expect(try await store.accounts() == previous.accounts)
        #expect(!previous.accounts.isEmpty)
        let migrated = try await store.transactions(accountID: nil)
        let tagged = try #require(migrated.first { $0.notes == "kept" })
        #expect(tagged.tagIDs == [H.dining, H.groceries])

        // The migrated store starts with no budgets and accepts them.
        #expect(try await store.budgets().isEmpty)
        let saved = try await store.saveBudget(H.budget("dining", .tag(H.dining), 150), at: H.t0)
        try await store.saveBudget(H.budget("food", .group(H.food), 500), at: H.t0)
        #expect(try await FinanceDataStore(modelContainer: container).budgets().map(\.id) == ["food", "dining"])
        #expect(try await store.budgets().last == saved)
        #expect(try await store.transactions(accountID: nil).count == 4)
    }
}

@MainActor
@Suite("Budgets through the repository and FinanceStore")
struct BudgetStoreTests {
    private func syncedStore() async throws -> (store: FinanceStore, disk: FinanceDataStore) {
        let h = try await H()
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        return (store, h.store)
    }

    @Test func theSwiftDataRepositoryRoundTripsBudgets() async throws {
        let h = try await H()
        let repository: any FinanceRepository = SwiftDataFinanceRepository(dataStore: h.store)
        #expect(try await repository.budgets().isEmpty)
        let saved = try await repository.saveBudget(H.budget("dining", .tag(H.dining), 90))
        #expect(saved.createdAt == H.t0)
        #expect(try await repository.budgets() == [saved])
        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await repository.saveBudget(H.budget("again", .tag(H.dining), 10))
        }
        try await repository.deleteBudget("dining")
        #expect(try await repository.budgets().isEmpty)
    }

    @Test func theDemoRepositoryStoresNoBudgets() async throws {
        let repository: any FinanceRepository = MockFinanceRepository()
        #expect(try await repository.budgets().isEmpty)
        let echoed = try await repository.saveBudget(H.budget("demo", .overall, 10))
        #expect(echoed.id == "demo")
        #expect(try await repository.budgets().isEmpty)
        try await repository.deleteBudget("demo")
    }

    @Test func theStoreLoadsSavesAndDeletesBudgets() async throws {
        let (store, disk) = try await syncedStore()
        #expect(store.budgets.isEmpty)

        try await store.saveBudget(H.budget("dining", .tag(H.dining), 100))
        try await store.saveBudget(H.budget("overall", .overall, 1_000))
        try await store.saveBudget(H.budget("food", .group(H.food), 400))
        #expect(store.budgets.map(\.id) == ["overall", "food", "dining"])
        #expect(try await disk.budgets() == store.budgets)

        try await store.saveBudget(H.budget("dining", .tag(H.dining), 140))
        #expect(store.budgets.last?.amount == 140)
        #expect(store.budgets.count == 3)

        try await store.deleteBudget("overall")
        #expect(store.budgets.map(\.id) == ["food", "dining"])
        #expect(try await disk.budgets().map(\.id) == ["food", "dining"])

        // A fresh store over the same data sees the same budgets.
        let reloaded = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: disk), source: .synced)
        await reloaded.load()
        #expect(reloaded.budgets == store.budgets)
    }

    @Test func aRejectedSaveLeavesThePublishedBudgetsUnchanged() async throws {
        let (store, disk) = try await syncedStore()
        try await store.saveBudget(H.budget("dining", .tag(H.dining), 100))
        let before = store.budgets

        await #expect(throws: BudgetValidationError.invalidAmount) {
            try await store.saveBudget(H.budget("dining", .tag(H.dining), 0))
        }
        await #expect(throws: BudgetValidationError.duplicateTarget) {
            try await store.saveBudget(H.budget("other", .tag(H.dining), 10))
        }
        await #expect(throws: BudgetValidationError.missingTag) {
            try await store.saveBudget(H.budget("other", .tag("gone"), 10))
        }
        await #expect(throws: BudgetValidationError.missingGroup) {
            try await store.saveBudget(H.budget("other", .group("gone"), 10))
        }
        #expect(store.budgets == before)
        #expect(try await disk.budgets() == before)
    }

    @Test func deletingATagOrGroupRemovesTheMatchingBudgetInMemoryAndOnDisk() async throws {
        let (store, disk) = try await syncedStore()
        try await store.saveBudget(H.budget("dining", .tag(H.dining), 100))
        try await store.saveBudget(H.budget("groceries", .tag(H.groceries), 300))
        try await store.saveBudget(H.budget("food", .group(H.food), 400))

        store.deleteTag(H.dining)
        #expect(store.budgets.map(\.id) == ["food", "groceries"])
        store.deleteGroup(H.food)
        #expect(store.budgets.map(\.id) == ["groceries"])

        // The writes behind those edits are fire-and-forget; the data store applies the same rule directly.
        try await disk.deleteTag(H.dining)
        try await disk.deleteGroup(H.food)
        #expect(try await disk.budgets().map(\.id) == ["groceries"])
    }

    @Test func storeTransactionsFeedTheCalculatorWithoutHiddenAccounts() throws {
        var hidden = Account(
            simplefinId: "ACT-hidden", name: "Old card", institution: nil, type: .creditCard, currencyCode: "USD",
            balance: -50, availableBalance: nil, creditLimit: nil, balanceDate: TagFixture.now
        )
        hidden.isHidden = true
        var hiddenSpend = TagFixture.tx("h1", 500, tags: ["dining"])
        hiddenSpend.accountID = hidden.id
        let store = FinanceStore(snapshot: MockData.Snapshot(
            categories: TagFixture.categories, groups: TagFixture.groups, accounts: [TagFixture.account, hidden],
            transactions: TagFixture.spending + [hiddenSpend], netWorthHistory: []
        ))
        let budgets = [
            Budget(id: "overall", target: .overall, amount: 100, createdAt: TagFixture.now),
            Budget(id: "food", target: .group("food"), amount: 100, createdAt: TagFixture.now),
            Budget(id: "dining", target: .tag("dining"), amount: 100, createdAt: TagFixture.now),
        ]
        func spent(_ transactions: [Transaction]) -> [Decimal] {
            BudgetCalculator.statuses(for: budgets, transactions: transactions, categories: store.categories,
                                      groups: store.groups, month: TagFixture.month).map(\.spent)
        }
        // `transactions` (what every screen uses) leaves the hidden account out; the full history still has it.
        #expect(spent(store.transactions) == [42, 30, 30])
        #expect(spent(store.allTransactions) == [542, 530, 530])
        #expect(spent(store.allTransactions) != spent(store.transactions))
        #expect(BudgetCalculator.statuses(
            for: budgets, transactions: store.allTransactions, categories: store.categories, groups: store.groups,
            month: TagFixture.month, hiddenAccountIDs: Set(store.hiddenAccounts.map(\.id))
        ).map(\.spent) == [42, 30, 30])
    }
}
