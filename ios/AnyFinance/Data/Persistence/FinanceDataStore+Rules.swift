import Foundation
import SwiftData

extension FinanceDataStore {
    /// Reorder atomically; a stale list must not drop a concurrently created rule.
    func reorderRules(_ ids: [String]) throws {
        let records = try modelContext.fetch(FetchDescriptor<RuleRecord>())
        guard RuleEngine.reordered(records.map { $0.toRule() }, ids: ids) != nil else { throw RuleValidationError.changedRules }
        let position = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        do {
            for record in records { record.priority = position[record.id] }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Save the rule and optional historical application in one transaction.
    func saveRule(_ rule: CategorizationRule, applyToExisting: Bool) throws {
        let rule = try rule.validated(knownTags: Set(categories().map(\.id)))
        do {
            let id = rule.id
            let existing = try modelContext.fetch(FetchDescriptor<RuleRecord>(predicate: #Predicate { $0.id == id })).first
            let record = existing ?? RuleRecord(id: id, name: rule.name, pattern: rule.pattern,
                                                 match: rule.match, categoryID: rule.categoryID, createdAt: rule.createdAt)
            record.name = rule.name
            record.pattern = rule.pattern
            record.matchRaw = rule.match.rawValue
            record.categoryID = rule.categoryID
            record.categoryIDs = rule.categoryIDs
            record.kindRaw = rule.kind?.rawValue
            record.accountIDs = Array(Set(rule.accountIDs)).sorted()
            if existing == nil { modelContext.insert(record) }
            if applyToExisting { try applyToHistory(rule) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func applyToHistory(_ rule: CategorizationRule) throws {
        let ordered = try rules()
        let visible = try visibleAccountKeys()
        let tags = rule.categoryIDs.isEmpty ? [:] : try tagMap()
        for record in try modelContext.fetch(FetchDescriptor<TransactionRecord>()) where visible.contains(record.accountSimplefinId) {
            let transaction = record.toDomain(tags: tags[record.uniqueKey] ?? [])
            guard let actions = RuleEngine.applicableActions(of: rule, to: transaction, rules: ordered) else { continue }
            if let kind = actions.kind { record.setKind(kind, rule: rule) }
            if !actions.categoryIDs.isEmpty {
                try replaceAssignments(forKey: record.uniqueKey, with: actions.tagIDs, source: .rule, rule: rule)
            }
        }
    }

    /// Deleting a rule preserves the types and tags it previously assigned.
    func deleteRule(_ id: String) throws {
        do {
            for record in try modelContext.fetch(FetchDescriptor<RuleRecord>(predicate: #Predicate { $0.id == id })) {
                modelContext.delete(record)
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}
