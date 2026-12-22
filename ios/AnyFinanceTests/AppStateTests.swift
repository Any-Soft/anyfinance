import Testing
@testable import AnyFinance

@MainActor
@Suite("Shared navigation and sheets")
struct AppStateTests {
    @Test func startsOnDashboard() {
        let state = AppState()
        #expect(state.destination == .dashboard)
        #expect(state.navigationPath.isEmpty)
        #expect(state.selectedTransactionID == nil)
    }

    @Test func transactionSheetsKeepTheirOpeningDestination() {
        for destination in Destination.pages {
            let state = AppState()
            state.select(destination)
            state.openTransaction("TRN-1")
            #expect(state.destination == destination)
            #expect(state.navigationPath.isEmpty)
            #expect(state.selectedTransactionID == "TRN-1")
            state.selectedTransactionID = nil
            #expect(state.destination == destination)
            #expect(state.navigationPath.isEmpty)
        }
    }

    @Test func dismissingTransactionSheetPreservesNestedAccountAndTagDetails() {
        let state = AppState()
        state.select(.accounts)
        state.openAccount("ACT-1")
        state.openTag("TAG-1")
        state.openTransaction("TRN-1")
        #expect(state.navigationPath == [.account("ACT-1"), .tag("TAG-1")])
        state.selectedTransactionID = nil
        #expect(state.selectedTagID == "TAG-1")
        state.navigationPath.removeLast()
        #expect(state.selectedAccountID == "ACT-1")
        #expect(state.destination == .accounts)
    }

    @Test func rowBindingsKeepModalAndNavigationSelectionSeparate() {
        let state = AppState()
        state.selectedAccountID = "ACT-1"
        state.selectedAccountID = nil
        state.selectedTagID = "TAG-1"
        state.selectedTransactionID = "TRN-1"
        #expect(state.navigationPath == [.tag("TAG-1")])
        state.selectedTransactionID = nil
        #expect(state.selectedTagID == "TAG-1")
    }

    @Test func repeatedOpeningDoesNotDuplicateTheSameDetail() {
        let state = AppState()
        state.openTransaction("TRN-1")
        state.openTransaction("TRN-1")
        #expect(state.navigationPath.isEmpty)
        #expect(state.selectedTransactionID == "TRN-1")
    }

    @Test func explicitDestinationChangesClearDetailsButKeepFiltersAndChartState() {
        let state = AppState()
        state.transactionFilter = .pending
        state.searchText = "coffee"
        state.selectedSpendingDay = 7
        state.openTransaction("TRN-1")
        state.destinationSelection = .accounts
        #expect(state.navigationPath.isEmpty)
        #expect(state.selectedTransactionID == nil)
        #expect(state.transactionFilter == .pending)
        #expect(state.searchText == "coffee")
        #expect(state.selectedSpendingDay == 7)
    }

    @Test func tagPickerPreservesTheUnderlyingStack() {
        let state = AppState()
        state.openTag("TAG-1")
        state.transactionTagEditorID = "TRN-1"
        state.transactionTagEditorID = nil
        #expect(state.destination == .dashboard)
        #expect(state.navigationPath == [.tag("TAG-1")])
    }

    @Test func searchFinishesDismissingBeforeShowingTransactionSheet() {
        let state = AppState()
        state.openTag("TAG-1")
        state.isSearchPresented = true
        state.openTransaction("TRN-1")
        #expect(!state.isSearchPresented)
        #expect(state.selectedTransactionID == nil)
        state.completeSearchDismissal()
        #expect(state.selectedTransactionID == "TRN-1")
        #expect(state.navigationPath == [.tag("TAG-1")])
        state.selectedTransactionID = nil
        state.completeSearchDismissal()
        #expect(state.selectedTransactionID == nil)
    }

    @Test func openingTheTransactionsAccountDismissesTheSheet() {
        let state = AppState()
        state.openTransaction("TRN-1")
        state.openAccount("ACT-1")
        #expect(state.selectedTransactionID == nil)
        #expect(state.navigationPath == [.account("ACT-1")])
        #expect(state.destination == .dashboard)
    }

    @Test func destinationsAndFiltersContainOnlyTheRequestedScope() {
        #expect(Destination.allCases.map(\.rawValue) == ["dashboard", "transactions", "tags", "recurring", "accounts", "settings"])
        #expect(TransactionFilter.Status.allCases.map(\.rawValue) == ["all", "pending", "posted"])
    }

    @Test func accountGroupsStartClosedAndExpandIndependently() {
        let state = AppState()
        let groups = Set(AccountType.sections)
        #expect(state.collapsedAccountGroups == groups)
        state.toggleAccountGroup(.creditCard)
        #expect(state.collapsedAccountGroups == groups.subtracting([.creditCard]))
        state.toggleAccountGroup(.creditCard)
        #expect(state.collapsedAccountGroups == groups)
    }
}
