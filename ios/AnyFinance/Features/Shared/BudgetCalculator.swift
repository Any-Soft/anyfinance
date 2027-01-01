import Foundation

/// One budget measured against one calendar month.
struct BudgetStatus: Identifiable, Hashable, Sendable {
    let budget: Budget
    /// The calendar month measured: `[start, end)`.
    let month: DateInterval
    /// Spending that counts toward the budget in `month`. Never negative.
    let spent: Decimal

    var id: BudgetID { budget.id }
    var limit: Decimal { budget.amount }
    /// Limit minus spent. Negative once the budget is exceeded.
    var remaining: Decimal { budget.amount - spent }
    /// "Left to spend": `remaining`, floored at zero.
    var leftToSpend: Decimal { max(0, remaining) }
    /// How far past the limit, or zero.
    var overspent: Decimal { max(0, -remaining) }
    /// Spending exactly at the limit is not over.
    var isOver: Bool { spent > budget.amount }
    /// Spent as a fraction of the limit, like `MonthlySpending.percentChange`: 0.5 is 50%, above 1 is over.
    /// Nil when the limit is not positive (validation never stores one).
    var percentUsed: Double? {
        guard budget.amount > 0 else { return nil }
        return Double(truncating: (spent / budget.amount) as NSDecimalNumber)
    }
}

/// Spent, remaining and percent used per calendar month. Pure: the caller supplies the transactions, catalog,
/// month and calendar.
///
/// Accounting, all inherited from `SpendingMath` so a budget always agrees with the Dashboard and Tags totals:
/// - Only regular outflows count. Income, transfers and regular credits (refunds) contribute nothing, so a refund
///   does not give budget back.
/// - A transaction carrying any tag that is excluded from spending counts toward no budget, the overall one included.
/// - Pending transactions count.
/// - A transaction counts in full under each of its tags (there are no split amounts), once per group, and once
///   overall. Budgets therefore overlap and are never added together.
/// - Pass `FinanceStore.transactions`, which already leaves hidden accounts out, or name them in `hiddenAccountIDs`.
/// - `Budget.rollsOver` is ignored: every month starts from the full limit.
enum BudgetCalculator {
    /// The calendar month containing `date`, in the calendar's time zone: `[first midnight, next first midnight)`.
    static func month(containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: .month, for: date) ?? SpendingMath.monthToDate(now: date, calendar: calendar)
    }

    /// The month `offset` months away from the one containing `date` (-1 = the previous month).
    static func month(offsetBy offset: Int, from date: Date, calendar: Calendar) -> DateInterval {
        let start = month(containing: date, calendar: calendar).start
        let shifted = calendar.date(byAdding: .month, value: offset, to: start) ?? start
        return month(containing: shifted, calendar: calendar)
    }

    /// True while the budget's tag or group still exists. An overall budget always resolves.
    static func isResolvable(_ target: BudgetTarget, categories: [Category], groups: [TagGroup]) -> Bool {
        switch target {
        case .overall: true
        case .tag(let id): categories.contains { $0.id == id }
        case .group(let id): groups.contains { $0.id == id }
        }
    }

    /// One status per budget whose target still exists, in the order given. A budget left behind by a deleted tag
    /// or group is omitted (`orphaned` lists those).
    static func statuses(
        for budgets: [Budget], transactions: [Transaction], categories: [Category], groups: [TagGroup],
        month: DateInterval, hiddenAccountIDs: Set<AccountID> = []
    ) -> [BudgetStatus] {
        let resolvable = budgets.filter { isResolvable($0.target, categories: categories, groups: groups) }
        guard !resolvable.isEmpty else { return [] }
        let visible = hiddenAccountIDs.isEmpty
            ? transactions : transactions.filter { !hiddenAccountIDs.contains($0.accountID) }

        // Each total is computed at most once, and only when some budget needs it.
        var overall: Decimal?
        var byTag: [CategoryID: Decimal]?
        var byGroup: [TagGroupID: Decimal]?

        return resolvable.map { budget in
            let spent: Decimal
            switch budget.target {
            case .overall:
                let total = overall ?? SpendingMath.total(visible, in: month, categories: categories, metric: .spending)
                overall = total
                spent = total
            case .tag(let id):
                let totals = byTag ?? tagTotals(visible, categories: categories, month: month)
                byTag = totals
                spent = totals[id] ?? 0
            case .group(let id):
                let totals = byGroup ?? groupTotals(visible, categories: categories, month: month)
                byGroup = totals
                spent = totals[id] ?? 0
            }
            return BudgetStatus(budget: budget, month: month, spent: spent)
        }
    }

    /// A single budget's status; nil when its tag or group no longer exists.
    static func status(
        for budget: Budget, transactions: [Transaction], categories: [Category], groups: [TagGroup],
        month: DateInterval, hiddenAccountIDs: Set<AccountID> = []
    ) -> BudgetStatus? {
        statuses(for: [budget], transactions: transactions, categories: categories, groups: groups,
                 month: month, hiddenAccountIDs: hiddenAccountIDs).first
    }

    /// Budgets whose tag or group was deleted. Persistence removes them with their target; this covers stale input.
    static func orphaned(_ budgets: [Budget], categories: [Category], groups: [TagGroup]) -> [Budget] {
        budgets.filter { !isResolvable($0.target, categories: categories, groups: groups) }
    }

    private static func tagTotals(_ transactions: [Transaction], categories: [Category], month: DateInterval) -> [CategoryID: Decimal] {
        var totals: [CategoryID: Decimal] = [:]
        for row in SpendingMath.byTag(transactions, in: month, categories: categories, metric: .spending) {
            if let id = row.tagID { totals[id] = row.amount }
        }
        return totals
    }

    private static func groupTotals(_ transactions: [Transaction], categories: [Category], month: DateInterval) -> [TagGroupID: Decimal] {
        var totals: [TagGroupID: Decimal] = [:]
        for row in SpendingMath.byGroup(transactions, categories: categories, in: month, metric: .spending) {
            if let id = row.groupID { totals[id] = row.amount }
        }
        return totals
    }
}
