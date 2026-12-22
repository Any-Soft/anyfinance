import Foundation

/// Why a tag is on a transaction. Stored as a raw string on `TransactionTagRecord.sourceRaw` (and, for rows written
/// before tag sets, on the legacy `TransactionRecord.categorySourceRaw`).
enum CategorySource: String, CaseIterable, Hashable, Sendable {
    /// The user picked or confirmed it. Locked: nothing automatic overwrites it.
    case manual
    /// Learned from the user's earlier choice for the same merchant (`MerchantMemoryRecord`).
    case memory
    /// On-device AI assignment. Stored as provenance; no review queue.
    case suggestion
    /// A name rule (`RuleRecord`).
    case rule
    /// The data provider's own category (Plaid `personal_finance_category`).
    case provider

    /// Resolves the stored value. Rows written before this field existed have an empty raw value:
    /// user-set rows were `manual`, any other row that already has a category came from a rule or provider
    /// (never `suggestion`, so AI cannot overwrite it), and a row with no category has no source.
    static func resolve(raw: String, hasCategory: Bool, isUserSet: Bool) -> CategorySource? {
        if let known = CategorySource(rawValue: raw) { return known }
        if isUserSet { return .manual }
        return hasCategory ? .rule : nil
    }
}

/// One tag on a transaction, with the reason it is there.
struct TaggedAssignment: Hashable, Sendable {
    var tagID: CategoryID
    var source: CategorySource
    var ruleID: String? = nil
    var ruleTitle: String? = nil
}

/// Who may overwrite whom. One place, used by the data store (at write time) and by `FinanceStore` (in memory).
/// "Has tags" and "source" describe a transaction's WHOLE tag set (`Transaction.tagSource`): manual as soon as the
/// user chose the set (even an empty one), otherwise the source of its automatic tags.
///
/// Order of authority: manual > memory > provider/rule > suggestion. Only untagged rows and AI suggestions can ever
/// be changed automatically, and a manual tag is never added to, removed or replaced by automation.
enum CategoryPolicy {
    /// Merchant memory fills untagged rows and replaces AI suggestions. It also re-tags rows memory itself filled
    /// earlier, so changing your mind about a merchant is not left half-applied. Never manual, provider or rule tags.
    static func memoryMayApply(hasTags: Bool, source: CategorySource?) -> Bool {
        if source == .manual { return false }
        return !hasTags || source == .suggestion || source == .memory
    }

    /// An AI suggestion only ever fills a row that has no tags (and is not a locked "No tags" choice).
    static func suggestionMayApply(hasTags: Bool, source: CategorySource?) -> Bool {
        source != .manual && !hasTags
    }
}
