import Foundation
import SwiftData
import Testing
@testable import AnyFinance

// The pipeline, merchant memory and the data store, against a real in-memory SwiftData store and a MOCK categorizer.
// Nothing here can reach Foundation Models, the network or the Keychain.

// MARK: - Fakes

/// Answers from a closure and records everything it was asked. Never throws (the protocol never does).
final class MockCategorizer: TransactionCategorizer, @unchecked Sendable {
    typealias Answer = @Sendable (CategorizationRequest) -> CategoryID??

    private let lock = NSLock()
    private var recorded: [[CategorizationRequest]] = []
    private var prewarms = 0
    private let available: Bool
    private let answer: Answer
    private let confidence: Double
    private let issue: CategorizationIssue?
    /// Only the first N requests of each call get an answer (rate-limit-style partial results).
    private let answersPerCall: Int?

    init(available: Bool = true, confidence: Double = 0.9, answersPerCall: Int? = nil, issue: CategorizationIssue? = nil, answer: @escaping Answer) {
        self.available = available
        self.confidence = confidence
        self.answersPerCall = answersPerCall
        self.issue = issue
        self.answer = answer
    }

    /// Same tag for everything.
    static func all(_ id: CategoryID?, available: Bool = true) -> MockCategorizer {
        MockCategorizer(available: available) { _ in .some(id) }
    }

    /// By normalized merchant; anything not listed gets no answer at all.
    static func byMerchant(_ answers: [String: CategoryID?]) -> MockCategorizer {
        MockCategorizer { request in answers[request.normalizedMerchant] }
    }

    var requests: [CategorizationRequest] { lock.withLock { recorded.flatMap { $0 } } }
    var calls: Int { lock.withLock { recorded.count } }
    var prewarmCount: Int { lock.withLock { prewarms } }
    var askedIDs: Set<TransactionID> { Set(requests.map(\.transactionID)) }

    var isAvailable: Bool { get async { available } }
    var unavailabilityNote: String? { get async { available ? nil : "mock unavailable" } }
    func prewarm() async { lock.withLock { prewarms += 1 } }

    func categorize(_ requests: [CategorizationRequest]) async -> [CategorizationResult] {
        lock.withLock { recorded.append(requests) }
        var results: [CategorizationResult] = []
        for request in requests.prefix(answersPerCall ?? Int.max) {
            guard let choice = answer(request) else { continue }
            results.append(CategorizationResult(transactionID: request.transactionID, categoryID: choice, confidence: confidence))
        }
        return results
    }

    func categorizeWithOutcome(_ requests: [CategorizationRequest]) async -> CategorizationBatchOutcome {
        CategorizationBatchOutcome(results: await categorize(requests), issue: issue)
    }
}

/// A store whose every call fails: the pipeline must still complete.
struct FailingStore: CategorizationStore {
    struct Boom: Error {}
    func categorizationRows() async throws -> [CategorizationRow] { throw Boom() }
    func takeCategorizationRows(scope: CategorizationScope, limit: Int?) async throws -> [CategorizationRow] { throw Boom() }
    func tagOptions() async throws -> [TagOption] { throw Boom() }
    func applyCategorizations(_ updates: [CategorizationUpdate]) async throws -> Int { throw Boom() }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [[Int]] = []
    func record(_ done: Int, _ total: Int) { lock.withLock { events.append([done, total]) } }
    var all: [[Int]] { lock.withLock { events } }
}

// MARK: - Harness

/// An in-memory store with the default tags and one checking account, synced from code (no fixture files).
struct CatHarness {
    static let accountID = "ACT-cat"
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400

    let store: FinanceDataStore
    let container: ModelContainer

    static let dining = MockData.categoryID("dining")
    static let groceries = MockData.categoryID("groceries")
    static let subscriptions = MockData.categoryID("subscriptions")
    static let transport = MockData.categoryID("transport")
    static let other = MockData.categoryID("other")

    init() async throws {
        container = try AppSchema.makeContainer(inMemory: true)
        store = FinanceDataStore(modelContainer: container)
        try await store.seedCategoriesIfNeeded()
    }

    static func id(_ transactionID: String) -> TransactionID {
        TransactionID(TransactionKey.make(accountID: accountID, transactionID: transactionID))
    }

    /// Applies a sync with these transactions (id, bank description, amount). Include earlier rows again to model a
    /// re-sync of the same data.
    @discardableResult
    func sync(_ rows: [(String, String, Decimal)], at offset: TimeInterval = 0) async throws -> SyncSummary {
        let transactions = rows.enumerated().map { index, row in
            SFTransaction(
                id: row.0, posted: Self.t0 - Double(index) * Self.day, amount: row.2, description: row.1,
                transactedAt: nil, pending: false
            )
        }
        let account = SFAccount(
            id: Self.accountID, connectionID: nil, institution: nil, name: "Everyday Checking", currency: "USD",
            balance: 100, availableBalance: nil, balanceDate: Self.t0, transactions: transactions
        )
        let set = SFAccountSet(protocolVersion: 1, messages: [], accounts: [account])
        return try await store.apply(set, syncedAt: Self.t0 + offset, fetchStart: Self.t0 - 90 * Self.day)
    }

    /// Records left by older releases must never behave like undisclosed rules.
    func seedLegacyMemory(_ tags: [CategoryID], merchant: String) throws {
        let context = ModelContext(container)
        context.insert(MerchantMemoryRecord(normalizedMerchant: merchant, tagIDs: tags.map(\.rawValue), updatedAt: Self.t0))
        try context.save()
    }

    func transaction(_ transactionID: String) async throws -> Transaction {
        let all = try await store.transactions(accountID: nil)
        return try #require(all.first { $0.id == Self.id(transactionID) })
    }

    func setManual(_ category: CategoryID?, _ transactionID: String) async throws {
        try await store.setCategory(category, source: .manual, forTransactionKey: Self.id(transactionID).rawValue)
    }

    func pipeline(_ categorizer: any TransactionCategorizer) -> CategorizationPipeline {
        CategorizationPipeline(store: store, categorizer: categorizer)
    }
}

private let blueBottle1 = ("b1", "BLUE BOTTLE COFFEE #112 SF CA", Decimal(-6))
private let blueBottle2 = ("b2", "SQ *BLUE BOTTLE COFFEE 0423 SF", Decimal(-7))
private let blueBottle3 = ("b3", "TST*BLUE BOTTLE COFFEE SAN FRANCISCO CA", Decimal(-8))
private let netflix = ("n1", "NETFLIX.COM", Decimal(-15))
private let shell = ("s1", "SHELL OIL 57444", Decimal(-40))

private let bluebottleKey = MerchantNameNormalizer.normalize("BLUE BOTTLE COFFEE")
private let netflixKey = MerchantNameNormalizer.normalize("NETFLIX.COM")

// MARK: - Pipeline

@Suite("CategorizationPipeline")
struct CategorizationPipelineTests {
    @Test func manualEditsDoNotBecomeRulesForNewTransactions() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, netflix, shell])
        try await h.setManual(CatHarness.dining, "b1")
        try await h.sync([blueBottle1, netflix, shell, blueBottle2])
        let ai = MockCategorizer.byMerchant([netflixKey: CatHarness.subscriptions])
        let outcome = await h.pipeline(ai).run(useAI: true)
        #expect(ai.askedIDs == [CatHarness.id("b2"), CatHarness.id("n1"), CatHarness.id("s1")])
        #expect(ai.prewarmCount == 1)
        #expect(try await h.transaction("b1").categorySource == .manual)
        #expect(try await h.transaction("b2").categoryID == nil)
        #expect(try await h.transaction("n1").isSuggested)
        #expect(outcome.appliedFromAI == 1)
        #expect(outcome.remaining == 2)
    }

    @Test func eachMerchantIsAskedOnceAndEveryRowOfItGetsTheSuggestion() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2, blueBottle3, netflix])
        let ai = MockCategorizer.byMerchant([bluebottleKey: CatHarness.dining, netflixKey: CatHarness.subscriptions])
        let outcome = await h.pipeline(ai).run(useAI: true)

        #expect(ai.requests.count == 2)
        #expect(outcome.appliedFromAI == 4)
        for id in ["b1", "b2", "b3"] {
            let t = try await h.transaction(id)
            #expect(t.categoryID == CatHarness.dining && t.isSuggested, "\(id)")
        }
    }

    @Test func requestsCarryMerchantKeyAmountAccountTypeAndTheUsersTagsOnly() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle2])
        let ai = MockCategorizer.all(nil)
        _ = await h.pipeline(ai).run(useAI: true)

        let request = try #require(ai.requests.first)
        #expect(request.normalizedMerchant == bluebottleKey)
        #expect(request.rawDescription == "SQ *BLUE BOTTLE COFFEE 0423 SF")
        #expect(request.amount == -7)
        #expect(request.accountType == .checking)
        let defaults = MockData.defaultCategories
        #expect(request.tags.map(\.id) == defaults.map(\.id))
        #expect(request.tags.map(\.name) == defaults.map(\.name))
    }

    @Test func turningAIOffDoesNotApplyLegacyMerchantProfiles() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, netflix])
        try await h.setManual(CatHarness.dining, "b1")
        try h.seedLegacyMemory([CatHarness.dining], merchant: bluebottleKey)
        try await h.sync([blueBottle1, netflix, blueBottle2])
        let ai = MockCategorizer.all(CatHarness.other)
        let outcome = await h.pipeline(ai).run(useAI: false)
        #expect(ai.calls == 0)
        #expect(ai.prewarmCount == 0)
        #expect(outcome.applied == 0)
        #expect(try await h.transaction("b2").tags.isEmpty)
        #expect(try await h.transaction("n1").tags.isEmpty)
    }

    // MARK: Precedence

    @Test func manualCorrectionLeavesTheOtherTransactionsSuggestionAlone() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2])
        _ = await h.pipeline(MockCategorizer.all(CatHarness.groceries)).run(useAI: true)
        let before = try await h.transaction("b2")
        try await h.setManual(CatHarness.dining, "b1")
        #expect(try await h.transaction("b2") == before)
        #expect(try await h.transaction("b1").categorySource == .manual)
    }

    @Test func legacyMerchantProfilesCannotOverrideSuggestionsOrGuideAI() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2, netflix])
        _ = await h.pipeline(MockCategorizer.byMerchant([bluebottleKey: CatHarness.groceries])).run(useAI: true)
        try h.seedLegacyMemory([CatHarness.dining], merchant: bluebottleKey)
        let before = try await h.transaction("b1")
        let ai = MockCategorizer.all(CatHarness.other)
        _ = await h.pipeline(ai).run(useAI: true)
        #expect(try await h.transaction("b1") == before)
        #expect(ai.askedIDs.isEmpty) // A previous failed suggestion is historical now, not a new import.
        // The persistence boundary also rejects a stale memory update from an older worker.
        let applied = try await h.store.applyCategorizations([
            CategorizationUpdate(id: CatHarness.id("b2"), categoryID: CatHarness.dining, source: .memory)
        ])
        #expect(applied == 0)
    }

    @Test func memoryNeverOverwritesProviderOrRuleOrManualTags() async throws {
        let h = try await CatHarness()
        try await h.store.addRule(name: "Shell", pattern: "SHELL", match: .contains, categoryID: CatHarness.transport.rawValue, at: CatHarness.t0)
        try await h.sync([shell, ("s2", "SHELL OIL 99999", -30)])
        let s1 = try await h.transaction("s1")
        #expect(s1.categoryID == CatHarness.transport)
        #expect(s1.categorySource == .rule)

        let n = try await h.store.applyCategorizations([
            CategorizationUpdate(id: CatHarness.id("s1"), categoryID: CatHarness.dining, source: .memory),
            CategorizationUpdate(id: CatHarness.id("s2"), categoryID: CatHarness.dining, source: .suggestion),
        ])
        #expect(n == 0)

        // A user choice for the merchant changes neither rule-tagged row.
        try await h.setManual(CatHarness.groceries, "s1")                 // s1 itself is user-editable...
        #expect(try await h.transaction("s2").categoryID == CatHarness.transport)   // ...but s2 (rule) is not overwritten
        #expect(try await h.transaction("s2").categorySource == .rule)
    }

    @Test func aSuggestionNeverReplacesAnythingAlreadyCategorized() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2])
        try await h.setManual(CatHarness.dining, "b1")
        try await h.store.setTags([CatHarness.groceries], source: .suggestion, forTransactionKey: CatHarness.id("b2").rawValue)
        let n = try await h.store.applyCategorizations([
            CategorizationUpdate(id: CatHarness.id("b1"), categoryID: CatHarness.other, source: .suggestion),
            CategorizationUpdate(id: CatHarness.id("b2"), categoryID: CatHarness.other, source: .suggestion),
        ])
        #expect(n == 0)
        #expect(try await h.transaction("b1").categoryID == CatHarness.dining)
        #expect(try await h.transaction("b2").categorySource == .suggestion)
    }

    // MARK: Never overwrite manual

    @Test func manualRowsSurvivePipelineRunsOtherMerchantsEditsAndReSyncs() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2, netflix, shell])
        try await h.setManual(CatHarness.dining, "b1")
        try await h.setManual(nil, "n1")                                  // a deliberate "Uncategorized"

        // The model would love to retag everything.
        let ai = MockCategorizer.all(CatHarness.other)
        _ = await h.pipeline(ai).run(useAI: true)
        #expect(!ai.askedIDs.contains(CatHarness.id("b1")))
        #expect(!ai.askedIDs.contains(CatHarness.id("n1")))

        // Another merchant's tag, a same-merchant choice, and a re-sync of identical data.
        try await h.setManual(CatHarness.transport, "s1")
        try await h.setManual(CatHarness.groceries, "b2")                 // same merchant as b1, different tag
        try await h.sync([blueBottle1, blueBottle2, netflix, shell], at: 3600)
        _ = await h.pipeline(ai).run(useAI: true)

        let b1 = try await h.transaction("b1")
        #expect(b1.categoryID == CatHarness.dining && b1.categorySource == .manual)
        let n1 = try await h.transaction("n1")
        #expect(n1.categoryID == nil && n1.categorySource == .manual)
        let b2 = try await h.transaction("b2")
        #expect(b2.categoryID == CatHarness.groceries && b2.categorySource == .manual)
        #expect(try await h.transaction("s1").categoryID == CatHarness.transport)
    }

    @Test func reSyncingTheSameDataKeepsSuggestionsAndMemoryTags() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, netflix])
        try await h.setManual(CatHarness.dining, "b1")
        _ = await h.pipeline(MockCategorizer.all(CatHarness.subscriptions)).run(useAI: true)

        let summary = try await h.sync([blueBottle1, netflix], at: 3600)
        #expect(summary.insertedTransactions == 0)
        let n1 = try await h.transaction("n1")
        #expect(n1.isSuggested && n1.categoryID == CatHarness.subscriptions)
        let b1 = try await h.transaction("b1")
        #expect(b1.categorySource == .manual)
    }

    // MARK: Fallback

    @Test func anUnavailableCategorizerLeavesEverythingUncategorizedAndCompletes() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix, shell])
        let outcome = await h.pipeline(UnavailableCategorizer()).run(useAI: true)
        #expect(outcome.aiUnavailable)
        #expect(!outcome.aiRan)
        #expect(outcome.applied == 0)
        #expect(outcome.candidates == 2)
        #expect(outcome.remaining == 2)
        #expect(try await h.transaction("n1").categoryID == nil)

        let unreachable = MockCategorizer.all(CatHarness.dining, available: false)
        _ = await h.pipeline(unreachable).run(useAI: true)
        #expect(unreachable.calls == 0)
    }

    @Test func anEmptyAnswerLeavesRowsAloneAndAnUnknownTagIsIgnored() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix, shell])
        let silent = MockCategorizer { _ in nil }
        let first = await h.pipeline(silent).run(useAI: true)
        #expect(first.aiRan && first.appliedFromAI == 0)

        let invented = MockCategorizer.all("c-invented")
        let second = await h.pipeline(invented).run(useAI: true, scope: .allWithoutRules)
        #expect(second.appliedFromAI == 0)
        #expect(try await h.transaction("n1").categoryID == nil)
    }

    @Test func lowConfidenceResultsAreNotApplied() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix])
        let unsure = MockCategorizer(confidence: 0.1) { _ in .some(CatHarness.subscriptions) }
        let outcome = await h.pipeline(unsure).run(useAI: true)
        #expect(outcome.appliedFromAI == 0)
        #expect(try await h.transaction("n1").categoryID == nil)
    }

    @Test func partialResultsStillApplyWhatWasReturned() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix, shell, ("g1", "TRADER JOES", -50)])
        // Like a rate-limited run: only the first request of the call is answered.
        let partial = MockCategorizer(answersPerCall: 1) { _ in .some(CatHarness.other) }
        let outcome = await h.pipeline(partial).run(useAI: true)
        #expect(outcome.appliedFromAI == 1)
        #expect(outcome.remaining == 2)
        let all = try await h.store.transactions(accountID: nil)
        #expect(all.filter(\.isSuggested).count == 1)
    }

    @Test func aFailingStoreNeverCrashesOrThrows() async {
        let pipeline = CategorizationPipeline(store: FailingStore(), categorizer: MockCategorizer.all(CatHarness.dining))
        let outcome = await pipeline.run(useAI: true)
        #expect(outcome == CategorizationOutcome(candidates: 0, appliedFromAI: 0, aiRan: false, aiUnavailable: false, remaining: 0, issue: .storage))
    }

    // MARK: Progress and chunking

    @Test func progressReportsTotalsThatAddUp() async throws {
        let h = try await CatHarness()
        // 30 distinct merchants -> two chunks (24 + 6).
        let rows: [(String, String, Decimal)] = (0..<30).map { i in
            let name = "SHOP Q" + String(UnicodeScalar(UInt8(97 + i / 26))) + String(UnicodeScalar(UInt8(97 + i % 26)))
            return ("p\(i)", name, -5)
        }
        try await h.sync(rows)
        let ai = MockCategorizer.all(CatHarness.groceries)
        let recorder = ProgressRecorder()
        let outcome = await h.pipeline(ai).run(useAI: true) { done, total in recorder.record(done, total) }

        #expect(ai.calls == 2)
        #expect(recorder.all == [[0, 30], [24, 30], [30, 30]])
        #expect(outcome.appliedFromAI == 30)
    }

    @Test func backgroundStyleRunsAreBounded() async throws {
        let h = try await CatHarness()
        let rows: [(String, String, Decimal)] = (0..<10).map { i in
            ("p\(i)", "SHOP Q" + String(UnicodeScalar(UInt8(97 + i))) + "x", -5)
        }
        try await h.sync(rows)
        let ai = MockCategorizer.all(CatHarness.groceries)
        let outcome = await h.pipeline(ai).run(useAI: true, maxAIRows: 4)
        #expect(ai.requests.count == 4)
        #expect(outcome.appliedFromAI == 4)
        #expect(outcome.remaining == 0)
        let next = await h.pipeline(ai).run(useAI: true)
        #expect(next.appliedFromAI == 6) // Bounded work remains pending, without re-asking the first four.
    }
}

// MARK: - Learning loop in the data store

@Suite("Manual transaction tag isolation")
struct MerchantMemoryTests {
    @Test func confirmingASuggestionOnlyLocksTheSelectedTransaction() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2, netflix])
        _ = await h.pipeline(MockCategorizer.byMerchant([bluebottleKey: CatHarness.dining])).run(useAI: true)
        try await h.sync([blueBottle1, blueBottle2, netflix, blueBottle3], at: 3600)
        let before = try await h.store.transactions(accountID: nil).filter { $0.id != CatHarness.id("b1") }
        try await h.setManual(CatHarness.dining, "b1")
        #expect(try await h.transaction("b1").categorySource == .manual)
        #expect(try await h.store.merchantMemoryCount() == 0)
        #expect(try await h.store.transactions(accountID: nil).filter { $0.id != CatHarness.id("b1") } == before)
    }


    @Test func changingATagRepeatedlyDoesNotRetagSiblings() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2])
        try await h.setManual(CatHarness.dining, "b1")
        try await h.setManual(CatHarness.groceries, "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        #expect(try await h.transaction("b1").categoryID == CatHarness.groceries)
        #expect(try await h.transaction("b2").tags.isEmpty)
    }

    @Test func choosingUncategorizedLocksOnlyTheSelectedRow() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1, blueBottle2])
        try await h.setManual(CatHarness.dining, "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        try await h.setManual(nil, "b1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        let b1 = try await h.transaction("b1")
        #expect(b1.categoryID == nil && b1.categorySource == .manual)
        // Locked: the pipeline will not ask about it again.
        let ai = MockCategorizer.all(CatHarness.other)
        _ = await h.pipeline(ai).run(useAI: true)
        #expect(!ai.askedIDs.contains(CatHarness.id("b1")))
    }

    @Test func descriptionsWithNoKeyNeverShareMemory() async throws {
        let h = try await CatHarness()
        try await h.sync([("x1", "***", -5), ("x2", "###", -6)])
        try await h.setManual(CatHarness.dining, "x1")
        #expect(try await h.store.merchantMemoryCount() == 0)
        #expect(try await h.transaction("x2").categoryID == nil)
    }

    @Test func legacyProfilesCannotTagNewRowsEvenAfterReload() async throws {
        let h = try await CatHarness()
        try await h.sync([blueBottle1])
        try h.seedLegacyMemory([CatHarness.dining], merchant: bluebottleKey)
        try await h.sync([blueBottle1, blueBottle2])
        let reloaded = FinanceDataStore(modelContainer: h.container)
        let outcome = await CategorizationPipeline(store: reloaded, categorizer: UnavailableCategorizer()).run(useAI: false)
        #expect(outcome.applied == 0)
        #expect(try await reloaded.transactions(accountID: nil).allSatisfy { $0.tags.isEmpty })
    }

    @Test func legacyMemorySurvivesImportResetWithoutBeingApplied() async throws {
        let h = try await CatHarness()
        try h.seedLegacyMemory([CatHarness.dining], merchant: bluebottleKey)
        try await h.store.eraseSyncedData()
        #expect(try await h.store.merchantMemoryCount() == 1)
        try await h.sync([blueBottle1])
        _ = await h.pipeline(UnavailableCategorizer()).run(useAI: false)
        #expect(try await h.transaction("b1").tags.isEmpty)
    }
}

// MARK: - Controller

@MainActor
@Suite("CategorizationController")
struct CategorizationControllerTests {
    @Test func automaticFailuresAreVisibleButDoNotRetryHistory() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix])
        let ai = MockCategorizer(issue: .schema) { _ in nil }
        let controller = CategorizationController(pipeline: h.pipeline(ai), preferences: InMemoryCategorizationPreferences())
        await controller.afterSync()
        #expect(controller.phase == .failed(CategorizationIssue.schema.message))
        #expect(controller.modelNote == CategorizationIssue.schema.message)
        #expect(controller.statusText == "AI tagging couldn't finish.")
        await controller.afterSync()
        #expect(ai.calls == 1)
        await controller.retagAllWithAI()
        #expect(ai.calls == 2)
    }

    @Test func enablingAutoTaggingDoesNotBackfillTransactionsImportedWhileOff() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix])
        let ai = MockCategorizer.all(CatHarness.other)
        let prefs = InMemoryCategorizationPreferences(isAIEnabled: false)
        let controller = CategorizationController(pipeline: h.pipeline(ai), preferences: prefs)
        await controller.afterSync()
        controller.setAIEnabled(true)
        await controller.afterSync()
        #expect(ai.calls == 0)
        try await h.sync([netflix, shell])
        await controller.afterSync()
        #expect(ai.askedIDs == [CatHarness.id("s1")])
        #expect(try await h.transaction("n1").tags.isEmpty)
    }

    @Test func explicitRetagCanRunWithAutomaticTaggingOffAndReloadsResults() async throws {
        let h = try await CatHarness()
        try await h.sync([netflix])
        try await h.setManual(CatHarness.dining, "n1")
        let controller = CategorizationController(pipeline: h.pipeline(MockCategorizer.all(CatHarness.other)),
            preferences: InMemoryCategorizationPreferences(isAIEnabled: false))
        var reloads = 0
        controller.onApplied = { reloads += 1 }
        await controller.retagAllWithAI()
        #expect(controller.phase == .finished(applied: 1))
        #expect(reloads == 1)
        #expect(!controller.isAIEnabled)
        #expect(try await h.transaction("n1").tagIDs == [CatHarness.other])
    }

    @Test func preferencesDefaultToOnAndPersistInUserDefaults() {
        let suite = "categorization-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = UserDefaultsCategorizationPreferences(defaults: defaults)
        #expect(preferences.isAIEnabled)
        preferences.isAIEnabled = false
        #expect(!UserDefaultsCategorizationPreferences(defaults: defaults).isAIEnabled)
    }
}
