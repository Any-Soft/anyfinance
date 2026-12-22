import Foundation
import Testing
@testable import AnyFinance

@Suite("Transaction notes")
struct TransactionNotesTests {
    @Test @MainActor func notesSaveReloadAndClearWithoutChangingOtherTransactionsOrTags() async throws {
        let h = try await CatHarness()
        let imported: [(String, String, Decimal)] = [("one", "Shop", -5), ("two", "Shop", -6)]
        try await h.sync(imported)
        try await h.setManual(CatHarness.dining, "one")
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: h.store), source: .synced)
        await store.load()
        let vm = TransactionsViewModel(store: store, appState: AppState())
        try await vm.setNotes("  Birthday gift\nFor Alex  ", for: CatHarness.id("one"))
        #expect(vm.detail(for: CatHarness.id("one"))?.notes == "Birthday gift\nFor Alex")
        try await h.sync(imported)
        await store.load(force: true)
        #expect(vm.detail(for: CatHarness.id("one"))?.notes == "Birthday gift\nFor Alex")
        #expect(vm.detail(for: CatHarness.id("two"))?.notes == nil)
        #expect(try await h.transaction("one").tagIDs == [CatHarness.dining])
        try await vm.setNotes("  \n ", for: CatHarness.id("one"))
        #expect(try await h.transaction("one").notes == nil)
    }
}
