import Foundation
import SwiftData

// Milestone 5: Splitwise links. `FinanceDataStore` stays the only SwiftData writer.

extension FinanceDataStore {
    func splitwiseLinks() throws -> [SplitwiseLink] {
        try modelContext.fetch(FetchDescriptor<SplitwiseLinkRecord>()).map { $0.toDomain() }
    }

    func splitwiseLink(forTransactionKey key: String) throws -> SplitwiseLink? {
        try splitwiseRecord(forKey: key)?.toDomain()
    }

    /// Creates the link, or replaces the transaction's existing one ("Add again" records the latest expense).
    func saveSplitwiseLink(_ link: SplitwiseLink) throws {
        if let existing = try splitwiseRecord(forKey: link.transactionID.rawValue) {
            existing.apply(link)
        } else {
            modelContext.insert(SplitwiseLinkRecord(
                transactionKey: link.transactionID.rawValue, expenseID: link.expenseID, groupID: link.groupID ?? 0,
                friendIDs: link.friendIDs, myOwedCents: link.myOwedCents, currencyCode: link.currencyCode,
                createdAt: link.createdAt, isManual: link.isManual
            ))
        }
        try modelContext.save()
    }

    /// Records that the user added this transaction to Splitwise by hand (no expense id, nothing sent anywhere).
    /// Replaces an existing link, like `saveSplitwiseLink`.
    func saveManualSplitwiseLink(forTransactionKey key: String, currencyCode: String, createdAt: Date) throws {
        try saveSplitwiseLink(.manual(transactionID: TransactionID(key), currencyCode: currencyCode, createdAt: createdAt))
    }

    /// Removes the local link only. Never calls Splitwise (this is the "Unmark" path). Idempotent.
    func deleteSplitwiseLink(forTransactionKey key: String) throws {
        if let existing = try splitwiseRecord(forKey: key) {
            modelContext.delete(existing)
            try modelContext.save()
        }
    }

    /// A pending Plaid transaction that posted under a new id keeps its Splitwise link. Does not save: the caller's
    /// sync save covers it.
    func moveSplitwiseLink(fromKey oldKey: String, toKey newKey: String) throws {
        guard let old = try splitwiseRecord(forKey: oldKey) else { return }
        if try splitwiseRecord(forKey: newKey) != nil {
            // The posted row already has its own link; the pending one is stale.
            modelContext.delete(old)
        } else {
            old.transactionKey = newKey
        }
    }

    private func splitwiseRecord(forKey key: String) throws -> SplitwiseLinkRecord? {
        var descriptor = FetchDescriptor<SplitwiseLinkRecord>(
            predicate: #Predicate<SplitwiseLinkRecord> { $0.transactionKey == key }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
