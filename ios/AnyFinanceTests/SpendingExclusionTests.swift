import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@MainActor
@Suite("Tags excluded from spending")
struct SpendingExclusionTests {
    @Test func excludedTagWinsOverOtherTagsWithoutChangingTransactions() {
        var categories = TagFixture.categories
        categories[0].includesInSpending = false
        let transactions = TagFixture.spending + [
            TagFixture.tx("refund", -12, tags: ["gifts"]),
            TagFixture.tx("transfer", 400, tags: ["gifts"], kind: .transfer)
        ]
        #expect(SpendingMath.total(transactions, in: TagFixture.month, categories: categories) == 12)
        let byTag = SpendingMath.byTag(transactions, in: TagFixture.month, categories: categories)
        #expect(byTag.count == 2)
        #expect(byTag.first?.tagID == nil)
        #expect(byTag.first?.amount == 7)
        #expect(byTag.last?.tagID == "gifts")
        let byGroup = SpendingMath.byGroup(transactions, categories: categories, in: TagFixture.month)
        #expect(byGroup.count == 1)
        #expect(byGroup.first?.groupID == nil)
        #expect(byGroup.first?.amount == 5)
        #expect(transactions[0].tagIDs == ["dining", "coffee"])
        #expect(transactions[0].amount == -10)
    }

    @Test func bothMonthsAndContinuousChartSelectionUseTheSameExclusions() {
        var dining = VMFixture.dining
        dining.includesInSpending = false
        let categories = [dining, VMFixture.groceries, VMFixture.income]
        let math = MonthlySpending(transactions: VMFixture.transactions, now: VMFixture.now,
                                   calendar: VMFixture.calendar, categories: categories)
        #expect(math.spent == 35)
        #expect(math.lastMonthToDate == 40)
        #expect(math.lastMonthTotal == 70)
        #expect(math.delta == -5)
        #expect(math.percentChange == -0.125)
        let chart = MonthlySpendingCardModel.make(transactions: VMFixture.transactions, now: VMFixture.now,
                                                  calendar: VMFixture.calendar, locale: VMFixture.locale,
                                                  categories: categories)
        #expect(chart.selection(at: 11.5)?.currentTotal == Decimal(string: "17.5"))
        #expect(chart.selection(at: 11.5)?.previousTotal == 40)
        #expect(chart.inspection(at: 12)?.currentTotal == 35)
        #expect(chart.comparisonPoints.last?.value == 70)
    }

    @Test func editingSettingRecalculatesHistoricalViewsAndKeepsAllRows() throws {
        let store = TagFixture.store(TagFixture.spending)
        let state = AppState()
        state.spendingMetric = .spending
        let tags = TagsViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        let dashboard = DashboardViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        var draft = tags.draft(for: .edit("dining"))
        #expect(draft.includesInSpending)
        draft.includesInSpending = false
        #expect(tags.save(draft, as: .edit("dining")))
        #expect(!tags.draft(for: .edit("dining")).includesInSpending)
        #expect(tags.totalSpent == 12)
        #expect(tags.trend.spent == 12)
        #expect(dashboard.monthlySpending.spent == 12)
        #expect(dashboard.topTags.map(\.categoryID) == [nil, CategoryID("gifts")])
        #expect(dashboard.topGroups.map(\.groupID) == [nil])
        #expect(tags.sections.first?.spent == 0)
        #expect(tags.rows.first(where: { $0.categoryID == "dining" })?.includesInSpending == false)
        let detail = try #require(tags.detail(for: "dining"))
        #expect(!detail.includesInSpending)
        #expect(detail.spent == 0)
        #expect(detail.transactionCount == 2)
        #expect(detail.sections.flatMap(\.rows).count == 2)
        #expect(dashboard.recentSections.flatMap(\.rows).count == TagFixture.spending.count)
        #expect(store.transactions == TagFixture.spending)
        #expect(store.accounts.first?.balance == 100)
        draft.includesInSpending = true
        #expect(tags.save(draft, as: .edit("dining")))
        #expect(dashboard.monthlySpending.spent == 42)
        #expect(tags.totalSpent == 42)
        #expect(tags.detail(for: "dining")?.spent == 30)
    }

    @Test func newTagDraftCarriesTheSetting() throws {
        let store = TagFixture.store([])
        let tags = TagsViewModel(store: store, appState: AppState())
        let target = TagEditorTarget.new(groupID: nil)
        var draft = tags.draft(for: target)
        #expect(draft.includesInSpending)
        draft.name = "Reimbursed"
        draft.includesInSpending = false
        #expect(tags.save(draft, as: target))
        let tag = try #require(store.categories.first(where: { $0.name == "Reimbursed" }))
        #expect(!tag.includesInSpending)
        #expect(!tags.draft(for: .edit(tag.id)).includesInSpending)
    }

    @Test func newAndEditedSettingsSurviveRepositoryReload() async throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let disk = FinanceDataStore(modelContainer: container)
        var tag = TagFixture.gifts
        tag.includesInSpending = false
        try await disk.saveTag(tag)
        let reloaded = FinanceDataStore(modelContainer: container)
        #expect(try await reloaded.categories() == [tag])
        tag.includesInSpending = true
        try await reloaded.saveTag(tag)
        #expect(try await disk.categories() == [tag])
    }

    @Test func legacyTagsRemainIncluded() throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let record = CategoryRecord(id: "legacy", name: "Legacy", color: .gray, emoji: nil, sortOrder: 0)
        record.includesInSpending = nil
        context.insert(record)
        try context.save()
        let reloaded = try ModelContext(container).fetch(FetchDescriptor<CategoryRecord>())
        #expect(reloaded.first?.toDomain().includesInSpending == true)
        #expect(TagFixture.dining.includesInSpending)
    }
}
