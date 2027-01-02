import Foundation
import Testing
@testable import AnyFinance

// Hermetic view-model tests: in-memory fake data, a fixed calendar / locale / "now", no network, no UI.
// "now" is Thursday 12 November 2026, 15:00 UTC.

enum VMFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
    static let locale = Locale(identifier: "en_US")

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    static let now = date(2026, 11, 12, 15)

    static let dining = Category(id: "c-dining", name: "Dining", color: .pink)
    static let groceries = Category(id: "c-groceries", name: "Groceries", color: .green)
    static let income = Category(id: "c-income", name: "Income", color: .blue)
    static let unusedTag = Category(id: "c-unused", name: "Gifts", color: .gold, emoji: "🎁")

    static let checking = Account(
        simplefinId: "a1", name: "Everyday Checking",
        institution: Institution(id: "o1", name: "Harbor Bank", domain: nil),
        type: .depository, currencyCode: "USD", balance: 1000, balanceDate: now, mask: "6717"
    )
    static let card = Account(
        simplefinId: "a2", name: "Summit Cash Card",
        institution: Institution(id: "o2", name: "Summit Credit", domain: nil),
        type: .creditCard, currencyCode: "USD", balance: -200, creditLimit: 1000, balanceDate: now
    )
    static let savings = Account(
        simplefinId: "a3", name: "High-Yield Savings",
        institution: Institution(id: "o1", name: "Harbor Bank", domain: nil),
        type: .depository, currencyCode: "USD", balance: 500, balanceDate: now
    )

    /// Whole-dollar helper: `tx(.., dollars: -25)` is money out.
    static func tx(
        _ id: String, _ date: Date, dollars: Int, account: Account = checking, category: AnyFinance.Category? = nil,  // qualified: objc/runtime.h also has Category
        kind: TransactionKind = .regular, pending: Bool = false, merchant: String? = nil
    ) -> Transaction {
        Transaction(
            simplefinId: id, accountID: account.id, amount: Decimal(dollars), currencyCode: "USD",
            postedDate: date, isPending: pending, merchant: merchant ?? "Merchant \(id)",
            originalDescription: "ORIGINAL \(id)", categoryID: category?.id, kind: kind, notes: nil
        )
    }

    /// This month (November, 12 days in) and last month (October, 31 days).
    static let transactions: [Transaction] = [
        // November
        tx("n1", date(2026, 11, 1), dollars: -100, category: dining),
        tx("n2", date(2026, 11, 5), dollars: -50, category: dining),
        tx("n3", date(2026, 11, 12, 10), dollars: -25, category: groceries, pending: true),
        tx("n4", date(2026, 11, 12, 9), dollars: -10),          // uncategorized
        tx("n5", date(2026, 11, 3), dollars: -500, kind: .transfer),             // not spending
        tx("n6", date(2026, 11, 2), dollars: 2000, category: income, kind: .income),   // not spending
        // October
        tx("o1", date(2026, 10, 1), dollars: -40, category: groceries),
        tx("o2", date(2026, 10, 10), dollars: -60, category: dining),
        tx("o3", date(2026, 10, 12), dollars: -20, category: dining),
        tx("o4", date(2026, 10, 20), dollars: -30, category: groceries),
        tx("o5", date(2026, 10, 31), dollars: -10, category: dining),
    ]

    @MainActor
    static func store(transactions: [Transaction] = transactions, accounts: [Account] = [checking, card, savings],
                      history: [BalancePoint] = []) -> FinanceStore {
        FinanceStore(snapshot: MockData.Snapshot(
            categories: [dining, groceries, income, unusedTag], groups: [], accounts: accounts,
            transactions: transactions, netWorthHistory: history
        ), calendar: calendar)
    }
}

// MARK: - Date headers

@Suite("DateSectionTitle")
struct DateSectionTitleTests {
    private let titles = DateSectionTitle(now: VMFixture.now, calendar: VMFixture.calendar, locale: VMFixture.locale)

    @Test func todayAndYesterday() {
        #expect(titles.title(for: VMFixture.date(2026, 11, 12, 1)) == "TODAY")
        #expect(titles.title(for: VMFixture.date(2026, 11, 11, 23)) == "YESTERDAY")
    }

    @Test func pastWeekUsesShortUppercaseWeekday() {
        #expect(titles.title(for: VMFixture.date(2026, 11, 10)) == "TUE")   // 2 days ago
        #expect(titles.title(for: VMFixture.date(2026, 11, 9)) == "MON")
        #expect(titles.title(for: VMFixture.date(2026, 11, 6)) == "FRI")    // 6 days ago, still a weekday
    }

    @Test func olderDatesUseMonthAndDay() {
        #expect(titles.title(for: VMFixture.date(2026, 11, 5)) == "NOVEMBER 5")   // 7 days ago
        #expect(titles.title(for: VMFixture.date(2026, 2, 26)) == "FEBRUARY 26")
    }

    @Test func otherYearsAddTheYear() {
        #expect(titles.title(for: VMFixture.date(2025, 12, 31)).contains("2025"))
        #expect(titles.title(for: VMFixture.date(2025, 12, 31)).hasPrefix("DECEMBER 31"))
    }
}

// MARK: - Sectioning

@Suite("TransactionSectioner")
struct TransactionSectionerTests {
    private let sectioner = TransactionSectioner(
        titles: DateSectionTitle(now: VMFixture.now, calendar: VMFixture.calendar, locale: VMFixture.locale)
    )
    private let categories = Dictionary(uniqueKeysWithValues: [VMFixture.dining, VMFixture.groceries].map { ($0.id, $0) })
    private let accountNames = [VMFixture.checking.id: VMFixture.checking.name]

    @Test func groupsByDayNewestFirstWithCapsTitles() {
        let sections = sectioner.sections(
            from: VMFixture.transactions.filter { $0.postedDate > VMFixture.date(2026, 11, 4) },
            categories: categories, accountNames: accountNames
        )
        #expect(sections.map(\.title) == ["TODAY", "NOVEMBER 5"])
        // Newest first within the day (10:00 before 09:00).
        #expect(sections[0].rows.map(\.merchant) == ["Merchant n3", "Merchant n4"])
    }

    @Test func rowsCarryTagAccountAndFlags() throws {
        let sections = sectioner.sections(
            from: [VMFixture.tx("n3", VMFixture.date(2026, 11, 12, 10), dollars: -25, category: VMFixture.groceries, pending: true)],
            categories: categories, accountNames: accountNames
        )
        let row = try #require(sections.first?.rows.first)
        #expect(row.tag == TagPillModel(emoji: "🥑", name: "Groceries", color: .green))
        #expect(row.accountName == "Everyday Checking")
        #expect(row.isPending)
        #expect(row.amount == -25)
    }

    @Test func untaggedTransactionsHaveNoPillsAndTransfersHaveTheirOwnAmountStyle() {
        let uncategorized = TransactionRowModel(VMFixture.tx("u", VMFixture.now, dollars: -5), category: nil, accountName: nil)
        #expect(uncategorized.tags.isEmpty)
        let transfer = TransactionRowModel(
            VMFixture.tx("t", VMFixture.now, dollars: -5, kind: .transfer),
            category: nil, accountName: nil
        )
        #expect(transfer.tags.isEmpty)
        #expect(transfer.amountKind == .transfer)
        let taggedTransfer = TransactionRowModel(
            VMFixture.tx("tagged", VMFixture.now, dollars: -5, category: VMFixture.dining, kind: .transfer),
            category: VMFixture.dining, accountName: nil
        )
        #expect(taggedTransfer.tag.name == "Dining")
        #expect(taggedTransfer.amountKind == .transfer)
    }

    @Test func limitKeepsTheNewestRowsAndAccountCanBeHidden() {
        let sections = sectioner.sections(
            from: VMFixture.transactions, categories: categories, accountNames: accountNames,
            showsAccount: false, limit: 2
        )
        #expect(sections.flatMap(\.rows).count == 2)
        #expect(sections.flatMap(\.rows).allSatisfy { $0.accountName == nil })
        #expect(sections.first?.title == "TODAY")
    }
}

// MARK: - Spending math

@Suite("SpendingMath")
struct SpendingMathTests {
    @Test func spendingIgnoresTransfersIncomeAndInflows() {
        let interval = VMFixture.calendar.dateInterval(of: .month, for: VMFixture.now)!
        // 100 + 50 + 25 + 10 outflows; the transfer and the income do not count.
        #expect(SpendingMath.total(VMFixture.transactions, in: interval) == 185)
    }

    @Test func monthlySpendingAgainstLastMonth() {
        let math = MonthlySpending(transactions: VMFixture.transactions, now: VMFixture.now, calendar: VMFixture.calendar)
        #expect(math.spent == 185)
        // October through the 12th: 40 + 60 + 20. The 20th and 31st are not yet "to date".
        #expect(math.lastMonthToDate == 120)
        #expect(math.lastMonthTotal == 160)
        #expect(math.delta == 65)
        let percent = math.percentChange ?? 0
        #expect(abs(percent - 65.0 / 120.0) < 0.0001)
    }

    @Test func seriesIsCumulativeDayByDay() throws {
        let math = MonthlySpending(transactions: VMFixture.transactions, now: VMFixture.now, calendar: VMFixture.calendar)
        #expect(math.series.count == 12)                       // day 1 through today
        #expect(math.series[0].value == 100)                   // Nov 1
        #expect(math.series[4].value == 150)                   // Nov 5
        #expect(math.series[10].value == 150)                  // quiet days carry the total forward
        #expect(math.series[11].value == 185)                  // today
        #expect(zip(math.series, math.series.dropFirst()).allSatisfy { $0.value <= $1.value })
        #expect(math.series[0].date == VMFixture.date(2026, 11, 1, 0))
    }

    @Test func comparisonSeriesKeepsTheLastDayOfALongerMonth() {
        let math = MonthlySpending(transactions: VMFixture.transactions, now: VMFixture.now, calendar: VMFixture.calendar)
        #expect(math.comparison.count == 31)
        #expect(math.comparison[11].value == 120)
        #expect(math.comparison[29].value == 150)
        #expect(math.comparison[30].value == 160)
        #expect(math.comparison[30].date == VMFixture.date(2026, 10, 31, 0))
    }

    @Test func noLastMonthMeansNoPercent() {
        let onlyNovember = VMFixture.transactions.filter { $0.postedDate >= VMFixture.date(2026, 11, 1) }
        let math = MonthlySpending(transactions: onlyNovember, now: VMFixture.now, calendar: VMFixture.calendar)
        #expect(math.lastMonthToDate == 0)
        #expect(math.percentChange == nil)
        #expect(DashboardViewModel.comparisonText(math) == "No spending last month to compare")
    }

    @Test func shortPriorMonthUsesItsWholeTotal() {
        // On 30 March, February (28 days) is all "to date".
        let now = VMFixture.date(2026, 3, 30)
        let transactions = [
            VMFixture.tx("f1", VMFixture.date(2026, 2, 3), dollars: -30),
            VMFixture.tx("f2", VMFixture.date(2026, 2, 28), dollars: -20),
            VMFixture.tx("m1", VMFixture.date(2026, 3, 10), dollars: -80),
        ]
        let math = MonthlySpending(transactions: transactions, now: now, calendar: VMFixture.calendar)
        #expect(math.lastMonthToDate == 50)
        #expect(math.spent == 80)
    }

    @Test func categoryTotalsRankBiggestFirst() {
        let interval = VMFixture.calendar.dateInterval(of: .month, for: VMFixture.now)!
        let totals = SpendingMath.byCategory(VMFixture.transactions, in: interval)
        #expect(totals.map { $0.categoryID } == [VMFixture.dining.id, VMFixture.groceries.id, nil])
        #expect(totals.map { $0.amount } == [150, 25, 10])
    }
}

// MARK: - Net worth

@Suite("NetWorthSummary")
struct NetWorthSummaryTests {
    private let history: [BalancePoint] = [
        BalancePoint(date: VMFixture.date(2026, 8, 12), value: 800),
        BalancePoint(date: VMFixture.date(2026, 10, 12), value: 1000),
        BalancePoint(date: VMFixture.date(2026, 11, 12), value: 1100),
    ]

    @Test func percentChangeOverTheSelectedRange() {
        let month = NetWorthSummary(value: 1100, history: history, timeframe: .month, calendar: VMFixture.calendar)
        #expect(month.points.count == 2)
        #expect(month.isIncrease)
        #expect(abs((month.change.fraction ?? 0) - 0.10) < 0.0001)
        #expect(month.percentText?.hasPrefix("10") == true)

        let all = NetWorthSummary(value: 1100, history: history, timeframe: .all, calendar: VMFixture.calendar)
        #expect(all.points.count == 3)
        #expect(abs((all.change.fraction ?? 0) - 0.375) < 0.0001)       // 800 -> 1100
    }

    @Test func decreaseAndEmptyHistory() {
        let falling = [
            BalancePoint(date: VMFixture.date(2026, 11, 1), value: 1000),
            BalancePoint(date: VMFixture.date(2026, 11, 12), value: 900),
        ]
        let summary = NetWorthSummary(value: 900, history: falling, timeframe: .month, calendar: VMFixture.calendar)
        #expect(!summary.isIncrease)
        #expect(summary.change.amount == -100)

        let empty = NetWorthSummary(value: 0, history: [], timeframe: .month, calendar: VMFixture.calendar)
        #expect(empty.points.isEmpty)
        #expect(empty.percentText == nil)
    }
}

// MARK: - Dashboard

@MainActor
@Suite("DashboardViewModel")
struct DashboardViewModelTests {
    @Test func netIsTheDefaultAndTheMenuSwitchesAllMonthlyViews() throws {
        let state = AppState()
        let store = VMFixture.store()
        let dashboard = DashboardViewModel(store: store, appState: state, now: { VMFixture.now },
                                           calendar: VMFixture.calendar, locale: VMFixture.locale)
        let tags = TagsViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let net = dashboard.monthlySpending
        #expect(net.metric == .net)
        #expect(net.totals.spending == 185)
        #expect(net.totals.income == 2000)
        #expect(net.total == -1815)
        #expect(net.metric.label(for: net.total) == "Surplus")
        #expect(net.selection(at: 1)?.displayTotal == 100)
        #expect(net.selection(at: 1.5)?.displayTotal == -900)
        #expect(net.selection(at: 12)?.percentChange == nil)
        #expect(net.selection(at: 12)?.isImprovement == true)
        #expect(net.selection(at: 19.5)?.displayTotal == 135)
        #expect(tags.trend.total == net.total)
        #expect(dashboard.topTags.first?.amount == -2000)
        #expect(tags.detail(for: VMFixture.income.id)?.trend.total == -2000)
        state.selectedSpendingDay = 4
        state.spendingMetric = .income
        #expect(state.selectedSpendingDay == nil)
        #expect(dashboard.monthlySpending.total == 2000)
        #expect(dashboard.monthlySpending.lastMonthToDate == 0)
        #expect(dashboard.monthlySpending.selection(at: 12)?.isImprovement == true)
        #expect(dashboard.topTags.map(\.amount) == [2000])
        #expect(tags.rows.first?.categoryID == VMFixture.income.id)
        #expect(tags.detail(for: VMFixture.income.id)?.trend.total == 2000)
        #expect(tags.untaggedRow?.amount == 0)
        state.spendingMetric = .spending
        #expect(dashboard.monthlySpending.total == 185)
        #expect(tags.trend.total == 185)
        #expect(dashboard.topTags.map(\.amount) == [150, 25, 10])
    }

    @Test func surplusComparisonAndPendingIncomeFollowTheSameDayCutoff() throws {
        let store = VMFixture.store(transactions: [
            VMFixture.tx("income", VMFixture.date(2026, 11, 12, 23), dollars: 100, kind: .income, pending: true),
            VMFixture.tx("previous", VMFixture.date(2026, 10, 12), dollars: 200, kind: .income),
            VMFixture.tx("future", VMFixture.date(2026, 11, 13, 0), dollars: 500, kind: .income)
        ])
        let state = AppState()
        let dashboard = DashboardViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let model = dashboard.monthlySpending
        #expect(model.total == -100)
        #expect(model.menuTitle(for: .net, locale: VMFixture.locale).contains("+$100.00"))
        #expect(dashboard.topTags.map(\.amount) == [-100])
        let today = try #require(model.selection(at: 12))
        #expect(today.directionSymbol == "arrowtriangle.down.fill")
        #expect(!today.isImprovement)
        #expect(today.differenceText(locale: VMFixture.locale) == "$100.00 (50.00%)")
        #expect(today.accessibilitySummary.contains("Surplus"))
        state.spendingMetric = .income
        #expect(dashboard.topTags.map(\.amount) == [100])
        #expect(dashboard.monthlySpending.lastMonthToDate == 200)
    }

    @Test func incomeTotalsHonorTagExclusionsGroupsAndFilters() throws {
        let income = TagFixture.tx("deposit", -120, tags: ["dining", "coffee"], kind: .income)
        let store = TagFixture.store([income, TagFixture.tx("bill", 40, tags: ["coffee"]),
                                      TagFixture.tx("transfer", -500, tags: ["dining"], kind: .transfer),
                                      TagFixture.tx("credit", -30, tags: ["dining"])])
        let state = AppState()
        let dashboard = DashboardViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        let tags = TagsViewModel(store: store, appState: state, now: { TagFixture.now }, calendar: TagFixture.calendar)
        #expect(dashboard.monthlySpending.total == -80)
        #expect(dashboard.topTags.map(\.amount) == [-120, -80])
        #expect(dashboard.topGroups.map(\.amount) == [-80])
        #expect(tags.largestGroupSpend == 80)
        #expect(tags.largestTagSpend == 120)
        state.transactionFilter.kind = .income
        #expect(dashboard.monthlySpending.total == -120)
        #expect(dashboard.monthlySpending.totals.spending == 0)
        #expect(dashboard.topGroups.map(\.amount) == [-120])
        var draft = tags.draft(for: .edit("dining"))
        draft.includesInSpending = false
        #expect(tags.save(draft, as: .edit("dining")))
        #expect(dashboard.monthlySpending.total == 0)
        #expect(tags.trend.total == 40)
        #expect(tags.detail(for: "coffee")?.trend.totals.income == 0)
        #expect(dashboard.topTags.isEmpty)
    }

    private func make(
        transactions: [Transaction] = VMFixture.transactions, history: [BalancePoint] = []
    ) -> (DashboardViewModel, AppState, FinanceStore) {
        let store = VMFixture.store(transactions: transactions, history: history)
        let appState = AppState()
        // Exercise the original gross spending chart independently of the new Net default.
        appState.spendingMetric = .spending
        let viewModel = DashboardViewModel(
            store: store, appState: appState, now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        return (viewModel, appState, store)
    }

    @Test func monthlySpendingCard() {
        let (viewModel, _, _) = make()
        let card = viewModel.monthlySpending
        #expect(card.monthName == "November")
        #expect(card.caption == "spent in November")
        #expect(card.spent == 185)
        #expect(card.points.count == 12)
        #expect(card.comparison.contains("more than last month so far"))
        #expect(card.hasData)
    }

    @Test func chartInspectionComparesTheSameDayAndCarriesQuietDays() throws {
        let (viewModel, _, _) = make()
        let day = try #require(viewModel.monthlySpending.inspection(at: 6))
        #expect(day.day == 6)
        #expect(day.currentTotal == 150)
        #expect(day.previousTotal == 40)
        #expect(day.currentDateLabel == "Nov 6")
        #expect(day.previousDateLabel == "Oct 6")
    }

    @Test func chartInspectionDoesNotInventFutureSpending() throws {
        let (viewModel, _, _) = make()
        let day = try #require(viewModel.monthlySpending.inspection(at: 20))
        #expect(day.currentTotal == nil)
        #expect(day.previousTotal == 150)
    }

    @Test func continuousSelectionInterpolatesTheDrawnLines() throws {
        let (viewModel, _, _) = make()
        let model = viewModel.monthlySpending
        let betweenCurrent = try #require(model.selection(at: 4.5))
        #expect(betweenCurrent.position == 4.5)
        #expect(betweenCurrent.currentTotal == 125)
        #expect(betweenCurrent.previousTotal == 40)
        #expect(betweenCurrent.delta == 85)
        #expect(betweenCurrent.isInterpolated)
        let betweenPrevious = try #require(model.selection(at: 9.5))
        #expect(betweenPrevious.currentTotal == 150)
        #expect(betweenPrevious.previousTotal == 70)
        #expect(betweenPrevious.delta == 80)
    }

    @Test func continuousSelectionKeepsSubDayPrecisionAndBounds() throws {
        let (viewModel, _, _) = make()
        let model = viewModel.monthlySpending
        let fine = try #require(model.selection(at: 4.001))
        let fineValue = try #require(fine.currentValue)
        #expect(abs(fineValue - 100.05) < 0.000001)
        #expect(model.selection(at: -5)?.position == 1)
        let latest = try #require(model.selection(at: 40))
        #expect(latest.position == 31)
        #expect(latest.currentTotal == nil)
        #expect(latest.previousTotal == 160)
        #expect(latest.displayDateLabel == "Oct 31")
        #expect(latest.delta == nil)
        #expect(!latest.isInterpolated)
        #expect(model.selection(at: .nan) == nil)
        #expect(model.selection(at: .infinity) == nil)
    }

    @Test func scrubPastTodayReadsOnlyTheHistoricalLine() throws {
        let (viewModel, _, _) = make()
        let chart = viewModel.monthlySpending
        let today = try #require(chart.selection(at: 12))
        #expect(today.currentTotal == 185)
        #expect(today.delta == 65)
        let later = try #require(chart.selection(at: 19.5))
        #expect(later.position == 19.5)
        #expect(later.currentTotal == nil)
        #expect(later.displayTotal == 135)
        #expect(later.displayDateLabel == "Oct 20")
        #expect(later.percentChange == nil)
        #expect(!later.accessibilitySummary.contains("Nov"))
    }

    @Test func choosingAnOlderMonthIsSharedByAllSpendingCharts() throws {
        let older = [
            VMFixture.tx("a", VMFixture.date(2025, 11, 1), dollars: -300, category: VMFixture.dining),
            VMFixture.tx("b", VMFixture.date(2025, 11, 24), dollars: -50, category: VMFixture.groceries),
            VMFixture.tx("c", VMFixture.date(2025, 12, 1, 0), dollars: -1000)
        ]
        let (dashboard, state, store) = make(transactions: VMFixture.transactions + older)
        let tags = TagsViewModel(store: store, appState: state, now: { VMFixture.now },
                                 calendar: VMFixture.calendar, locale: VMFixture.locale)
        let choices = dashboard.monthlySpending.comparisonMonths
        #expect(choices.count == 12)
        #expect(choices.first?.name == "October")
        let oldest = try #require(choices.last)
        #expect(oldest.name == "November 2025")
        state.selectedSpendingDay = 7
        state.spendingComparisonMonth = oldest.id
        #expect(state.selectedSpendingDay == nil)
        let chart = dashboard.monthlySpending
        #expect(chart.spent == 185)
        #expect(chart.lastMonthToDate == 300)
        #expect(chart.selection(at: 12)?.delta == -115)
        #expect(chart.selection(at: 24)?.displayTotal == 350)
        #expect(chart.selection(at: 24)?.displayDateLabel == "Nov 24, 2025")
        #expect(tags.trend.previousMonthName == oldest.name)
        let detail = try #require(tags.detail(for: VMFixture.dining.id))
        #expect(detail.trend.comparisonMonths == choices)
        #expect(detail.trend.selection(at: 24)?.displayTotal == 300)
        #expect(tags.detail(for: VMFixture.unusedTag.id)?.trend.previousMonthName == oldest.name)
        state.spendingComparisonMonth = nil
        #expect(dashboard.monthlySpending.lastMonthToDate == 120)
    }

    @Test func differenceReadoutShowsMagnitudePercentageAndDirection() throws {
        let (viewModel, _, _) = make()
        let positive = try #require(viewModel.monthlySpending.selection(at: 12))
        #expect(positive.differenceText(locale: VMFixture.locale) == "$65.00 (54.17%)")
        #expect(positive.directionSymbol == "arrowtriangle.up.fill")
        let negative = SpendingChartSelection(position: 1, currentTotal: 40, previousTotal: 100,
            currentDateLabel: "Nov 1", previousDateLabel: "Oct 1", isInterpolated: false)
        #expect(negative.differenceText(locale: VMFixture.locale) == "$60.00 (60.00%)")
        #expect(negative.directionSymbol == "arrowtriangle.down.fill")
        let empty = SpendingChartSelection(position: 1, currentTotal: 0, previousTotal: 0,
            currentDateLabel: "Nov 1", previousDateLabel: "Oct 1", isInterpolated: false)
        #expect(empty.percentChange == nil)
        #expect(empty.differenceText(locale: VMFixture.locale) == "$0.00")
        #expect(empty.directionSymbol == "minus")
    }

    @Test func inspectedDaySurvivesRecreatingTheDashboardForAFold() {
        let (viewModel, appState, store) = make()
        viewModel.selectedSpendingDay = 7
        let recreated = DashboardViewModel(store: store, appState: appState)
        #expect(recreated.selectedSpendingDay == 7)
        recreated.selectedSpendingDay = nil
        #expect(viewModel.selectedSpendingDay == nil)
    }

    @Test func chartInspectionClampsAndRejectsInvalidCoordinates() {
        let (viewModel, _, _) = make()
        let model = viewModel.monthlySpending
        #expect(model.inspection(at: -10)?.day == 1)
        #expect(model.inspection(at: 50)?.day == 31)
        #expect(model.inspection(at: 5.7)?.day == 6)
        #expect(model.inspection(at: .nan) == nil)
    }

    @Test func chartInspectionUsesTheLastActualDateOfAShorterPreviousMonth() throws {
        let transactions = [VMFixture.tx("feb", VMFixture.date(2026, 2, 28), dollars: -80)]
        let viewModel = DashboardViewModel(
            store: VMFixture.store(transactions: transactions), appState: AppState(),
            now: { VMFixture.date(2026, 3, 30) }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        let day = try #require(viewModel.monthlySpending.inspection(at: 30))
        #expect(day.currentTotal == 0)
        #expect(day.previousTotal == 80)
        #expect(day.previousDateLabel == "Feb 28")
        #expect(viewModel.monthlySpending.previousMonthName == "February")
    }

    @Test func chartInspectionHandlesEmptyHistoryAcrossTheYearBoundary() throws {
        let viewModel = DashboardViewModel(
            store: VMFixture.store(transactions: []), appState: AppState(),
            now: { VMFixture.date(2027, 1, 1) }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        let day = try #require(viewModel.monthlySpending.inspection(at: 1))
        #expect(day.currentTotal == 0)
        #expect(day.previousTotal == 0)
        #expect(day.previousDateLabel == "Dec 1, 2026")
        #expect(viewModel.monthlySpending.lastMonthToDate == 0)
    }

    @Test func comparisonWordsLessAndSame() {
        let fewer = [
            VMFixture.tx("a", VMFixture.date(2026, 10, 2), dollars: -100),
            VMFixture.tx("b", VMFixture.date(2026, 11, 2), dollars: -40),
        ]
        let less = DashboardViewModel.comparisonText(
            MonthlySpending(transactions: fewer, now: VMFixture.now, calendar: VMFixture.calendar)
        )
        #expect(less.contains("less than last month so far"))
        let same = [
            VMFixture.tx("a", VMFixture.date(2026, 10, 2), dollars: -100),
            VMFixture.tx("b", VMFixture.date(2026, 11, 2), dollars: -100),
        ]
        #expect(DashboardViewModel.comparisonText(
            MonthlySpending(transactions: same, now: VMFixture.now, calendar: VMFixture.calendar)
        ) == "Same as last month so far")
    }

    @Test func recentTransactionsIncludeReviewedAndPendingNewestFirst() {
        let (viewModel, _, _) = make()
        let sections = viewModel.recentSections
        let rows = sections.flatMap(\.rows)
        #expect(sections.first?.title == "TODAY")
        #expect(rows.map(\.merchant) == ["Merchant n3", "Merchant n4", "Merchant n2", "Merchant n5",
                                         "Merchant n6", "Merchant n1", "Merchant o5", "Merchant o4"])
        #expect(rows.first?.isPending == true)
    }

    @Test func recentTransactionsKeepOnlyTheNewestEight() {
        let many = (1...20).map {
            VMFixture.tx("r\($0)", VMFixture.date(2026, 11, $0), dollars: -$0)
        }
        let (viewModel, _, _) = make(transactions: many)
        let rows = viewModel.recentSections.flatMap(\.rows)
        #expect(rows.count == DashboardViewModel.recentRowLimit)
        #expect(rows.first?.merchant == "Merchant r20")
        #expect(rows.last?.merchant == "Merchant r13")
    }

    @Test func recentTransactionsAreEmptyWithoutActivity() {
        let (viewModel, _, _) = make(transactions: [])
        #expect(viewModel.recentSections.isEmpty)
    }

    @Test func topTagsAreThisMonthsSpendRanked() {
        let (viewModel, _, _) = make()
        let top = viewModel.topTags
        #expect(top.map(\.name) == ["Dining", "Groceries", "No tags"])
        #expect(top.map(\.amount) == [150, 25, 10])
        #expect(top[0].emoji == "🍔")
    }

    @Test func cardLinksNavigate() {
        let (viewModel, appState, _) = make()
        appState.transactionFilter = .pending
        appState.searchText = "Coffee"
        appState.selectedTransactionID = VMFixture.transactions[0].id
        viewModel.showTransactions()
        #expect(appState.destination == .transactions)
        #expect(appState.transactionFilter == .pending)
        #expect(appState.searchText.isEmpty)
        #expect(appState.selectedTransactionID == nil)
        viewModel.showTags()
        #expect(appState.destination == .tags)
        viewModel.openTag(VMFixture.dining.id)
        #expect(appState.selectedTagID == VMFixture.dining.id)
        let id = VMFixture.transactions[0].id
        viewModel.openTransaction(id)
        #expect(appState.destination == .tags)
        #expect(appState.selectedTransactionID == id)
    }

    @Test func noTagsFromDashboardOpensItsListAboveDashboard() {
        let store = VMFixture.store()
        let state = AppState()
        let viewModel = DashboardViewModel(store: store, appState: state)
        viewModel.openTag(nil)
        #expect(state.destination == .dashboard)
        #expect(state.navigationPath == [.untaggedTransactions])
    }


    @Test func demoDataFillsEveryCard() {
        let snapshot = MockData.snapshot(now: VMFixture.now, calendar: VMFixture.calendar)
        let store = FinanceStore(snapshot: snapshot)
        let viewModel = DashboardViewModel(
            store: store, appState: AppState(), now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        #expect(viewModel.monthlySpending.spent > 0)
        #expect(viewModel.monthlySpending.comparisonPoints.count > 1)
        #expect(!viewModel.recentSections.isEmpty)
        #expect(!viewModel.topTags.isEmpty)
        let magnitudes = viewModel.topTags.map(\.amount.magnitude)
        #expect(magnitudes == magnitudes.sorted(by: >))
    }
}

@Suite("DashboardLayout")
struct DashboardLayoutTests {
    @Test func regularColumnsLeaveRoomForDetailOnNarrowCanvases() {
        for width: CGFloat in [660, 800, 950] {
            let sidebar = AFLayout.sidebarWidth(availableWidth: width)
            #expect(width - sidebar >= width * 0.7)
            #expect(sidebar > 160)
        }
    }

    @Test func reviewRowsKeepTheFullCanvasAtNarrowRegularWidths() {
        // A 600–800 pt canvas cannot fit two cards containing a checkbox, full merchant,
        // tag and amount. These are canvas widths, independent of the device or its insets.
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: 600) == .single)
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: 800) == .single)
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: 1200) == .twoColumns)
    }

    @Test func compactIsAlwaysOneColumn() {
        #expect(DashboardLayout.resolve(isRegular: false, canvasWidth: 2000) == .single)
    }

    // MARK: Coalesced measurements

    @Test func chartHeightOnlyChangesBetweenItsLimits() {
        #expect(AFLayout.dashboardChartHeight(contentWidth: 0) == AFLayout.dashboardChartHeight)
        #expect(AFLayout.dashboardChartHeight(contentWidth: 200) == AFLayout.dashboardChartMinHeight)
        #expect(AFLayout.dashboardChartHeight(contentWidth: 300) == 300 * AFLayout.dashboardChartHeightToWidth)
        // Every wide canvas resolves to one value, so resizing between them does not update the chart.
        for width: CGFloat in [420, 700, 1100] {
            #expect(AFLayout.dashboardChartHeight(contentWidth: width) == AFLayout.dashboardChartMaxHeight)
        }
    }

    @Test func topFadeStopsChangingOutsideItsRange() {
        let width = AFLayout.pageEdgeFadeWidth
        #expect(AFLayout.pageTopFadeDistance(scrolled: -80) == 0)
        #expect(AFLayout.pageTopFadeDistance(scrolled: width / 2) == width / 2)
        #expect(AFLayout.pageTopFadeDistance(scrolled: width) == width)
        #expect(AFLayout.pageTopFadeDistance(scrolled: 5_000) == width)
    }

    // MARK: Clearance above the floating bottom bar

    @Test func contentClearsTheWholeBarRegionWhenTheSystemReservesNothing() {
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 96, systemInset: 0, hasVerticalBars: false) == 96)
    }

    @Test func clearanceNeverDoubleCountsWhatTheSystemAlreadyReserves() {
        // Partly reserved: only the missing part is added.
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 96, systemInset: 34, hasVerticalBars: false) == 62)
        // Fully (or more than) reserved: nothing is added, and never a negative amount.
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 96, systemInset: 96, hasVerticalBars: false) == 0)
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 34, systemInset: 96, hasVerticalBars: false) == 0)
    }

    @Test func verticalSideBarsKeepTheirExistingBottomSpacing() {
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 96, systemInset: 0, hasVerticalBars: true) == 0)
    }

    @Test func clearanceIgnoresNonsenseInsets() {
        // A rubber-banding scroll view can briefly report a negative inset; no bar region means no clearance.
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 96, systemInset: -20, hasVerticalBars: false) == 96)
        #expect(AFLayout.bottomBarClearance(bottomBarRegion: 0, systemInset: 0, hasVerticalBars: false) == 0)
    }

    @Test func regularUsesTwoColumnsOnlyWhenTheCanvasIsWideEnough() {
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: AFLayout.dashboardTwoColumnMinWidth) == .twoColumns)
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: AFLayout.dashboardTwoColumnMinWidth - 1) == .single)
        #expect(DashboardLayout.resolve(isRegular: true, canvasWidth: 0) == .single)
    }
}

// MARK: - Transactions

@MainActor
@Suite("TransactionsViewModel")
struct TransactionsViewModelTests {
    private func make() -> (TransactionsViewModel, AppState) {
        let appState = AppState()
        let viewModel = TransactionsViewModel(
            store: VMFixture.store(), appState: appState,
            now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        return (viewModel, appState)
    }

    @Test func groupsEverythingByDayNewestFirst() {
        let (viewModel, _) = make()
        let titles = viewModel.sections.map(\.title)
        #expect(titles.first == "TODAY")
        #expect(titles.contains("NOVEMBER 5"))
        #expect(titles.contains("OCTOBER 31"))
        #expect(viewModel.sections.flatMap(\.rows).count == VMFixture.transactions.count)
    }

    @Test func filtersApplyAndLiveInAppState() {
        let (viewModel, appState) = make()
        viewModel.filter = .pending
        #expect(appState.transactionFilter == .pending)
        #expect(viewModel.sections.flatMap(\.rows).count == 1)
        viewModel.filter = .pending
        #expect(viewModel.sections.flatMap(\.rows).map(\.merchant) == ["Merchant n3"])
        viewModel.clearFilter()
        #expect(viewModel.filter == .all)
    }

    @Test func searchMatchesMerchantTagAndAccount() {
        let (viewModel, _) = make()
        viewModel.searchText = "n3"
        #expect(viewModel.sections.flatMap(\.rows).map(\.merchant) == ["Merchant n3"])
        viewModel.searchText = "dining"                       // by tag name
        #expect(viewModel.filteredTransactions.count == 5)
        viewModel.searchText = "everyday"                     // by account name: all are on checking
        #expect(viewModel.filteredTransactions.count == VMFixture.transactions.count)
        viewModel.searchText = "zzz-no-match"
        #expect(viewModel.isEmpty)
        #expect(viewModel.emptyMessage == "Nothing matches your search.")
    }

    @Test func emptyMessageDependsOnFilter() {
        let (viewModel, _) = make()
        viewModel.filter = .pending
        #expect(viewModel.emptyMessage == "Nothing matches this filter.")
    }

    @Test func detailIsReadyToRender() throws {
        let (viewModel, _) = make()
        let target = VMFixture.tx("n3", VMFixture.date(2026, 11, 12, 10), dollars: -25, category: VMFixture.groceries, pending: true)
        let detail = try #require(viewModel.detail(for: target.id))
        #expect(detail.merchant == "Merchant n3")
        #expect(detail.heading == "Regular transaction")
        #expect(detail.dateText == "Thursday, November 12")
        #expect(
            TransactionsViewModel.formattedDate(
                VMFixture.date(2025, 2, 26, 10), now: VMFixture.now,
                calendar: VMFixture.calendar, locale: VMFixture.locale
            ) == "Wednesday, February 26, 2025"
        )
        #expect(detail.tags.map(\.name) == ["Groceries"])
        #expect(detail.accountName == "Everyday Checking")
        #expect(detail.accountMask == "6717")
        #expect(detail.isPending)
        #expect(detail.originalDescription == "ORIGINAL n3")
        #expect(viewModel.detail(for: "no-such-id") == nil)
    }

    @Test func detailSkipsEmptyOrRepeatedBankDescriptions() throws {
        for description in ["  ", " \nMERCHANT A "] {
            var transaction = VMFixture.tx("a", VMFixture.now, dollars: -5)
            transaction.originalDescription = description
            let model = TransactionsViewModel(store: VMFixture.store(transactions: [transaction]), appState: AppState())
            let detail = try #require(model.detail(for: transaction.id))
            #expect(detail.originalDescription == nil)
        }
    }

}

// MARK: - Accounts

@MainActor
@Suite("AccountsViewModel")
struct AccountsViewModelTests {
    private func make(history: [BalancePoint] = []) -> (AccountsViewModel, AppState) {
        let appState = AppState()
        let viewModel = AccountsViewModel(
            store: VMFixture.store(history: history), appState: appState,
            now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        return (viewModel, appState)
    }

    @Test func groupsByTypeInDisplayOrderWithTotals() {
        let (viewModel, _) = make()
        let groups = viewModel.groups
        #expect(groups.map(\.type) == [.creditCard, .depository])
        #expect(groups.map(\.title) == ["Credit cards", "Depository"])
        #expect(groups[0].total == -200)
        #expect(groups[1].total == 1500)
        #expect(groups[1].rows.map(\.name) == ["Everyday Checking", "High-Yield Savings"])
        #expect(groups[1].rows[0].subtitle == "Harbor Bank · Depository")
        #expect(groups[0].rows[0].utilizationText == "20% used")
    }

    @Test func netWorthUsesTheSharedTimeframeInAppState() {
        let history = [
            BalancePoint(date: VMFixture.date(2026, 10, 12), value: 1000),
            BalancePoint(date: VMFixture.date(2026, 11, 12), value: 1300),
        ]
        let (viewModel, appState) = make(history: history)
        #expect(viewModel.timeframe == .threeMonths)
        viewModel.timeframe = .week
        #expect(appState.netWorthTimeframe == .week)         // survives a fold: it lives in AppState
        #expect(viewModel.netWorth.timeframe == .week)
        #expect(viewModel.netWorth.value == 1300)             // 1000 + (-200) + 500
    }

    @Test func netWorthIsTheSumOfBalances() {
        let (viewModel, _) = make()
        #expect(viewModel.netWorth.value == 1300)
    }

    @Test func collapsedGroupsLiveInAppState() {
        let (viewModel, appState) = make()
        #expect(viewModel.isCollapsed(.depository))
        viewModel.toggleGroup(.depository)
        let restored = AccountsViewModel(store: VMFixture.store(), appState: appState)
        #expect(!restored.isCollapsed(.depository))
        #expect(restored.isCollapsed(.creditCard))
        #expect(restored.groups.first { $0.type == .creditCard }?.rows.count == 1)
        restored.toggleGroup(.depository)
        #expect(viewModel.isCollapsed(.depository))
    }

    @Test func detailHasRecentTransactionsWithoutRepeatingTheAccount() throws {
        let (viewModel, _) = make()
        let detail = try #require(viewModel.detail(for: VMFixture.checking.id))
        #expect(detail.name == "Everyday Checking")
        #expect(detail.balance == 1000)
        #expect(detail.typeTitle == "Depository")
        #expect(detail.utilization == nil)
        #expect(detail.recent.flatMap(\.rows).count == AccountsViewModel.recentLimit)
        #expect(detail.recent.flatMap(\.rows).allSatisfy { $0.accountName == nil })

        let card = try #require(viewModel.detail(for: VMFixture.card.id))
        #expect(card.utilization == 0.2)
        #expect(card.creditLimit == 1000)
        #expect(viewModel.detail(for: "missing") == nil)
    }

    @Test func openingAnAccountSelectsIt() {
        let (viewModel, appState) = make()
        viewModel.open(VMFixture.card.id)
        #expect(appState.destination == .dashboard)
        #expect(appState.selectedAccountID == VMFixture.card.id)
    }
}

// MARK: - Tags

@MainActor
@Suite("TagsViewModel")
struct TagsViewModelTests {
    private func make() -> (TagsViewModel, AppState) {
        let appState = AppState()
        let viewModel = TagsViewModel(
            store: VMFixture.store(), appState: appState,
            now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        return (viewModel, appState)
    }

    @Test func listsEveryTagRankedBySpendThenTheUnspentOnes() {
        let (viewModel, state) = make()
        state.spendingMetric = .spending
        // Dining 150, Groceries 25; then the tags with no spend this month, in their own order. Untagged spend (10) is
        // its own row, not a tag.
        #expect(viewModel.rows.map(\.name) == ["Dining", "Groceries", "Income", "Gifts"])
        #expect(viewModel.rows.map(\.amount) == [150, 25, 0, 0])
        #expect(viewModel.untaggedRow?.amount == 10)
        #expect(viewModel.totalSpent == 185)
        #expect(viewModel.monthName == "November")
    }

    @Test func detailShowsMonthSpendAndAllItsTransactions() throws {
        let (viewModel, _) = make()
        let detail = try #require(viewModel.detail(for: VMFixture.dining.id))
        #expect(detail.pill == TagPillModel(emoji: "🍔", name: "Dining", color: .pink))
        #expect(detail.spent == 150)
        #expect(detail.transactionCount == 5)                     // 2 in November, 3 in October
        #expect(detail.sections.flatMap(\.rows).allSatisfy { $0.tag.name == "Dining" })
        #expect(viewModel.detail(for: "missing") == nil)
    }

    @Test func openingATagSelectsIt() {
        let (viewModel, appState) = make()
        viewModel.open(VMFixture.groceries.id)
        #expect(appState.destination == .dashboard)
        #expect(appState.selectedTagID == VMFixture.groceries.id)
    }
}

// MARK: - Search

@MainActor
@Suite("SearchViewModel")
struct SearchViewModelTests {
    @Test func matchesAccountsAndTransactions() {
        let viewModel = SearchViewModel(
            store: VMFixture.store(), appState: AppState(),
            now: { VMFixture.now }, calendar: VMFixture.calendar, locale: VMFixture.locale
        )
        #expect(viewModel.accountRows(matching: "summit").map(\.name) == ["Summit Cash Card"])
        #expect(viewModel.transactionSections(matching: "n3").flatMap(\.rows).count == 1)
        #expect(viewModel.transactionSections(matching: "   ").isEmpty)
        #expect(viewModel.accountRows(matching: "").isEmpty)
    }
}
