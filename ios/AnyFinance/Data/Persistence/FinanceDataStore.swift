import Foundation
import SwiftData

struct SyncSummary: Equatable, Sendable {
    var accounts = 0
    var insertedTransactions = 0
    var updatedTransactions = 0
    var prunedPending = 0
    var snapshots = 0
}

/// What the last sync attempts left behind (persisted).
struct SyncStateSnapshot: Equatable, Sendable {
    var lastSuccess: Date?
    var lastAttempt: Date?
    var lastError: String?
    var warnings: [String] = []
}

/// All SwiftData reads and writes, on a single actor-owned `ModelContext`. Only Sendable value types
/// cross its boundary, so views and the sync service never touch a `ModelContext`.
@ModelActor
actor FinanceDataStore {
    // No request survives a process restart. This generation rejects responses still in flight when data is removed.
    private var simpleFINSyncSessionID = UUID()

    func simpleFINSyncSession() -> UUID { simpleFINSyncSessionID }

    func applySimpleFINSync(_ set: SFAccountSet, sessionID: UUID, syncedAt: Date, fetchStart: Date) throws -> Bool {
        guard sessionID == simpleFINSyncSessionID else { return false }
        _ = try apply(set, syncedAt: syncedAt, fetchStart: fetchStart)
        try recordSyncSuccess(at: syncedAt, warnings: set.messages.map(\.message))
        return true
    }

    func recordSimpleFINFailure(sessionID: UUID, at date: Date, message: String) throws -> Bool {
        guard sessionID == simpleFINSyncSessionID else { return false }
        try recordSyncFailure(at: date, message: message)
        return true
    }

    // MARK: Sync apply (upsert)

    /// Upserts a downloaded account set, deduped by SimpleFIN ids, and writes one balance snapshot per
    /// account. Re-applying the same data changes nothing but adds snapshots; changed balances, names,
    /// amounts, pending flags and descriptions are updated in place.
    ///
    /// - Parameter fetchStart: start of the window that was requested. Pending rows inside the window that the
    ///   server no longer reports are removed (they posted under a new id, or were dropped), but only when the
    ///   response carried no server errors, since a partial response must not delete anything.
    func apply(_ set: SFAccountSet, syncedAt: Date, fetchStart: Date) throws -> SyncSummary {
        var summary = SyncSummary()
        let rules = try fetchRules()
        let partial = !set.messages.isEmpty

        var institutions: [String: InstitutionRecord] = [:]
        for record in try modelContext.fetch(FetchDescriptor<InstitutionRecord>()) {
            institutions[record.key] = record
        }
        var accounts: [String: AccountRecord] = [:]
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) {
            accounts[record.simplefinId] = record
        }

        for source in set.accounts {
            let institution = upsertInstitution(source.institution, into: &institutions)
            let account: AccountRecord
            if let existing = accounts[source.id] {
                account = existing
                updateAccount(account, from: source, institution: institution, syncedAt: syncedAt)
            } else {
                account = AccountRecord(
                    simplefinId: source.id,
                    name: source.name.isEmpty ? "Account" : source.name,
                    currencyCode: Self.currencyCode(source.currency),
                    type: AccountTypeInference.infer(name: source.name),
                    balance: source.balance,
                    availableBalance: source.availableBalance,
                    balanceDate: source.balanceDate ?? syncedAt,
                    connectionID: source.connectionID,
                    lastSeenAt: syncedAt
                )
                account.institution = institution
                modelContext.insert(account)
                accounts[source.id] = account
            }
            summary.accounts += 1

            try applyTransactions(source, to: account, rules: rules, syncedAt: syncedAt,
                                  fetchStart: fetchStart, prune: !partial, summary: &summary)

            let snapshot = BalanceSnapshotRecord(
                accountSimplefinId: source.id,
                timestamp: syncedAt,
                balance: account.balance,
                availableBalance: source.availableBalance
            )
            modelContext.insert(snapshot)
            snapshot.account = account
            summary.snapshots += 1
        }

        if modelContext.hasChanges { try modelContext.save() }
        return summary
    }

    /// A provider balance as stored: untouched, except that an account whose type the USER set to a liability keeps
    /// the "owed = negative" sign even when the provider sends an unsigned figure (otherwise every sync would undo the
    /// user's change). Ordinary accounts are never re-signed.
    private static func balance(_ provided: Decimal, for account: AccountRecord) -> Decimal {
        AccountSign.effective(provided, type: account.type, typeIsUserSet: account.typeIsUserSet)
    }

    private func upsertInstitution(
        _ source: SFInstitution?, into cache: inout [String: InstitutionRecord]
    ) -> InstitutionRecord? {
        guard let source else { return nil }
        let name = source.name ?? source.domain ?? "Institution"
        if let existing = cache[source.key] {
            _ = Self.assign(existing, \.name, name)
            _ = Self.assign(existing, \.domain, source.domain)
            _ = Self.assign(existing, \.sfinURL, source.sfinURL)
            _ = Self.assign(existing, \.url, source.url)
            return existing
        }
        let record = InstitutionRecord(
            key: source.key, name: name, domain: source.domain, sfinURL: source.sfinURL, url: source.url
        )
        modelContext.insert(record)
        cache[source.key] = record
        return record
    }

    private func updateAccount(
        _ account: AccountRecord, from source: SFAccount, institution: InstitutionRecord?, syncedAt: Date
    ) {
        // The provider's name is always recorded; the display name only follows it until the user renames the account.
        if !source.name.isEmpty {
            _ = Self.assign(account, \.providerName, source.name)
            if !account.nameIsUserSet { _ = Self.assign(account, \.name, source.name) }
        }
        _ = Self.assign(account, \.currencyCode, Self.currencyCode(source.currency))
        _ = Self.assign(account, \.balance, Self.balance(source.balance, for: account))
        _ = Self.assign(account, \.availableBalance, source.availableBalance)
        _ = Self.assign(account, \.balanceDate, source.balanceDate ?? syncedAt)
        _ = Self.assign(account, \.connectionID, source.connectionID)
        _ = Self.assign(account, \.lastSeenAt, syncedAt)
        if !account.typeIsUserSet {
            // Infer from the provider's name, so a custom display name can't change the guess.
            let inferred = AccountTypeInference.infer(name: account.providerName.isEmpty ? account.name : account.providerName)
            _ = Self.assign(account, \.typeRaw, inferred.rawValue)
        }
        if let institution, account.institution !== institution {
            account.institution = institution
        }
        if account.providerAccountId.isEmpty { account.providerAccountId = source.id }
    }

    private func applyTransactions(
        _ source: SFAccount, to account: AccountRecord, rules: [CategorizationRule],
        syncedAt: Date, fetchStart: Date, prune: Bool, summary: inout SyncSummary
    ) throws {
        let accountID = source.id
        var existing: [String: TransactionRecord] = [:]
        let descriptor = FetchDescriptor<TransactionRecord>(
            predicate: #Predicate { $0.accountSimplefinId == accountID }
        )
        for record in try modelContext.fetch(descriptor) {
            existing[record.uniqueKey] = record
        }

        var seen = Set<String>()
        let deleted = try deletedTransactionKeys(accountKey: accountID)
        let currency = Self.currencyCode(source.currency)
        for incoming in source.transactions {
            let key = TransactionKey.make(accountID: accountID, transactionID: incoming.id)
            seen.insert(key)
            guard !deleted.contains(key) else { continue }
            let merchant = MerchantNameCleaner.clean(incoming.description)

            if let record = existing[key] {
                var changed = false
                changed = Self.assign(record, \.amount, incoming.amount) || changed
                changed = Self.assign(record, \.isPending, incoming.pending) || changed
                changed = Self.assign(record, \.originalDescription, incoming.description) || changed
                changed = Self.assign(record, \.postedDate, incoming.posted ?? incoming.transactedAt ?? record.postedDate) || changed
                changed = Self.assign(record, \.transactedAt, incoming.transactedAt ?? record.transactedAt) || changed
                if !record.merchantIsUserSet {
                    changed = Self.assign(record, \.merchant, merchant) || changed
                }
                // A rule only fills a transaction with no tags that the user has not locked.
                if !record.categoryIsUserSet,
                    let matched = RuleEngine.firstMatch(merchant: merchant, description: incoming.description, accountID: accountID, rules: rules),
                    !matched.categoryIDs.isEmpty,
                    try assignments(forKey: key).isEmpty
                {
                    try replaceAssignments(forKey: key, with: matched.tagIDs, source: .rule, rule: matched)
                    changed = true
                }
                if changed { summary.updatedTransactions += 1 }
            } else {
                let record = TransactionRecord(
                    uniqueKey: key,
                    simplefinId: incoming.id,
                    accountSimplefinId: accountID,
                    amount: incoming.amount,
                    currencyCode: currency,
                    postedDate: incoming.posted ?? incoming.transactedAt ?? syncedAt,
                    transactedAt: incoming.transactedAt,
                    isPending: incoming.pending,
                    originalDescription: incoming.description,
                    merchant: merchant,
                    categoryID: nil,
                    kind: incoming.amount > 0 ? .income : .regular,
                    firstSeenAt: syncedAt
                )
                modelContext.insert(record)
                record.account = account
                if let matched = RuleEngine.firstMatch(merchant: merchant, description: incoming.description, accountID: accountID, rules: rules) {
                    if let kind = matched.kind { record.setKind(kind, rule: matched) }
                    if !matched.categoryIDs.isEmpty {
                        try replaceAssignments(forKey: key, with: matched.tagIDs, source: .rule, rule: matched)
                    }
                }
                existing[key] = record
                summary.insertedTransactions += 1
            }
        }

        if prune {
            for (key, record) in existing where record.isPending && !seen.contains(key) && record.postedDate >= fetchStart {
                try deleteAssignments(forKey: key)
                modelContext.delete(record)
                summary.prunedPending += 1
            }
        }
    }

    /// Writes only if different, and reports whether it did ("skip unchanged records").
    static func assign<Model: AnyObject, Value: Equatable>(
        _ object: Model, _ keyPath: ReferenceWritableKeyPath<Model, Value>, _ value: Value
    ) -> Bool {
        guard object[keyPath: keyPath] != value else { return false }
        object[keyPath: keyPath] = value
        return true
    }

    /// 3-letter ISO codes are kept; anything else (the protocol allows custom-currency URLs) falls back to USD.
    private static func currencyCode(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        return trimmed.count == 3 && trimmed.allSatisfy(\.isLetter) ? trimmed.uppercased() : "USD"
    }

    // MARK: Reads

    /// Only `owned` accounts (hidden ones included; `FinanceStore` keeps them out of net worth). A superseded or undecided duplicate (same real account via the other provider) is
    /// hidden here, so every list and the net-worth total count each account once.
    func accounts() throws -> [Account] {
        try modelContext.fetch(FetchDescriptor<AccountRecord>(sortBy: [SortDescriptor(\.name)]))
            .filter { $0.ownership.isVisible }
            .map { $0.toDomain() }
    }

    /// App keys of the accounts that count toward net worth: owned and not hidden.
    func countedAccountKeys() throws -> Set<String> {
        Set(try modelContext.fetch(FetchDescriptor<AccountRecord>())
            .filter { $0.ownership.isVisible && !$0.isHidden }
            .map(\.simplefinId))
    }

    /// Owned accounts including hidden ones. FinanceStore retains their history but excludes it from displayed transactions.
    func visibleAccountKeys() throws -> Set<String> {
        Set(try modelContext.fetch(FetchDescriptor<AccountRecord>())
            .filter { $0.ownership.isVisible }
            .map(\.simplefinId))
    }

    func transactions(accountID: AccountID?) throws -> [Transaction] {
        var descriptor = FetchDescriptor<TransactionRecord>(sortBy: [SortDescriptor(\.postedDate, order: .reverse)])
        if let accountID {
            let id = accountID.rawValue
            descriptor.predicate = #Predicate<TransactionRecord> { $0.accountSimplefinId == id }
        }
        let visible = try visibleAccountKeys()
        let tags = try tagMap()
        return try modelContext.fetch(descriptor)
            .filter { visible.contains($0.accountSimplefinId) }
            .map { $0.toDomain(tags: tags[$0.uniqueKey] ?? []) }
    }

    func categories() throws -> [Category] {
        try modelContext.fetch(FetchDescriptor<CategoryRecord>(sortBy: [SortDescriptor(\.sortOrder)]))
            .map { $0.toDomain() }
    }

    func netWorthHistory() throws -> [BalancePoint] {
        let snapshots = try modelContext.fetch(
            FetchDescriptor<BalanceSnapshotRecord>(sortBy: [SortDescriptor(\.timestamp)])
        )
        // Hidden accounts leave the net-worth history too (they are not in the total either).
        let visible = try countedAccountKeys()
        let entries = snapshots.filter { visible.contains($0.accountSimplefinId) }.map {
            SnapshotSeries.Entry(accountID: $0.accountSimplefinId, timestamp: $0.timestamp, balance: $0.balance)
        }
        return SnapshotSeries.netWorth(from: entries)
    }

    func snapshotCount() throws -> Int {
        try modelContext.fetchCount(FetchDescriptor<BalanceSnapshotRecord>())
    }

    // MARK: Categories and rules (local only; never from SimpleFIN)

    /// Seeds the default categories once, when there are none. (The demo categories double as the defaults.)
    func seedCategoriesIfNeeded() throws {
        guard try modelContext.fetchCount(FetchDescriptor<CategoryRecord>()) == 0 else { return }
        // No groups for a real store: the user's tags are not put into groups they did not choose.
        for (index, category) in MockData.defaultCategories.enumerated() {
            modelContext.insert(
                CategoryRecord(
                    id: category.id.rawValue, name: category.name, color: category.color,
                    emoji: category.emoji, sortOrder: index
                )
            )
        }
        try modelContext.save()
    }

    func rules() throws -> [CategorizationRule] { try fetchRules() }

    func addRule(name: String, pattern: String, match: CategorizationRule.Match, categoryID: String, at date: Date) throws {
        try saveRule(CategorizationRule(pattern: pattern, match: match, categoryID: categoryID, name: name, createdAt: date), applyToExisting: false)
    }

    private func fetchRules() throws -> [CategorizationRule] {
        RuleEngine.ordered(try modelContext.fetch(FetchDescriptor<RuleRecord>()).map { $0.toRule() })
    }

    // MARK: Sync state

    func syncState() throws -> SyncStateSnapshot {
        guard let record = try modelContext.fetch(FetchDescriptor<SyncStateRecord>()).first else {
            return SyncStateSnapshot()
        }
        return SyncStateSnapshot(
            lastSuccess: record.lastSuccess, lastAttempt: record.lastAttempt,
            lastError: record.lastError, warnings: record.warnings
        )
    }

    func recordSyncSuccess(at date: Date, warnings: [String]) throws {
        let record = try syncStateRecord()
        record.lastSuccess = date
        record.lastAttempt = date
        record.lastError = nil
        record.warnings = warnings
        try modelContext.save()
    }

    func recordSyncFailure(at date: Date, message: String) throws {
        let record = try syncStateRecord()
        record.lastAttempt = date
        record.lastError = message
        try modelContext.save()
    }

    private func syncStateRecord() throws -> SyncStateRecord {
        if let record = try modelContext.fetch(FetchDescriptor<SyncStateRecord>()).first { return record }
        let record = SyncStateRecord()
        modelContext.insert(record)
        return record
    }

    // MARK: Erase

    func hasSimpleFINData() throws -> Bool {
        try modelContext.fetchCount(FetchDescriptor<AccountRecord>(predicate: #Predicate { $0.providerRaw == "simplefin" })) > 0
    }

    /// Remove only SimpleFIN imports, including hidden duplicates and local transaction metadata.
    /// Tags, groups, rules, budgets, merchant memory and other providers' data/connections remain.
    func removeSimpleFINData() throws {
        simpleFINSyncSessionID = UUID()
        do {
            try removeTransactionDeletions(provider: .simpleFIN)
            let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
            let removed = all.filter { $0.provider == .simpleFIN }
            let keys = Set(removed.map(\.simplefinId))
            let institutionKeys = Set(removed.compactMap { $0.institution?.key })
            let remainingInstitutionKeys = Set(all.filter { $0.provider != .simpleFIN }.compactMap { $0.institution?.key })
            let transactions = try modelContext.fetch(FetchDescriptor<TransactionRecord>()).filter { keys.contains($0.accountSimplefinId) }
            let transactionKeys = Set(transactions.map(\.uniqueKey))
            for record in try modelContext.fetch(FetchDescriptor<TransactionTagRecord>()) where transactionKeys.contains(record.transactionKey) {
                modelContext.delete(record)
            }
            for record in try modelContext.fetch(FetchDescriptor<SplitwiseLinkRecord>()) where transactionKeys.contains(record.transactionKey) {
                modelContext.delete(record)
            }
            for record in transactions { modelContext.delete(record) }
            for record in try modelContext.fetch(FetchDescriptor<BalanceSnapshotRecord>()) where keys.contains(record.accountSimplefinId) {
                modelContext.delete(record)
            }
            for removedAccount in removed {
                let replacements = all.filter { $0.provider != .simpleFIN && $0.matchedAccountKey == removedAccount.simplefinId }
                    .sorted { $0.simplefinId < $1.simplefinId }
                let existingOwner = replacements.first { $0.ownership == .owned }
                guard let survivor = existingOwner ?? replacements.first(where: { $0.provider == .plaid }) ?? replacements.first else { continue }
                survivor.ownership = .owned
                survivor.matchedAccountKey = nil
                for other in replacements where other !== survivor {
                    // If Wallet and Plaid both waited on SimpleFIN, retain one visible source and use the
                    // existing Wallet source chooser to resolve the remaining pair without double-counting.
                    other.ownership = existingOwner == nil && other.provider == .financeKit ? .undecided : .superseded
                    other.matchedAccountKey = survivor.simplefinId
                }
            }
            for record in removed { modelContext.delete(record) }
            for record in try modelContext.fetch(FetchDescriptor<InstitutionRecord>())
                where institutionKeys.contains(record.key) && !remainingInstitutionKeys.contains(record.key) {
                modelContext.delete(record)
            }
            for record in try modelContext.fetch(FetchDescriptor<SyncStateRecord>()) { modelContext.delete(record) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    /// Deletes imports from all providers (institutions, accounts, snapshots, transactions and their tag
    /// assignments) and the sync state. Tags, groups, rules, budgets and merchant memory are the user's own and stay.
    func eraseSyncedData() throws {
        simpleFINSyncSessionID = UUID()
        for record in try modelContext.fetch(FetchDescriptor<TransactionDeletionRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<TransactionRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<TransactionTagRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<SplitwiseLinkRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<BalanceSnapshotRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<InstitutionRecord>()) { modelContext.delete(record) }
        for record in try modelContext.fetch(FetchDescriptor<SyncStateRecord>()) { modelContext.delete(record) }
        try eraseSyncedPlaidData()
        try resetWalletSyncState()
        try modelContext.save()
    }
}
