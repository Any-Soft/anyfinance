import Foundation
import SwiftData

extension FinanceDataStore {
    private func walletStateRecord() throws -> WalletStateRecord {
        if let record = try modelContext.fetch(FetchDescriptor<WalletStateRecord>()).first { return record }
        let record = WalletStateRecord()
        modelContext.insert(record)
        return record
    }

    func walletConnection() throws -> WalletConnectionInfo {
        guard let record = try modelContext.fetch(FetchDescriptor<WalletStateRecord>()).first else { return .init() }
        let provider = AccountProvider.financeKit.rawValue
        return WalletConnectionInfo(
            isConnected: record.isConnected, sessionID: record.sessionID,
            lastSuccess: record.lastSuccess, lastError: record.lastError,
            accountCount: try modelContext.fetchCount(FetchDescriptor<AccountRecord>(predicate: #Predicate { $0.providerRaw == provider })),
            transactionCount: try modelContext.fetchCount(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.providerRaw == provider }))
        )
    }

    func connectWallet() throws {
        let record = try walletStateRecord()
        record.isConnected = true
        record.sessionID = UUID().uuidString
        record.lastError = nil
        try modelContext.save()
    }

    func recordWalletFailure(_ message: String, sessionID: String) throws {
        let record = try walletStateRecord()
        guard record.isConnected, record.sessionID == sessionID else { return }
        record.lastError = message
        try modelContext.save()
    }

    func walletTokens() throws -> [UUID: Data] {
        var tokens: [UUID: Data] = [:]
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) where record.provider == .financeKit {
            if let id = UUID(uuidString: record.providerAccountId), let token = record.walletTransactionToken { tokens[id] = token }
        }
        return tokens
    }

    /// One atomic commit for the authorized account set, balances, transactions and cursors.
    /// A failed or cancelled fetch never removes existing data or advances a cursor.
    @discardableResult
    func applyWalletSync(
        accounts incoming: [WalletAccount], balances: [WalletAccount.Balance],
        changes: [UUID: WalletTransaction.Changes], sessionID: String, at date: Date
    ) throws -> Bool {
        let state = try walletStateRecord()
        guard state.isConnected, state.sessionID == sessionID else { return false }
        do {
            let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
            var byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.simplefinId, $0) })
            var institutions = Dictionary(uniqueKeysWithValues: try modelContext.fetch(FetchDescriptor<InstitutionRecord>()).map { ($0.key, $0) })
            let authorizedKeys = Set(incoming.map(\.key))
            // A removed account no longer has permission. Purge its imported data immediately.
            for record in all where record.provider == .financeKit && !authorizedKeys.contains(record.simplefinId) {
                try deleteWalletAccount(record, allAccounts: all)
                byKey[record.simplefinId] = nil
            }
            let rules = try rules()
            for source in incoming {
                let record: AccountRecord
                if let existing = byKey[source.key] {
                    record = existing
                } else {
                    record = AccountRecord(
                        simplefinId: source.key, name: source.name, currencyCode: source.currencyCode,
                        type: source.type, balance: 0, availableBalance: nil, balanceDate: date,
                        connectionID: nil, lastSeenAt: date
                    )
                    record.provider = .financeKit
                    record.providerAccountId = source.id.uuidString
                    modelContext.insert(record)
                    byKey[source.key] = record
                    let candidate = AccountMatchCandidate(key: source.key, name: source.name, mask: nil, institutionName: source.institution)
                    let otherAccounts = all.filter { $0.provider != .financeKit && $0.ownership == .owned }
                    let candidates = otherAccounts.map {
                        AccountMatchCandidate(key: $0.simplefinId, name: $0.providerName.isEmpty ? $0.name : $0.providerName,
                                              mask: $0.mask, institutionName: $0.institution?.name)
                    }
                    if let match = AccountMatcher.candidates(for: candidate, among: candidates).first {
                        record.ownership = .undecided
                        record.matchedAccountKey = match.key
                    }
                }
                let institutionKey = "wallet:\(source.institution)"
                if institutions[institutionKey] == nil {
                    let institution = InstitutionRecord(key: institutionKey, name: source.institution, domain: nil, sfinURL: nil, url: nil)
                    modelContext.insert(institution)
                    institutions[institutionKey] = institution
                }
                record.institution = institutions[institutionKey]
                record.providerName = source.name
                if !record.nameIsUserSet { record.name = source.name }
                if !record.typeIsUserSet { record.type = source.type }
                record.currencyCode = source.currencyCode
                record.creditLimit = source.creditLimit
                record.lastSeenAt = date
                if let balance = balances.filter({ $0.accountID == source.id }).max(by: { $0.date < $1.date }) {
                    // FinanceKit already signs debit/credit balances; preserve overpayments on liability accounts.
                    record.balance = balance.amount
                    record.availableBalance = balance.available
                    record.balanceDate = balance.date
                    if !record.snapshots.contains(where: { $0.timestamp == balance.date && $0.balance == balance.amount }) {
                        let snapshot = BalanceSnapshotRecord(accountSimplefinId: source.key, timestamp: balance.date,
                                                             balance: balance.amount, availableBalance: balance.available)
                        modelContext.insert(snapshot)
                        snapshot.account = record
                    }
                }
                if let update = changes[source.id] {
                    try applyWalletTransactions(update, account: record, rules: rules, at: date)
                    if let token = update.token { record.walletTransactionToken = token }
                    else if update.replacesHistory { record.walletTransactionToken = nil }
                }
            }
            state.lastSuccess = date
            state.lastError = nil
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func applyWalletTransactions(
        _ changes: WalletTransaction.Changes, account: AccountRecord, rules: [CategorizationRule], at date: Date
    ) throws {
        let accountKey = account.simplefinId
        let suppressed = try deletedTransactionKeys(accountKey: accountKey)
        let existing = try modelContext.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.accountSimplefinId == accountKey }))
        var byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.simplefinId, $0) })
        let incomingIDs = Set(changes.upserted.map { $0.id.uuidString })
        let deleted = Set(changes.deleted.map(\.uuidString))
        for record in existing where deleted.contains(record.simplefinId) || (changes.replacesHistory && !incomingIDs.contains(record.simplefinId)) {
            try deleteAssignments(forKey: record.uniqueKey)
            modelContext.delete(record)
            byID[record.simplefinId] = nil
        }
        for source in changes.upserted where WalletAccount.key(source.accountID) == accountKey {
            let id = source.id.uuidString
            let key = TransactionKey.make(accountID: accountKey, transactionID: id)
            guard !suppressed.contains(key) else { continue }
            let existing = byID[id]
            let record: TransactionRecord
            if let existing {
                record = existing
                if !record.hasLocalKind { record.kindRaw = source.kind.rawValue }
            } else {
                record = TransactionRecord(
                    uniqueKey: key, simplefinId: id, accountSimplefinId: accountKey, amount: source.amount,
                    currencyCode: source.currencyCode, postedDate: source.postedDate ?? source.date,
                    transactedAt: source.date, isPending: source.isPending, originalDescription: source.description,
                    merchant: source.merchant, categoryID: nil, kind: source.kind, firstSeenAt: date
                )
                record.providerRaw = AccountProvider.financeKit.rawValue
                modelContext.insert(record)
                record.account = account
                byID[id] = record
            }
            record.amount = source.amount
            record.currencyCode = source.currencyCode
            record.postedDate = source.postedDate ?? source.date
            record.transactedAt = source.date
            record.isPending = source.isPending
            record.originalDescription = source.description
            if !record.merchantIsUserSet { record.merchant = source.merchant }
            let rule = RuleEngine.firstMatch(merchant: record.merchant, description: source.description, accountID: accountKey, rules: rules)
            if existing == nil, let rule, let kind = rule.kind { record.setKind(kind, rule: rule) }
            if let rule, !rule.categoryIDs.isEmpty, !record.categoryIsUserSet, try assignments(forKey: key).isEmpty {
                try replaceAssignments(forKey: key, with: rule.tagIDs, source: .rule, rule: rule)
            }
        }
    }

    /// Stops local access and erases only Wallet imports. Other connections and user-created tags/rules remain.
    func disconnectWallet() throws {
        do {
            try removeTransactionDeletions(provider: .financeKit)
            let state = try walletStateRecord()
            state.isConnected = false
            state.sessionID = UUID().uuidString
            state.lastSuccess = nil
            state.lastError = nil
            let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
            for record in all where record.provider == .financeKit { try deleteWalletAccount(record, allAccounts: all) }
            for record in try modelContext.fetch(FetchDescriptor<InstitutionRecord>()) where record.key.hasPrefix("wallet:") {
                modelContext.delete(record)
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func deleteWalletAccount(_ record: AccountRecord, allAccounts: [AccountRecord]) throws {
        let key = record.simplefinId
        try removeTransactionDeletions(accountKey: key)
        for transaction in try modelContext.fetch(FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.accountSimplefinId == key })) {
            try deleteAssignments(forKey: transaction.uniqueKey)
            modelContext.delete(transaction)
        }
        for snapshot in try modelContext.fetch(FetchDescriptor<BalanceSnapshotRecord>(predicate: #Predicate { $0.accountSimplefinId == key })) {
            modelContext.delete(snapshot)
        }
        for other in allAccounts where other.provider != .financeKit && other.matchedAccountKey == key {
            other.ownership = .owned
            other.matchedAccountKey = nil
        }
        modelContext.delete(record)
    }

    func walletConflicts() throws -> [WalletConflict] {
        let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
        return all.filter { $0.provider == .financeKit && $0.ownership == .undecided }.compactMap { wallet in
            guard let other = all.first(where: { $0.simplefinId == wallet.matchedAccountKey }) else { return nil }
            return WalletConflict(walletAccountKey: wallet.simplefinId, walletName: wallet.name,
                                  existingAccountKey: other.simplefinId, existingName: other.name, existingProvider: other.provider)
        }
    }

    func resolveWalletConflict(_ conflict: WalletConflict, useWallet: Bool) throws {
        let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
        guard let wallet = all.first(where: { $0.simplefinId == conflict.walletAccountKey && $0.provider == .financeKit }),
              let other = all.first(where: { $0.simplefinId == conflict.existingAccountKey }) else { return }
        wallet.ownership = useWallet ? .owned : .superseded
        other.ownership = useWallet ? .superseded : .owned
        wallet.matchedAccountKey = other.simplefinId
        other.matchedAccountKey = wallet.simplefinId
        try modelContext.save()
    }

    /// The existing erase-all command keeps connections but invalidates their incremental state.
    func resetWalletSyncState() throws {
        guard let record = try modelContext.fetch(FetchDescriptor<WalletStateRecord>()).first else { return }
        record.sessionID = UUID().uuidString
        record.lastSuccess = nil
        record.lastError = nil
    }
}
