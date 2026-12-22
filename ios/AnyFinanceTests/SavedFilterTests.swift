import Foundation
import Testing
@testable import AnyFinance

@MainActor
@Suite("Saved transaction filters")
struct SavedFilterTests {
    @Test(arguments: [("Coffee", "c.circle"), ("Éating out", "e.circle"), ("💼 Work", "w.circle"), ("2026", "2.circle"), ("日本", "bookmark")])
    func toolbarSymbolsUseReadableInitials(example: (String, String)) {
        let saved = SavedTransactionFilter(id: UUID(), name: example.0, filter: .pending)
        #expect(saved.shortcutSymbol == example.1)
    }

    @Test func everyConditionSurvivesSavingAndRelaunch() throws {
        let suite = "SavedFilterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let filter = TransactionFilter(name: "Café", minimumAmount: Decimal(string: "12.34"), maximumAmount: 50,
                                       tagIDs: ["tag-a", "tag-b"], groupIDs: ["group"], accountIDs: ["removed-account"],
                                       includesUntagged: true, includesUngrouped: true, status: .posted, kind: .regular,
                                       startDate: VMFixture.date(2026, 10, 1), endDate: VMFixture.date(2026, 11, 15))
        let store = SavedFilterStore(defaults: defaults)
        let saved = try store.save(name: "  Work expenses  ", filter: filter)
        #expect(saved.name == "Work expenses")
        let restored = SavedFilterStore(defaults: defaults)
        #expect(restored.filters == [saved])
        #expect(restored.filters.first?.filter == filter)
        // Deleted source IDs stay restrictive instead of silently broadening the preset.
        #expect(restored.filters.first?.filter.accountIDs == ["removed-account"])
    }

    @Test func updateRenameAndDeleteKeepOtherPresetsAndOrder() throws {
        let store = SavedFilterStore()
        let first = try store.save(name: "Coffee", filter: .init(name: "Coffee"))
        let second = try store.save(name: "Pending", filter: .pending)
        let updated = try store.save(name: "Coffee card", filter: .init(name: "Coffee", accountIDs: ["card"]), replacing: first.id)
        #expect(updated.id == first.id)
        #expect(store.filters == [updated, second])
        try store.rename(first.id, to: "Work")
        #expect(store.filters[0].filter == updated.filter)
        #expect(store.filters[0].name == "Work")
        try store.delete(first.id)
        #expect(store.filters == [second])
    }

    @Test func invalidAndDuplicateSavesCannotAlterExistingPresets() throws {
        let store = SavedFilterStore()
        let saved = try store.save(name: "Coffee", filter: .init(name: "Coffee"))
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "coffee ", filter: .pending) }
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: " ", filter: .pending) }
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "Everything", filter: .all) }
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "Invalid", filter: .init(minimumAmount: -1)) }
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "Invalid", filter: .init(minimumAmount: 20, maximumAmount: 10)) }
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "Missing", filter: .pending, replacing: UUID()) }
        #expect(store.filters == [saved])
    }

    @Test func unreadableSavedDataIsNotOverwritten() throws {
        let suite = "SavedFilterTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let data = Data("invalid data".utf8)
        defaults.set(data, forKey: SavedFilterStore.storageKey)
        let store = SavedFilterStore(defaults: defaults)
        #expect(store.loadError != nil)
        #expect(throws: SavedFilterStore.Failure.self) { try store.save(name: "Pending", filter: .pending) }
        #expect(defaults.data(forKey: SavedFilterStore.storageKey) == data)
    }

    @Test func shortcutsOpenTransactionsAndSharedFilterSurvivesPageChanges() {
        let saved = SavedTransactionFilter(id: UUID(), name: "Coffee", filter: .init(name: "Coffee"))
        let state = AppState()
        state.navigationPath = [.account("a")]
        state.selectedTransactionID = TransactionID("transaction")
        state.selectedSpendingDay = 2
        state.applySavedFilter(saved, openTransactions: true)
        #expect(state.destination == .transactions)
        #expect(state.navigationPath.isEmpty && state.selectedTransactionID == nil)
        #expect(state.transactionFilter == saved.filter)
        #expect(state.selectedSavedFilterID == saved.id)
        #expect(state.selectedSpendingDay == nil)
        state.select(.dashboard)
        #expect(state.transactionFilter == saved.filter && state.selectedSavedFilterID == saved.id)
        state.transactionFilter = .all
        #expect(state.selectedSavedFilterID == nil)
    }

    @Test func editingADraftDoesNotMutateTheSavedFilterOrCurrentSelection() throws {
        let store = SavedFilterStore()
        let saved = try store.save(name: "Coffee", filter: .init(name: "Coffee"))
        let state = AppState()
        state.applySavedFilter(saved)
        var draft = TransactionFilterDraft(saved.filter)
        draft.selection.name = "Groceries"
        #expect(store.filters.first == saved)
        #expect(state.transactionFilter == saved.filter)
        #expect(draft.filter?.name == "Groceries")
    }
}
