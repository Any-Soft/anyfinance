import Foundation
import Testing
@testable import AnyFinance

@MainActor
@Suite("Tag charts and disclosure state")
struct TagsPresentationTests {
    @Test func chartCountsMultiTaggedPurchasesOnce() {
        let state = AppState()
        state.spendingMetric = .spending
        let model = TagsViewModel(store: TagFixture.store(TagFixture.spending), appState: state,
                                  now: { TagFixture.now }, calendar: TagFixture.calendar)
        #expect(model.trend.spent == 42)
        #expect(model.trend.points.last?.value == 42)
        #expect(model.largestTagSpend == 30)
        #expect(model.largestGroupSpend == 30)
        #expect(model.rows.reduce(Decimal.zero) { $0 + $1.amount } > model.trend.spent)
    }

    @Test func detailChartIncludesOnlyItsTagAcrossBothMonths() throws {
        let model = TagsViewModel(store: VMFixture.store(), appState: AppState(),
                                  now: { VMFixture.now }, calendar: VMFixture.calendar)
        let detail = try #require(model.detail(for: VMFixture.dining.id))
        #expect(detail.trend.spent == 150)
        #expect(detail.trend.lastMonthToDate == 80)
        #expect(detail.trend.comparisonPoints.last?.value == 90) // Includes October 31 on November's chart.
        #expect(detail.trend.inspection(at: 13)?.currentTotal == nil)
        #expect(detail.trend.selection(at: 4.5)?.currentTotal == 125)
        let empty = try #require(model.detail(for: VMFixture.unusedTag.id))
        #expect(empty.trend.spent == 0)
        #expect(empty.trend.days.allSatisfy { ($0.currentTotal ?? 0) == 0 && $0.previousTotal == 0 })
    }

    @Test func disclosureSurvivesRecreatingTheScreenAndKeepsGroupTotals() throws {
        let store = TagFixture.store(TagFixture.spending)
        let state = AppState()
        let first = TagsViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        let food = try #require(first.sections.first)
        first.toggleGroup(food)
        let restored = TagsViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        #expect(restored.isCollapsed(food))
        #expect(restored.sections.first?.spent == 30)
        #expect(restored.sections.first?.rows.count == 2)
        #expect(!restored.isCollapsed(try #require(restored.sections.last)))
        restored.toggleGroup(food)
        #expect(!first.isCollapsed(food))
    }
}
