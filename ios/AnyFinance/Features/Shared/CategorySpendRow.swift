import Foundation

/// One tag's spend, for "Top tags" on the Dashboard and the Tags list. Rows overlap (a transaction counts under each of
/// its tags), so they are never summed into a total.
struct CategorySpendRow: Identifiable, Hashable, Sendable {
    /// nil = spend on transactions with no tags.
    let categoryID: CategoryID?
    let name: String
    let emoji: String
    let color: TagColor
    let amount: Decimal
    var includesInSpending: Bool = true
    /// The whole comparison month. Only the Tags list fills this in.
    var comparisonAmount: Decimal = 0

    var id: String { categoryID?.rawValue ?? "no-tags" }
    var pill: TagPillModel { TagPillModel(emoji: emoji, name: name, color: color) }
}

enum CategorySpend {
    /// Ranked spend per tag in `interval`. With `includeEmpty`, tags that had no spend follow (in their own order),
    /// so the Tags screen lists every tag; without it only tags with spend appear (Dashboard).
    static func rows(
        transactions: [Transaction], categories: [Category], in interval: DateInterval, includeEmpty: Bool,
        metric: SpendingMetric = .spending
    ) -> [CategorySpendRow] {
        let lookup = Dictionary(categories.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var rows: [CategorySpendRow] = []
        var seen = Set<CategoryID>()
        for entry in SpendingMath.byTag(transactions, in: interval, categories: categories, metric: metric) {
            if let id = entry.tagID {
                guard let category = lookup[id] else { continue }
                seen.insert(id)
                rows.append(CategorySpendRow(
                    categoryID: id, name: category.name, emoji: category.emoji, color: category.color, amount: entry.amount
                ))
            } else {
                rows.append(CategorySpendRow(
                    categoryID: nil, name: Category.uncategorizedName, emoji: Category.uncategorizedEmoji,
                    color: .gray, amount: entry.amount
                ))
            }
        }
        if includeEmpty {
            for category in categories where !seen.contains(category.id) {
                rows.append(CategorySpendRow(
                    categoryID: category.id, name: category.name, emoji: category.emoji, color: category.color, amount: 0,
                    includesInSpending: category.includesInSpending
                ))
            }
        }
        return rows
    }
}

/// One group's spend (a transaction counts once per group). Overlaps with other groups, so never summed.
struct GroupSpendRow: Identifiable, Hashable, Sendable {
    /// nil = the ungrouped bucket.
    let groupID: TagGroupID?
    let name: String
    let amount: Decimal

    var id: String { groupID?.rawValue ?? "ungrouped" }
}

enum GroupSpend {
    /// Ranked spend per group in `interval` (groups with no spend are omitted).
    static func rows(
        transactions: [Transaction], categories: [Category], groups: [TagGroup], in interval: DateInterval,
        metric: SpendingMetric = .spending
    ) -> [GroupSpendRow] {
        let names = Dictionary(groups.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return SpendingMath.byGroup(transactions, categories: categories, in: interval, metric: metric).compactMap { entry in
            guard let id = entry.groupID else {
                return GroupSpendRow(groupID: nil, name: TagGroup.ungroupedName, amount: entry.amount)
            }
            guard let name = names[id] else { return nil }
            return GroupSpendRow(groupID: id, name: name, amount: entry.amount)
        }
    }
}

/// The Dashboard "Top tags" card shows either tags or groups.
enum TopSpendMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case tags
    case groups

    var id: String { rawValue }
    var title: String { self == .tags ? "Tags" : "Groups" }
}
