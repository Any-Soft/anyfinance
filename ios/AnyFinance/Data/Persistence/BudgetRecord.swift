import Foundation
import SwiftData

/// A monthly budget for all spending, one tag, or one tag group. Local only; written only by `FinanceDataStore`.
///
/// This model is an additive schema change: stores created before budgets open unchanged and simply have no rows.
/// Every attribute has a default so later additions stay lightweight too. The target is a plain key rather than a
/// relationship, like `CategoryRecord.groupID`, so tags and groups keep their own delete paths (`deleteTag` and
/// `deleteGroup` remove the matching budget by key).
@Model
final class BudgetRecord {
    @Attribute(.unique) var id: String = ""
    /// `BudgetTarget.key`: "overall", "tag:<tag id>" or "group:<group id>". One row per key, enforced by
    /// `FinanceDataStore.saveBudget` (not a unique attribute, so a clash is an error instead of a silent overwrite).
    var targetKey: String = ""
    /// The monthly limit, positive.
    var amount: Decimal = 0
    /// Modeled only; off by default and not applied by any calculation yet.
    var rollsOver: Bool = false
    var createdAt: Date = Date.distantPast
    var updatedAt: Date = Date.distantPast

    init(id: String, targetKey: String, amount: Decimal, rollsOver: Bool, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.targetKey = targetKey
        self.amount = amount
        self.rollsOver = rollsOver
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Nil for a target key this version does not understand; such a row is left in place, never rewritten.
    func toDomain() -> Budget? {
        guard let target = BudgetTarget(key: targetKey) else { return nil }
        return Budget(id: BudgetID(id), target: target, amount: amount, rollsOver: rollsOver,
                      createdAt: createdAt, updatedAt: updatedAt)
    }
}
