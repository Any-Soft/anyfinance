import Foundation
import Testing
@testable import AnyFinance

@Suite("Account and card rule conditions")
struct AccountRuleTests {
    private func simpleFINSet() -> SFAccountSet {
        SFAccountSet(protocolVersion: 1, messages: [], accounts: ["card-a", "checking-b"].map { id in
            SFAccount(id: id, name: id, currency: "USD", balance: 100,
                      transactions: [SFTransaction(id: "coffee", posted: TestData.t0, amount: -5,
                                                   description: "Blue Bottle Coffee", pending: false)])
        })
    }

    @Test func previewBackfillAndEditsKeepTheAccountCondition() async throws {
        let rig = try PlaidRig()
        let store = rig.dataStore
        try await store.seedCategoriesIfNeeded()
        _ = try await store.apply(simpleFINSet(), syncedAt: TestData.t0, fetchStart: .distantPast)
        let tag = try #require(try await store.categories().first?.id)
        var draft = RuleDraft()
        draft.matchBy = .both
        draft.pattern = "Coffee"
        draft.categoryIDs = [tag]
        draft.accountIDs = [AccountID("card-a")]
        let rows = try await store.transactions(accountID: nil)
        #expect(draft.applicableTransactions(in: rows, rules: []).map(\.accountID) == [AccountID("card-a")])
        var rule = try #require(draft.rule)
        try await store.saveRule(rule, applyToExisting: true)
        #expect(try await store.transactions(accountID: AccountID("card-a")).first?.tagIDs == [tag])
        #expect(try await store.transactions(accountID: AccountID("checking-b")).first?.tags.isEmpty == true)
        rule.accountIDs = ["checking-b"]
        try await store.saveRule(rule, applyToExisting: true)
        let reloaded = FinanceDataStore(modelContainer: store.modelContainer)
        #expect(try await reloaded.rules().first?.accountIDs == ["checking-b"])
        #expect(try await reloaded.transactions(accountID: AccountID("checking-b")).first?.tagIDs == [tag])
        try await store.removeSimpleFINData()
        #expect(try await store.rules().first?.accountIDs == ["checking-b"])
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "new-account", rules: [rule]) == nil)
    }

    @Test func matchModeIsInferredFromSavedConditions() {
        #expect(RuleDraft().matchBy == .account)
        let account = CategorizationRule(pattern: "  ", match: .contains, categoryID: "tag", accountIDs: ["unavailable"])
        let title = CategorizationRule(pattern: "Coffee", match: .exact, categoryID: "tag")
        let both = CategorizationRule(pattern: "Coffee", match: .exact, categoryID: "tag", accountIDs: ["a"])
        #expect(RuleDraft(rule: account).matchBy == .account)
        #expect(RuleDraft(rule: account).rule?.accountIDs == ["unavailable"])
        #expect(RuleDraft(rule: title).matchBy == .title)
        #expect(RuleDraft(rule: both).matchBy == .both)
    }

    @Test(arguments: RuleDraft.MatchBy.allCases, [(false, false), (false, true), (true, false), (true, true)])
    func eachModeRequiresItsVisibleConditions(mode: RuleDraft.MatchBy, conditions: (Bool, Bool)) {
        let (hasTitle, hasAccount) = conditions
        var draft = RuleDraft()
        draft.matchBy = mode
        draft.pattern = hasTitle ? " Coffee " : " \n "
        draft.accountIDs = hasAccount ? [AccountID("a")] : []
        draft.categoryIDs = [CatHarness.dining]
        let valid = (!mode.usesTitle || hasTitle) && (!mode.usesAccount || hasAccount)
        #expect((draft.rule != nil) == valid)
        draft.categoryIDs = []
        #expect(draft.rule == nil)
    }

    @Test func changingModeIgnoresHiddenCriteriaAndRestoresDraftChoices() throws {
        var draft = RuleDraft()
        draft.pattern = " Coffee "
        draft.match = .exact
        draft.accountIDs = [AccountID("b"), AccountID("a")]
        draft.categoryIDs = [CatHarness.dining]
        let accountOnly = try #require(draft.rule)
        #expect(accountOnly.pattern.isEmpty)
        #expect(accountOnly.accountIDs == ["a", "b"])
        #expect(RuleEngine.firstMatch(merchant: "Groceries", description: "", accountID: "a", rules: [accountOnly]) != nil)
        draft.matchBy = .title
        let titleOnly = try #require(draft.rule)
        #expect(titleOnly.pattern == "Coffee")
        #expect(titleOnly.accountIDs.isEmpty)
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "c", rules: [titleOnly]) != nil)
        draft.matchBy = .both
        let both = try #require(draft.rule)
        #expect(both.pattern == "Coffee")
        #expect(both.accountIDs == ["a", "b"])
        #expect(both.match == .exact)
        #expect(both.id == accountOnly.id && both.createdAt == accountOnly.createdAt)
        #expect(RuleEngine.firstMatch(merchant: "Groceries", description: "", accountID: "a", rules: [both]) == nil)
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "c", rules: [both]) == nil)
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "b", rules: [both]) != nil)
    }

    @Test func previewUsesOnlyTheChosenMode() async throws {
        let rig = try PlaidRig()
        _ = try await rig.dataStore.apply(simpleFINSet(), syncedAt: TestData.t0, fetchStart: .distantPast)
        let rows = try await rig.dataStore.transactions(accountID: nil)
        var draft = RuleDraft()
        draft.accountIDs = [AccountID("card-a")]
        draft.categoryIDs = [CatHarness.dining]
        draft.pattern = "No match"
        #expect(draft.applicableTransactions(in: rows, rules: []).count == 1)
        draft.matchBy = .both
        #expect(draft.applicableTransactions(in: rows, rules: []).isEmpty)
        draft.pattern = "Coffee"
        #expect(draft.applicableTransactions(in: rows, rules: []).count == 1)
        draft.matchBy = .title
        #expect(draft.applicableTransactions(in: rows, rules: []).count == 2)
    }

    @Test func cardOnlyRulesNeedNoTitleAndCanBeAppliedToHistory() async throws {
        let rig = try PlaidRig()
        try await rig.dataStore.seedCategoriesIfNeeded()
        _ = try await rig.dataStore.apply(simpleFINSet(), syncedAt: TestData.t0, fetchStart: .distantPast)
        var draft = RuleDraft()
        draft.categoryIDs = [CatHarness.dining]
        #expect(draft.rule == nil) // No accidental global match.
        draft.accountIDs = [AccountID("card-a")]
        let rule = try #require(draft.rule)
        try await rig.dataStore.saveRule(rule, applyToExisting: true)
        let reloaded = FinanceDataStore(modelContainer: rig.dataStore.modelContainer)
        #expect(try await reloaded.rules().first?.pattern == "")
        #expect(try await reloaded.transactions(accountID: AccountID("card-a")).first?.tagIDs == [CatHarness.dining])
        #expect(try await reloaded.transactions(accountID: AccountID("checking-b")).first?.tags.isEmpty == true)
        #expect(RuleEngine.firstMatch(merchant: "Any merchant", description: "", accountID: "card-a", rules: [rule]) == rule)
        #expect(RuleEngine.firstMatch(merchant: "Any merchant", description: "", accountID: "missing", rules: [rule]) == nil)
    }

    @Test func multipleAccountsUseORWhileMerchantAndAccountUseAND() {
        let rule = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: "tag", accountIDs: ["a", "b"])
        for account in ["a", "b"] {
            #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: account, rules: [rule]) == rule)
            #expect(RuleEngine.firstMatch(merchant: "Groceries", description: "", accountID: account, rules: [rule]) == nil)
        }
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "c", rules: [rule]) == nil)
        var unrestricted = rule
        unrestricted.accountIDs = []
        #expect(RuleEngine.firstMatch(merchant: "Coffee", description: "", accountID: "c", rules: [rule, unrestricted]) == unrestricted)
    }

    @Test(arguments: AccountProvider.allCases, [false, true])
    func futureImportsRespectTheSelectedAccount(provider: AccountProvider, cardOnly: Bool) async throws {
        let rig = try PlaidRig()
        let store = rig.dataStore
        try await store.seedCategoriesIfNeeded()
        let tag = try #require(try await store.categories().first?.id)
        let walletAccounts = [WalletTestData.account(), WalletTestData.account()]
        let keys: [String]
        switch provider {
        case .simpleFIN: keys = ["card-a", "checking-b"]
        case .plaid: keys = ["plaid:card-a", "plaid:checking-b"]
        case .financeKit: keys = walletAccounts.map(\.key)
        }
        let rule = CategorizationRule(pattern: cardOnly ? "" : "Coffee", match: .contains,
                                      categoryIDs: [tag.rawValue], kind: .transfer, accountIDs: [keys[0]])
        let otherTag = try #require(try await store.categories().first { $0.id != tag }?.id)
        let olderRule = CategorizationRule(pattern: rule.pattern, match: .contains, categoryID: otherTag.rawValue,
                                           createdAt: .distantPast, accountIDs: [keys[0]])
        try await store.saveRule(olderRule, applyToExisting: false)
        try await store.saveRule(rule, applyToExisting: false)
        switch provider {
        case .simpleFIN:
            _ = try await store.apply(simpleFINSet(), syncedAt: TestData.t0, fetchStart: .distantPast)
        case .plaid:
            let item = try await rig.linkItem()
            let accounts = try ["card-a", "checking-b"].map { try PlaidRig.accountDTO($0, name: $0, current: 100) }
            let rows = try ["card-a", "checking-b"].map { id in
                try PlaidClient.decoder().decode(PlaidTransactionDTO.self, from: Data("""
                {"account_id":"\(id)","transaction_id":"coffee-\(id)","amount":5,"date":"2026-11-15","name":"Blue Bottle Coffee"}
                """.utf8))
            }
            let payload = PlaidSyncPayload(added: rows, accounts: accounts, finalCursor: "account-rules")
            _ = try await store.applyPlaidSync(itemID: item.itemID, payload: payload, syncedAt: TestData.t0)
        case .financeKit:
            try await store.connectWallet()
            let session = try await store.walletConnection().sessionID
            var changes: [UUID: WalletTransaction.Changes] = [:]
            for account in walletAccounts {
                var row = WalletTestData.transaction(account: account)
                row.merchant = "Blue Bottle Coffee"
                changes[account.id] = .init(upserted: [row])
            }
            try await store.applyWalletSync(accounts: walletAccounts, balances: [], changes: changes, sessionID: session, at: TestData.t0)
        }
        let rows = try await store.transactions(accountID: nil)
        #expect(rows.count == 2)
        #expect(rows.first { $0.accountID.rawValue == keys[0] }?.kind == .transfer)
        #expect(rows.first { $0.accountID.rawValue == keys[0] }?.kindRuleID == rule.id)
        #expect(rows.first { $0.accountID.rawValue == keys[1] }?.kindRuleID == nil)
        #expect(rows.first { $0.accountID.rawValue == keys[0] }?.tags.first?.ruleID == rule.id)
        #expect(rows.first { $0.accountID.rawValue == keys[1] }?.tags.allSatisfy { $0.ruleID != rule.id } == true)
        let ai = MockCategorizer.all(CatHarness.groceries)
        let pipeline = CategorizationPipeline(store: store, categorizer: ai)
        _ = await pipeline.run(useAI: true)
        #expect(ai.askedIDs == Set(rows.filter { $0.accountID.rawValue == keys[1] }.map(\.id)))
        _ = await pipeline.run(useAI: true)
        #expect(ai.calls == 1)

    }
}
