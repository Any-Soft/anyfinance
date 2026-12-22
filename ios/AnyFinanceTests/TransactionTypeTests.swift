import Foundation
import Testing
@testable import AnyFinance

@Suite("Transaction type edits")
struct TransactionTypeTests {
    @Test @MainActor func editsPersistThroughSyncAndUpdateSpendingWithoutChangingTagsOrAmounts() async throws {
        let h = try await CatHarness()
        let imported: [(String, String, Decimal)] = [("one", "Shop", -5), ("two", "Shop", -6)]
        try await h.sync(imported)
        try await h.setManual(CatHarness.dining, "one")
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let vm = TransactionsViewModel(store: store, appState: AppState())
        let id = CatHarness.id("one")
        try await vm.setTransactionKind(.transfer, for: id)
        #expect(vm.detail(for: id)?.kind == .transfer)
        #expect(vm.detail(for: id)?.amountKind == .transfer)
        #expect(store.transactions.reduce(Decimal.zero) { $0 + SpendingMath.outflow($1) } == 6)
        try await h.sync(imported)
        let reopened = FinanceDataStore(modelContainer: h.container)
        #expect(try await reopened.transactions(accountID: nil).first { $0.id == id }?.kind == .transfer)
        await store.load(force: true)
        let updated = try #require(store.transaction(id))
        #expect(updated.amount == -5)
        #expect(updated.tagIDs == [CatHarness.dining])
        #expect(updated.tagsAreUserSet)
        #expect(store.transaction(CatHarness.id("two"))?.kind == .regular)
        try await vm.setTransactionKind(.regular, for: id)
        #expect(store.transactions.reduce(Decimal.zero) { $0 + SpendingMath.outflow($1) } == 11)
        try await vm.setTransactionKind(.income, for: id)
        #expect(store.transactions.reduce(Decimal.zero) { $0 + SpendingMath.outflow($1) } == 6)
        #expect(try await h.transaction("one").kind == .income)
    }

    @Test @MainActor func missingTransactionDoesNotPublishAnUnsavedType() async throws {
        let h = try await CatHarness()
        try await h.sync([("one", "Shop", -5)])
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let id = CatHarness.id("one")
        // Model the transaction disappearing while its detail remains on screen.
        try await h.store.removeSimpleFINData()
        await #expect(throws: TransactionEditError.self) {
            try await store.setTransactionKind(.transfer, for: id)
        }
        #expect(store.transaction(id)?.kind == .regular)
    }
}
