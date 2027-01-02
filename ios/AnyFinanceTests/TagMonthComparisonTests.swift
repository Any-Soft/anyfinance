import Foundation
import Testing
@testable import AnyFinance

/// The Tags list's two months: this month so far beside the whole comparison month.
@MainActor
@Suite("Tags month comparison")
struct TagMonthComparisonTests {
    private func make(
        _ transactions: [Transaction] = VMFixture.transactions, metric: SpendingMetric = .spending, now: Date = VMFixture.now
    ) -> (TagsViewModel, AppState) {
        let state = AppState()
        state.spendingMetric = metric
        let model = TagsViewModel(store: VMFixture.store(transactions: transactions), appState: state, now: { now },
                                  calendar: VMFixture.calendar, locale: VMFixture.locale)
        return (model, state)
    }

    /// The same transaction one month earlier, as its own record.
    private func previousMonth(_ transaction: Transaction) -> Transaction {
        Transaction(
            simplefinId: "\(transaction.simplefinId)-previous", accountID: transaction.accountID, amount: transaction.amount,
            currencyCode: transaction.currencyCode,
            postedDate: TagFixture.calendar.date(byAdding: .month, value: -1, to: transaction.postedDate) ?? transaction.postedDate,
            isPending: false, merchant: transaction.merchant, originalDescription: transaction.originalDescription,
            tags: transaction.tags, kind: transaction.kind
        )
    }

    @Test func comparesTheMonthSoFarWithTheWholePreviousMonth() {
        let edges = [
            VMFixture.tx("first-instant", VMFixture.date(2026, 10, 1, 0), dollars: -1, category: VMFixture.dining),
            VMFixture.tx("last-hour", VMFixture.date(2026, 10, 31, 23), dollars: -2, category: VMFixture.dining),
            VMFixture.tx("september", VMFixture.date(2026, 9, 30, 23), dollars: -400, category: VMFixture.dining),
            VMFixture.tx("tomorrow", VMFixture.date(2026, 11, 13, 0), dollars: -800, category: VMFixture.dining),
            VMFixture.tx("untagged", VMFixture.date(2026, 10, 25), dollars: -33)
        ]
        let overview = make(VMFixture.transactions + edges).0.overview
        #expect(overview.rows.map(\.name) == ["Dining", "Groceries", "Income", "Gifts"])
        #expect(overview.rows.map(\.amount) == [150, 25, 0, 0])
        #expect(overview.rows.map(\.comparisonAmount) == [93, 70, 0, 0])
        #expect(overview.untagged?.amount == 10)
        #expect(overview.untagged?.comparisonAmount == 33)
        #expect(overview.sections.map(\.spent) == [175])
        #expect(overview.sections.map(\.comparisonSpent) == [163])
        #expect(overview.trend.comparisonMonthTotal().amount == 196)
        #expect(overview.columns.currentHeading == "Nov")
        #expect(overview.columns.comparisonHeading == "Oct")
    }

    @Test func theComparisonScalesBarsWithoutReorderingTags() {
        let previous = VMFixture.tx("large", VMFixture.date(2026, 10, 5), dollars: -9000, category: VMFixture.unusedTag)
        let overview = make(VMFixture.transactions + [previous]).0.overview
        #expect(overview.rows.map(\.name) == ["Dining", "Groceries", "Income", "Gifts"])
        #expect(overview.rows.last?.amount == 0)
        #expect(overview.rows.last?.comparisonAmount == 9000)
        #expect(overview.largestTagSpend == 9000)
        #expect(overview.largestGroupSpend == 9160)
        #expect(overview.columns.widestAmount == 9160)
        #expect(make().0.overview.columns.widestAmount == TagMonthColumns.minimumWidestAmount)
    }

    @Test func tagAndGroupBarsScaleIndependentlyAcrossBothMonths() {
        let overview = make().0.overview
        #expect(overview.rows.map(\.amount) == [150, 25, 0, 0])
        #expect(overview.rows.map(\.comparisonAmount) == [90, 70, 0, 0])
        #expect(overview.largestTagSpend == 150)
        #expect(overview.largestGroupSpend == 175)
    }

    @Test func barLengthsStartAtZeroAndUseMagnitudes() {
        #expect(SpendingBars.fraction(of: 50, maximum: 200) == 0.25)
        #expect(SpendingBars.fraction(of: -50, maximum: 200) == 0.25)
        #expect(SpendingBars.fraction(of: 200, maximum: 200) == 1)
        #expect(SpendingBars.fraction(of: 0, maximum: 200) == 0)
        #expect(SpendingBars.fraction(of: 0, maximum: 0) == 0)
    }

    @Test func aLargerNetInflowLastMonthSetsTheScale() {
        let salary = VMFixture.tx("salary", VMFixture.date(2026, 10, 15), dollars: 5000, category: VMFixture.income, kind: .income)
        let overview = make(VMFixture.transactions + [salary], metric: .net).0.overview
        #expect(overview.rows.first?.amount == -2000)
        #expect(overview.rows.first?.comparisonAmount == -5000)
        #expect(overview.largestTagSpend == 5000)
    }

    @Test func thePickerMovesTheSummaryAndEveryColumnTogether() throws {
        let older = [
            VMFixture.tx("a", VMFixture.date(2025, 11, 1), dollars: -300, category: VMFixture.dining),
            VMFixture.tx("b", VMFixture.date(2025, 11, 30, 23), dollars: -50, category: VMFixture.groceries),
            VMFixture.tx("c", VMFixture.date(2025, 11, 9), dollars: -4),
            VMFixture.tx("d", VMFixture.date(2025, 12, 1, 0), dollars: -1000, category: VMFixture.dining)
        ]
        let (model, state) = make(VMFixture.transactions + older)
        state.spendingComparisonMonth = try #require(model.trend.comparisonMonths.last).id
        let overview = model.overview
        #expect(overview.columns.comparisonHeading == "Nov 2025")
        #expect(overview.columns.comparisonPeriod == "November 2025")
        #expect(overview.trend.comparisonMonthTotal().title == "Spending")
        #expect(overview.trend.comparisonMonthTotal().spoken(locale: VMFixture.locale) == "November 2025, Spending of $354.00")
        #expect(overview.trend.comparisonMonthTotal().amount == 354)
        #expect(overview.rows.map(\.amount) == [150, 25, 0, 0])
        #expect(overview.rows.map(\.comparisonAmount) == [300, 50, 0, 0])
        #expect(overview.sections.map(\.comparisonSpent) == [350])
        #expect(overview.untagged?.comparisonAmount == 4)

        // A month outside the history falls back with the chart instead of leaving the columns on other dates.
        state.spendingComparisonMonth = VMFixture.date(2020, 1, 1, 0)
        #expect(model.overview.trend.comparisonMonth.name == "October")
        #expect(model.overview.columns.comparisonHeading == "Oct")
        #expect(model.overview.rows.map(\.comparisonAmount) == [90, 70, 0, 0])
    }

    @Test func januaryComparesWithDecemberOfTheYearBefore() {
        let transactions = [
            VMFixture.tx("jan", VMFixture.date(2027, 1, 2), dollars: -5, category: VMFixture.dining),
            VMFixture.tx("dec", VMFixture.date(2026, 12, 31, 23), dollars: -8, category: VMFixture.dining)
        ]
        let overview = make(transactions, now: VMFixture.date(2027, 1, 3)).0.overview
        #expect(overview.columns.currentHeading == "Jan")
        #expect(overview.columns.comparisonHeading == "Dec 2026")
        #expect(overview.rows.first?.amount == 5)
        #expect(overview.rows.first?.comparisonAmount == 8)
    }

    @Test func bothMonthsFollowTheMetric() {
        let salary = VMFixture.tx("salary", VMFixture.date(2026, 10, 15), dollars: 400, category: VMFixture.income, kind: .income)
        let (model, state) = make(VMFixture.transactions + [salary], metric: .net)
        #expect(model.overview.rows.map(\.name) == ["Income", "Dining", "Groceries", "Gifts"])
        #expect(model.overview.rows.map(\.amount) == [-2000, 150, 25, 0])
        #expect(model.overview.rows.map(\.comparisonAmount) == [-400, 90, 70, 0])
        #expect(model.overview.sections.first?.comparisonSpent == -240)
        state.spendingMetric = .income
        #expect(model.overview.rows.map(\.amount) == [2000, 0, 0, 0])
        #expect(model.overview.rows.map(\.comparisonAmount) == [400, 0, 0, 0])
        #expect(model.overview.columns.metric == .income)
    }

    @Test func multiTaggedTransactionsCountOncePerGroupAndExclusionsApplyInBothMonths() throws {
        let previous = TagFixture.spending.map(previousMonth)
        let store = TagFixture.store(TagFixture.spending + previous)
        let state = AppState()
        state.spendingMetric = .spending
        let model = TagsViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar,
                                  locale: VMFixture.locale)
        #expect(model.overview.sections.map(\.title) == ["Food & drink", "Everyday", "Later", "Ungrouped"])
        #expect(model.overview.sections.map(\.comparisonSpent) == [30, 20, 0, 5])
        #expect(model.overview.sections.map(\.comparisonSpent) == model.overview.sections.map(\.spent))
        #expect(model.overview.trend.comparisonMonthTotal().amount == 42)
        #expect(model.overview.untagged?.comparisonAmount == 7)

        var draft = model.draft(for: .edit("dining"))
        draft.includesInSpending = false
        #expect(model.save(draft, as: .edit("dining")))
        #expect(model.overview.sections.map(\.comparisonSpent) == [0, 0, 0, 5])
        #expect(model.overview.trend.comparisonMonthTotal().amount == 12)
        let dining = try #require(model.overview.rows.first { $0.categoryID == "dining" })
        #expect(!dining.includesInSpending)
        #expect(dining.comparisonAmount == 0)
    }

    @Test func summaryShowsOnlyTheMetricSpeaksTheMonthAndLeavesTotalsUnsigned() throws {
        let trend = make(metric: .net).0.overview.trend
        let current = try #require(trend.currentMonthTotal())
        #expect(current.title == "Surplus")
        #expect(current.amount == -1815)
        #expect(AmountFormat.string(current.displayAmount, kind: .balance, locale: VMFixture.locale) == "$1,815.00")
        #expect(current.spoken(locale: VMFixture.locale) == "November so far, Surplus of $1,815.00")
        let previous = trend.comparisonMonthTotal()
        #expect(previous.title == "Net spending")
        #expect(AmountFormat.string(previous.displayAmount, kind: .balance, locale: VMFixture.locale) == "$160.00")
        #expect(previous.spoken(locale: VMFixture.locale) == "October, Net spending of $160.00")
        let zero = TagMonthTotal(period: "May", amount: 0, metric: .net)
        #expect(zero.title == "Net")
        #expect(zero.spoken(locale: VMFixture.locale) == "May, Net of $0.00")

        let spending = make().0.overview.trend.comparisonMonthTotal()
        #expect(spending.title == "Spending")
        #expect(AmountFormat.string(spending.displayAmount, kind: .balance, locale: VMFixture.locale) == "$160.00")
        let income = try #require(make(metric: .income).0.overview.trend.currentMonthTotal())
        #expect(income.title == "Income")
        #expect(income.amount > 0)
        #expect(income.displayAmount == income.amount)
    }

    @Test func inspectingReplacesBothTotalsAndKeepsOnlyTheComparisonPastToday() throws {
        let trend = make().0.overview.trend
        let fifth = trend.selection(at: 5)
        #expect(trend.currentMonthTotal(at: fifth)?.title == "Nov 5 · Spending")
        #expect(trend.currentMonthTotal(at: fifth)?.amount == 150)
        #expect(trend.comparisonMonthTotal(at: fifth).title == "Oct 5 · Spending")
        #expect(trend.comparisonMonthTotal(at: fifth).amount == 40)
        #expect(trend.comparisonMonthTotal(at: fifth).spoken(locale: VMFixture.locale) == "Oct 5, Spending of $40.00")
        let later = try #require(trend.selection(at: 20))
        #expect(trend.currentMonthTotal(at: later) == nil)
        #expect(trend.comparisonMonthTotal(at: later).amount == 150)
        #expect(trend.widestDailyTotal == 185)
        let net = make(metric: .net).0.overview.trend
        let today = try #require(net.currentMonthTotal(at: net.selection(at: 12)))
        #expect(today.isInspected)
        #expect(today.amount == -1815)
        #expect(today.displayAmount == 1815)
        let widest = net.widestInspectedTitles
        #expect(widest.current == "Nov 30 · Net spending")
        #expect(widest.comparison == "Oct 31 · Net spending")
    }

    @Test func voiceOverNamesTheMonthOfEachAmount() {
        let columns = make(metric: .net).0.overview.columns
        #expect(columns.spokenComparison(current: 150, comparison: -90, locale: VMFixture.locale)
            == "November so far, Spent $150. October, Received $90.")
        #expect(columns.spoken(0, locale: VMFixture.locale) == "$0")
    }

    @Test func tagDetailKeepsItsSingleMonthTotal() throws {
        let detail = try #require(make().0.detail(for: VMFixture.dining.id))
        #expect(detail.spent == 150)
        #expect(detail.trend.total == 150)
    }
}
