import Foundation
import SwiftData

// Milestone 4: tag assignments (many per transaction), tag and group CRUD, and the one-time backfills.
// `FinanceDataStore` stays the only SwiftData writer.

extension FinanceDataStore {
    // MARK: Assignments

    /// A transaction's tag rows, in display order.
    func assignments(forKey key: String) throws -> [TransactionTagRecord] {
        let descriptor = FetchDescriptor<TransactionTagRecord>(
            predicate: #Predicate<TransactionTagRecord> { $0.transactionKey == key },
            sortBy: [SortDescriptor(\.sortOrder)]
        )
        return try modelContext.fetch(descriptor)
    }

    /// Every transaction's tags, keyed by transaction key (one fetch for a whole list).
    func tagMap() throws -> [String: [TaggedAssignment]] {
        let rows = try modelContext.fetch(FetchDescriptor<TransactionTagRecord>(sortBy: [SortDescriptor(\.sortOrder)]))
        return Dictionary(grouping: rows, by: \.transactionKey).mapValues { $0.map(\.assignment) }
    }

    /// Makes the transaction's rows exactly `ids` (deduplicated, in order) with one `source`. Updates in place and
    /// only inserts or deletes the difference, so a unique `assignmentKey` is never deleted and re-inserted in one go.
    func replaceAssignments(forKey key: String, with ids: [CategoryID], source: CategorySource, rule: CategorizationRule? = nil) throws {
        try transactionRecord(key: key)?.tagRevision = UUID()
        let wanted = Transaction.unique(ids)
        var current: [String: TransactionTagRecord] = [:]
        for row in try assignments(forKey: key) { current[row.tagID] = row }
        let wantedRaw = Set(wanted.map(\.rawValue))
        for (tag, row) in current where !wantedRaw.contains(tag) { modelContext.delete(row) }
        for (index, id) in wanted.enumerated() {
            if let row = current[id.rawValue] {
                if row.sortOrder != index { row.sortOrder = index }
                if row.source != source { row.source = source }
                row.ruleID = source == .rule ? rule?.id : nil
                row.ruleTitle = source == .rule ? rule?.title : nil
            } else {
                let row = TransactionTagRecord(transactionKey: key, tagID: id.rawValue, source: source, sortOrder: index)
                row.ruleID = source == .rule ? rule?.id : nil
                row.ruleTitle = source == .rule ? rule?.title : nil
                modelContext.insert(row)
            }
        }
    }

    func deleteAssignments(forKey key: String) throws {
        for row in try assignments(forKey: key) { modelContext.delete(row) }
    }

    // MARK: Backfill (migration, no data loss)

    /// Copies a leftover single `categoryID` (before tag sets) into a join row with its source, then clears it. A row
    /// the user had chosen stays locked through `categoryIsUserSet`. Safe to run on every launch.
    func backfillTagAssignments() throws {
        let descriptor = FetchDescriptor<TransactionRecord>(predicate: #Predicate<TransactionRecord> { $0.categoryID != nil })
        var changed = false
        for record in try modelContext.fetch(descriptor) {
            guard let legacy = record.categoryID else { continue }
            if try assignments(forKey: record.uniqueKey).isEmpty {
                let source = record.legacyCategorySource ?? .rule
                modelContext.insert(
                    TransactionTagRecord(transactionKey: record.uniqueKey, tagID: legacy, source: source, sortOrder: 0)
                )
            }
            record.categoryID = nil
            changed = true
        }
        if changed { try modelContext.save() }
    }

    /// `providerName` starts as the current name for rows from before account settings.
    func backfillAccountFields() throws {
        var changed = false
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) where record.providerName.isEmpty {
            record.providerName = record.name
            changed = true
        }
        if changed { try modelContext.save() }
    }

    /// Re-runs type inference on SimpleFIN accounts the user has not typed, so data synced before the heuristic
    /// improved is fixed without waiting for the next sync. Never touches a user-set type, never re-signs a balance.
    func reinferAccountTypes() throws {
        var changed = false
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>())
        where record.provider == .simpleFIN && !record.typeIsUserSet {
            let inferred = AccountTypeInference.infer(name: record.providerName.isEmpty ? record.name : record.providerName)
            if Self.assign(record, \.typeRaw, inferred.rawValue) { changed = true }
        }
        if changed { try modelContext.save() }
    }

    // MARK: Tags

    func groups() throws -> [TagGroup] {
        try modelContext.fetch(FetchDescriptor<TagGroupRecord>(sortBy: [SortDescriptor(\.sortOrder)])).map { $0.toDomain() }
    }

    /// Creates or updates a tag by id (name, emoji, color, group). New tags go to the end.
    func saveTag(_ tag: Category) throws {
        let id = tag.id.rawValue
        var lookup = FetchDescriptor<CategoryRecord>(predicate: #Predicate<CategoryRecord> { $0.id == id })
        lookup.fetchLimit = 1
        if let record = try modelContext.fetch(lookup).first {
            record.name = tag.name
            record.emoji = tag.emoji
            record.colorRaw = tag.color.rawValue
            record.groupID = tag.groupID?.rawValue
            record.includesInSpending = tag.includesInSpending
        } else {
            let last = try modelContext.fetch(FetchDescriptor<CategoryRecord>()).map(\.sortOrder).max() ?? -1
            modelContext.insert(
                CategoryRecord(
                    id: id, name: tag.name, color: tag.color, emoji: tag.emoji, sortOrder: last + 1,
                    groupID: tag.groupID?.rawValue, includesInSpending: tag.includesInSpending
                )
            )
        }
        try modelContext.save()
    }

    /// Deletes a tag and removes it everywhere: from every transaction (an emptied set is unlocked, since the user did
    /// not choose "No tags"), from merchant memory (a memory left empty is dropped) and from name rules. Its budget,
    /// if any, is deleted with it.
    func deleteTag(_ id: CategoryID) throws {
        let raw = id.rawValue
        var lookup = FetchDescriptor<CategoryRecord>(predicate: #Predicate<CategoryRecord> { $0.id == raw })
        lookup.fetchLimit = 1
        if let record = try modelContext.fetch(lookup).first { modelContext.delete(record) }

        let rows = try modelContext.fetch(FetchDescriptor<TransactionTagRecord>(predicate: #Predicate<TransactionTagRecord> { $0.tagID == raw }))
        let affected = Set(rows.map(\.transactionKey))
        for row in rows { modelContext.delete(row) }
        for key in affected {
            let remaining = try assignments(forKey: key).filter { $0.tagID != raw }
            guard remaining.isEmpty, let transaction = try transactionRecord(key: key) else { continue }
            transaction.categoryIsUserSet = false
        }

        for memory in try modelContext.fetch(FetchDescriptor<MerchantMemoryRecord>()) where memory.tags.contains(raw) {
            let kept = memory.tags.filter { $0 != raw }
            if kept.isEmpty { modelContext.delete(memory) } else { memory.tags = kept }
        }
        for rule in try modelContext.fetch(FetchDescriptor<RuleRecord>()) {
            var updated = rule.toRule()
            guard updated.categoryIDs.contains(raw) else { continue }
            updated.categoryIDs.removeAll { $0 == raw }
            if !updated.hasAction { modelContext.delete(rule) }
            else { rule.categoryIDs = updated.categoryIDs; rule.categoryID = updated.categoryID }
        }
        // A budget cannot outlive its tag.
        try deleteBudgets(targetKey: BudgetTarget.tag(id).key)
        try modelContext.save()
    }

    func setTagGroup(_ groupID: TagGroupID?, forTag id: CategoryID) throws {
        let raw = id.rawValue
        var lookup = FetchDescriptor<CategoryRecord>(predicate: #Predicate<CategoryRecord> { $0.id == raw })
        lookup.fetchLimit = 1
        guard let record = try modelContext.fetch(lookup).first else { return }
        record.groupID = groupID?.rawValue
        try modelContext.save()
    }

    // MARK: Groups

    /// Creates or renames a group by id. New groups go to the end.
    func saveGroup(_ group: TagGroup) throws {
        let id = group.id.rawValue
        var lookup = FetchDescriptor<TagGroupRecord>(predicate: #Predicate<TagGroupRecord> { $0.id == id })
        lookup.fetchLimit = 1
        if let record = try modelContext.fetch(lookup).first {
            record.name = group.name
        } else {
            let last = try modelContext.fetch(FetchDescriptor<TagGroupRecord>()).map(\.sortOrder).max() ?? -1
            modelContext.insert(TagGroupRecord(id: id, name: group.name, sortOrder: last + 1))
        }
        try modelContext.save()
    }

    /// Deleting a group never deletes its tags: they become ungrouped. The group's budget, if any, is deleted.
    func deleteGroup(_ id: TagGroupID) throws {
        let raw = id.rawValue
        var lookup = FetchDescriptor<TagGroupRecord>(predicate: #Predicate<TagGroupRecord> { $0.id == raw })
        lookup.fetchLimit = 1
        if let record = try modelContext.fetch(lookup).first { modelContext.delete(record) }
        let target: String? = raw       // optional on both sides, which is what #Predicate compares
        let members = try modelContext.fetch(FetchDescriptor<CategoryRecord>(predicate: #Predicate<CategoryRecord> { $0.groupID == target }))
        for tag in members { tag.groupID = nil }
        // The group's own budget goes with it; its tags' budgets stay.
        try deleteBudgets(targetKey: BudgetTarget.group(id).key)
        try modelContext.save()
    }

    /// Display order for groups: `ids` first, in order; anything not listed keeps its relative order after them.
    func reorderGroups(_ ids: [TagGroupID]) throws {
        let records = try modelContext.fetch(FetchDescriptor<TagGroupRecord>(sortBy: [SortDescriptor(\.sortOrder)]))
        let position = Dictionary(ids.enumerated().map { ($0.element.rawValue, $0.offset) }, uniquingKeysWith: { first, _ in first })
        let ordered = records.sorted { lhs, rhs in
            (position[lhs.id] ?? Int.max, lhs.sortOrder) < (position[rhs.id] ?? Int.max, rhs.sortOrder)
        }
        for (index, record) in ordered.enumerated() where record.sortOrder != index { record.sortOrder = index }
        try modelContext.save()
    }
}
