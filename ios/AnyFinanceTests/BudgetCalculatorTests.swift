import Foundation
import Testing
@testable import AnyFinance

// Budgets, part 1: the pure calculator (spent, remaining, percent used per calendar month) and the budget value
// types. Fixed calendars and dates; no store, no clock, no network.

private enum BudgetFixture {
    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    static let utc = calendar("UTC")
    static let losAngeles = calendar("America/Los_Angeles")
    static let tokyo = calendar("Asia/Tokyo")

    static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0,
        in calendar: Calendar = utc
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))
            ?? .distantPast
    }

    static func month(_ year: Int, _ month: Int, in calendar: Calendar = utc) -> DateInterval {
        BudgetCalculator.month(containing: date(year, month, 15, in: calendar), calendar: calendar)
    }

    static let november = month(2026, 11)
    static let day = date(2026, 11, 10)

    static let dining = AnyFinance.Category(id: "dining", name: "Dining", color: .pink, emoji: "🍔", groupID: "food")
    static let coffee = AnyFinance.Category(id: "coffee", name: "Coffee", color: .gold, emoji: "☕️", groupID: "food")
    static let transport = AnyFinance.Category(id: "transport", name: "Transport", color: .orange, emoji: "🚌", groupID: "everyday")
    static let gifts = AnyFinance.Category(id: "gifts", name: "Gifts", color: .blue, emoji: "🎁")
    static let reimbursed = AnyFinance.Category(
        id: "reimbursed", name: "Reimbursed", color: .gray, emoji: "🧾", includesInSpending: false
    )
    static let categories = [dining, coffee, transport, gifts, reimbursed]
    static let groups = [
        TagGroup(id: "food", name: "Food & drink", sortOrder: 0),
        TagGroup(id: "everyday", name: "Everyday", sortOrder: 1),
    ]

    /// `amount` is signed like the model: negative is money out.
    static func tx(
        _ id: String, _ amount: Decimal, on date: Date = day, tags: [CategoryID] = [],
        kind: TransactionKind = .regular, account: AccountID = "A1", pending: Bool = false
    ) -> Transaction {
        Transaction(
            simplefinId: id, accountID: account, amount: amount, currencyCode: "USD", postedDate: date,
            isPending: pending, merchant: "Merchant \(id)", originalDescription: "DESC \(id)",
            tags: tags.map { TaggedAssignment(tagID: $0, source: .manual) }, kind: kind
        )
    }

    static func budget(_ id: BudgetID, _ target: BudgetTarget, _ amount: Decimal, rollsOver: Bool = false) -> Budget {
        Budget(id: id, target: target, amount: amount, rollsOver: rollsOver, createdAt: date(2026, 1, 1))
    }

    static func statuses(
        _ budgets: [Budget], _ transactions: [Transaction], month: DateInterval = november,
        categories: [AnyFinance.Category] = categories, groups: [TagGroup] = groups, hidden: Set<AccountID> = []
    ) -> [BudgetStatus] {
        BudgetCalculator.statuses(for: budgets, transactions: transactions, categories: categories, groups: groups,
                                  month: month, hiddenAccountIDs: hidden)
    }

    static func spent(
        _ target: BudgetTarget, _ transactions: [Transaction], month: DateInterval = november,
        categories: [AnyFinance.Category] = categories, groups: [TagGroup] = groups, hidden: Set<AccountID> = []
    ) -> Decimal? {
        statuses([budget("b", target, 100)], transactions, month: month, categories: categories, groups: groups,
                 hidden: hidden).first?.spent
    }
}

private typealias F = BudgetFixture

@Suite("Budget calculator: spent, remaining, percent used")
struct BudgetCalculatorBasicsTests {
    @Test func aTagBudgetReportsSpentRemainingAndPercentUsed() throws {
        let transactions = [F.tx("a", -30, tags: ["dining"]), F.tx("b", -20, tags: ["dining"])]
        let status = try #require(F.statuses([F.budget("b1", .tag("dining"), 200)], transactions).first)
        #expect(status.id == "b1")
        #expect(status.month == F.november)
        #expect(status.limit == 200)
        #expect(status.spent == 50)
        #expect(status.remaining == 150)
        #expect(status.leftToSpend == 150)
        #expect(status.overspent == 0)
        #expect(status.percentUsed == 0.25)
        #expect(!status.isOver)
    }

    @Test func nothingSpentLeavesTheWholeBudget() throws {
        let status = try #require(F.statuses([F.budget("b1", .overall, 80)], []).first)
        #expect(status.spent == 0)
        #expect(status.remaining == 80)
        #expect(status.percentUsed == 0)
        #expect(!status.isOver)
    }

    @Test func spendingExactlyTheLimitIsNotOver() throws {
        let status = try #require(F.statuses([F.budget("b1", .tag("dining"), 50)], [F.tx("a", -50, tags: ["dining"])]).first)
        #expect(status.remaining == 0)
        #expect(status.leftToSpend == 0)
        #expect(status.percentUsed == 1)
        #expect(!status.isOver)
    }

    @Test func overspendingGivesANegativeRemainderAndMoreThanOneHundredPercent() throws {
        let status = try #require(F.statuses([F.budget("b1", .tag("dining"), 100)], [F.tx("a", -150, tags: ["dining"])]).first)
        #expect(status.spent == 150)
        #expect(status.remaining == -50)
        #expect(status.leftToSpend == 0)
        #expect(status.overspent == 50)
        #expect(status.percentUsed == 1.5)
        #expect(status.isOver)
    }

    @Test func centsStayExact() throws {
        let transactions = [
            F.tx("a", Decimal(string: "-0.10") ?? 0, tags: ["coffee"]),
            F.tx("b", Decimal(string: "-0.20") ?? 0, tags: ["coffee"]),
            F.tx("c", Decimal(string: "-19.99") ?? 0, tags: ["coffee"]),
        ]
        let status = try #require(F.statuses([F.budget("b1", .tag("coffee"), Decimal(string: "25.50") ?? 0)], transactions).first)
        #expect(status.spent == Decimal(string: "20.29"))
        #expect(status.remaining == Decimal(string: "5.21"))
    }

    @Test func aNonPositiveLimitHasNoPercentage() {
        // Validation never stores one; the calculator still must not divide by zero.
        let zero = BudgetStatus(budget: F.budget("z", .overall, 0), month: F.november, spent: 10)
        #expect(zero.percentUsed == nil)
        #expect(zero.remaining == -10)
        #expect(zero.isOver)
    }

    @Test func noBudgetsGiveNoStatusesAndInputOrderIsKept() {
        #expect(F.statuses([], [F.tx("a", -5)]).isEmpty)
        let budgets = [F.budget("t", .tag("dining"), 10), F.budget("o", .overall, 10), F.budget("g", .group("food"), 10)]
        #expect(F.statuses(budgets, []).map(\.id) == ["t", "o", "g"])
    }

    @Test func pendingTransactionsCountLikeTheDashboard() {
        let transactions = [F.tx("p", -12, tags: ["dining"], pending: true), F.tx("q", -8, tags: ["dining"])]
        #expect(F.spent(.tag("dining"), transactions) == 20)
        #expect(F.spent(.overall, transactions) == 20)
    }

    @Test func theOverallBudgetMatchesTheDashboardSpendingTotal() {
        let transactions = [
            F.tx("a", -30, tags: ["dining", "coffee"]), F.tx("b", -7), F.tx("c", 2_000, tags: ["gifts"], kind: .income),
            F.tx("d", -500, kind: .transfer), F.tx("e", 15, tags: ["dining"]), F.tx("f", -40, tags: ["reimbursed"]),
        ]
        let total = SpendingMath.total(transactions, in: F.november, categories: F.categories)
        #expect(total == 37)
        #expect(F.spent(.overall, transactions) == total)
    }
}

@Suite("Budget calculator: what counts as spending")
struct BudgetCalculatorAccountingTests {
    @Test func aTransactionWithSeveralTagsCountsInFullUnderEachAndOnceOverall() {
        // There are no split amounts in the app: each tag sees the whole transaction.
        let transactions = [F.tx("a", -10, tags: ["dining", "coffee"])]
        #expect(F.spent(.tag("dining"), transactions) == 10)
        #expect(F.spent(.tag("coffee"), transactions) == 10)
        #expect(F.spent(.group("food"), transactions) == 10)      // both tags are in Food & drink: once
        #expect(F.spent(.overall, transactions) == 10)
        #expect(F.spent(.tag("transport"), transactions) == 0)
    }

    @Test func tagsInTwoGroupsCountInFullInBothGroups() {
        let transactions = [F.tx("a", -20, tags: ["dining", "transport"])]
        #expect(F.spent(.group("food"), transactions) == 20)
        #expect(F.spent(.group("everyday"), transactions) == 20)
        #expect(F.spent(.overall, transactions) == 20)
    }

    @Test func overlappingBudgetsAreEachMeasuredInFullAndNeverSummed() {
        let transactions = [
            F.tx("t1", -10, tags: ["dining", "coffee"]),
            F.tx("t2", -20, tags: ["dining", "transport"]),
            F.tx("t3", -5, tags: ["gifts"]),
            F.tx("t4", -7),
        ]
        let budgets = [
            F.budget("overall", .overall, 100), F.budget("food", .group("food"), 40),
            F.budget("dining", .tag("dining"), 25), F.budget("coffee", .tag("coffee"), 10),
            F.budget("transport", .tag("transport"), 50), F.budget("gifts", .tag("gifts"), 5),
        ]
        let statuses = F.statuses(budgets, transactions)
        let spent = Dictionary(uniqueKeysWithValues: statuses.map { ($0.id, $0.spent) })
        #expect(spent["overall"] == 42)
        #expect(spent["food"] == 30)        // t1 once + t2
        #expect(spent["dining"] == 30)      // over its 25
        #expect(spent["coffee"] == 10)
        #expect(spent["transport"] == 20)
        #expect(spent["gifts"] == 5)
        #expect(statuses.first { $0.id == "dining" }?.isOver == true)
        #expect(statuses.first { $0.id == "food" }?.isOver == false)
        // The tag rows overlap: adding them up (65) would overstate the 42 actually spent.
        #expect(["dining", "coffee", "transport", "gifts"].compactMap { spent[BudgetID($0)] }.reduce(0, +) == 65)
    }

    @Test func untaggedSpendingCountsOnlyTowardTheOverallBudget() {
        let transactions = [F.tx("a", -9)]
        #expect(F.spent(.overall, transactions) == 9)
        #expect(F.spent(.tag("dining"), transactions) == 0)
        #expect(F.spent(.group("food"), transactions) == 0)
    }

    @Test func anUngroupedTagCountsTowardNoGroup() {
        let transactions = [F.tx("a", -9, tags: ["gifts"])]
        #expect(F.spent(.tag("gifts"), transactions) == 9)
        #expect(F.spent(.group("food"), transactions) == 0)
        #expect(F.spent(.group("everyday"), transactions) == 0)
    }

    @Test func refundsDoNotGiveBudgetBack() {
        // A regular credit counts toward neither spending nor income (`SpendingMath.contribution`).
        let transactions = [F.tx("buy", -60, tags: ["dining"]), F.tx("refund", 25, tags: ["dining"])]
        #expect(F.spent(.tag("dining"), transactions) == 60)
        #expect(F.spent(.group("food"), transactions) == 60)
        #expect(F.spent(.overall, transactions) == 60)
        #expect(F.spent(.tag("dining"), [F.tx("refund", 25, tags: ["dining"])]) == 0)
    }

    @Test func incomeNeverCountsEvenWhenTaggedOrNegative() {
        let transactions = [
            F.tx("pay", 3_000, tags: ["dining"], kind: .income),
            F.tx("clawback", -40, tags: ["dining"], kind: .income),
        ]
        #expect(F.spent(.tag("dining"), transactions) == 0)
        #expect(F.spent(.group("food"), transactions) == 0)
        #expect(F.spent(.overall, transactions) == 0)
    }

    @Test func transfersNeverCountInEitherDirection() {
        let transactions = [
            F.tx("out", -500, tags: ["dining"], kind: .transfer),
            F.tx("in", 500, tags: ["dining"], kind: .transfer),
            F.tx("real", -11, tags: ["dining"]),
        ]
        #expect(F.spent(.tag("dining"), transactions) == 11)
        #expect(F.spent(.group("food"), transactions) == 11)
        #expect(F.spent(.overall, transactions) == 11)
    }

    @Test func aTagExcludedFromSpendingRemovesTheTransactionFromEveryBudget() {
        let transactions = [
            F.tx("work-dinner", -80, tags: ["dining", "reimbursed"]),
            F.tx("own-dinner", -30, tags: ["dining"]),
            F.tx("expense", -45, tags: ["reimbursed"]),
        ]
        #expect(F.spent(.tag("dining"), transactions) == 30)
        #expect(F.spent(.group("food"), transactions) == 30)
        #expect(F.spent(.overall, transactions) == 30)
        // A budget on the excluded tag itself never fills.
        #expect(F.spent(.tag("reimbursed"), transactions) == 0)
    }

    @Test func includingTheTagAgainRestoresItsSpending() {
        var reimbursed = F.reimbursed
        reimbursed.includesInSpending = true
        let categories = [F.dining, F.coffee, F.transport, F.gifts, reimbursed]
        let transactions = [F.tx("work-dinner", -80, tags: ["dining", "reimbursed"])]
        #expect(F.spent(.tag("dining"), transactions, categories: categories) == 80)
        #expect(F.spent(.tag("reimbursed"), transactions, categories: categories) == 80)
        #expect(F.spent(.overall, transactions, categories: categories) == 80)
    }

    @Test func hiddenAccountsAreLeftOut() {
        let transactions = [
            F.tx("seen", -10, tags: ["dining"], account: "A1"),
            F.tx("hidden", -90, tags: ["dining"], account: "HIDDEN"),
        ]
        #expect(F.spent(.tag("dining"), transactions) == 100)
        #expect(F.spent(.tag("dining"), transactions, hidden: ["HIDDEN"]) == 10)
        #expect(F.spent(.group("food"), transactions, hidden: ["HIDDEN"]) == 10)
        #expect(F.spent(.overall, transactions, hidden: ["HIDDEN"]) == 10)
        #expect(F.spent(.overall, transactions, hidden: ["A1", "HIDDEN"]) == 0)
    }

    @Test func rolloverIsModeledButNotApplied() throws {
        #expect(!Budget(target: .overall, amount: 10).rollsOver)
        // October left 80 of 100 unspent; November still starts from 100, with or without the flag.
        let transactions = [
            F.tx("oct", -20, on: F.date(2026, 10, 10), tags: ["dining"]),
            F.tx("nov", -30, on: F.date(2026, 11, 10), tags: ["dining"]),
        ]
        let plain = try #require(F.statuses([F.budget("b", .tag("dining"), 100)], transactions).first)
        let rolling = try #require(F.statuses([F.budget("b", .tag("dining"), 100, rollsOver: true)], transactions).first)
        #expect(plain.spent == 30)
        #expect(rolling.spent == 30)
        #expect(rolling.limit == 100)
        #expect(rolling.remaining == 70)
        #expect(rolling.percentUsed == plain.percentUsed)
    }
}

@Suite("Budget calculator: deleted tags and groups")
struct BudgetCalculatorDeletedTargetTests {
    @Test func aBudgetForADeletedTagIsOmittedAndReportedAsOrphaned() {
        let budgets = [
            F.budget("gone", .tag("deleted-tag"), 50), F.budget("kept", .tag("dining"), 50), F.budget("all", .overall, 500),
        ]
        let transactions = [F.tx("a", -10, tags: ["deleted-tag", "dining"])]
        #expect(F.statuses(budgets, transactions).map(\.id) == ["kept", "all"])
        #expect(BudgetCalculator.orphaned(budgets, categories: F.categories, groups: F.groups).map(\.id) == ["gone"])
        #expect(BudgetCalculator.status(for: budgets[0], transactions: transactions, categories: F.categories,
                                        groups: F.groups, month: F.november) == nil)
    }

    @Test func aBudgetForADeletedGroupIsOmitted() {
        let budgets = [F.budget("gone", .group("deleted-group"), 50), F.budget("food", .group("food"), 50)]
        #expect(F.statuses(budgets, []).map(\.id) == ["food"])
        #expect(BudgetCalculator.orphaned(budgets, categories: F.categories, groups: F.groups).map(\.id) == ["gone"])
        // A group id that only survives on a tag (no group row) is not a budget target either.
        let stray = AnyFinance.Category(id: "stray", name: "Stray", color: .gray, groupID: "deleted-group")
        #expect(F.statuses(budgets, [F.tx("a", -5, tags: ["stray"])], categories: F.categories + [stray]).map(\.id) == ["food"])
    }

    @Test func aLeftoverAssignmentOfADeletedTagStillCountsOverallButInNoGroup() {
        let transactions = [F.tx("a", -10, tags: ["deleted-tag"]), F.tx("b", -4, tags: ["deleted-tag", "coffee"])]
        #expect(F.spent(.overall, transactions) == 14)
        #expect(F.spent(.tag("coffee"), transactions) == 4)
        #expect(F.spent(.group("food"), transactions) == 4)
        #expect(F.spent(.group("everyday"), transactions) == 0)
    }

    @Test func movingATagToAnotherGroupMovesItsSpending() {
        var coffee = F.coffee
        coffee.groupID = "everyday"
        let categories = [F.dining, coffee, F.transport, F.gifts, F.reimbursed]
        let transactions = [F.tx("a", -6, tags: ["coffee"])]
        #expect(F.spent(.group("food"), transactions, categories: categories) == 0)
        #expect(F.spent(.group("everyday"), transactions, categories: categories) == 6)
    }

    @Test func anOverallBudgetAlwaysResolves() {
        #expect(BudgetCalculator.isResolvable(.overall, categories: [], groups: []))
        #expect(F.statuses([F.budget("all", .overall, 10)], [F.tx("a", -3)], categories: [], groups: []).first?.spent == 3)
    }
}

@Suite("Budget calculator: month boundaries, time zones and DST")
struct BudgetCalculatorCalendarTests {
    @Test func theMonthIsHalfOpenFromTheFirstMidnightToTheNext() {
        let november = F.november
        #expect(november.start == F.date(2026, 11, 1, 0))
        #expect(november.end == F.date(2026, 12, 1, 0))
        let transactions = [
            F.tx("before", -1, on: F.date(2026, 10, 31, 23, 59, 59), tags: ["dining"]),
            F.tx("first", -2, on: F.date(2026, 11, 1, 0, 0, 0), tags: ["dining"]),
            F.tx("last", -4, on: F.date(2026, 11, 30, 23, 59, 59), tags: ["dining"]),
            F.tx("after", -8, on: F.date(2026, 12, 1, 0, 0, 0), tags: ["dining"]),
        ]
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 10)) == 1)
        #expect(F.spent(.tag("dining"), transactions, month: november) == 6)
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 12)) == 8)
        #expect(F.spent(.overall, transactions, month: november) == 6)
        #expect(F.spent(.group("food"), transactions, month: november) == 6)
    }

    @Test func everyTransactionFallsInExactlyOneMonth() {
        let transactions = (0..<400).map { offset in
            F.tx("d\(offset)", -1, on: F.date(2026, 1, 1, 0).addingTimeInterval(Double(offset) * 86_400 + 43_200))
        }
        let january = F.date(2026, 1, 15)
        let perMonth = (0..<14).map { offset in
            F.spent(.overall, transactions, month: BudgetCalculator.month(offsetBy: offset, from: january, calendar: F.utc)) ?? 0
        }
        #expect(perMonth.prefix(12).map { NSDecimalNumber(decimal: $0).intValue } == [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31])
        #expect(perMonth.reduce(0, +) == 400)
    }

    @Test func monthOffsetsCrossYearsAndLeapFebruary() {
        let december = F.date(2026, 12, 31, 23)
        let next = BudgetCalculator.month(offsetBy: 1, from: december, calendar: F.utc)
        #expect(next.start == F.date(2027, 1, 1, 0))
        #expect(next.end == F.date(2027, 2, 1, 0))
        let previous = BudgetCalculator.month(offsetBy: -1, from: F.date(2027, 1, 1, 0), calendar: F.utc)
        #expect(previous == F.month(2026, 12))
        #expect(BudgetCalculator.month(offsetBy: 0, from: december, calendar: F.utc) == F.month(2026, 12))
        #expect(F.month(2027, 2).duration == 28 * 86_400)
        #expect(F.month(2028, 2).duration == 29 * 86_400)
        // From March 31 back one month is February, not a skipped or doubled month.
        #expect(BudgetCalculator.month(offsetBy: -1, from: F.date(2028, 3, 31), calendar: F.utc) == F.month(2028, 2))
        let leapDay = F.tx("leap", -3, on: F.date(2028, 2, 29, 23, 59, 59))
        #expect(F.spent(.overall, [leapDay], month: F.month(2028, 2)) == 3)
        #expect(F.spent(.overall, [leapDay], month: F.month(2028, 3)) == 0)
    }

    @Test func theCalendarTimeZoneDecidesTheMonth() {
        // 03:00 UTC on December 1 is still November 30 in Los Angeles and already midday December 1 in Tokyo.
        let instant = F.date(2026, 12, 1, 3)
        let transactions = [F.tx("edge", -10, on: instant, tags: ["dining"])]
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 11)) == 0)
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 12)) == 10)
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 11, in: F.losAngeles)) == 10)
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 12, in: F.losAngeles)) == 0)
        #expect(F.spent(.tag("dining"), transactions, month: F.month(2026, 12, in: F.tokyo)) == 10)

        // 20:00 UTC on November 30 is already December 1 in Tokyo.
        let evening = [F.tx("tokyo", -7, on: F.date(2026, 11, 30, 20))]
        #expect(F.spent(.overall, evening, month: F.month(2026, 11)) == 7)
        #expect(F.spent(.overall, evening, month: F.month(2026, 12, in: F.tokyo)) == 7)
        #expect(F.spent(.overall, evening, month: F.month(2026, 11, in: F.tokyo)) == 0)
    }

    @Test func monthsThatContainADSTChangeKeepLocalMidnightBoundaries() {
        let la = F.losAngeles
        // Clocks go forward on March 14, 2027 and back on November 1, 2026 and November 7, 2027.
        let march = F.month(2027, 3, in: la)
        #expect(march.start == F.date(2027, 3, 1, 8, in: F.utc))          // midnight PST
        #expect(march.end == F.date(2027, 4, 1, 7, in: F.utc))            // midnight PDT
        #expect(march.duration == 31 * 86_400 - 3_600)
        let november = F.month(2026, 11, in: la)
        #expect(november.start == F.date(2026, 11, 1, 7, in: F.utc))      // midnight PDT, before the change at 2:00
        #expect(november.end == F.date(2026, 12, 1, 8, in: F.utc))        // midnight PST
        #expect(november.duration == 30 * 86_400 + 3_600)

        let transactions = [
            F.tx("oct-late", -1, on: F.date(2026, 10, 31, 23, 30, in: la)),
            F.tx("nov-first-hour", -2, on: F.date(2026, 11, 1, 0, 30, in: la)),
            // 1:30 happens twice on November 1; both instants are in November.
            F.tx("nov-repeated-hour", -4, on: F.date(2026, 11, 1, 9, 30, in: F.utc)),
            F.tx("nov-last", -8, on: F.date(2026, 11, 30, 23, 30, in: la)),          // 07:30 UTC on December 1
            F.tx("dec-first", -16, on: F.date(2026, 12, 1, 0, 0, in: la)),
        ]
        #expect(F.spent(.overall, transactions, month: F.month(2026, 10, in: la)) == 1)
        #expect(F.spent(.overall, transactions, month: november) == 14)
        #expect(F.spent(.overall, transactions, month: F.month(2026, 12, in: la)) == 16)

        let spring = [
            F.tx("before-gap", -1, on: F.date(2027, 3, 14, 1, 59, 59, in: la)),
            F.tx("after-gap", -2, on: F.date(2027, 3, 14, 3, 0, in: la)),
            F.tx("mar-last", -4, on: F.date(2027, 3, 31, 23, 30, in: la)),           // 06:30 UTC on April 1
            F.tx("apr-first", -8, on: F.date(2027, 4, 1, 0, 0, in: la)),
        ]
        #expect(F.spent(.overall, spring, month: march) == 7)
        #expect(F.spent(.overall, spring, month: F.month(2027, 4, in: la)) == 8)
    }

    @Test func monthContainingUsesTheGivenCalendarNotTheDeviceOne() {
        let instant = F.date(2026, 12, 1, 3)
        #expect(BudgetCalculator.month(containing: instant, calendar: F.utc) == F.month(2026, 12))
        #expect(BudgetCalculator.month(containing: instant, calendar: F.losAngeles) == F.month(2026, 11, in: F.losAngeles))
        #expect(BudgetCalculator.month(offsetBy: -1, from: instant, calendar: F.losAngeles) == F.month(2026, 10, in: F.losAngeles))
    }
}

@Suite("Budget model and validation")
struct BudgetModelTests {
    private let tags: Set<CategoryID> = ["dining", "coffee"]
    private let groups: Set<TagGroupID> = ["food"]

    private func validate(_ budget: Budget, existing: [Budget] = []) throws {
        try budget.validate(existing: existing, tagIDs: tags, groupIDs: groups)
    }

    @Test func targetKeysRoundTrip() {
        for target in [BudgetTarget.overall, .tag("dining"), .group("food"), .tag("CAT-with:colon"), .group("tag:odd")] {
            #expect(BudgetTarget(key: target.key) == target)
        }
        #expect(BudgetTarget.overall.key == "overall")
        #expect(BudgetTarget.tag("dining").key == "tag:dining")
        #expect(BudgetTarget.group("food").key == "group:food")
        // A tag and a group with the same raw id are different targets.
        #expect(BudgetTarget.tag("x") != BudgetTarget.group("x"))
        #expect(BudgetTarget.tag("x").key != BudgetTarget.group("x").key)
        for unknown in ["", "tag:", "group:", "account:1", "Overall", "overall:1"] {
            #expect(BudgetTarget(key: unknown) == nil)
        }
    }

    @Test func newBudgetsGetDistinctIDsAndNoRollover() {
        let first = Budget(target: .overall, amount: 10)
        let second = Budget(target: .overall, amount: 10)
        #expect(first.id != second.id)
        #expect(!first.id.rawValue.isEmpty)
        #expect(!first.rollsOver)
        #expect(first.updatedAt == first.createdAt)
    }

    @Test func validBudgetsPass() throws {
        try validate(F.budget("a", .overall, 1))
        try validate(F.budget("b", .tag("dining"), Decimal(string: "0.01") ?? 0))
        try validate(F.budget("c", .group("food"), Budget.maximumAmount))
        try validate(F.budget("d", .tag("coffee"), 10, rollsOver: true))
    }

    @Test func amountsMustBePositiveFiniteAndBounded() {
        #expect(throws: BudgetValidationError.invalidAmount) { try validate(F.budget("a", .overall, 0)) }
        #expect(throws: BudgetValidationError.invalidAmount) { try validate(F.budget("a", .overall, -5)) }
        #expect(throws: BudgetValidationError.invalidAmount) { try validate(F.budget("a", .overall, Decimal.nan)) }
        #expect(throws: BudgetValidationError.amountTooLarge) {
            try validate(F.budget("a", .overall, Budget.maximumAmount + 1))
        }
    }

    @Test func theTagOrGroupMustExist() {
        #expect(throws: BudgetValidationError.missingTag) { try validate(F.budget("a", .tag("gone"), 10)) }
        #expect(throws: BudgetValidationError.missingGroup) { try validate(F.budget("a", .group("gone"), 10)) }
        // Ids are not interchangeable between tags and groups.
        #expect(throws: BudgetValidationError.missingTag) { try validate(F.budget("a", .tag("food"), 10)) }
        #expect(throws: BudgetValidationError.missingGroup) { try validate(F.budget("a", .group("dining"), 10)) }
    }

    @Test func thereIsOneBudgetPerTarget() throws {
        let existing = [F.budget("overall", .overall, 100), F.budget("dining", .tag("dining"), 40)]
        #expect(throws: BudgetValidationError.duplicateTarget) { try validate(F.budget("other", .overall, 50), existing: existing) }
        #expect(throws: BudgetValidationError.duplicateTarget) { try validate(F.budget("other", .tag("dining"), 50), existing: existing) }
        // Updating a budget in place is not a duplicate of itself; a free target is fine.
        try validate(F.budget("dining", .tag("dining"), 55), existing: existing)
        try validate(F.budget("coffee", .tag("coffee"), 5), existing: existing)
        try validate(F.budget("food", .group("food"), 5), existing: existing)
        // Retargeting onto a taken target is rejected.
        #expect(throws: BudgetValidationError.duplicateTarget) { try validate(F.budget("dining", .overall, 40), existing: existing) }
    }

    @Test func anEmptyIDIsRejectedAndEveryErrorHasAMessage() {
        #expect(throws: BudgetValidationError.emptyID) { try validate(F.budget("", .overall, 10)) }
        let errors: [BudgetValidationError] = [.invalidAmount, .amountTooLarge, .missingTag, .missingGroup, .duplicateTarget, .emptyID]
        for error in errors { #expect(error.errorDescription?.isEmpty == false) }
        // User-visible text says "tag", never "category".
        #expect(errors.allSatisfy { $0.errorDescription?.localizedCaseInsensitiveContains("categor") == false })
    }

    @Test func orderingPutsOverallFirstThenGroupsThenTagsOldestFirst() {
        let early = F.date(2026, 1, 1)
        let late = F.date(2026, 6, 1)
        let budgets = [
            Budget(id: "tag-late", target: .tag("coffee"), amount: 1, createdAt: late),
            Budget(id: "group", target: .group("food"), amount: 1, createdAt: late),
            Budget(id: "tag-early-b", target: .tag("dining"), amount: 1, createdAt: early),
            Budget(id: "overall", target: .overall, amount: 1, createdAt: late),
            Budget(id: "tag-early-a", target: .tag("gifts"), amount: 1, createdAt: early),
        ]
        #expect(Budget.ordered(budgets).map(\.id) == ["overall", "group", "tag-early-a", "tag-early-b", "tag-late"])
        #expect(Budget.ordered(budgets.reversed()).map(\.id) == Budget.ordered(budgets).map(\.id))
    }
}
