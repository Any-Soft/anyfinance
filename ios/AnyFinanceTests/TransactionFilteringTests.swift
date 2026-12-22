import Foundation
import Testing
@testable import AnyFinance

@Suite("Combined transaction filters")
struct TransactionFilteringTests {
    private let food = TagGroupID("food")

    @Test func conditionsIntersectAndTagSelectionsMatchAnyAssignment() {
        let dining = Category(id: "dining", name: "Dining", color: .pink, groupID: food)
        let coffee = Category(id: "coffee", name: "Coffee", color: .gold)
        let categories = [dining.id: dining, coffee.id: coffee]
        var transaction = VMFixture.tx("one", VMFixture.now, dollars: -25, pending: true, merchant: "Café Morning")
        transaction.tags = [.init(tagID: dining.id, source: .rule), .init(tagID: coffee.id, source: .rule)]
        var filter = TransactionFilter(name: "cafe", minimumAmount: 25, maximumAmount: 25,
                                       tagIDs: [coffee.id], groupIDs: [food], accountIDs: [transaction.accountID],
                                       status: .pending, kind: .regular)
        #expect(filter.matches(transaction, categories: categories))
        filter.tagIDs = ["other", dining.id]
        #expect(filter.matches(transaction, categories: categories))
        filter.groupIDs = ["other-group"]
        #expect(!filter.matches(transaction, categories: categories))
        filter.groupIDs = [food]
        filter.status = .posted
        #expect(!filter.matches(transaction, categories: categories))
        filter.status = .all
        filter.kind = .transfer
        #expect(!filter.matches(transaction, categories: categories))
        filter.kind = nil
        filter.accountIDs = ["other-account"]
        #expect(!filter.matches(transaction, categories: categories))
    }

    @Test func untaggedAndUngroupedAreDistinctAndAmountUsesMagnitude() {
        var transaction = VMFixture.tx("one", VMFixture.now, dollars: 25)
        #expect(TransactionFilter(minimumAmount: 25, maximumAmount: 25).matches(transaction))
        #expect(TransactionFilter(includesUntagged: true).matches(transaction))
        #expect(!TransactionFilter(includesUngrouped: true).matches(transaction))
        transaction.tags = [.init(tagID: "no-group", source: .rule)]
        #expect(!TransactionFilter(includesUntagged: true).matches(transaction))
        #expect(TransactionFilter(includesUngrouped: true).matches(transaction))
        #expect(!TransactionFilter(minimumAmount: 26).matches(transaction))
        #expect(!TransactionFilter(maximumAmount: 24).matches(transaction))
        #expect(TransactionFilter(name: "ORIGINAL ONE").matches(transaction))
    }

    @Test func dateBoundsIncludeTheWholeLastDay() {
        let day = VMFixture.date(2026, 11, 12)
        let filter = TransactionFilter(startDate: day, endDate: day)
        for hour in [0, 12, 23] {
            #expect(filter.matches(VMFixture.tx("same", VMFixture.date(2026, 11, 12, hour), dollars: -1), calendar: VMFixture.calendar))
        }
        #expect(!filter.matches(VMFixture.tx("before", VMFixture.date(2026, 11, 11, 23), dollars: -1), calendar: VMFixture.calendar))
        #expect(!filter.matches(VMFixture.tx("after", VMFixture.date(2026, 11, 13, 0), dollars: -1), calendar: VMFixture.calendar))
    }

    @Test func draftRejectsInvalidRangesAndPreservesDecimalPrecision() {
        var draft = TransactionFilterDraft(.all, locale: Locale(identifier: "en_US"))
        draft.minimumText = "6.75"
        draft.maximumText = "10.01"
        #expect(draft.filter?.minimumAmount == Decimal(string: "6.75"))
        #expect(draft.filter?.maximumAmount == Decimal(string: "10.01"))
        for invalid in ["12abc", "-1", "1.2.3", "$5"] {
            draft.minimumText = invalid
            #expect(draft.filter == nil)
            #expect(draft.validationMessage != nil)
        }
        draft.minimumText = "11"
        #expect(draft.filter == nil)
        draft.minimumText = ""
        draft.maximumText = ""
        #expect(draft.filter == .all)
        draft.selection.startDate = VMFixture.date(2026, 11, 13)
        draft.selection.endDate = VMFixture.date(2026, 11, 12)
        #expect(draft.filter == nil)

        var german = TransactionFilterDraft(.all, locale: Locale(identifier: "de_DE"))
        german.minimumText = "6,75"
        #expect(german.filter?.minimumAmount == Decimal(string: "6.75"))
    }

    @Test @MainActor func dashboardAndTransactionsShareTheSameSelection() {
        let transactions = [
            VMFixture.tx("current", VMFixture.date(2026, 11, 5), dollars: -100, category: VMFixture.dining, merchant: "Coffee"),
            VMFixture.tx("previous", VMFixture.date(2026, 10, 5), dollars: -80, category: VMFixture.dining, merchant: "Coffee"),
            VMFixture.tx("other", VMFixture.date(2026, 11, 6), dollars: -500, category: VMFixture.groceries, merchant: "Groceries")
        ]
        let store = VMFixture.store(transactions: transactions)
        let state = AppState()
        state.transactionFilter = TransactionFilter(name: "Coffee", minimumAmount: 50, maximumAmount: 150)
        let dashboard = DashboardViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let list = TransactionsViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        #expect(dashboard.monthlySpending.spent == 100)
        #expect(dashboard.monthlySpending.lastMonthToDate == 80)
        #expect(dashboard.topTags.map(\.amount) == [100])
        #expect(Set(dashboard.recentSections.flatMap(\.rows).map(\.id)) == Set(list.filteredTransactions.map(\.id)))
        dashboard.showTransactions()
        #expect(state.transactionFilter.name == "Coffee")
        list.clearFilter()
        #expect(dashboard.monthlySpending.spent == 600)
        #expect(!dashboard.hasActiveFilters)
    }
}
