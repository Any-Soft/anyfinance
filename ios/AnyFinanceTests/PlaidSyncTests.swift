import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@Suite("Plaid /transactions/sync")
struct PlaidSyncTests {
    @Test func manualTransactionTypeSurvivesPendingReplacementAndLaterSync() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let pending = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        try await rig.dataStore.setTransactionKind(.transfer, forTransactionKey: pending.id.rawValue)
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            let posted = try #require(try await rig.dataStore.transactions(accountID: nil).first)
            #expect(posted.kind == .transfer)
            #expect(!posted.isPending)
            #expect(SpendingMath.outflow(posted) == 0)
        }
    }

    @Test func typeOnlyRuleKeepsProviderTagThroughPostingAndRefresh() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        let rule = CategorizationRule(pattern: "Corner Cafe", match: .exact, kind: .transfer)
        try await rig.dataStore.saveRule(rule, applyToExisting: false)
        for fixture in ["plaid_sync_pending", "plaid_sync_posted", "plaid_sync_posted"] {
            try rig.server.enqueue("/transactions/sync", fixture)
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            let row = try #require(try await rig.dataStore.transactions(accountID: nil).first)
            #expect(row.kind == .transfer)
            #expect(row.kindRuleID == rule.id)
            #expect(row.tagSource == .provider)
            #expect(!row.tagIDs.isEmpty)
            #expect(SpendingMath.outflow(row) == 0)
        }
    }

    @Test @MainActor func typeBackfillPreservesEarlierTagRuleWhenPlaidChangesTheTransactionID() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try await rig.dataStore.seedCategoriesIfNeeded()
        let tagRule = CategorizationRule(pattern: "Corner", match: .contains,
                                         categoryID: CatHarness.groceries.rawValue, createdAt: .distantPast)
        try await rig.dataStore.saveRule(tagRule, applyToExisting: false)
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let typeRule = CategorizationRule(pattern: "Corner Cafe", match: .exact, kind: .transfer)
        try await rig.dataStore.saveRule(typeRule, applyToExisting: true)
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: rig.dataStore), source: .synced)
        let viewModel = TransactionsViewModel(store: store, appState: AppState())
        for step in 0...2 {
            if step > 0 {
                try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
                try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            }
            await store.load(force: true)
            let row = try #require(store.transactions.first)
            #expect(row.kind == .transfer)
            #expect(row.tagIDs == [CatHarness.groceries])
            let detail = try #require(viewModel.detail(for: row.id))
            #expect(detail.appliedRules.compactMap(\.rule) == [typeRule, tagRule])
        }
    }

    @Test func notesAndAITagsSurvivePendingReplacementAndLaterSync() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try await rig.dataStore.seedCategoriesIfNeeded()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let pending = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        try await rig.dataStore.setNotes("Birthday dinner", forTransactionKey: pending.id.rawValue)
        let ai = MockCategorizer.all(CatHarness.groceries)
        let pipeline = CategorizationPipeline(store: rig.dataStore, categorizer: ai)
        _ = await pipeline.run(useAI: true)
        #expect(ai.calls == 1)
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            _ = await pipeline.run(useAI: true)
            let posted = try #require(try await rig.dataStore.transactions(accountID: nil).first)
            #expect(posted.notes == "Birthday dinner")
            #expect(posted.tagIDs == [CatHarness.groceries])
            #expect(posted.categorySource == .suggestion)
        }
        #expect(ai.calls == 1)
    }

    @Test func chosenDateSurvivesPendingReplacementAndLaterSync() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let pending = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        let chosen = try #require(CalendarDay(storage: "2026-10-31"))
        try await rig.dataStore.setDateOverride(chosen, forTransactionKey: pending.id.rawValue)
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            let rows = try await rig.dataStore.transactions(accountID: nil)
            #expect(rows.count == 1)
            let posted = try #require(rows.first)
            #expect(!posted.isPending)
            #expect(CalendarDay(posted.postedDate) == chosen)
            #expect(posted.bankDate == PlaidDate.parse("2026-11-05"))
        }
        let posted = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        try await rig.dataStore.setDateOverride(nil, forTransactionKey: posted.id.rawValue)
        let restored = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        #expect(restored.postedDate == PlaidDate.parse("2026-11-05"))
        #expect(restored.bankDate == nil)
    }

    @Test func multiTagRuleAndAttributionSurvivePendingToPosted() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try await rig.dataStore.seedCategoriesIfNeeded()
        let tags = [CatHarness.dining, CatHarness.groceries]
        let rule = CategorizationRule(pattern: "Corner Cafe", match: .exact,
                                      categoryIDs: tags.map(\.rawValue), name: "Cafe visits")
        try await rig.dataStore.saveRule(rule, applyToExisting: false)
        for fixture in ["plaid_sync_pending", "plaid_sync_posted"] {
            try rig.server.enqueue("/transactions/sync", fixture)
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            let transaction = try #require(try await rig.dataStore.transactions(accountID: nil).first)
            #expect(transaction.tagIDs == tags)
            #expect(transaction.tags.allSatisfy { $0.ruleID == rule.id && $0.ruleTitle == "Corner Cafe" })
        }
        let transaction = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        try await rig.dataStore.setTags([CatHarness.subscriptions], source: .manual, forTransactionKey: transaction.id.rawValue)
        try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let manual = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        #expect(manual.tagIDs == [CatHarness.subscriptions])
        #expect(manual.tags.allSatisfy { $0.ruleID == nil })
    }

    private func cursors(_ rig: PlaidRig) throws -> [String?] {
        try rig.requests("/transactions/sync").map { try PlaidRig.json($0)["cursor"] as? String }
    }

    private func amount(_ s: String) -> Decimal { Decimal(string: s)! }

    @Test func firstSyncPaginatesPersistsTheFinalCursorAndFlipsAmountSigns() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        // First call has no cursor; second continues from the first page's next_cursor.
        #expect(try cursors(rig) == [nil, "cursor-1"])
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == "cursor-2")

        let all = try await rig.dataStore.transactions(accountID: nil)
        #expect(all.count == 3)
        func tx(_ id: String) throws -> Transaction { try #require(all.first { $0.simplefinId == id }) }
        // Plaid: positive = money out. Ours: positive = money in. tx-1 was modified from 12.34 to 13.00.
        #expect(try tx("tx-1").amount == amount("-13.00"))
        #expect(try tx("tx-2").amount == amount("2500.00"))
        #expect(try tx("tx-3").amount == amount("-45.10"))
        #expect(try tx("tx-2").kind == .income)
        #expect(try tx("tx-1").accountID == AccountID(PlaidTestData.checkingKey))

        // Accounts: credit balances are stored negative (amount owed).
        let accounts = try await rig.dataStore.accounts()
        #expect(accounts.count == 2)
        let card = try #require(accounts.first { $0.name == "Plaid Credit Card" })
        #expect(card.balance == amount("-410"))
        #expect(card.type == .creditCard)
        #expect(card.provider == .plaid)
        #expect(card.creditLimit == amount("2000"))
        #expect(card.mask == "3333")
        // Balances fell back to a snapshot (balance/get wasn't queued): one per account.
        #expect(try await rig.dataStore.snapshotCount() == 2)
    }

    @Test func replayingThePagesDoesNotDuplicate() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        }
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        #expect(try await rig.dataStore.transactions(accountID: nil).count == 3)
        #expect(try await rig.dataStore.accounts().count == 2)
    }

    @Test func removedTransactionsAreDeleted() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_removed")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        let ids = try await rig.dataStore.transactions(accountID: nil).map(\.simplefinId).sorted()
        #expect(ids == ["tx-1", "tx-3"])
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == "cursor-3")
        // The second sync started from the saved cursor.
        #expect(try cursors(rig).last == "cursor-2")
    }

    @Test func pendingToPostedWithANewIdLeavesNoDuplicateAndKeepsUserEdits() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        var rows = try await rig.dataStore.transactions(accountID: nil)
        #expect(rows.map(\.simplefinId) == ["pend-1"])
        #expect(rows[0].isPending)

        let shopping = MockData.categoryID("shopping").rawValue
        try await rig.dataStore.setUserEdits(
            accountKey: PlaidTestData.checkingKey, transactionID: "pend-1",
            merchant: "My Usual Cafe", categoryID: shopping
        )

        try rig.server.enqueue("/transactions/sync", "plaid_sync_posted")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        rows = try await rig.dataStore.transactions(accountID: nil)
        #expect(rows.map(\.simplefinId) == ["post-1"])
        let posted = rows[0]
        #expect(!posted.isPending)
        #expect(posted.merchant == "My Usual Cafe")
        #expect(posted.categoryID == CategoryID(shopping))
        #expect(posted.amount == amount("-20.00"))
    }

    @Test func userEditsSurviveLaterModifiedUpdates() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let other = MockData.categoryID("other").rawValue
        try await rig.dataStore.setUserEdits(
            accountKey: PlaidTestData.checkingKey, transactionID: "tx-1", merchant: "Morning Coffee",
            categoryID: other
        )
        // Same modified record arrives again.
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let row = try #require(try await rig.dataStore.transactions(accountID: nil).first { $0.simplefinId == "tx-1" })
        #expect(row.merchant == "Morning Coffee")
        #expect(row.categoryID == CategoryID(other))
    }

    @Test func personalFinanceCategoryMapsOntoExistingCategoriesAndRawValuesAreKept() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        let all = try await rig.dataStore.transactions(accountID: nil)
        #expect(all.first { $0.simplefinId == "tx-1" }?.categoryID == MockData.categoryID("dining"))
        #expect(all.first { $0.simplefinId == "tx-2" }?.categoryID == MockData.categoryID("income"))
        #expect(all.first { $0.simplefinId == "tx-3" }?.categoryID == MockData.categoryID("groceries"))
        let raw = try #require(try await rig.dataStore.plaidCategoryValues(accountKey: PlaidTestData.checkingKey, transactionID: "tx-1"))
        #expect(raw.primary == "FOOD_AND_DRINK")
        #expect(raw.detailed == "FOOD_AND_DRINK_COFFEE")
    }

    @Test func categoryMapperCoversTheEightHues() {
        let ids = Set([
            PlaidCategoryMapper.categoryID(primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_GROCERIES"),
            PlaidCategoryMapper.categoryID(primary: "FOOD_AND_DRINK", detailed: "FOOD_AND_DRINK_RESTAURANT"),
            PlaidCategoryMapper.categoryID(primary: "TRAVEL", detailed: nil),
            PlaidCategoryMapper.categoryID(primary: "RENT_AND_UTILITIES", detailed: nil),
            PlaidCategoryMapper.categoryID(primary: "GENERAL_MERCHANDISE", detailed: nil),
            PlaidCategoryMapper.categoryID(primary: "ENTERTAINMENT", detailed: "ENTERTAINMENT_TV_AND_MOVIES"),
            PlaidCategoryMapper.categoryID(primary: "INCOME", detailed: nil),
            PlaidCategoryMapper.categoryID(primary: "BANK_FEES", detailed: nil),
        ].compactMap { $0 })
        let known = Set(MockData.defaultCategories.map(\.id.rawValue))
        #expect(ids.count == 8)
        #expect(ids.isSubset(of: known))
        #expect(PlaidCategoryMapper.categoryID(primary: nil, detailed: nil) == nil)
        #expect(PlaidCategoryMapper.kind(primary: "TRANSFER_OUT", amount: -5) == .transfer)
    }

    @Test func mutationDuringPaginationRestartsFromTheCursorThatStartedTheUpdate() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_pending")        // sets cursor-p1
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        try rig.server.enqueue("/transactions/sync", "plaid_sync_mutation_page1") // has_more, next cursor-mid
        try rig.server.enqueue("/transactions/sync", status: 400, "plaid_error_mutation")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_empty")          // restart succeeds
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)

        // pending sync, then: start cursor, mid-loop cursor (errors), RESTART from the start cursor (not cursor-mid).
        #expect(try cursors(rig) == [nil, "cursor-p1", "cursor-mid", "cursor-p1"])
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == "cursor-same")
        // The abandoned page's transaction was never applied.
        let ids = try await rig.dataStore.transactions(accountID: nil).map(\.simplefinId)
        #expect(!ids.contains("tx-m1"))
    }

    @Test func repeatedMutationErrorsGiveUpAndLeaveTheCursorAlone() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        for _ in 0..<PlaidService.maxSyncAttempts {
            try rig.server.enqueue("/transactions/sync", status: 400, "plaid_error_mutation")
        }
        await #expect(throws: PlaidError.syncRetriesExhausted) {
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        }
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == nil)
    }

    @Test func pullToRefreshCallsRefreshThenSync() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/refresh", "plaid_ok")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .manual, now: rig.clock.now)

        let order = rig.paths.filter { $0 == "/transactions/refresh" || $0 == "/transactions/sync" }
        #expect(order == ["/transactions/refresh", "/transactions/sync"])
        let refresh = try #require(rig.requests("/transactions/refresh").first)
        #expect(refresh.timeoutInterval >= 90)
    }

    @Test func launchDoesNotCallRefresh() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        #expect(rig.requests("/transactions/refresh").isEmpty)
    }

    @Test func refreshProductsNotSupportedIsSoft() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/refresh", status: 400, "plaid_error_products_not_supported")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .manual, now: rig.clock.now)
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == "cursor-2")
        #expect(try await rig.dataStore.transactions(accountID: nil).count == 2)
    }

    @Test func loginRequiredMarksTheItemAndStopsFurtherCalls() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", status: 400, "plaid_error_login_required")
        let result = try await rig.service.sync(trigger: .connect)
        guard case .deferred = result else { Issue.record("expected a deferral, got \(result)"); return }

        let stored = try #require(try await rig.dataStore.plaidItems().first)
        #expect(stored.needsReconnect)
        #expect(await rig.service.status().lastError != nil)

        // While flagged, syncs don't touch the network.
        let before = rig.http.requests.count
        _ = try await rig.service.sync(trigger: .connect)
        #expect(rig.http.requests.count == before)

        // Update mode succeeded: error cleared, token unchanged.
        try await rig.service.completeUpdate(itemID: item.itemID)
        #expect(try await rig.dataStore.plaidItems().first?.needsReconnect == false)
        #expect(try rig.secrets.loadAccessToken(itemID: item.itemID)?.reveal() == PlaidTestData.accessToken)
    }

    @Test func manualSyncRefreshesSyncsAndFetchesBalancesOnly() async throws {
        let rig = try PlaidRig()
        try await rig.linkItem()
        try rig.server.enqueue("/transactions/refresh", "plaid_ok")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try rig.server.enqueue("/accounts/balance/get", "plaid_balances")
        let result = try await rig.service.sync(trigger: .manual)
        #expect(result == .synced(rig.clock.now))

        let checking = try #require(try await rig.dataStore.accounts().first { $0.name == "Plaid Checking" })
        #expect(checking.balance == amount("1200"))                      // from /accounts/balance/get
        // The cut products are never requested, even for a card account.
        for path in ["/transactions/recurring/get", "/investments/holdings/get",
                     "/investments/transactions/get", "/liabilities/get"] {
            #expect(rig.requests(path).isEmpty)
        }
    }

    @Test func recentSuccessDefersWithoutNetwork() async throws {
        let rig = try PlaidRig()
        try await rig.linkItem()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        _ = try await rig.service.sync(trigger: .connect)
        let before = rig.http.requests.count
        rig.clock.advance(30)
        #expect(try await rig.service.sync(trigger: .manual) == .deferred(reason: "up to date"))
        #expect(rig.http.requests.count == before)
    }
}
