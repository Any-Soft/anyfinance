import Foundation

/// A tag (the type keeps its original name, `Category`; every user-visible string says "tag"), shown everywhere as a `TagPill` (emoji + uppercase label in the tag color).
/// The only chromatic color in the product comes from `color` (design-spec §9.5).
struct Category: Identifiable, Hashable, Sendable {
    let id: CategoryID
    var name: String
    var color: TagColor
    /// A single emoji. Stable per category so the same tag looks the same on every screen.
    var emoji: String
    /// The group this tag sits under on the Tags screen; nil = ungrouped. A tag is in zero or one group.
    var groupID: TagGroupID?
    /// Any transaction with this tag is omitted from spending totals and charts when false.
    var includesInSpending: Bool

    init(id: CategoryID, name: String, color: TagColor, emoji: String? = nil, groupID: TagGroupID? = nil, includesInSpending: Bool = true) {
        self.id = id
        self.name = name
        self.color = color
        self.emoji = emoji ?? CategoryEmoji.defaultEmoji(forName: name)
        self.groupID = groupID
        self.includesInSpending = includesInSpending
    }

    /// Shown for transactions that have no tags.
    static let uncategorizedName = "No tags"
    static let uncategorizedEmoji = CategoryEmoji.uncategorized
}

/// Default emoji for the built-in categories, plus a neutral fallback. Used when a category has no stored emoji
/// (rows seeded before emoji existed, or categories created later).
enum CategoryEmoji {
    static let uncategorized = "🏷️"

    private static let byName: [String: String] = [
        "groceries": "🥑",
        "dining": "🍔",
        "transport": "🚌",
        "utilities": "💡",
        "shopping": "🛍️",
        "subscriptions": "🔁",
        "income": "💵",
        "other": "🤷",
    ]

    static func defaultEmoji(forName name: String) -> String {
        byName[name.lowercased()] ?? uncategorized
    }
}

/// A named section of tags ("Food & drink"). Deleting a group never deletes its tags: they become ungrouped.
struct TagGroup: Identifiable, Hashable, Sendable {
    let id: TagGroupID
    var name: String
    /// Display order, ascending.
    var sortOrder: Int

    init(id: TagGroupID, name: String, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }

    /// Shown for tags that are in no group.
    static let ungroupedName = "Ungrouped"
}
