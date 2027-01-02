import Foundation
import SwiftData

// Milestone 3 (merchant memory, tag sources) as a tag SET since milestone 4: the writes behind the pipeline and the
// picker. `FinanceDataStore` stays the only SwiftData writer.

extension FinanceDataStore: CategorizationStore {
    // MARK: Pipeline reads and writes

    /// A transaction's whole-set source: manual when the user locked it or any tag is manual, else its first tag's.
    private static func setSource(_ rows: [TransactionTagRecord], locked: Bool) -> CategorySource? {
        if locked || rows.contains(where: { $0.source == .manual }) { return .manual }
        return rows.first?.source
    }

    func categorizationRows() throws -> [CategorizationRow] {
        try aiRows().filter { $0.source != .manual && ($0.tags.isEmpty || $0.source == .suggestion) }
    }

    /// Consume eligibility even when AI is off/unavailable. Turning it on later must not silently retag history.
    func takeCategorizationRows(scope: CategorizationScope, limit: Int?) throws -> [CategorizationRow] {
        let rows = try aiRows()
        let records = try modelContext.fetch(FetchDescriptor<TransactionRecord>())
        if scope == .allWithoutRules {
            // An explicit run supersedes any queued automatic work on these same rows.
            let ids = Set(rows.map(\.id.rawValue))
            for record in records where ids.contains(record.uniqueKey) { record.aiTaggingPending = false }
            do { try modelContext.save() } catch { modelContext.rollback(); throw error }
            return rows
        }
        let pending = Set(records.filter { $0.aiTaggingPending == true }.map(\.uniqueKey))
        let eligible = rows.filter {
            pending.contains($0.id.rawValue) && $0.source != .manual && $0.source != .rule
                && ($0.tags.isEmpty || $0.source == .provider) && $0.kind != .transfer
        }
        let chosen = Array(eligible.prefix(limit ?? Int.max))
        let deferred = Set(eligible.dropFirst(chosen.count).map(\.id.rawValue))
        for record in records where record.aiTaggingPending == true && !deferred.contains(record.uniqueKey) {
            record.aiTaggingPending = false
        }
        do { try modelContext.save() } catch { modelContext.rollback(); throw error }
        return chosen
    }

    /// Rule matching is checked even for historical rows whose saved tags predate the rule.
    private func aiRows() throws -> [CategorizationRow] {
        let visible = try visibleAccountKeys()
        let accountTypes = Dictionary(uniqueKeysWithValues: try modelContext.fetch(FetchDescriptor<AccountRecord>()).map {
            ($0.simplefinId, AccountType(rawValue: $0.typeRaw) ?? .other)
        })
        let rowsByKey = Dictionary(grouping: try modelContext.fetch(
            FetchDescriptor<TransactionTagRecord>(sortBy: [SortDescriptor(\.sortOrder)])), by: \.transactionKey)
        let rules = try rules()
        return try modelContext.fetch(FetchDescriptor<TransactionRecord>(sortBy: [SortDescriptor(\.postedDate, order: .reverse)]))
            .filter { visible.contains($0.accountSimplefinId) && RuleEngine.firstMatch(
                merchant: $0.merchant, description: $0.originalDescription, accountID: $0.accountSimplefinId, rules: rules) == nil }
            .map { record in
                let tags = rowsByKey[record.uniqueKey] ?? []
                return CategorizationRow(id: TransactionID(record.uniqueKey), merchant: record.merchant,
                    originalDescription: record.originalDescription, normalizedMerchant: Self.merchantKey(record),
                    amount: record.amount, accountType: accountTypes[record.accountSimplefinId] ?? .other,
                    kind: TransactionKind(rawValue: record.kindRaw) ?? .regular,
                    tags: tags.map { CategoryID($0.tagID) }, source: Self.setSource(tags, locked: record.categoryIsUserSet),
                    accountID: record.accountSimplefinId, tagRevision: record.tagRevision)
            }
    }

    /// Legacy records are retained for compatibility and cleanup, never used as automatic rules.
    func merchantMemory() throws -> [String: [CategoryID]] {
        var memory: [String: [CategoryID]] = [:]
        for record in try modelContext.fetch(FetchDescriptor<MerchantMemoryRecord>()) where !record.normalizedMerchant.isEmpty {
            let tags = record.tags.map { CategoryID($0) }
            if !tags.isEmpty { memory[record.normalizedMerchant] = tags }
        }
        return memory
    }

    func tagOptions() throws -> [TagOption] {
        try categories().map { TagOption(id: $0.id, name: $0.name) }
    }

    func applyCategorizations(_ updates: [CategorizationUpdate]) throws -> Int {
        guard !updates.isEmpty else { return 0 }
        // Fresh snapshots also recheck account visibility and any rules saved while the model was running.
        var current = Dictionary(uniqueKeysWithValues: try aiRows().map { ($0.id, $0) })
        let validTags = Set(try categories().map(\.id))
        var applied = 0
        do {
            for update in updates {
                guard update.source == .suggestion, let row = current[update.id],
                      !update.categoryIDs.isEmpty, update.categoryIDs.allSatisfy({ validTags.contains($0) }) else { continue }
                if let expected = update.expected {
                    guard expected == row else { continue }
                } else if update.replacesExisting { continue }
                if !update.replacesExisting {
                    guard row.source != .manual, row.source != .rule,
                          row.tags.isEmpty || (row.source == .provider && update.expected != nil) else { continue }
                }
                guard let record = try transactionRecord(key: update.id.rawValue) else { continue }
                try replaceAssignments(forKey: record.uniqueKey, with: update.categoryIDs, source: .suggestion)
                record.categoryIsUserSet = false
                current[update.id] = nil
                applied += 1
            }
            if modelContext.hasChanges { try modelContext.save() }
        } catch { modelContext.rollback(); throw error }
        return applied
    }

    // MARK: User edits

    func setTransactionKind(_ kind: TransactionKind, forTransactionKey key: String) throws {
        guard let record = try transactionRecord(key: key) else { throw TransactionEditError.missingTransaction }
        record.setKind(kind)
        do { try modelContext.save() }
        catch { modelContext.rollback(); throw error }
    }

    /// The bank's `postedDate` stays as it was, so sync and pending pruning are unaffected.
    func setDateOverride(_ day: CalendarDay?, forTransactionKey key: String) throws {
        guard let record = try transactionRecord(key: key) else { throw TransactionEditError.missingTransaction }
        record.dateOverride = day?.storage
        do { try modelContext.save() }
        catch { modelContext.rollback(); throw error }
    }

    func setNotes(_ notes: String?, forTransactionKey key: String) throws {
        guard let record = try transactionRecord(key: key) else { return }
        record.notes = notes
        do { try modelContext.save() }
        catch { modelContext.rollback(); throw error }
    }


    /// Manual edits lock only this transaction, including an empty tag set. They never learn merchant rules.
    func setTags(_ ids: [CategoryID], source: CategorySource, forTransactionKey key: String) throws {
        guard let record = try transactionRecord(key: key) else { return }
        let tags = Transaction.unique(ids)
        try replaceAssignments(forKey: key, with: tags, source: source)
        record.categoryIsUserSet = (source == .manual)
        try modelContext.save()
    }

    /// Single-tag spelling of `setTags` (`nil` = no tags).
    func setCategory(_ categoryID: CategoryID?, source: CategorySource, forTransactionKey key: String) throws {
        try setTags(categoryID.map { [$0] } ?? [], source: source, forTransactionKey: key)
    }


    // MARK: Memory

    func merchantMemoryCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<MerchantMemoryRecord>())
    }

    func transactionRecord(key: String) throws -> TransactionRecord? {
        var descriptor = FetchDescriptor<TransactionRecord>(predicate: #Predicate<TransactionRecord> { $0.uniqueKey == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func merchantKey(_ record: TransactionRecord) -> String {
        MerchantNameNormalizer.key(description: record.originalDescription, merchant: record.merchant)
    }
}
