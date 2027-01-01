import Foundation

/// A budget's local id. Budgets never come from a provider.
struct BudgetID: Hashable, Codable, Sendable, RawRepresentable, ExpressibleByStringLiteral, CustomStringConvertible {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
    init(_ rawValue: String) { self.rawValue = rawValue }
    init(stringLiteral value: String) { self.rawValue = value }
    var description: String { rawValue }

    static func new() -> BudgetID { BudgetID("BUD-\(UUID().uuidString)") }
}

/// What a budget limits: all spending, one tag, or one tag group. There is at most one budget per target.
enum BudgetTarget: Hashable, Sendable {
    case overall
    case tag(CategoryID)
    case group(TagGroupID)

    /// Stable storage key; also the uniqueness key ("one budget per target").
    var key: String {
        switch self {
        case .overall: "overall"
        case .tag(let id): "tag:\(id.rawValue)"
        case .group(let id): "group:\(id.rawValue)"
        }
    }

    /// Inverse of `key`; nil for anything this version does not understand.
    init?(key: String) {
        if key == "overall" {
            self = .overall
        } else if key.hasPrefix("tag:"), key.count > 4 {
            self = .tag(CategoryID(String(key.dropFirst(4))))
        } else if key.hasPrefix("group:"), key.count > 6 {
            self = .group(TagGroupID(String(key.dropFirst(6))))
        } else {
            return nil
        }
    }
}

/// A monthly spending limit. The same amount applies to every calendar month; it is compared with that month's
/// spending by `BudgetCalculator`. Like spending totals, it is currency-agnostic.
struct Budget: Identifiable, Hashable, Sendable {
    /// Upper bound that keeps `Decimal` arithmetic and formatting sane.
    static let maximumAmount = Decimal(999_999_999)

    let id: BudgetID
    var target: BudgetTarget
    /// The monthly limit: positive, never zero.
    var amount: Decimal
    /// Modeled for a later release and off by default. Nothing reads it yet: an unused or overspent amount is NOT
    /// carried into the next month.
    var rollsOver: Bool
    var createdAt: Date
    var updatedAt: Date

    init(id: BudgetID = .new(), target: BudgetTarget, amount: Decimal, rollsOver: Bool = false,
         createdAt: Date = Date(), updatedAt: Date? = nil) {
        self.id = id
        self.target = target
        self.amount = amount
        self.rollsOver = rollsOver
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    /// Overall first, then groups, then tags; oldest first within each, with the id as a stable tie-break.
    static func ordered(_ budgets: [Budget]) -> [Budget] {
        func rank(_ target: BudgetTarget) -> Int {
            switch target {
            case .overall: 0
            case .group: 1
            case .tag: 2
            }
        }
        return budgets.sorted {
            let (lhs, rhs) = (rank($0.target), rank($1.target))
            if lhs != rhs { return lhs < rhs }
            if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
            return $0.id.rawValue < $1.id.rawValue
        }
    }
}

enum BudgetValidationError: LocalizedError, Equatable {
    case invalidAmount, amountTooLarge, missingTag, missingGroup, duplicateTarget, emptyID

    var errorDescription: String? {
        switch self {
        case .invalidAmount: "Enter a monthly amount greater than zero."
        case .amountTooLarge: "That monthly amount is too large."
        case .missingTag: "That tag no longer exists."
        case .missingGroup: "That tag group no longer exists."
        case .duplicateTarget: "There is already a budget for this."
        case .emptyID: "This budget could not be saved."
        }
    }
}

extension Budget {
    /// The one validation policy, shared by `FinanceStore` (before persisting) and `FinanceDataStore` (before writing).
    /// `existing` may include this budget itself (an update); only a DIFFERENT budget on the same target is a duplicate.
    func validate(existing: [Budget], tagIDs: Set<CategoryID>, groupIDs: Set<TagGroupID>) throws {
        guard !id.rawValue.isEmpty else { throw BudgetValidationError.emptyID }
        guard !amount.isNaN, amount > 0 else { throw BudgetValidationError.invalidAmount }
        guard amount <= Self.maximumAmount else { throw BudgetValidationError.amountTooLarge }
        switch target {
        case .overall: break
        case .tag(let tag): guard tagIDs.contains(tag) else { throw BudgetValidationError.missingTag }
        case .group(let group): guard groupIDs.contains(group) else { throw BudgetValidationError.missingGroup }
        }
        guard !existing.contains(where: { $0.id != id && $0.target == target }) else {
            throw BudgetValidationError.duplicateTarget
        }
    }
}
