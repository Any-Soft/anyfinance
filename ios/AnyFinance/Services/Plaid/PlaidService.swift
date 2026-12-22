import Foundation

/// What Link hands back on success. Only what we need; the public token is redacted and exchanged immediately.
struct PlaidLinkSuccess: Sendable {
    var publicToken: PlaidSecret
    var institutionID: String?
    var institutionName: String?
}

/// Link, exchange, disconnect and sync for Plaid Items. Everything on-device: credentials and access tokens come
/// from `PlaidSecretStore` (Keychain), HTTP goes through `HTTPPerforming`, data lands in `FinanceDataStore`.
/// Never logs a token, secret, URL, header or body.
actor PlaidService: SyncService {
    /// Soft cap on `/transactions/sync` restarts after `TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION`.
    static let maxSyncAttempts = 3

    private let secrets: any PlaidSecretStore
    private let ledgerStorage: any PlaidTrialLedgerStorage
    private let settings: any PlaidSettingsStore
    private let http: any HTTPPerforming
    private let dataStore: FinanceDataStore
    private let clock: @Sendable () -> Date

    init(
        secrets: any PlaidSecretStore, ledger: any PlaidTrialLedgerStorage, settings: any PlaidSettingsStore,
        http: any HTTPPerforming, dataStore: FinanceDataStore, clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.secrets = secrets
        self.ledgerStorage = ledger
        self.settings = settings
        self.http = http
        self.dataStore = dataStore
        self.clock = clock
    }

    // MARK: Client

    private func makeClient(_ environment: PlaidEnvironment) throws -> PlaidClient {
        guard let credentials = try? secrets.loadCredentials(for: environment), credentials.isComplete else {
            throw PlaidError.missingCredentials(environment)
        }
        return PlaidClient(http: http, environment: environment, credentials: credentials)
    }

    func trialLedger() -> PlaidTrialLedger { (try? ledgerStorage.load()) ?? PlaidTrialLedger() }

    /// Demo mode only.
    func seedLedger(productionItemIDs: [String]) {
        var ledger = PlaidTrialLedger()
        for id in productionItemIDs { ledger.recordProductionItem(id) }
        try? ledgerStorage.save(ledger)
    }

    // MARK: Link

    /// `/link/token/create`. New Item: `products: [transactions]` (blocked when the Trial is full). Update mode
    /// (`updateItemID`): the Item's existing access token, no products.
    func createLinkToken(environment: PlaidEnvironment, updateItemID: String? = nil) async throws -> PlaidSecret {
        let client = try makeClient(environment)
        let body: PlaidLinkTokenRequest
        if let updateItemID {
            guard let token = try? secrets.loadAccessToken(itemID: updateItemID) else { throw PlaidError.missingAccessToken }
            body = .update(userID: settings.clientUserID(), redirectURI: settings.redirectURI, accessToken: token)
        } else {
            if environment.countsAgainstTrial, trialLedger().isFull { throw PlaidError.trialLimitReached }
            body = .initial(userID: settings.clientUserID(), redirectURI: settings.redirectURI)
        }
        return try await client.createLinkToken(body).linkToken
    }

    /// `/item/public_token/exchange`, then Keychain, then the Item row. The Trial ledger is incremented only here,
    /// only after a SUCCESSFUL Production exchange, and never again decreased.
    func completeLink(_ success: PlaidLinkSuccess, environment: PlaidEnvironment) async throws -> PlaidItemInfo {
        let client = try makeClient(environment)
        let exchanged = try await client.exchangePublicToken(success.publicToken)
        if environment.countsAgainstTrial {
            var ledger = trialLedger()
            ledger.recordProductionItem(exchanged.itemId)
            try? ledgerStorage.save(ledger)
        }
        do {
            try secrets.saveAccessToken(exchanged.accessToken, itemID: exchanged.itemId)
        } catch {
            throw PlaidError.storageFailed
        }
        return try await dataStore.upsertPlaidItem(
            itemID: exchanged.itemId, institutionID: success.institutionID,
            institutionName: success.institutionName ?? "Bank", environment: environment,
            products: ["transactions"], at: clock()
        )
    }

    /// After update-mode Link succeeded. The access token is unchanged; just clear the error.
    func completeUpdate(itemID: String) async throws {
        try await dataStore.setPlaidItemError(itemID: itemID, code: nil)
    }

    // MARK: Disconnect

    /// `/item/remove`, then delete the Keychain token and the Item row. Does NOT touch the Trial ledger: Plaid does
    /// not free the slot. If Plaid can't be reached the token is kept so the user can retry.
    func disconnect(itemID: String) async throws {
        let items = try await dataStore.plaidItems()
        guard let item = items.first(where: { $0.itemID == itemID }) else { return }
        if let token = try? secrets.loadAccessToken(itemID: itemID) {
            let client = try makeClient(item.environment)
            do {
                try await client.removeItem(accessToken: token)
            } catch PlaidError.api(let error) where error.isItemAlreadyRemoved {
                // Already gone at Plaid: carry on locally.
            }
        }
        try? secrets.deleteAccessToken(itemID: itemID)
        try await dataStore.removePlaidItem(itemID: itemID)
    }

    // MARK: SyncService

    func sync(trigger: SyncTrigger) async throws -> SyncResult {
        let now = clock()
        let items = try await dataStore.plaidItems()
        guard !items.isEmpty else { return .notConnected }

        var synced = false
        var firstError: Error?
        var needsReconnect = false
        for item in items {
            if item.needsReconnect { needsReconnect = true; continue }
            if let last = item.lastSyncAt, now.timeIntervalSince(last) < trigger.minimumInterval { continue }
            do {
                try await syncItem(item, trigger: trigger, now: now)
                synced = true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if case PlaidError.api(let api) = error, api.isLoginRequired { needsReconnect = true }
                if firstError == nil { firstError = error }
            }
        }
        if synced { return .synced(now) }
        if let firstError, !needsReconnect { throw firstError }
        if needsReconnect { return .deferred(reason: "a bank needs you to sign in again (Settings, Reconnect)") }
        return .deferred(reason: "up to date")
    }

    func status() async -> SyncStatusSnapshot {
        let items = (try? await dataStore.plaidItems()) ?? []
        var snapshot = SyncStatusSnapshot()
        snapshot.isConnected = !items.isEmpty
        snapshot.lastSuccess = items.compactMap(\.lastSyncAt).max()
        if items.contains(where: \.needsReconnect) {
            snapshot.lastError = "A bank needs you to sign in again."
        }
        snapshot.warnings = items.compactMap(\.warning)
        return snapshot
    }

    // MARK: One Item

    func syncItem(_ item: PlaidItemInfo, trigger: SyncTrigger, now: Date) async throws {
        let client = try makeClient(item.environment)
        guard let token = try? secrets.loadAccessToken(itemID: item.itemID) else { throw PlaidError.missingAccessToken }
        do {
            try await runSync(client: client, token: token, item: item, trigger: trigger, now: now)
        } catch PlaidError.api(let error) where error.isLoginRequired {
            try? await dataStore.setPlaidItemError(itemID: item.itemID, code: error.errorCode)
            throw PlaidError.api(error)
        }
    }

    private func runSync(
        client: PlaidClient, token: PlaidSecret, item: PlaidItemInfo, trigger: SyncTrigger, now: Date
    ) async throws {
        let itemID = item.itemID

        // 1. Pull-to-refresh asks Plaid to re-extract first. A product problem (Capital One non-depository
        //    PRODUCTS_NOT_SUPPORTED, etc.) is soft: fall through to /transactions/sync.
        if trigger == .manual {
            do {
                try await client.refreshTransactions(accessToken: token)
            } catch PlaidError.api(let error) where error.isLoginRequired {
                throw PlaidError.api(error)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Soft: the cursor sync below still runs.
            }
        }

        // 2. Cursor sync. Pages accumulate in memory; nothing is saved until the whole loop succeeded.
        //    On TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION restart from the cursor this update STARTED at.
        let startCursor = try await dataStore.plaidCursor(itemID: itemID)
        var attempts = 0
        syncLoop: while true {
            attempts += 1
            do {
                var payload = PlaidSyncPayload()
                var accounts: [String: PlaidAccountDTO] = [:]
                var cursor = startCursor
                while true {
                    let page = try await client.syncTransactions(accessToken: token, cursor: cursor)
                    payload.added += page.added
                    payload.modified += page.modified
                    payload.removedIDs += page.removed.map(\.transactionId)
                    for account in page.accounts { accounts[account.accountId] = account }
                    cursor = page.nextCursor
                    payload.finalCursor = page.nextCursor
                    if !page.hasMore { break }
                }
                payload.accounts = Array(accounts.values)
                _ = try await dataStore.applyPlaidSync(itemID: itemID, payload: payload, syncedAt: now)
                break syncLoop
            } catch PlaidError.api(let error) where error.isMutationDuringPagination {
                if attempts >= Self.maxSyncAttempts { throw PlaidError.syncRetriesExhausted }
            }
        }

        // 3. Balances (every sync): fresh balances + a snapshot per account. Soft-fails to a snapshot of what the
        //    sync response stored.
        do {
            let balances = try await client.balances(accessToken: token)
            try await dataStore.applyPlaidBalances(itemID: itemID, accounts: balances.accounts, at: now)
        } catch PlaidError.api(let error) where error.isLoginRequired {
            throw PlaidError.api(error)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try? await dataStore.snapshotPlaidAccounts(itemID: itemID, at: now)
        }

        // Nothing optional is pulled any more, so there is no per-product warning to keep.
        try? await dataStore.setPlaidItemWarning(itemID: itemID, warning: nil)
    }
}

/// Runs SimpleFIN and Plaid for every sync trigger (launch, pull-to-refresh, background) and merges the outcome.
/// SimpleFIN's own daily-cap and minimum-interval guards still apply inside its service.
struct CompositeSyncService: SyncService {
    let simpleFIN: any SyncService
    let plaid: any SyncService
    var wallet: any SyncService = DeferredSyncService()

    func sync(trigger: SyncTrigger) async throws -> SyncResult {
        var firstError: Error?
        var results: [SyncResult] = []
        for service in [simpleFIN, plaid, wallet] {
            do {
                results.append(try await service.sync(trigger: trigger))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        for result in results { if case .synced = result { return result } }
        if let firstError { throw firstError }
        for result in results { if case .deferred = result { return result } }
        return .notConnected
    }

    func status() async -> SyncStatusSnapshot {
        var a = await simpleFIN.status()
        let b = await plaid.status()
        a.isConnected = a.isConnected || b.isConnected
        if let theirs = b.lastSuccess { a.lastSuccess = max(a.lastSuccess ?? theirs, theirs) }
        a.lastError = a.lastError ?? b.lastError
        a.warnings += b.warnings
        let c = await wallet.status()
        a.isConnected = a.isConnected || c.isConnected
        if let theirs = c.lastSuccess { a.lastSuccess = max(a.lastSuccess ?? theirs, theirs) }
        a.lastError = a.lastError ?? c.lastError
        a.warnings += c.warnings
        return a
    }
}
