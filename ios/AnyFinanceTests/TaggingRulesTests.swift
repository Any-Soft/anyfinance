import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@Suite("Tagging rule management")
struct TaggingRulesTests {
    private let dining = CatHarness.dining
    private let groceries = CatHarness.groceries

    @Test @MainActor func typeOnlyRuleBackfillsBothSidesWithoutTouchingTagsOrManualTypes() async throws {
        let h = try await CatHarness()
        try await h.sync([("debit", "IO AUTOPAY", -60), ("credit", "IO Autopay", 60),
                          ("manual", "IO Autopay", -10), ("purchase", "Coffee", -60)])
        try await h.setManual(dining, "debit")
        try await h.store.setTags([groceries], source: .provider, forTransactionKey: CatHarness.id("credit").rawValue)
        try await h.store.setTransactionKind(.regular, forTransactionKey: CatHarness.id("manual").rawValue)
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        var draft = RuleDraft()
        draft.matchBy = .title
        draft.pattern = "IO Autopay"
        #expect(draft.rule == nil)
        draft.kind = .transfer
        let rule = try #require(draft.rule)
        #expect(rule.tagIDs.isEmpty)
        #expect(draft.applicableTransactions(in: store.transactions, rules: []).map(\.simplefinId) == ["debit", "credit"])
        try await store.saveRule(rule, applyToExisting: false)
        #expect(store.transaction(CatHarness.id("debit"))?.kind == .regular)
        try await store.saveRule(rule, applyToExisting: true)
        let viewModel = TransactionsViewModel(store: store, appState: AppState())
        for reload in [false, true] {
            if reload { await store.load(force: true) }
            #expect(store.rules == [rule])
            #expect(RuleDraft(rule: store.rules.first).rule == rule)
            let debit = try #require(store.transaction(CatHarness.id("debit")))
            let credit = try #require(store.transaction(CatHarness.id("credit")))
            #expect(debit.kind == .transfer && credit.kind == .transfer)
            #expect(debit.tagIDs == [dining] && debit.tagSource == .manual)
            #expect(credit.tagIDs == [groceries] && credit.tagSource == .provider)
            #expect(viewModel.detail(for: debit.id)?.appliedRules.first?.rule == rule)
            #expect(SpendingMath.outflow(debit) == 0)
            #expect(store.transaction(CatHarness.id("manual"))?.kind == .regular)
            #expect(store.transaction(CatHarness.id("purchase"))?.kind == .regular)
        }
        try await store.setTransactionKind(.regular, for: CatHarness.id("debit"))
        try await store.saveRule(rule, applyToExisting: true)
        await store.load(force: true)
        #expect(viewModel.detail(for: CatHarness.id("debit"))?.appliedRules.isEmpty == true)
        #expect(store.transaction(CatHarness.id("debit"))?.kind == .regular)
    }

    @Test func combinedRuleHonorsManualFieldsAndSurvivesTagDeletion() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "IO AUTOPAY", -5), ("b", "IO AUTOPAY", -5)])
        try await h.setManual(nil, "a")
        try await h.store.setTransactionKind(.regular, forTransactionKey: CatHarness.id("b").rawValue)
        var rule = CategorizationRule(pattern: "IO Autopay", match: .exact, categoryID: dining.rawValue)
        rule.kind = .transfer
        try await h.store.saveRule(rule, applyToExisting: true)
        #expect(try await h.transaction("a").kind == .transfer)
        #expect(try await h.transaction("a").tags.isEmpty)
        #expect(try await h.transaction("b").kind == .regular)
        #expect(try await h.transaction("b").tagIDs == [dining])
        try await h.store.deleteTag(dining)
        try await h.store.deleteTag(groceries)
        let saved = try #require(try await h.store.rules().first)
        #expect(saved.kind == .transfer && saved.tagIDs.isEmpty)
        try await h.sync([("c", "IO AUTOPAY", -5)])
        #expect(try await h.transaction("c").kind == .transfer)
        #expect(try await h.transaction("c").tags.isEmpty)
        try await h.store.deleteRule(rule.id)
        try await h.sync([("c", "IO AUTOPAY", -5), ("d", "IO AUTOPAY", -5)])
        #expect(try await h.transaction("c").kind == .transfer)
        #expect(try await h.transaction("d").kind == .regular)
    }

    @Test func typeRuleEditsRespectPriorityAndHistoryChoice() async throws {
        let h = try await CatHarness()
        try await h.sync([("old", "PAYMENT", -4)])
        var first = CategorizationRule(pattern: "Payment", match: .contains, kind: .transfer, createdAt: CatHarness.t0)
        try await h.store.saveRule(first, applyToExisting: false)
        try await h.sync([("old", "PAYMENT", -4), ("new", "PAYMENT", -7)])
        #expect(try await h.transaction("old").kind == .regular)
        #expect(try await h.transaction("new").kind == .transfer)
        let second = CategorizationRule(pattern: "Payment", match: .contains, kind: .income, createdAt: CatHarness.t0 + 1)
        try await h.store.saveRule(second, applyToExisting: true)
        first.kind = .regular
        try await h.store.saveRule(first, applyToExisting: true)
        #expect(try await h.transaction("new").kind == .income)
        try await h.store.reorderRules([first.id, second.id])
        try await h.store.saveRule(first, applyToExisting: true)
        #expect(try await h.transaction("new").kind == .regular)
        first.kind = nil
        await #expect(throws: RuleValidationError.missingAction) {
            try await h.store.saveRule(first, applyToExisting: true)
        }
    }

    @Test @MainActor func ruleTagsOnTransfersAgreeAcrossRowsDetailAndPicker() async throws {
        let transaction = VMFixture.tx("transfer", VMFixture.now, dollars: -500,
                                       category: VMFixture.dining, kind: .transfer, merchant: "Transfer to Savings")
        let store = VMFixture.store(transactions: [transaction])
        let state = AppState()
        let transactions = TransactionsViewModel(store: store, appState: state)
        let dashboard = DashboardViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let rule = CategorizationRule(pattern: "Transfer to Savings", match: .exact,
                                      categoryIDs: [VMFixture.groceries.id.rawValue, VMFixture.unusedTag.id.rawValue])
        try await store.saveRule(rule, applyToExisting: true)

        #expect(transactions.tagPicker(for: transaction.id).selection == [VMFixture.groceries.id, VMFixture.unusedTag.id])
        #expect(transactions.sections.flatMap(\.rows).first?.tags.map(\.name) == ["Groceries", "Gifts"])
        #expect(transactions.detail(for: transaction.id)?.tags.map(\.name) == ["Groceries", "Gifts"])
        #expect(dashboard.recentSections.flatMap(\.rows).first?.tags.map(\.name) == ["Groceries", "Gifts"])
        #expect(transactions.detail(for: transaction.id)?.heading == "Transfer transaction")
        #expect(transactions.detail(for: transaction.id)?.appliedRules.first?.rule?.id == rule.id)
        let saved = try #require(store.transaction(transaction.id))
        #expect(saved.kind == .transfer)
        #expect(SpendingMath.outflow(saved) == 0)
    }

    @Test func ruleCreatedFromTransactionTagsFutureMerchantMatchesWithoutBroadening() async throws {
        let h = try await CatHarness()
        try await h.sync([("source", "BLUE BOTTLE COFFEE", -6)])
        var source = try await h.transaction("source")
        source.setAutomaticTags([dining, groceries], source: .suggestion)
        let draft = RuleDraft(transaction: source)
        #expect(draft.matchBy == .both)
        let rule = try #require(draft.rule)
        try await h.store.saveRule(rule, applyToExisting: false)
        try await h.sync([("same", "BLUE BOTTLE COFFEE", -7), ("other", "BLUE BOTTLE COFFEE HOUSE", -9)])
        #expect(try await h.transaction("same").tagIDs == [dining, groceries])
        #expect(try await h.transaction("same").tags.allSatisfy { $0.ruleID == rule.id })
        #expect(try await h.transaction("same").categorySource == .rule)
        #expect(try await h.transaction("other").tags.isEmpty)
    }

    @Test func transactionRulePreservesAllTagsAndRequiresAChoiceOnlyWhenUntagged() async throws {
        let h = try await CatHarness()
        try await h.sync([("source", "BLUE BOTTLE COFFEE", -6)])
        var source = try await h.transaction("source")
        #expect(RuleDraft(transaction: source).rule == nil)
        source.setAutomaticTags([dining, groceries], source: .suggestion)
        let draft = RuleDraft(transaction: source)
        #expect(draft.rule?.tagIDs == [dining, groceries])
        #expect(draft.rule?.accountIDs == [source.accountID.rawValue])
        #expect(draft.applicableTransactions(in: [source], rules: []).map(\.id) == [source.id])
    }

    @Test func legacySingleTagRecordsStillLoadAsRules() {
        let record = RuleRecord(name: "Coffee", pattern: "Coffee", match: .contains,
                                categoryID: dining.rawValue, createdAt: CatHarness.t0)
        #expect(record.categoryIDs.isEmpty)
        #expect(record.toRule().accountIDs.isEmpty)
        #expect(record.toRule().tagIDs == [dining])
    }

    @Test @MainActor func multiTagRulesRetainAttributionAfterReloadAndClearItAfterManualEdits() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "BLUE BOTTLE", -6)])
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let rule = CategorizationRule(pattern: "Blue Bottle", match: .contains,
                                      categoryIDs: [dining.rawValue, groceries.rawValue], name: "Coffee shops")
        try await store.saveRule(rule, applyToExisting: true)
        let viewModel = TransactionsViewModel(store: store, appState: AppState())
        #expect(viewModel.detail(for: CatHarness.id("a"))?.appliedRules.first?.rule == rule)
        #expect(store.transactions.first?.tagIDs == [dining, groceries])
        await store.load(force: true)
        #expect(store.rules.first?.tagIDs == [dining, groceries])
        #expect(viewModel.detail(for: CatHarness.id("a"))?.appliedRules.first?.title == "Blue Bottle")
        #expect(store.transactions.first?.tags.allSatisfy { $0.ruleID == rule.id } == true)
        try await store.deleteRule(rule.id)
        #expect(viewModel.detail(for: CatHarness.id("a"))?.appliedRules.first?.rule == nil)
        #expect(viewModel.detail(for: CatHarness.id("a"))?.appliedRules.first?.title == "Blue Bottle")
        try await h.store.setTags([dining], source: .manual, forTransactionKey: CatHarness.id("a").rawValue)
        await store.load(force: true)
        #expect(viewModel.detail(for: CatHarness.id("a"))?.appliedRules.isEmpty == true)
        #expect(store.transactions.first?.tags.allSatisfy { $0.ruleID == nil && $0.ruleTitle == nil } == true)
    }

    @Test func deletingOneRuleTagKeepsTheRemainingTagsAndAutomation() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "BLUE BOTTLE", -6)])
        let rule = CategorizationRule(pattern: "Blue Bottle", match: .contains,
                                      categoryIDs: [dining.rawValue, groceries.rawValue])
        try await h.store.saveRule(rule, applyToExisting: true)
        try await h.store.deleteTag(dining)
        #expect(try await h.store.rules().first?.tagIDs == [groceries])
        #expect(try await h.transaction("a").tagIDs == [groceries])
        #expect(try await h.transaction("a").tags.first?.ruleID == rule.id)
        try await h.sync([("b", "BLUE BOTTLE", -7)])
        #expect(try await h.transaction("b").tagIDs == [groceries])
        try await h.store.deleteTag(groceries)
        #expect(try await h.store.rules().isEmpty)
        #expect(try await h.transaction("a").tags.isEmpty)
    }

    @Test func createEditDeleteSurviveRepositoryReloadAndKeepOrder() async throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let disk = FinanceDataStore(modelContainer: container)
        try await disk.seedCategoriesIfNeeded()
        let first = CategorizationRule(pattern: "  Blue Bottle  ", match: .contains, categoryID: dining.rawValue,
                                       id: "first", name: "Coffee", createdAt: CatHarness.t0)
        let second = CategorizationRule(pattern: "Whole Foods", match: .exact, categoryID: groceries.rawValue,
                                        id: "second", createdAt: CatHarness.t0 + 1)
        try await disk.saveRule(first, applyToExisting: false)
        try await disk.saveRule(second, applyToExisting: false)
        var edited = first
        edited.name = "Coffee shops"
        edited.pattern = "BLUE BOTTLE COFFEE"
        edited.match = .exact
        edited.categoryID = groceries.rawValue
        try await disk.saveRule(edited, applyToExisting: false)

        let reloaded = FinanceDataStore(modelContainer: container)
        let rules = try await reloaded.rules()
        #expect(rules.map(\.id) == ["second", "first"])
        #expect(rules[1] == edited)
        try await reloaded.deleteRule(first.id)
        #expect(try await disk.rules().map(\.id) == ["second"])
    }

    @Test func explicitApplicationRespectsManualTagsAndFirstMatchingRule() async throws {
        let h = try await CatHarness()
        try await h.sync([
            ("a", "BLUE BOTTLE COFFEE", -6), ("b", "BLUE BOTTLE COFFEE", -7),
            ("c", "BLUE BOTTLE COFFEE", -8), ("d", "WHOLE FOODS", -9)
        ])
        try await h.store.setTags([groceries], source: .manual, forTransactionKey: CatHarness.id("b").rawValue)
        try await h.store.setTags([], source: .manual, forTransactionKey: CatHarness.id("c").rawValue)
        let rule = CategorizationRule(pattern: "Blue Bottle", match: .contains, categoryID: dining.rawValue, createdAt: CatHarness.t0)
        try await h.store.saveRule(rule, applyToExisting: false)
        #expect(try await h.transaction("a").categoryID == nil) // Editing b and saving a rule do not back-apply tags.
        try await h.store.saveRule(rule, applyToExisting: true)
        #expect(try await h.transaction("a").categoryID == dining)
        #expect(try await h.transaction("a").categorySource == .rule)
        #expect(try await h.transaction("b").categoryID == groceries)
        #expect(try await h.transaction("c").tags.isEmpty)
        #expect(try await h.transaction("c").tagsAreUserSet)
        #expect(try await h.transaction("d").tags.isEmpty)

        let later = CategorizationRule(pattern: "COFFEE", match: .contains, categoryID: groceries.rawValue, createdAt: CatHarness.t0 + 1)
        try await h.store.saveRule(later, applyToExisting: true)
        #expect(try await h.transaction("a").categoryID == groceries)
        var edited = rule
        edited.categoryID = CatHarness.subscriptions.rawValue
        try await h.store.saveRule(edited, applyToExisting: true)
        #expect(try await h.transaction("a").categoryID == groceries) // Editing keeps its lower priority.
        try await h.store.deleteRule(rule.id)
        #expect(try await h.transaction("a").categoryID == groceries) // Delete keeps historical tags.
    }

    @Test func invalidEditsDoNotChangeTheSavedRuleOrTransactions() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "BLUE BOTTLE", -6)])
        let rule = CategorizationRule(pattern: "Blue Bottle", match: .contains, categoryID: dining.rawValue)
        try await h.store.saveRule(rule, applyToExisting: true)
        var invalid = rule
        invalid.pattern = "   "
        await #expect(throws: RuleValidationError.emptyPattern) {
            try await h.store.saveRule(invalid, applyToExisting: true)
        }
        invalid = rule
        invalid.categoryIDs = [dining.rawValue, "deleted-tag"]
        await #expect(throws: RuleValidationError.missingTag) {
            try await h.store.saveRule(invalid, applyToExisting: true)
        }
        #expect(try await h.store.rules() == [rule])
        #expect(try await h.transaction("a").categoryID == dining)
    }

    @Test func futureSyncUsesCreatedAndEditedRulesAndStopsAfterDeletion() async throws {
        let h = try await CatHarness()
        var rule = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: dining.rawValue)
        try await h.store.saveRule(rule, applyToExisting: false)
        try await h.sync([("a", "BLUE BOTTLE COFFEE", -6)])
        #expect(try await h.transaction("a").categoryID == dining)
        rule.categoryID = groceries.rawValue
        try await h.store.saveRule(rule, applyToExisting: false)
        try await h.sync([("b", "BLUE BOTTLE COFFEE", -7)])
        #expect(try await h.transaction("b").categoryID == groceries)
        try await h.store.deleteRule(rule.id)
        try await h.sync([("c", "BLUE BOTTLE COFFEE", -8)])
        #expect(try await h.transaction("c").tags.isEmpty)
    }

    @Test @MainActor func observableStorePersistsRulesAndUpdatesRowsOnlyWhenRequested() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "BLUE BOTTLE", -6)])
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let rule = CategorizationRule(pattern: "Blue Bottle", match: .contains, categoryID: dining.rawValue)
        try await store.saveRule(rule, applyToExisting: false)
        #expect(store.rules == [rule])
        #expect(store.transactions.first?.tags.isEmpty == true)
        try await store.saveRule(rule, applyToExisting: true)
        #expect(store.transactions.first?.categoryID == dining)
        await store.load(force: true)
        #expect(store.rules == [rule])
        #expect(store.transactions.first?.categoryID == dining)
        try await store.deleteRule(rule.id)
        await store.load(force: true)
        #expect(store.rules.isEmpty)
        #expect(store.transactions.first?.categoryID == dining)
    }

    @Test func previewMatchesStoragePolicyAndExcludesEarlierRuleMatches() async throws {
        let h = try await CatHarness()
        try await h.sync([("a", "CAFÉ BLUE BOTTLE", -6), ("b", "BLUE BOTTLE COFFEE", -7)])
        let earlier = CategorizationRule(pattern: "Cafe Blue Bottle", match: .exact, categoryID: groceries.rawValue, createdAt: CatHarness.t0)
        var draft = RuleDraft(rule: CategorizationRule(pattern: "blue bottle", match: .contains, categoryID: dining.rawValue, createdAt: .distantPast))
        draft.matchBy = .title
        draft.pattern = "blue bottle"
        draft.categoryIDs = [dining]
        #expect(draft.applicableTransactions(in: try await h.store.transactions(accountID: nil), rules: [earlier]).map(\.simplefinId) == ["b"])
        draft.pattern = "  "
        #expect(draft.rule == nil)
    }

    @Test func dragPrioritySurvivesReloadAndEditsAndNewRulesStartAtTop() async throws {
        let h = try await CatHarness()
        let old = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: dining.rawValue, id: "old", createdAt: CatHarness.t0)
        var recent = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: groceries.rawValue, id: "recent", createdAt: CatHarness.t0 + 1)
        try await h.store.saveRule(old, applyToExisting: false)
        try await h.store.saveRule(recent, applyToExisting: false)
        #expect(try await h.store.rules().map(\.id) == ["recent", "old"])
        try await h.sync([("before", "COFFEE", -5)])
        #expect(try await h.transaction("before").categoryID == groceries)

        try await h.store.reorderRules(["old", "recent"])
        #expect(try await h.transaction("before").categoryID == groceries) // Dragging does not retag history.
        let reloaded = FinanceDataStore(modelContainer: h.store.modelContainer)
        #expect(try await reloaded.rules().map(\.id) == ["old", "recent"])
        recent.pattern = "COFFEE"
        try await h.store.saveRule(recent, applyToExisting: false) // Stale draft has no manual priority.
        #expect(try await h.store.rules().map(\.id) == ["old", "recent"])
        let loadedOld = try #require(try await h.store.rules().first)
        #expect(RuleDraft(rule: loadedOld).rule?.priority == 0)
        try await h.sync([("after", "COFFEE", -6)])
        #expect(try await h.transaction("after").categoryID == dining)
        let newest = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: CatHarness.subscriptions.rawValue,
                                        id: "newest", createdAt: CatHarness.t0 + 2)
        try await h.store.saveRule(newest, applyToExisting: true)
        #expect(try await h.store.rules().map(\.id) == ["newest", "old", "recent"])
        #expect(try await h.transaction("after").categoryID == CatHarness.subscriptions)
        await #expect(throws: RuleValidationError.changedRules) { try await h.store.reorderRules(["recent", "old"]) }
        await #expect(throws: RuleValidationError.changedRules) { try await h.store.reorderRules(["old", "old", "recent"]) }
        #expect(try await h.store.rules().map(\.id) == ["newest", "old", "recent"])
    }

    @Test func nativeMoveOffsetsProduceTheSameConflictOrderAsTheList() {
        let rules = (0..<4).map { CategorizationRule(pattern: "Coffee", match: .contains, categoryID: "tag", id: "\($0)") }
        let moved = RuleEngine.moving(rules, from: IndexSet([0, 2]), to: 4)
        #expect(moved.map(\.id) == ["1", "3", "0", "2"])
        #expect(moved.map(\.priority) == [0, 1, 2, 3])
        #expect(RuleEngine.ordered(moved.reversed()).map(\.id) == moved.map(\.id))
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", rules: moved)?.id == "1")
        #expect(RuleEngine.moving(rules, from: IndexSet(integer: 3), to: 0).map(\.id) == ["3", "0", "1", "2"])
    }
}
