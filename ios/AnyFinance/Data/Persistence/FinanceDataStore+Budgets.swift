import Foundation
import SwiftData

// Budgets: a monthly limit per tag, per tag group, and an optional overall one. Budgets are the user's own data,
// like tags, groups and rules: provider disconnects and "clear imported data" (`eraseSyncedData`) keep them.
// Deleting a tag or a group removes its budget (`deleteBudgets(targetKey:)`, called from `deleteTag` / `deleteGroup`).

extension FinanceDataStore {
    /// Every readable budget: overall first, then groups, then tags (`Budget.ordered`).
    func budgets() throws -> [Budget] {
        Budget.ordered(try modelContext.fetch(FetchDescriptor<BudgetRecord>()).compactMap { $0.toDomain() })
    }

    /// Creates the budget, or updates the one with the same id (amount, target, rollover). Validates first
    /// (`Budget.validate`): a positive bounded amount, an existing tag or group, and one budget per target.
    /// An update keeps the original creation date. Returns what was stored.
    @discardableResult
    func saveBudget(_ budget: Budget, at date: Date = Date()) throws -> Budget {
        let records = try modelContext.fetch(FetchDescriptor<BudgetRecord>())
        let tagIDs = Set(try modelContext.fetch(FetchDescriptor<CategoryRecord>()).map { CategoryID($0.id) })
        let groupIDs = Set(try modelContext.fetch(FetchDescriptor<TagGroupRecord>()).map { TagGroupID($0.id) })
        try budget.validate(existing: records.compactMap { $0.toDomain() }, tagIDs: tagIDs, groupIDs: groupIDs)

        let id = budget.id.rawValue
        let key = budget.target.key
        let record: BudgetRecord
        if let existing = records.first(where: { $0.id == id }) {
            existing.targetKey = key
            existing.amount = budget.amount
            existing.rollsOver = budget.rollsOver
            existing.updatedAt = date
            record = existing
        } else {
            record = BudgetRecord(id: id, targetKey: key, amount: budget.amount, rollsOver: budget.rollsOver,
                                  createdAt: budget.createdAt, updatedAt: date)
            modelContext.insert(record)
        }
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        return Budget(id: budget.id, target: budget.target, amount: record.amount, rollsOver: record.rollsOver,
                      createdAt: record.createdAt, updatedAt: record.updatedAt)
    }

    /// Deletes one budget. A missing id is not an error. Transactions and tags are untouched.
    func deleteBudget(_ id: BudgetID) throws {
        let raw = id.rawValue
        let matches = try modelContext.fetch(FetchDescriptor<BudgetRecord>(predicate: #Predicate<BudgetRecord> { $0.id == raw }))
        guard !matches.isEmpty else { return }
        for record in matches { modelContext.delete(record) }
        try modelContext.save()
    }

    /// Removes the budget of a tag or group that is being deleted. Does not save: the caller's save commits the
    /// deletion together with the rest of its changes.
    func deleteBudgets(targetKey key: String) throws {
        for record in try modelContext.fetch(FetchDescriptor<BudgetRecord>(predicate: #Predicate<BudgetRecord> { $0.targetKey == key })) {
            modelContext.delete(record)
        }
    }
}
