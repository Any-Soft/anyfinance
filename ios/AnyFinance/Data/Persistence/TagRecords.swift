import Foundation
import SwiftData

// Milestone 4: many tags per transaction, and tag groups. Only touched inside `FinanceDataStore`.

/// One tag on one transaction (a join row), with why it is there. Keyed by plain ids rather than relationships so a
/// deleted tag or transaction never leaves a dangling reference the store can't clean up by id.
@Model
final class TransactionTagRecord {
    /// "<transaction uniqueKey>|<tag id>": one row per (transaction, tag).
    @Attribute(.unique) var assignmentKey: String
    var transactionKey: String
    var tagID: String
    /// `CategorySource.rawValue`.
    var sourceRaw: String
    /// Position within the transaction's tags (display order).
    var sortOrder: Int
    /// Optional so stores written before rule attribution migrate without changing assignments.
    var ruleID: String?
    var ruleTitle: String?

    init(transactionKey: String, tagID: String, source: CategorySource, sortOrder: Int) {
        self.assignmentKey = Self.key(transactionKey: transactionKey, tagID: tagID)
        self.transactionKey = transactionKey
        self.tagID = tagID
        self.sourceRaw = source.rawValue
        self.sortOrder = sortOrder
    }

    static func key(transactionKey: String, tagID: String) -> String { "\(transactionKey)|\(tagID)" }

    var source: CategorySource {
        get { CategorySource(rawValue: sourceRaw) ?? .rule }
        set { sourceRaw = newValue.rawValue }
    }

    var assignment: TaggedAssignment {
        TaggedAssignment(tagID: CategoryID(tagID), source: source, ruleID: ruleID, ruleTitle: ruleTitle)
    }
}

/// A named group of tags. A tag belongs to zero or one (`CategoryRecord.groupID`).
@Model
final class TagGroupRecord {
    @Attribute(.unique) var id: String
    var name: String
    var sortOrder: Int

    init(id: String, name: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.sortOrder = sortOrder
    }

    func toDomain() -> TagGroup { TagGroup(id: TagGroupID(id), name: name, sortOrder: sortOrder) }
}
