import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@Suite("Transaction deletion")
struct TransactionDeletionTests {
    @Test @MainActor func deletionUpdatesTotalsAndClosesOnlyItsSheetAfterSaving() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5), ("two", "Shop", -6)])
        let id = CatHarness.id("one")
        try await h.setManual(CatHarness.dining, "one")
        try await h.store.setNotes("A note", forTransactionKey: id.rawValue)
        try await h.store.saveManualSplitwiseLink(forTransactionKey: id.rawValue, currencyCode: "USD", createdAt: CatHarness.t0)
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let state = AppState()
        state.openTransaction(id)
        let viewModel = TransactionsViewModel(store: store, appState: state)
        let balances = store.accounts.map(\.balance)

        try await viewModel.deleteTransaction(id)

        #expect(state.selectedTransactionID == nil)
        #expect(state.destination == .dashboard)
        #expect(store.transaction(id) == nil)
        #expect(store.allTransactions.map(\.id) == [CatHarness.id("two")])
        #expect(store.transactions.reduce(Decimal.zero) { $0 + SpendingMath.outflow($1) } == 6)
        #expect(store.accounts.map(\.balance) == balances)
        #expect(store.splitwiseLink(for: id) == nil)
        #expect(try await h.store.splitwiseLinks().isEmpty)
        #expect(try await h.store.tagMap()[id.rawValue] == nil)
        #expect(try await h.store.deletedTransactionKeys().contains(id.rawValue))
        try await viewModel.deleteTransaction(id) // repeat is harmless
    }

    @Test @MainActor func failedDeletionKeepsTheTransactionAndSheet() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let state = AppState()
        let id = CatHarness.id("one")
        state.openTransaction(id)
        try await h.store.removeSimpleFINData()
        let viewModel = TransactionsViewModel(store: store, appState: state)
        await #expect(throws: TransactionEditError.self) { try await viewModel.deleteTransaction(id) }
        #expect(state.selectedTransactionID == id)
        #expect(store.transaction(id) != nil)
    }

    @Test func deletionSurvivesReloadAndSimpleFINResyncWithoutAffectingReusedIDs() async throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let store = FinanceDataStore(modelContainer: container)
        let set = try Fixture.accountSet("simplefin_v1_reused_ids")
        _ = try await store.apply(set, syncedAt: CatHarness.t0, fetchStart: .distantPast)
        let key = TransactionKey.make(accountID: "ACT-3001", transactionID: "TX-1")
        try await store.deleteTransaction(forTransactionKey: key)
        let reopened = FinanceDataStore(modelContainer: container)
        _ = try await reopened.apply(set, syncedAt: CatHarness.t0 + 60, fetchStart: .distantPast)
        let rows = try await reopened.transactions(accountID: nil)
        #expect(rows.count == 3)
        #expect(!rows.contains { $0.id.rawValue == key })
        #expect(rows.contains { $0.accountID == "ACT-3002" && $0.simplefinId == "TX-1" })
    }

    @Test(arguments: [true, false])
    func plaidDeletionSurvivesPendingReplacementRemovalsAndReplay(deleteWhilePending: Bool) async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        for fixture in deleteWhilePending ? ["plaid_sync_pending"] : ["plaid_sync_pending", "plaid_sync_posted"] {
            try rig.server.enqueue("/transactions/sync", fixture)
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        }
        let row = try #require(try await rig.dataStore.transactions(accountID: nil).first)
        try await rig.dataStore.deleteTransaction(forTransactionKey: row.id.rawValue)
        for fixture in ["plaid_sync_posted", "plaid_sync_pending", "plaid_sync_posted"] {
            try rig.server.enqueue("/transactions/sync", fixture)
            try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
            #expect(try await rig.dataStore.transactions(accountID: nil).isEmpty)
        }
        #expect(try await rig.dataStore.deletedTransactionKeys().count == 2)
        #expect(try await rig.dataStore.tagMap().isEmpty)
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) != nil)
    }

    @Test func walletDeletionSurvivesUpdatesFullHistoryAndProviderRemoval() async throws {
        let store = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let account = WalletTestData.account()
        var row = WalletTestData.transaction(account: account)
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [row])], sessionID: session, at: CatHarness.t0)
        let key = TransactionKey.make(accountID: account.key, transactionID: row.id.uuidString)
        try await store.deleteTransaction(forTransactionKey: key)
        row.isPending = false
        row.amount = -25
        for changes in [WalletTransaction.Changes(upserted: [row]), .init(deleted: [row.id]), .init(upserted: [row], replacesHistory: true)] {
            try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: changes], sessionID: session, at: CatHarness.t0 + 60)
            #expect(try await store.transactions(accountID: nil).isEmpty)
        }
        #expect(try await store.deletedTransactionKeys().contains(key))
        // Revoking an account removes its retained deletion identities too.
        try await store.applyWalletSync(accounts: [], balances: [], changes: [:], sessionID: session, at: CatHarness.t0 + 120)
        #expect(try await store.deletedTransactionKeys().isEmpty)
    }

    @Test func disconnectAndEraseRemoveDeletionMarkersWithTheirProviderData() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        try await h.store.deleteTransaction(forTransactionKey: CatHarness.id("one").rawValue)
        try await h.store.connectWallet()
        let session = try await h.store.walletConnection().sessionID
        let account = WalletTestData.account()
        let row = WalletTestData.transaction(account: account)
        try await h.store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [row])], sessionID: session, at: CatHarness.t0)
        let walletKey = TransactionKey.make(accountID: account.key, transactionID: row.id.uuidString)
        try await h.store.deleteTransaction(forTransactionKey: walletKey)
        try await h.store.removeSimpleFINData()
        #expect(try await h.store.deletedTransactionKeys() == [walletKey])
        try await h.store.disconnectWallet()
        #expect(try await h.store.deletedTransactionKeys().isEmpty)
        try await h.sync([("one", "Shop", -5)])
        try await h.store.deleteTransaction(forTransactionKey: CatHarness.id("one").rawValue)
        try await h.store.eraseSyncedData()
        #expect(try await h.store.deletedTransactionKeys().isEmpty)
    }

    @Test func addingDeletionStorageMigratesAnExistingDatabaseWithoutLosingHistory() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("AnyFinance-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("history.store")
        func createPreviousStore() async throws {
            let schema = Schema(AppSchema.models.filter { ObjectIdentifier($0) != ObjectIdentifier(TransactionDeletionRecord.self) })
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
            let store = FinanceDataStore(modelContainer: container)
            _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: CatHarness.t0, fetchStart: .distantPast)
        }
        try await createPreviousStore()
        let schema = Schema(AppSchema.models)
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url)])
        let store = FinanceDataStore(modelContainer: container)
        let rows = try await store.transactions(accountID: nil)
        #expect(rows.count == 4)
        try await store.deleteTransaction(forTransactionKey: #require(rows.first).id.rawValue)
        #expect(try await store.transactions(accountID: nil).count == 3)
    }
}
