import Foundation

/// "Recent" choices for the Add to Splitwise pickers, derived from the local link history only: each expense made
/// from AnyFinance records who it was split with (`friendIDs`) or which group it went to (`groupID`), and when.
/// Nothing extra is stored. Removing an expense removes its link, and with it that bit of recency.
///
/// Group expenses record no member IDs locally, so a group split never makes its members "recent people".
enum SplitwiseRecents {
    /// How many recent choices lead a picker before the alphabetical rest.
    static let limit = 5

    struct Sections<Item> {
        var recent: [Item] = []
        var others: [Item] = []

        var isEmpty: Bool { recent.isEmpty && others.isEmpty }
        /// Recent first, then the rest: the order the picker shows.
        var all: [Item] { recent + others }
    }

    /// When each person was last split with directly. Manual links, group expenses and the current user are ignored.
    static func lastFriendSplits(in links: some Sequence<SplitwiseLink>, excluding meID: Int?) -> [Int: Date] {
        var dates: [Int: Date] = [:]
        for link in links where !link.isManual && link.groupID == nil {
            for id in link.friendIDs where id != meID {
                dates[id] = max(dates[id] ?? link.createdAt, link.createdAt)
            }
        }
        return dates
    }

    /// When each group last received an expense. Manual links and friends-only expenses are ignored.
    static func lastGroupSplits(in links: some Sequence<SplitwiseLink>) -> [Int: Date] {
        var dates: [Int: Date] = [:]
        for link in links where !link.isManual {
            guard let id = link.groupID, id != 0 else { continue }
            dates[id] = max(dates[id] ?? link.createdAt, link.createdAt)
        }
        return dates
    }

    /// Splits `items` into the most recently used (newest first, at most `limit`) and everyone else by name.
    /// An ID in `lastUsed` that is no longer in `items` (a removed friend, a left group) simply doesn't appear.
    /// Search text filters both parts, so an item never changes section while typing.
    static func sections<Item>(
        _ items: [Item], id: (Item) -> Int, name: (Item) -> String, lastUsed: [Int: Date],
        query: String = "", limit: Int = SplitwiseRecents.limit
    ) -> Sections<Item> {
        let byName = items.sorted {
            let order = name($0).localizedStandardCompare(name($1))
            return order == .orderedSame ? id($0) < id($1) : order == .orderedAscending
        }
        // Stable sort: people from the same expense (same date) stay in name order.
        let recent = byName
            .compactMap { item in lastUsed[id(item)].map { (item: item, date: $0) } }
            .sorted { $0.date > $1.date }
            .prefix(max(0, limit))
            .map { $0.item }
        let recentIDs = Set(recent.map(id))
        let others = byName.filter { !recentIDs.contains(id($0)) }

        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return Sections(recent: recent, others: others) }
        return Sections(
            recent: recent.filter { name($0).localizedStandardContains(text) },
            others: others.filter { name($0).localizedStandardContains(text) }
        )
    }
}
