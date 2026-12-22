import Foundation
import SwiftData

extension FinanceDataStore {
    /// Removes local data and remembers its bank identity in the same save. Never calls a provider or Splitwise.
    func deleteTransaction(forTransactionKey key: String) throws {
        do {
            let descriptor = FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.uniqueKey == key })
            guard let record = try modelContext.fetch(descriptor).first else {
                if try deletedTransactionKeys().contains(key) { return }
                throw TransactionEditError.missingTransaction
            }
            let accountKey = record.accountSimplefinId
            var keys: Set<String> = [key]
            if record.providerRaw == AccountProvider.plaid.rawValue, let pendingID = record.plaidPendingTransactionId {
                keys.insert(TransactionKey.make(accountID: accountKey, transactionID: pendingID))
            }
            let deleted = try deletedTransactionKeys(accountKey: accountKey)
            for key in keys.subtracting(deleted) {
                modelContext.insert(TransactionDeletionRecord(uniqueKey: key, accountKey: accountKey, providerRaw: record.providerRaw))
            }
            let related = try modelContext.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.accountSimplefinId == accountKey }))
            for transaction in related where keys.contains(transaction.uniqueKey) {
                try removeLocalTransaction(transaction)
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Importers consult this once per batch/account, before creating records or scheduling AI tagging.
    func deletedTransactionKeys(accountKey: String? = nil) throws -> Set<String> {
        var descriptor = FetchDescriptor<TransactionDeletionRecord>()
        if let accountKey {
            descriptor.predicate = #Predicate { $0.accountKey == accountKey }
        }
        return Set(try modelContext.fetch(descriptor).map(\.uniqueKey))
    }

    /// No save here: the caller owns the atomic deletion or sync transaction.
    func removeLocalTransaction(_ record: TransactionRecord) throws {
        let key = record.uniqueKey
        try deleteAssignments(forKey: key)
        for link in try modelContext.fetch(FetchDescriptor<SplitwiseLinkRecord>(predicate: #Predicate { $0.transactionKey == key })) {
            modelContext.delete(link)
        }
        modelContext.delete(record)
    }

    func removeTransactionDeletions(accountKey: String) throws {
        for record in try modelContext.fetch(FetchDescriptor<TransactionDeletionRecord>(predicate: #Predicate { $0.accountKey == accountKey })) {
            modelContext.delete(record)
        }
    }

    func removeTransactionDeletions(provider: AccountProvider) throws {
        let raw = provider.rawValue
        for record in try modelContext.fetch(FetchDescriptor<TransactionDeletionRecord>(predicate: #Predicate { $0.providerRaw == raw })) {
            modelContext.delete(record)
        }
    }
}
