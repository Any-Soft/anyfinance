import Foundation

enum CategorizationScope: Sendable {
    case newTransactions
    /// Only entered after the user confirms replacing existing tags.
    case allWithoutRules
}

/// A snapshot, rechecked before writing so concurrent edits always win.
struct CategorizationRow: Sendable, Hashable {
    var id: TransactionID
    var merchant: String
    var originalDescription: String
    /// `MerchantNameNormalizer` key; empty when there is nothing to key on.
    var normalizedMerchant: String
    var amount: Decimal
    var accountType: AccountType
    var kind: TransactionKind
    /// Its current tags, in order. Empty = untagged.
    var tags: [CategoryID]
    /// Source of the current tag set (nil with no tags).
    var source: CategorySource?

    var accountID: String = ""
    var tagRevision: UUID? = nil

    var isUncategorized: Bool { tags.isEmpty }
}

/// One AI assignment. The store rechecks rules and the snapshot/revision before writing.
/// Bulk replacement requires an expected snapshot; an edit made during inference always wins.
struct CategorizationUpdate: Sendable, Hashable {
    var id: TransactionID
    /// The whole tag set to write (never empty: an empty set is not an update).
    var categoryIDs: [CategoryID]
    /// Only `.suggestion` writes are accepted. Legacy memory updates are ignored.
    var source: CategorySource
    var expected: CategorizationRow? = nil
    var replacesExisting = false

    init(id: TransactionID, categoryIDs: [CategoryID], source: CategorySource) {
        self.id = id
        self.categoryIDs = categoryIDs
        self.source = source
    }

    /// Single-tag spelling.
    init(id: TransactionID, categoryID: CategoryID, source: CategorySource) {
        self.init(id: id, categoryIDs: [categoryID], source: source)
    }
}

/// What the pipeline needs from persistence. `FinanceDataStore` is the real one; tests use it in memory or a fake.
protocol CategorizationStore: Sendable {
    /// Untagged rows and AI suggestions, newest first.
    func categorizationRows() async throws -> [CategorizationRow]
    /// Atomically claims new imports, or snapshots existing rows for an explicitly requested retag.
    func takeCategorizationRows(scope: CategorizationScope, limit: Int?) async throws -> [CategorizationRow]
    /// The user's available tag choices.
    func tagOptions() async throws -> [TagOption]
    /// Writes the updates the policy allows. Returns how many rows changed.
    func applyCategorizations(_ updates: [CategorizationUpdate]) async throws -> Int
}
