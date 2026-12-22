import Foundation
import SwiftData
import Testing
@testable import AnyFinance

private struct EditingCategorizer: TransactionCategorizer {
    let beforeAnswer: @Sendable () async throws -> Void
    var isAvailable: Bool { get async { true } }
    var unavailabilityNote: String? { get async { nil } }
    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult] {
        do { try await beforeAnswer() } catch { Issue.record(error) }
        return requests.map { CategorizationResult(transactionID: $0.transactionID, categoryID: CatHarness.groceries, confidence: 0.9) }
    }
}

private extension FinanceDataStore {
    func simulateLegacyAIEligibility() throws {
        for record in try modelContext.fetch(FetchDescriptor<TransactionRecord>()) { record.aiTaggingPending = nil }
        try modelContext.save()
    }
}

@Suite("AI tagging scope and concurrent changes")
struct AITaggingScopeTests {
    @Test func migratedHistoryAndResyncedRowsAreNotNewImports() async throws {
        let h = try await CatHarness()
        try await h.sync([("old", "Legacy shop", -10)])
        try await h.store.simulateLegacyAIEligibility()
        try await h.sync([("old", "Legacy shop", -10), ("new", "New shop", -20)])
        // Use a fresh store, just as after terminating and relaunching the app.
        let reloaded = FinanceDataStore(modelContainer: h.container)
        let ai = MockCategorizer.all(CatHarness.dining)
        _ = await CategorizationPipeline(store: reloaded, categorizer: ai).run(useAI: true)
        #expect(ai.askedIDs == [CatHarness.id("new")])
        #expect(try await reloaded.transactions(accountID: nil).first { $0.id == CatHarness.id("old") }?.tags.isEmpty == true)
        _ = await CategorizationPipeline(store: reloaded, categorizer: ai).run(useAI: true)
        #expect(ai.calls == 1)
    }

    @Test func aSavedButNotBackAppliedRuleProtectsHistoricalRowsDuringBulkRetag() async throws {
        let h = try await CatHarness()
        try await h.sync([("ruled", "Coffee shop", -5), ("manual", "Bookshop", -20), ("empty", "Bakery", -10)])
        try await h.setManual(CatHarness.dining, "ruled")
        try await h.setManual(CatHarness.dining, "manual")
        try await h.setManual(nil, "empty")
        let rule = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: CatHarness.transport.rawValue)
        try await h.store.saveRule(rule, applyToExisting: false)
        let ai = MockCategorizer.all(CatHarness.groceries)
        let outcome = await h.pipeline(ai).run(useAI: true, scope: .allWithoutRules)
        #expect(outcome.applied == 2)
        #expect(!ai.askedIDs.contains(CatHarness.id("ruled")))
        #expect(try await h.transaction("ruled").tagIDs == [CatHarness.dining])
        #expect(try await h.transaction("manual").tagIDs == [CatHarness.groceries])
        #expect(try await h.transaction("empty").tagIDs == [CatHarness.groceries])
        #expect(try await h.transaction("manual").categorySource == .suggestion)
        #expect(ai.requests.allSatisfy { $0.tags == MockData.defaultCategories.map { TagOption(id: $0.id, name: $0.name) } })
    }

    @Test func noResultOrUnknownTagNeverClearsExistingTags() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        try await h.setManual(CatHarness.dining, "one")
        for ai in [MockCategorizer.all(nil), MockCategorizer.all("invented")] {
            _ = await h.pipeline(ai).run(useAI: true, scope: .allWithoutRules)
            #expect(try await h.transaction("one").tagIDs == [CatHarness.dining])
            #expect(try await h.transaction("one").categorySource == .manual)
        }
    }

    @Test func aManualEditWhileBulkAIIsRunningWinsEvenWhenTheSameTagIsChosenAgain() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        try await h.setManual(CatHarness.dining, "one")
        let ai = EditingCategorizer { try await h.setManual(CatHarness.dining, "one") }
        let outcome = await h.pipeline(ai).run(useAI: true, scope: .allWithoutRules)
        #expect(outcome.applied == 0)
        #expect(try await h.transaction("one").tagIDs == [CatHarness.dining])
        #expect(try await h.transaction("one").categorySource == .manual)
    }

    @Test func accountOnlyRuleCreatedDuringAIAlsoProtectsTheWrite() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let ai = EditingCategorizer {
            try await h.store.saveRule(CategorizationRule(pattern: "", match: .contains,
                categoryID: CatHarness.dining.rawValue, accountIDs: [CatHarness.accountID]), applyToExisting: false)
        }
        let outcome = await h.pipeline(ai).run(useAI: true)
        #expect(outcome.applied == 0)
        #expect(try await h.transaction("one").tags.isEmpty)
    }

    @Test func tagDeletedDuringGenerationCannotBeAssigned() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let ai = EditingCategorizer { try await h.store.deleteTag(CatHarness.groceries) }
        let outcome = await h.pipeline(ai).run(useAI: true)
        #expect(outcome.applied == 0)
        #expect(try await h.transaction("one").tags.isEmpty)
    }

    @Test func automaticAIHonorsRulesAndManualChoicesButCanImproveNewProviderTags() async throws {
        let h = try await CatHarness()
        try await h.sync([("provider", "Shop", -5), ("manual", "Bakery", -10)])
        try await h.store.setTags([CatHarness.other], source: .provider, forTransactionKey: CatHarness.id("provider").rawValue)
        try await h.setManual(nil, "manual")
        let ai = MockCategorizer.all(CatHarness.groceries)
        let outcome = await h.pipeline(ai).run(useAI: true)
        #expect(outcome.applied == 1)
        #expect(ai.askedIDs == [CatHarness.id("provider")])
        #expect(try await h.transaction("manual").categorySource == .manual)
    }
}
