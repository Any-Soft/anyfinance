import Foundation
import Observation

/// One tag's detail: this month's spend and its recent transactions.
struct TagDetailModel: Identifiable, Hashable, Sendable {
    let categoryID: CategoryID
    let pill: TagPillModel
    let monthName: String
    let spent: Decimal
    let transactionCount: Int
    let includesInSpending: Bool
    let trend: MonthlySpendingCardModel
    let sections: [TransactionSection]

    var id: CategoryID { categoryID }
}

/// One section of the Tags list: a group header (or "Ungrouped") over its tags.
struct TagSectionModel: Identifiable, Hashable, Sendable {
    /// nil = the ungrouped section.
    let groupID: TagGroupID?
    let title: String
    /// This month's spend in the group, each transaction counted ONCE however many of its tags are in the group. It
    /// overlaps other groups, so it is not summed anywhere. nil for the ungrouped section when it has no spend.
    let spent: Decimal
    /// The same once-per-transaction total over the whole comparison month.
    let comparisonSpent: Decimal
    let rows: [CategorySpendRow]

    var id: String { groupID?.rawValue ?? "ungrouped" }
}

/// What the tag editor sheet edits: the name, emoji, color and group. Pure, so its rules are testable.
struct TagDraft: Hashable, Sendable {
    var name: String
    var emoji: String
    var color: TagColor
    var groupID: TagGroupID?
    var includesInSpending: Bool

    init(name: String = "", emoji: String = Category.uncategorizedEmoji, color: TagColor = .gray, groupID: TagGroupID? = nil, includesInSpending: Bool = true) {
        self.name = name
        self.emoji = emoji
        self.color = color
        self.groupID = groupID
        self.includesInSpending = includesInSpending
    }

    init(_ tag: Category) {
        self.init(name: tag.name, emoji: tag.emoji, color: tag.color, groupID: tag.groupID, includesInSpending: tag.includesInSpending)
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { !trimmedName.isEmpty }

    /// A tag shows ONE emoji: the first character of whatever was typed or pasted, or the neutral default.
    var normalizedEmoji: String {
        let trimmed = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.first.map { String($0) } ?? Category.uncategorizedEmoji
    }
}

/// Which sheet the Tags screen is showing (state lives in `AppState` so the compact "+" button can open it).
enum TagEditorTarget: Identifiable, Hashable, Sendable {
    case new(groupID: TagGroupID?)
    case edit(CategoryID)

    var id: String {
        switch self {
        case .new(let groupID): "new-\(groupID?.rawValue ?? "none")"
        case .edit(let id): "edit-\(id.rawValue)"
        }
    }
}

enum GroupEditorTarget: Identifiable, Hashable, Sendable {
    case new
    case rename(TagGroupID)

    var id: String {
        switch self {
        case .new: "new"
        case .rename(let id): "rename-\(id.rawValue)"
        }
    }
}

/// Tags: every tag with this month's spend under its group header, tag and group editing, and one tag's detail. There
/// are no budgets, so a tag row is emoji, name and amount, nothing to be under or over.
@MainActor
@Observable
final class TagsViewModel {
    static let detailLimit = 50

    private let store: FinanceStore
    private let appState: AppState
    private let now: () -> Date
    private let calendar: Calendar
    private let locale: Locale

    init(
        store: FinanceStore, appState: AppState,
        now: @escaping () -> Date = { Date() }, calendar: Calendar = .current, locale: Locale = .current
    ) {
        self.store = store
        self.appState = appState
        self.now = now
        self.calendar = calendar
        self.locale = locale
    }

    private var monthInterval: DateInterval {
        SpendingMath.monthToDate(now: now(), calendar: calendar)
    }

    var monthName: String { monthText("MMMM", for: now()) }

    private func monthText(_ template: String, for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    /// Spent in total this month: the TRUE total, from the transactions (each counted once). Per-tag and per-group
    /// numbers overlap when a transaction has several tags, so they are never added up to make this.
    var totalSpent: Decimal { SpendingMath.total(store.transactions, in: monthInterval, categories: store.categories) }

    private var untaggedTransactions: [Transaction] {
        store.transactions.filter { $0.tags.isEmpty }
    }

    /// All untagged transactions, without a date, type or recent-row limit. Recomputed after tag edits.
    var untaggedSections: [TransactionSection] {
        TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale)).sections(
            from: untaggedTransactions, categories: store.categoryLookup, accountNames: store.accountNameLookup,
            splitwiseLinked: store.splitwiseLinkedIDs
        )
    }

    /// The whole Tags list. The screen reads this once per update: each month is totalled in one pass per breakdown
    /// (tags, groups, No tags), never per row.
    var overview: TagsOverview {
        // Read the clock once, so the chart, intervals and headings cannot straddle midnight.
        let now = self.now()
        let transactions = store.transactions
        let metric = appState.spendingMetric
        let trend = self.trend(of: transactions, now: now)
        // The trend resolves the picker's choice against the available history, so the chart and columns always agree.
        let comparisonMonth = trend.comparisonMonth.id
        let current = SpendingMath.monthToDate(now: now, calendar: calendar)
        let comparison = calendar.dateInterval(of: .month, for: comparisonMonth) ?? DateInterval(start: comparisonMonth, duration: 0)

        let rows = tagRows(transactions, current: current, comparison: comparison, metric: metric)
        let sections = tagSections(transactions, rows: rows, current: current, comparison: comparison, metric: metric)
        let untagged = untaggedRow(transactions, current: current, comparison: comparison, metric: metric)

        let amounts = (rows + (untagged.map { [$0] } ?? [])).flatMap { [$0.amount, $0.comparisonAmount] }
            + sections.flatMap { [$0.spent, $0.comparisonSpent] }
        let sameYear = calendar.isDate(comparisonMonth, equalTo: now, toGranularity: .year)
        return TagsOverview(
            trend: trend,
            columns: TagMonthColumns(
                currentHeading: monthText("MMM", for: now),
                comparisonHeading: monthText(sameYear ? "MMM" : "yMMM", for: comparisonMonth),
                currentPeriod: "\(trend.monthName) so far",
                comparisonPeriod: trend.comparisonMonth.name,
                metric: metric,
                widestAmount: amounts.map(\.magnitude).reduce(TagMonthColumns.minimumWidestAmount, max)
            ),
            rows: rows, sections: sections, untagged: untagged
        )
    }

    var rows: [CategorySpendRow] { overview.rows }
    var sections: [TagSectionModel] { overview.sections }
    var untaggedRow: CategorySpendRow? { overview.untagged }

    /// Ranked by the current month only; the comparison never reorders the list.
    private func tagRows(
        _ transactions: [Transaction], current: DateInterval, comparison: DateInterval, metric: SpendingMetric
    ) -> [CategorySpendRow] {
        let earlier = Dictionary(
            SpendingMath.byTag(transactions, in: comparison, categories: store.categories, metric: metric)
                .map { ($0.tagID, $0.amount) },
            uniquingKeysWith: { first, _ in first }
        )
        return CategorySpend.rows(
            transactions: transactions, categories: store.categories, in: current, includeEmpty: true, metric: metric
        ).filter { $0.categoryID != nil }.map { row in
            var row = row
            row.comparisonAmount = earlier[row.categoryID] ?? 0
            return row
        }
    }

    /// Eligible totals, with a destination even when only older transactions, income or transfers are untagged.
    private func untaggedRow(
        _ transactions: [Transaction], current: DateInterval, comparison: DateInterval, metric: SpendingMetric
    ) -> CategorySpendRow? {
        let untagged = transactions.filter(\.tags.isEmpty)
        guard !untagged.isEmpty else { return nil }
        return CategorySpendRow(
            categoryID: nil, name: Category.uncategorizedName, emoji: Category.uncategorizedEmoji, color: .gray,
            amount: SpendingMath.total(untagged, in: current, categories: store.categories, metric: metric),
            comparisonAmount: SpendingMath.total(untagged, in: comparison, categories: store.categories, metric: metric)
        )
    }

    /// Tags under group headers, groups in their order (empty groups included, so they can be filled), then the
    /// ungrouped tags. Within a section: biggest spend first, then unspent tags in their own order.
    private func tagSections(
        _ transactions: [Transaction], rows: [CategorySpendRow], current: DateInterval, comparison: DateInterval,
        metric: SpendingMetric
    ) -> [TagSectionModel] {
        func groupTotals(in interval: DateInterval) -> [TagGroupID?: Decimal] {
            Dictionary(
                GroupSpend.rows(
                    transactions: transactions, categories: store.categories, groups: store.groups, in: interval,
                    metric: metric
                ).map { ($0.groupID, $0.amount) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        let spend = groupTotals(in: current)
        let earlier = groupTotals(in: comparison)
        let tagGroups = Dictionary(store.categories.map { ($0.id, $0.groupID) }, uniquingKeysWith: { first, _ in first })
        let knownGroups = Set(store.groups.map(\.id))
        /// The row's group, or nil when it is ungrouped (or points at a group that no longer exists).
        func groupOfRow(_ row: CategorySpendRow) -> TagGroupID? {
            guard let tagID = row.categoryID, let optional = tagGroups[tagID], let id = optional else { return nil }
            return knownGroups.contains(id) ? id : nil
        }
        let members = Dictionary(grouping: rows, by: groupOfRow)
        func section(_ id: TagGroupID?, title: String) -> TagSectionModel {
            TagSectionModel(groupID: id, title: title, spent: spend[id] ?? 0, comparisonSpent: earlier[id] ?? 0,
                            rows: members[id] ?? [])
        }

        var result = store.groups.sorted { $0.sortOrder < $1.sortOrder }.map { section($0.id, title: $0.name) }
        if members[nil] != nil { result.append(section(nil, title: TagGroup.ungroupedName)) }
        return result
    }

    var hasGroups: Bool { !store.groups.isEmpty }
    var isEmpty: Bool { store.categories.isEmpty && store.groups.isEmpty && untaggedTransactions.isEmpty }

    var trend: MonthlySpendingCardModel { trend(of: store.transactions, now: now()) }

    private func trend(of transactions: [Transaction], now: Date) -> MonthlySpendingCardModel {
        .make(transactions: transactions, now: now, calendar: calendar, locale: locale, categories: store.categories,
              comparisonMonth: appState.spendingComparisonMonth, metric: appState.spendingMetric)
    }

    var largestTagSpend: Decimal { overview.largestTagSpend }
    var largestGroupSpend: Decimal { overview.largestGroupSpend }

    func isCollapsed(_ section: TagSectionModel) -> Bool { appState.collapsedTagGroups.contains(section.id) }

    func toggleGroup(_ section: TagSectionModel) {
        if !appState.collapsedTagGroups.insert(section.id).inserted {
            appState.collapsedTagGroups.remove(section.id)
        }
    }

    // MARK: Tag and group editing

    /// A draft for the editor: the tag's current values, or a blank tag (new tags start in `groupID`, with the next
    /// palette color).
    func draft(for target: TagEditorTarget) -> TagDraft {
        switch target {
        case .edit(let id):
            return store.category(id).map(TagDraft.init) ?? TagDraft()
        case .new(let groupID):
            let palette = TagColor.allCases
            return TagDraft(color: palette[store.categories.count % palette.count], groupID: groupID)
        }
    }

    /// Group choices for the editor, in order.
    var groupChoices: [TagGroup] { store.groups.sorted { $0.sortOrder < $1.sortOrder } }

    /// Saves a draft as a new tag or as an edit of `target`'s tag. Returns false when the name is blank.
    @discardableResult
    func save(_ draft: TagDraft, as target: TagEditorTarget) -> Bool {
        guard draft.isValid else { return false }
        switch target {
        case .new:
            return store.createTag(
                name: draft.trimmedName, emoji: draft.normalizedEmoji, color: draft.color, groupID: draft.groupID,
                includesInSpending: draft.includesInSpending
            ) != nil
        case .edit(let id):
            guard var tag = store.category(id) else { return false }
            tag.name = draft.trimmedName
            tag.emoji = draft.normalizedEmoji
            tag.color = draft.color
            tag.groupID = draft.groupID
            tag.includesInSpending = draft.includesInSpending
            store.updateTag(tag)
            return true
        }
    }

    /// How many transactions carry the tag: shown in the delete confirmation.
    func usageCount(of id: CategoryID) -> Int {
        store.allTransactions.reduce(0) { $0 + ($1.tags.contains { $0.tagID == id } ? 1 : 0) }
    }

    func deleteConfirmation(for id: CategoryID) -> String {
        let count = usageCount(of: id)
        let name = store.category(id)?.name ?? "this tag"
        guard count > 0 else { return "Delete \(name)?" }
        return "Delete \(name)? It will be removed from \(count) \(count == 1 ? "transaction" : "transactions")."
    }

    func deleteTag(_ id: CategoryID) {
        if appState.selectedTagID == id { appState.selectedTagID = nil }
        store.deleteTag(id)
    }

    func groupName(_ id: TagGroupID) -> String { store.group(id)?.name ?? "" }

    @discardableResult
    func saveGroup(name: String, as target: GroupEditorTarget) -> Bool {
        switch target {
        case .new: return store.createGroup(name: name) != nil
        case .rename(let id):
            guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            store.renameGroup(id, to: name)
            return true
        }
    }

    func deleteGroup(_ id: TagGroupID) { store.deleteGroup(id) }

    /// Move groups like `List.onMove`: `source` offsets go before `destination` (an index in the ORIGINAL order).
    func moveGroups(from source: IndexSet, to destination: Int) {
        var ids = groupChoices.map(\.id)
        let moving = source.sorted().map { ids[$0] }
        let before = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { ids.remove(at: index) }
        ids.insert(contentsOf: moving, at: min(max(destination - before, 0), ids.count))
        store.reorderGroups(ids)
    }

    func detail(for id: CategoryID) -> TagDetailModel? {
        guard let category = store.category(id) else { return nil }
        let transactions = store.transactions.filter { $0.tagIDs.contains(id) }
        let sectioner = TransactionSectioner(titles: DateSectionTitle(now: now(), calendar: calendar, locale: locale))
        return TagDetailModel(
            categoryID: id,
            pill: TagPillModel(category: category),
            monthName: monthName,
            spent: SpendingMath.total(transactions, in: monthInterval, categories: store.categories),
            transactionCount: transactions.count,
            includesInSpending: category.includesInSpending,
            trend: .make(transactions: transactions, now: now(), calendar: calendar, locale: locale, categories: store.categories,
                         comparisonMonth: appState.spendingComparisonMonth, historyStart: store.transactions.lazy.map(\.postedDate).min(),
                         metric: appState.spendingMetric),
            sections: sectioner.sections(
                from: transactions, categories: store.categoryLookup, accountNames: store.accountNameLookup,
                limit: Self.detailLimit, splitwiseLinked: store.splitwiseLinkedIDs
            )
        )
    }

    func open(_ id: CategoryID) { appState.openTag(id) }
    func openUntaggedTransactions() { appState.openUntaggedTransactions() }
}
