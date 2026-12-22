import Foundation
import SwiftData
import Testing
@testable import AnyFinance

// Milestone 4 on disk: the migration from one category per transaction to tag sets, multi-tag writes, merchant memory
// as a set, "automation never touches a manual tag", tag and group CRUD. In-memory SwiftData, mock categorizer, no
// network.

/// Answers with tag SETS by normalized merchant; anything not listed gets no answer.
private struct SetCategorizer: TransactionCategorizer {
    let answers: [String: [CategoryID]]
    var confidence = 0.9

    var isAvailable: Bool { get async { true } }
    var unavailabilityNote: String? { get async { nil } }

    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult] {
        requests.compactMap { request in
            answers[request.normalizedMerchant].map {
                CategorizationResult(transactionID: request.transactionID, categoryIDs: $0, confidence: confidence)
            }
        }
    }
}

private let b1 = ("b1", "BLUE BOTTLE COFFEE #112 SF CA", Decimal(-6))
private let b2 = ("b2", "SQ *BLUE BOTTLE COFFEE 0423 SF", Decimal(-7))
private let b3 = ("b3", "TST*BLUE BOTTLE COFFEE SAN FRANCISCO CA", Decimal(-8))
private let n1 = ("n1", "NETFLIX.COM", Decimal(-15))
private let key = MerchantNameNormalizer.normalize("BLUE BOTTLE COFFEE")

private extension CatHarness {
    func setTags(_ ids: [CategoryID], _ transactionID: String, source: CategorySource = .manual) async throws {
        try await store.setTags(ids, source: source, forTransactionKey: Self.id(transactionID).rawValue)
    }

    func confirm(_ transactionID: String) async throws {
        let tags = try await transaction(transactionID).tagIDs
        try await setTags(tags, transactionID)
    }
}

private let dining = CatHarness.dining
private let groceries = CatHarness.groceries
private let transport = CatHarness.transport
private let subscriptions = CatHarness.subscriptions

@Suite("Migration from one category to tag sets")
struct TagMigrationTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func seedLegacyStore() async throws -> FinanceDataStore {
        let container = try AppSchema.makeContainer(inMemory: true)
        let store = FinanceDataStore(modelContainer: container)
        try await store.seedCategoriesIfNeeded()
        let context = ModelContext(container)
        let account = AccountRecord(
            simplefinId: "ACT-old", name: "Checking", currencyCode: "USD", type: .checking, balance: 1,
            availableBalance: nil, balanceDate: t0, connectionID: nil, lastSeenAt: t0
        )
        context.insert(account)
        func legacy(_ id: String, category: String?, userSet: Bool, sourceRaw: String) {
            let record = TransactionRecord(
                uniqueKey: TransactionKey.make(accountID: "ACT-old", transactionID: id), simplefinId: id,
                accountSimplefinId: "ACT-old", amount: -5, currencyCode: "USD", postedDate: t0, transactedAt: nil,
                isPending: false, originalDescription: "DESC \(id)", merchant: "M \(id)", categoryID: category,
                kind: .regular, firstSeenAt: t0
            )
            record.categoryIsUserSet = userSet
            record.categorySourceRaw = sourceRaw
            context.insert(record)
            record.account = account
        }
        legacy("manual", category: "CAT-mock-dining", userSet: true, sourceRaw: "")        // a user pick from before sources
        legacy("rule", category: "CAT-mock-income", userSet: false, sourceRaw: "")        // from a rule
        legacy("ai", category: "CAT-mock-shopping", userSet: false, sourceRaw: "suggestion")
        legacy("none", category: nil, userSet: true, sourceRaw: "manual")                  // chose "Uncategorized"
        legacy("plain", category: nil, userSet: false, sourceRaw: "")
        try context.save()
        return store
    }

    @Test func theOldTagBecomesTheTransactionsFirstAndOnlyTagWithItsSource() async throws {
        let store = try await seedLegacyStore()
        try await store.backfillProviderFields()
        let all = try await store.transactions(accountID: nil)
        #expect(all.count == 5)                                  // nothing lost
        func row(_ id: String) throws -> Transaction { try #require(all.first { $0.simplefinId == id }) }

        #expect(try row("manual").tags == [TaggedAssignment(tagID: "CAT-mock-dining", source: .manual)])
        #expect(try row("manual").tagsAreUserSet)
        #expect(try row("rule").tags == [TaggedAssignment(tagID: "CAT-mock-income", source: .rule)])
        #expect(try row("ai").tags == [TaggedAssignment(tagID: "CAT-mock-shopping", source: .suggestion)])
        #expect(try row("ai").isSuggested)
        #expect(try row("none").tags.isEmpty)
        #expect(try row("none").tagSource == .manual)            // the locked "No tags" choice survives
        #expect(try row("plain").tags.isEmpty)
        #expect(try row("plain").tagSource == nil)
    }

    @Test func runningTheBackfillAgainChangesNothing() async throws {
        let store = try await seedLegacyStore()
        try await store.backfillProviderFields()
        let first = try await store.transactions(accountID: nil).sorted { $0.simplefinId < $1.simplefinId }
        try await store.backfillProviderFields()
        let second = try await store.transactions(accountID: nil).sorted { $0.simplefinId < $1.simplefinId }
        #expect(first == second)
        #expect(second.flatMap(\.tags).count == 3)
    }

    @Test func aMilestoneThreeMemoryRowStillReadsAsAOneTagSet() async throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let store = FinanceDataStore(modelContainer: container)
        let context = ModelContext(container)
        let record = MerchantMemoryRecord(normalizedMerchant: "blue bottle", tagIDs: [], updatedAt: t0)
        record.categoryID = "CAT-mock-dining"                    // exactly what milestone 3 wrote: no tag set yet
        context.insert(record)
        try context.save()
        #expect(try await store.merchantMemory() == ["blue bottle": ["CAT-mock-dining"]])
    }
}

@Suite("Transaction-only multi-tag writes")
struct TagSetStoreTests {
    @Test func aTransactionKeepsSeveralTagsInOrderAndShrinksOnReplace() async throws {
        let h = try await CatHarness()
        try await h.sync([n1])
        try await h.setTags([subscriptions, dining, groceries], "n1")
        var tx = try await h.transaction("n1")
        #expect(tx.tagIDs == [subscriptions, dining, groceries])
        #expect(tx.tags.allSatisfy { $0.source == .manual })
        #expect(tx.tagsAreUserSet)

        try await h.setTags([groceries, subscriptions], "n1")
        tx = try await h.transaction("n1")
        #expect(tx.tagIDs == [groceries, subscriptions])         // new order, and Dining is gone
    }

    @Test func choosingASetAffectsOnlyOneTransactionNowAndAfterSync() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, b2, b3, n1])
        try await h.setTags([dining, groceries], "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])
        for id in ["b2", "b3", "n1"] { #expect(try await h.transaction(id).tags.isEmpty) }
        try await h.sync([b1, b2, b3, n1, ("b4", "BLUE BOTTLE COFFEE #9", Decimal(-9))], at: 3600)
        let outcome = await h.pipeline(SetCategorizer(answers: [:])).run(useAI: true)
        #expect(outcome.applied == 0)
        #expect(try await h.transaction("b4").tags.isEmpty)
    }

    @Test func editingTheSetKeepsUntaggedAndManuallyTaggedSiblingsUnchanged() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, b2, b3])
        try await h.setTags([dining], "b1")
        try await h.setTags([transport], "b3")
        try await h.setTags([dining, groceries], "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        #expect(try await h.transaction("b2").tags.isEmpty)
        #expect(try await h.transaction("b3").tagIDs == [transport])
        #expect(try await h.transaction("b3").tagSource == .manual)
    }

    @Test func choosingNoTagsLocksOnlyTheSelectedRow() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, b2])
        try await h.setTags([dining], "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        try await h.setTags([], "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        let tx = try await h.transaction("b1")
        #expect(tx.tags.isEmpty)
        #expect(tx.tagSource == .manual)
        // A locked "No tags" is never refilled by memory or the model.
        _ = await h.pipeline(SetCategorizer(answers: [key: [dining]])).run(useAI: true)
        #expect(try await h.transaction("b1").tags.isEmpty)
    }

    @Test func confirmingSuggestedTagsLeavesTheOtherTransactionsSuggestionsUnchanged() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, b2])
        let ai = SetCategorizer(answers: [key: [dining, groceries]])
        let outcome = await h.pipeline(ai).run(useAI: true)
        #expect(outcome.appliedFromAI == 2)
        #expect(try await h.transaction("b1").isSuggested)
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])
        #expect(try await h.store.merchantMemoryCount() == 0)    // a suggestion teaches nothing

        try await h.confirm("b1")
        let tx = try await h.transaction("b1")
        #expect(tx.tags.map(\.source) == [.manual, .manual])
        #expect(!tx.isSuggested)
        #expect(try await h.store.merchantMemory().isEmpty)
        #expect(try await h.transaction("b2").tagSource == .suggestion)
    }
}

@Suite("Automation never touches a manual tag")
struct ManualTagsAreSafeTests {
    @Test func aiAndMemoryCannotAddReplaceOrRemoveManualTags() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, b2, n1])
        try await h.setTags([dining, groceries], "b1")
        try await h.setTags([subscriptions], "n1")

        let written = try await h.store.applyCategorizations([
            CategorizationUpdate(id: CatHarness.id("b1"), categoryIDs: [transport], source: .suggestion),
            CategorizationUpdate(id: CatHarness.id("b1"), categoryIDs: [transport], source: .memory),
            CategorizationUpdate(id: CatHarness.id("n1"), categoryIDs: [dining, transport], source: .suggestion),
        ])
        #expect(written == 0)
        #expect(try await h.transaction("b1").tags == [
            TaggedAssignment(tagID: dining, source: .manual), TaggedAssignment(tagID: groceries, source: .manual),
        ])
        #expect(try await h.transaction("n1").tagIDs == [subscriptions])
    }

    @Test func aRowWithAnyManualTagIsLeftAloneEvenIfItAlsoHoldsSuggestions() async throws {
        let h = try await CatHarness()
        try await h.sync([b1])
        _ = await h.pipeline(SetCategorizer(answers: [key: [dining]])).run(useAI: true)
        #expect(try await h.transaction("b1").isSuggested)
        try await h.setTags([dining, groceries], "b1")           // the user edits: everything is now theirs
        let again = await h.pipeline(SetCategorizer(answers: [key: [transport]])).run(useAI: true)
        #expect(again.applied == 0)
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])
    }

    @Test func aiOnlyFillsRowsWithNoTagsAndManualEditsDoNotReplaceOtherSuggestions() async throws {
        let h = try await CatHarness()
        try await h.sync([b1, n1])
        let ai = SetCategorizer(answers: [key: [dining, groceries], MerchantNameNormalizer.normalize("NETFLIX.COM"): [subscriptions]])
        _ = await h.pipeline(ai).run(useAI: true)
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])
        #expect(try await h.transaction("b1").tags.allSatisfy { $0.source == .suggestion })

        // A second AI run does not stack more suggestions on rows that already have some.
        let second = await h.pipeline(SetCategorizer(answers: [key: [transport]])).run(useAI: true)
        #expect(second.appliedFromAI == 0)
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])

        // Editing another transaction preserves b1's existing suggested set.
        try await h.sync([b1, n1, b2], at: 3600)
        try await h.setTags([transport], "b2")
        #expect(try await h.transaction("b1").tags == [TaggedAssignment(tagID: dining, source: .suggestion), TaggedAssignment(tagID: groceries, source: .suggestion)])
    }

    @Test func aSyncNeverWipesTagsAndRulesNeverOverrideManualOnes() async throws {
        let h = try await CatHarness()
        try await h.store.addRule(name: "Netflix", pattern: "NETFLIX", match: .contains, categoryID: subscriptions.rawValue, at: CatHarness.t0)
        try await h.sync([b1, n1])
        let appliedRule = try #require(try await h.store.rules().first)
        #expect(try await h.transaction("n1").tags == [TaggedAssignment(tagID: subscriptions, source: .rule,
                                                                     ruleID: appliedRule.id, ruleTitle: "NETFLIX")])
        try await h.setTags([dining, groceries], "b1")
        try await h.setTags([transport, dining], "n1")           // the user overrides the rule's tag

        try await h.sync([b1, n1], at: 3600)                     // re-sync of identical data
        try await h.sync([b1, ("n1", "NETFLIX.COM", Decimal(-16))], at: 7200)   // and a changed amount
        #expect(try await h.transaction("b1").tagIDs == [dining, groceries])
        #expect(try await h.transaction("n1").tagIDs == [transport, dining])
        #expect(try await h.transaction("n1").tags.allSatisfy { $0.source == .manual })
    }

    @Test func plaidsMappedCategoryIsTheFirstProviderTagAndManualTagsSurviveItsResync() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        }
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        func tx(_ id: String) async throws -> Transaction {
            try #require(try await rig.dataStore.transactions(accountID: nil).first { $0.simplefinId == id })
        }
        let first = try await tx("tx-1")
        #expect(first.tags == [TaggedAssignment(tagID: MockData.categoryID("dining"), source: .provider)])

        try await rig.dataStore.setTags(
            [MockData.categoryID("shopping"), MockData.categoryID("dining")], source: .manual, forTransactionKey: first.id.rawValue
        )
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let after = try await tx("tx-1")
        #expect(after.tagIDs == [MockData.categoryID("shopping"), MockData.categoryID("dining")])
        #expect(after.tags.allSatisfy { $0.source == .manual })
    }
}

@Suite("Tags and groups on disk")
struct TagGroupPersistenceTests {
    private func makeStore() async throws -> FinanceDataStore {
        let store = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        try await store.seedCategoriesIfNeeded()
        return store
    }

    @Test func groupsAreCreatedRenamedReorderedAndDeletedWithoutLosingTags() async throws {
        let store = try await makeStore()
        try await store.saveGroup(TagGroup(id: "g-food", name: "Food"))
        try await store.saveGroup(TagGroup(id: "g-home", name: "Home"))
        try await store.saveGroup(TagGroup(id: "g-fun", name: "Fun"))
        #expect(try await store.groups().map(\.name) == ["Food", "Home", "Fun"])

        try await store.saveGroup(TagGroup(id: "g-home", name: "Home & bills"))
        #expect(try await store.groups().map(\.name) == ["Food", "Home & bills", "Fun"])

        try await store.reorderGroups(["g-fun", "g-food", "g-home"])
        #expect(try await store.groups().map(\.id.rawValue) == ["g-fun", "g-food", "g-home"])
        #expect(try await store.groups().map(\.sortOrder) == [0, 1, 2])

        var dining = try #require(try await store.categories().first { $0.id == MockData.categoryID("dining") })
        dining.groupID = "g-food"
        try await store.saveTag(dining)
        #expect(try await store.categories().first { $0.id == dining.id }?.groupID == "g-food")

        try await store.deleteGroup("g-food")
        #expect(try await store.groups().map(\.id.rawValue) == ["g-fun", "g-home"])
        let after = try #require(try await store.categories().first { $0.id == dining.id })
        #expect(after.groupID == nil)                            // ungrouped, not deleted
        #expect(try await store.categories().count == 8)
    }

    @Test func savingATagCreatesEditsAndKeepsItsOrder() async throws {
        let store = try await makeStore()
        try await store.saveTag(Category(id: "CAT-new", name: "Date night", color: .purple, emoji: "🕯️", groupID: nil))
        var all = try await store.categories()
        #expect(all.last?.name == "Date night")
        #expect(all.count == 9)

        var tag = try #require(all.last)
        tag.name = "Dates"
        tag.color = .teal
        tag.emoji = "💞"
        try await store.saveTag(tag)
        all = try await store.categories()
        #expect(all.count == 9)
        #expect(all.last?.name == "Dates" && all.last?.color == .teal && all.last?.emoji == "💞")
    }

    @Test func deletingATagStripsItFromTransactionsMemoryAndRules() async throws {
        let h = try await CatHarness()
        try await h.store.addRule(name: "Netflix", pattern: "NETFLIX", match: .contains, categoryID: subscriptions.rawValue, at: CatHarness.t0)
        try await h.sync([b1, b2, n1])
        try await h.setTags([dining, groceries], "b1")
        try await h.setTags([dining, groceries], "b2")
        try h.seedLegacyMemory([dining, groceries], merchant: key)
        let appliedRule = try #require(try await h.store.rules().first)
        #expect(try await h.transaction("n1").tags == [TaggedAssignment(tagID: subscriptions, source: .rule,
                                                                     ruleID: appliedRule.id, ruleTitle: "NETFLIX")])
        #expect(try await h.store.merchantMemory() == [key: [dining, groceries]])

        try await h.store.deleteTag(dining)
        #expect(try await h.store.categories().contains { $0.id == dining } == false)
        #expect(try await h.transaction("b1").tagIDs == [groceries])
        #expect(try await h.transaction("b2").tagIDs == [groceries])
        #expect(try await h.store.merchantMemory() == [key: [groceries]])

        // The only tag of a row: the row loses it, is unlocked, and a memory left empty is dropped.
        try await h.store.deleteTag(groceries)
        #expect(try await h.transaction("b1").tags.isEmpty)
        #expect(try await h.transaction("b1").tagSource == nil)   // not a locked "No tags"
        #expect(try await h.store.merchantMemoryCount() == 0)

        try await h.store.deleteTag(subscriptions)
        #expect(try await h.store.rules().isEmpty)                // the rule pointed at the deleted tag
        #expect(try await h.transaction("n1").tags.isEmpty)
        // A later sync cannot resurrect it through the rule.
        try await h.sync([b1, b2, n1], at: 3600)
        #expect(try await h.transaction("n1").tags.isEmpty)
    }

    @Test func aClearedSetThatLosesNothingStaysLockedWhenAnotherTagIsDeleted() async throws {
        let h = try await CatHarness()
        try await h.sync([n1])
        try await h.setTags([], "n1")
        try await h.store.deleteTag(dining)
        #expect(try await h.transaction("n1").tagSource == .manual)
    }
}
