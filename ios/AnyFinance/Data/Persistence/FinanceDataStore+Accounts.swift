import Foundation
import SwiftData

// Milestone 4: account settings (name, type, hidden). These are the user's overrides: sync never overwrites them
// (`FinanceDataStore.updateAccount`, `PlaidDataStore`). `FinanceDataStore` stays the only SwiftData writer.

extension FinanceDataStore {
    private func accountRecord(key: String) throws -> AccountRecord? {
        var descriptor = FetchDescriptor<AccountRecord>(predicate: #Predicate<AccountRecord> { $0.simplefinId == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    /// Sets the display name. A blank name is a reset (an account always has a name). The provider's name is kept
    /// in `providerName`, so this can be undone and sync keeps it up to date underneath.
    func setAccountName(_ name: String, forAccountKey key: String) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return try resetAccountName(forAccountKey: key) }
        guard let record = try accountRecord(key: key) else { return }
        if record.providerName.isEmpty { record.providerName = record.name }
        record.name = trimmed
        record.nameIsUserSet = trimmed != record.providerName
        try modelContext.save()
    }

    /// Back to the provider's name; later syncs may update it again.
    func resetAccountName(forAccountKey key: String) throws {
        guard let record = try accountRecord(key: key) else { return }
        record.nameIsUserSet = false
        if !record.providerName.isEmpty { record.name = record.providerName }
        try modelContext.save()
    }

    /// The user picks a type: it sticks (`typeIsUserSet`), and crossing the liability boundary re-signs the stored
    /// balance (and this account's history, so the net-worth chart doesn't jump). Not done by sync.
    func setAccountType(_ type: AccountType, forAccountKey key: String) throws {
        guard let record = try accountRecord(key: key) else { return }
        let old = record.type
        record.type = type
        record.typeIsUserSet = true
        if old.isLiability != type.isLiability {
            record.balance = AccountSign.rebalanced(record.balance, from: old, to: type)
            for snapshot in try modelContext.fetch(FetchDescriptor<BalanceSnapshotRecord>(
                predicate: #Predicate<BalanceSnapshotRecord> { $0.accountSimplefinId == key }
            )) {
                snapshot.balance = AccountSign.rebalanced(snapshot.balance, from: old, to: type)
            }
        }
        try modelContext.save()
    }

    func setAccountHidden(_ hidden: Bool, forAccountKey key: String) throws {
        guard let record = try accountRecord(key: key) else { return }
        record.isHidden = hidden
        try modelContext.save()
    }
}
