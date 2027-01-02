import Foundation
import SwiftData

/// Everything a finished `/transactions/sync` loop produced. Applied in ONE save together with the cursor.
struct PlaidSyncPayload: Sendable {
    var added: [PlaidTransactionDTO] = []
    var modified: [PlaidTransactionDTO] = []
    var removedIDs: [String] = []
    var accounts: [PlaidAccountDTO] = []
    /// The cursor after the last page. Empty = don't touch the stored cursor.
    var finalCursor: String = ""
}

struct PlaidApplySummary: Equatable, Sendable {
    var added = 0
    var modified = 0
    var removed = 0
    var migratedPending = 0
}

enum PlaidStoreError: Error, Equatable, Sendable {
    case itemNotFound
}

extension FinanceDataStore {
    // MARK: Migration

    /// Light, idempotent backfills for rows written by earlier milestones; run at launch. Milestone 2: provider ids.
    /// Milestone 4: account `providerName`, the single `categoryID` -> tag join rows, and type re-inference for
    /// accounts the user has not typed.
    func backfillProviderFields() throws {
        var changed = false
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) where record.providerAccountId.isEmpty {
            record.providerAccountId = record.simplefinId
            changed = true
        }
        if changed { try modelContext.save() }
        try backfillAccountFields()
        try backfillTagAssignments()
        try reinferAccountTypes()
    }

    // MARK: Items

    private func itemRecord(_ itemID: String) throws -> PlaidItemRecord? {
        try modelContext.fetch(FetchDescriptor<PlaidItemRecord>()).first { $0.itemID == itemID }
    }

    @discardableResult
    func upsertPlaidItem(
        itemID: String, institutionID: String?, institutionName: String, environment: PlaidEnvironment,
        products: [String], at date: Date
    ) throws -> PlaidItemInfo {
        let record: PlaidItemRecord
        if let existing = try itemRecord(itemID) {
            record = existing
            record.institutionName = institutionName
            record.institutionID = institutionID
        } else {
            record = PlaidItemRecord(
                itemID: itemID, institutionID: institutionID, institutionName: institutionName,
                environment: environment, products: products, createdAt: date
            )
            modelContext.insert(record)
        }
        try modelContext.save()
        return record.toInfo(accountCount: 0)
    }

    func plaidItems() throws -> [PlaidItemInfo] {
        let accounts = try modelContext.fetch(FetchDescriptor<AccountRecord>()).filter { $0.provider == .plaid }
        let counts = Dictionary(grouping: accounts, by: { $0.plaidItemID ?? "" }).mapValues(\.count)
        return try modelContext.fetch(FetchDescriptor<PlaidItemRecord>(sortBy: [SortDescriptor(\.createdAt)]))
            .map { $0.toInfo(accountCount: counts[$0.itemID] ?? 0) }
    }

    func plaidCursor(itemID: String) throws -> String? { try itemRecord(itemID)?.cursor }

    func setPlaidItemError(itemID: String, code: String?) throws {
        guard let item = try itemRecord(itemID) else { return }
        item.errorCode = code
        try modelContext.save()
    }

    func setPlaidItemWarning(itemID: String, warning: String?) throws {
        guard let item = try itemRecord(itemID) else { return }
        item.warning = warning
        try modelContext.save()
    }

    func markPlaidItemSynced(itemID: String, at date: Date) throws {
        guard let item = try itemRecord(itemID) else { return }
        item.lastSyncAt = date
        try modelContext.save()
    }

    /// Plaid disconnect removes the Item row; synced accounts and transactions stay until erased.
    func removePlaidItem(itemID: String) throws {
        if let item = try itemRecord(itemID) { modelContext.delete(item) }
        try modelContext.save()
    }

    // MARK: Accounts

    private func plaidAccounts() throws -> [String: AccountRecord] {
        var result: [String: AccountRecord] = [:]
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>()) where record.provider == .plaid {
            result[record.providerAccountId] = record
        }
        return result
    }

    private func plaidInstitution(for item: PlaidItemRecord) throws -> InstitutionRecord {
        let key = "plaid:\(item.institutionID ?? item.itemID)"
        if let existing = try modelContext.fetch(FetchDescriptor<InstitutionRecord>()).first(where: { $0.key == key }) {
            existing.name = item.institutionName
            return existing
        }
        let record = InstitutionRecord(key: key, name: item.institutionName, domain: nil, sfinURL: nil, url: nil)
        modelContext.insert(record)
        return record
    }

    /// Upserts accounts (no save). New accounts that look like an existing SimpleFIN account become `undecided`
    /// (hidden, not counted) until the user picks an owner.
    private func upsertPlaidAccounts(
        _ dtos: [PlaidAccountDTO], item: PlaidItemRecord, at date: Date, snapshot: Bool
    ) throws {
        var records = try plaidAccounts()
        let institution = try plaidInstitution(for: item)
        let simpleFIN: [AccountRecord] = try modelContext.fetch(FetchDescriptor<AccountRecord>())
            .filter { $0.provider == .simpleFIN && $0.ownership == .owned }

        for dto in dtos {
            let key = PlaidAccountMapping.key(accountID: dto.accountId)
            let mappedType = PlaidAccountMapping.type(plaidType: dto.type, subtype: dto.subtype)
            // The EFFECTIVE type signs the balance: a type the user set wins over Plaid's mapping.
            let type: AccountType = records[dto.accountId].flatMap { $0.typeIsUserSet ? $0.type : nil } ?? mappedType
            let current = dto.balances?.current?.value ?? 0
            let balance = PlaidAccountMapping.signedBalance(current: current, type: type)
            let available: Decimal? = type == .creditCard ? nil : dto.balances?.available?.value
            let name = (dto.name ?? dto.officialName).flatMap { $0.isEmpty ? nil : $0 } ?? "Account"
            let mask = PlaidAccountMapping.normalizedMask(dto.mask)
            let currency = PlaidAccountMapping.currency(dto.balances?.isoCurrencyCode)

            let record: AccountRecord
            if let existing = records[dto.accountId] {
                record = existing
                _ = Self.assign(record, \.providerName, name)
                if !record.nameIsUserSet { _ = Self.assign(record, \.name, name) }
                _ = Self.assign(record, \.balance, balance)
                _ = Self.assign(record, \.availableBalance, available)
                _ = Self.assign(record, \.currencyCode, currency)
                _ = Self.assign(record, \.balanceDate, date)
                _ = Self.assign(record, \.lastSeenAt, date)
                _ = Self.assign(record, \.mask, mask ?? record.mask)
                if !record.typeIsUserSet { _ = Self.assign(record, \.typeRaw, mappedType.rawValue) }
            } else {
                record = AccountRecord(
                    simplefinId: key, name: name, currencyCode: currency, type: type, balance: balance,
                    availableBalance: available, balanceDate: date, connectionID: nil, lastSeenAt: date
                )
                record.provider = .plaid
                record.providerAccountId = dto.accountId
                record.plaidItemID = item.itemID
                record.mask = mask
                record.institution = institution
                modelContext.insert(record)
                records[dto.accountId] = record

                let candidate = AccountMatchCandidate(
                    key: key, name: name, mask: mask, institutionName: item.institutionName
                )
                let existing = simpleFIN.map {
                    AccountMatchCandidate(
                        key: $0.simplefinId, name: $0.name, mask: $0.mask, institutionName: $0.institution?.name
                    )
                }
                if let match = AccountMatcher.candidates(for: candidate, among: existing).first {
                    record.ownership = .undecided
                    record.matchedAccountKey = match.key
                }
            }
            if let limit = dto.balances?.limit?.value { _ = Self.assign(record, \.creditLimit, limit) }

            if snapshot {
                let snap = BalanceSnapshotRecord(
                    accountSimplefinId: key, timestamp: date, balance: balance, availableBalance: available
                )
                modelContext.insert(snap)
                snap.account = record
            }
        }
    }

    /// `/accounts/balance/get`: updates balances and writes one snapshot per account.
    func applyPlaidBalances(itemID: String, accounts: [PlaidAccountDTO], at date: Date) throws {
        guard let item = try itemRecord(itemID) else { throw PlaidStoreError.itemNotFound }
        try upsertPlaidAccounts(accounts, item: item, at: date, snapshot: true)
        try modelContext.save()
    }

    /// Fallback when balances couldn't be fetched: snapshot what the sync response already stored.
    func snapshotPlaidAccounts(itemID: String, at date: Date) throws {
        for record in try modelContext.fetch(FetchDescriptor<AccountRecord>())
        where record.provider == .plaid && record.plaidItemID == itemID {
            let snap = BalanceSnapshotRecord(
                accountSimplefinId: record.simplefinId, timestamp: date, balance: record.balance,
                availableBalance: record.availableBalance
            )
            modelContext.insert(snap)
            snap.account = record
        }
        try modelContext.save()
    }

    // MARK: Transactions

    /// Applies a completed sync loop. Order follows Plaid: added, modified, then removed, so a posted transaction
    /// can inherit the user's edits from the pending one it replaces BEFORE that pending id is deleted. The new
    /// cursor is saved in the same `save()`: a failure leaves both untouched.
    func applyPlaidSync(itemID: String, payload: PlaidSyncPayload, syncedAt: Date) throws -> PlaidApplySummary {
        var saved = false
        defer { if !saved { modelContext.rollback() } }
        guard let item = try itemRecord(itemID) else { throw PlaidStoreError.itemNotFound }
        var summary = PlaidApplySummary()
        let rules = try rulesForPlaid()
        var deleted = try deletedTransactionKeys()

        try upsertPlaidAccounts(payload.accounts, item: item, at: syncedAt, snapshot: false)
        var accounts = try plaidAccounts()

        let plaidRaw = AccountProvider.plaid.rawValue
        var existing: [String: TransactionRecord] = [:]
        let descriptor = FetchDescriptor<TransactionRecord>(predicate: #Predicate { $0.providerRaw == plaidRaw })
        for record in try modelContext.fetch(descriptor) { existing[record.uniqueKey] = record }

        func account(for id: String) -> AccountRecord {
            if let found = accounts[id] { return found }
            // A transaction for an account we haven't seen: keep it rather than lose it. Balances fill in later.
            let placeholder = AccountRecord(
                simplefinId: PlaidAccountMapping.key(accountID: id), name: "Account", currencyCode: "USD",
                type: .other, balance: 0, availableBalance: nil, balanceDate: syncedAt, connectionID: nil,
                lastSeenAt: syncedAt
            )
            placeholder.provider = .plaid
            placeholder.providerAccountId = id
            placeholder.plaidItemID = itemID
            modelContext.insert(placeholder)
            accounts[id] = placeholder
            return placeholder
        }

        func upsert(_ dto: PlaidTransactionDTO, isAdded: Bool) throws {
            let owner = account(for: dto.accountId)
            let accountKey = owner.simplefinId
            let key = TransactionKey.make(accountID: accountKey, transactionID: dto.transactionId)
            let pendingKey = dto.pendingTransactionId.map { TransactionKey.make(accountID: accountKey, transactionID: $0) }
            if deleted.contains(key) || pendingKey.map({ deleted.contains($0) }) == true {
                // Plaid replaces pending IDs on posting. Carry the deletion forward, even after bank removal events.
                let keys = Set([key] + (pendingKey.map { [$0] } ?? []))
                for suppressedKey in keys {
                    if deleted.insert(suppressedKey).inserted {
                        modelContext.insert(TransactionDeletionRecord(uniqueKey: suppressedKey, accountKey: accountKey, providerRaw: plaidRaw))
                    }
                    if let record = existing.removeValue(forKey: suppressedKey) {
                        try removeLocalTransaction(record)
                        summary.removed += 1
                    }
                }
                return
            }
            let amount = -dto.amount.value                       // Plaid positive = out; ours positive = in
            let posted = PlaidDate.parse(dto.date) ?? syncedAt
            let authorized = PlaidDate.parse(dto.authorizedDate)
            let description = dto.name ?? dto.merchantName ?? ""
            let merchant = MerchantNameCleaner.clean(dto.merchantName ?? dto.name ?? "")
            let primary = dto.personalFinanceCategory?.primary
            let detailed = dto.personalFinanceCategory?.detailed
            let mapped = PlaidCategoryMapper.categoryID(primary: primary, detailed: detailed)
            let matched = RuleEngine.firstMatch(merchant: merchant, description: description, accountID: accountKey, rules: rules)
            // A type-only rule leaves provider tags and tag provenance intact.
            let tagRule = matched.flatMap { $0.categoryIDs.isEmpty ? nil : $0 }
            let kind = PlaidCategoryMapper.kind(primary: primary, amount: amount)

            if let record = existing[key] {
                _ = Self.assign(record, \.amount, amount)
                _ = Self.assign(record, \.isPending, dto.pending ?? false)
                _ = Self.assign(record, \.originalDescription, description)
                _ = Self.assign(record, \.postedDate, posted)
                _ = Self.assign(record, \.transactedAt, authorized ?? record.transactedAt)
                if !record.hasLocalKind { _ = Self.assign(record, \.kindRaw, kind.rawValue) }
                _ = Self.assign(record, \.plaidCategoryPrimary, primary)
                _ = Self.assign(record, \.plaidCategoryDetailed, detailed)
                if let pid = dto.pendingTransactionId { _ = Self.assign(record, \.plaidPendingTransactionId, pid) }
                if !record.merchantIsUserSet { _ = Self.assign(record, \.merchant, merchant) }
                // Only a tag rule can replace a suggestion or an earlier rule's tags.
                let next = tagRule?.tagIDs ?? mapped.map { [CategoryID($0)] } ?? []
                if !record.categoryIsUserSet, !next.isEmpty {
                    let current = try assignments(forKey: key)
                    let source: CategorySource = tagRule != nil ? .rule : .provider
                    let canReplace = current.allSatisfy {
                        $0.source == .provider || (tagRule != nil && ($0.source == .suggestion || $0.source == .rule))
                    }
                    if canReplace {
                        try replaceAssignments(forKey: key, with: next, source: source, rule: tagRule)
                    }
                }
                _ = isAdded; summary.modified += 1
                return
            }

            let record = TransactionRecord(
                uniqueKey: key, simplefinId: dto.transactionId, accountSimplefinId: accountKey, amount: amount,
                currencyCode: PlaidAccountMapping.currency(dto.isoCurrencyCode), postedDate: posted,
                transactedAt: authorized, isPending: dto.pending ?? false, originalDescription: description,
                merchant: merchant, categoryID: nil, kind: kind, firstSeenAt: syncedAt
            )
            record.providerRaw = plaidRaw
            record.plaidPendingTransactionId = dto.pendingTransactionId
            record.plaidCategoryPrimary = primary
            record.plaidCategoryDetailed = detailed
            modelContext.insert(record)
            record.account = owner
            if let matched, let kind = matched.kind { record.setKind(kind, rule: matched) }
            // Pending -> posted under a new id: inherit the user's edits, then drop the pending row.
            var keepTags = false
            if let oldKey = pendingKey, let old = existing[oldKey] {
                if old.merchantIsUserSet { record.merchant = old.merchant; record.merchantIsUserSet = true }
                if old.hasLocalKind {
                    record.kindRaw = old.kindRaw
                    record.kindIsUserSet = old.kindIsUserSet
                    record.kindRuleID = old.kindRuleID
                    record.kindRuleTitle = old.kindRuleTitle
                }
                // Move the original assignments so a type-only rule cannot erase earlier tag attribution.
                let oldRows = try assignments(forKey: oldKey)
                record.categoryIsUserSet = old.categoryIsUserSet
                keepTags = old.categoryIsUserSet || oldRows.contains {
                    $0.source == .manual || $0.source == .memory ||
                    (tagRule == nil && ($0.source == .suggestion || $0.source == .rule))
                }
                for row in oldRows {
                    if keepTags {
                        row.transactionKey = key
                        row.assignmentKey = TransactionTagRecord.key(transactionKey: key, tagID: row.tagID)
                    } else {
                        modelContext.delete(row)
                    }
                }
                record.aiTaggingPending = old.aiTaggingPending
                record.notes = old.notes
                record.dateOverride = old.dateOverride
                try moveSplitwiseLink(fromKey: oldKey, toKey: key)
                modelContext.delete(old)
                existing[oldKey] = nil
                summary.migratedPending += 1
            }
            let initialTags = tagRule?.tagIDs ?? mapped.map { [CategoryID($0)] } ?? []
            if !keepTags && !initialTags.isEmpty {
                try replaceAssignments(forKey: key, with: initialTags, source: tagRule != nil ? .rule : .provider, rule: tagRule)
            }
            existing[key] = record
            summary.added += 1
        }

        for dto in payload.added { try upsert(dto, isAdded: true) }
        for dto in payload.modified { try upsert(dto, isAdded: false) }

        if !payload.removedIDs.isEmpty {
            let gone = Set(payload.removedIDs)
            for (key, record) in existing where gone.contains(record.simplefinId) {
                try deleteAssignments(forKey: key)
                modelContext.delete(record)
                existing[key] = nil
                summary.removed += 1
            }
        }

        if !payload.finalCursor.isEmpty { item.cursor = payload.finalCursor }
        item.lastSyncAt = syncedAt
        item.errorCode = nil
        try modelContext.save()
        saved = true
        return summary
    }

    private func rulesForPlaid() throws -> [CategorizationRule] { try rules() }

    // MARK: Provider conflicts

    func pendingProviderConflicts() throws -> [ProviderConflict] {
        let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
        let byKey = Dictionary(uniqueKeysWithValues: all.map { ($0.simplefinId, $0) })
        return all.filter { $0.ownership == .undecided && $0.provider == .plaid }.compactMap { plaid in
            guard let key = plaid.matchedAccountKey, let sf = byKey[key] else { return nil }
            return ProviderConflict(
                plaidAccountKey: plaid.simplefinId, plaidName: plaid.name, plaidMask: plaid.mask,
                plaidInstitution: plaid.institution?.name, simpleFINAccountKey: sf.simplefinId,
                simpleFINName: sf.name, simpleFINInstitution: sf.institution?.name
            )
        }
    }

    /// Records the user's choice. The loser stays as a hidden `superseded` row, so later syncs of either
    /// provider find it (by key) instead of creating it again, and it never counts toward net worth.
    func resolveProviderConflict(plaidAccountKey: String, owner: AccountProvider) throws {
        let all = try modelContext.fetch(FetchDescriptor<AccountRecord>())
        guard
            let plaid = all.first(where: { $0.simplefinId == plaidAccountKey }),
            let otherKey = plaid.matchedAccountKey,
            let other = all.first(where: { $0.simplefinId == otherKey })
        else { return }
        let winner = owner == .plaid ? plaid : other
        let loser = owner == .plaid ? other : plaid
        winner.ownership = .owned
        winner.matchedAccountKey = loser.simplefinId
        loser.ownership = .superseded
        loser.matchedAccountKey = winner.simplefinId
        try modelContext.save()
    }

    // MARK: Reads

    /// All raw (hidden included) transactions for one account key. For tests and diagnostics.
    func rawTransactionRecords(accountKey: String) throws -> [Transaction] {
        let tags = try tagMap()
        return try modelContext.fetch(FetchDescriptor<TransactionRecord>())
            .filter { $0.accountSimplefinId == accountKey }
            .map { $0.toDomain(tags: tags[$0.uniqueKey] ?? []) }
    }

    /// Test/diagnostic: raw Plaid category values kept on a record.
    func plaidCategoryValues(accountKey: String, transactionID: String) throws -> (primary: String?, detailed: String?)? {
        let key = TransactionKey.make(accountID: accountKey, transactionID: transactionID)
        guard let record = try modelContext.fetch(FetchDescriptor<TransactionRecord>()).first(where: { $0.uniqueKey == key })
        else { return nil }
        return (record.plaidCategoryPrimary, record.plaidCategoryDetailed)
    }

    /// Test/diagnostic: user-edit helpers (the UI has no merchant/category editor yet).
    func setUserEdits(accountKey: String, transactionID: String, merchant: String?, categoryID: String?) throws {
        let key = TransactionKey.make(accountID: accountKey, transactionID: transactionID)
        guard let record = try modelContext.fetch(FetchDescriptor<TransactionRecord>()).first(where: { $0.uniqueKey == key })
        else { return }
        if let merchant { record.merchant = merchant; record.merchantIsUserSet = true }
        if let categoryID {
            try replaceAssignments(forKey: key, with: [CategoryID(categoryID)], source: .manual)
            record.categoryIsUserSet = true
        }
        try modelContext.save()
    }

    // MARK: Erase

    /// Deletes synced Plaid data. Items stay (their tokens are in the Keychain) but their cursors reset, so the
    /// next sync re-downloads history instead of returning nothing.
    func eraseSyncedPlaidData() throws {
        for item in try modelContext.fetch(FetchDescriptor<PlaidItemRecord>()) {
            item.cursor = nil
            item.lastSyncAt = nil
        }
    }
}
