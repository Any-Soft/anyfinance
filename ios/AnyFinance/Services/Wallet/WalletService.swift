import Foundation

actor WalletService: SyncService {
    private let client: any WalletClient
    private let dataStore: FinanceDataStore
    private let clock: @Sendable () -> Date
    private var isSyncing = false

    init(client: any WalletClient, dataStore: FinanceDataStore, clock: @escaping @Sendable () -> Date = { .now }) {
        self.client = client
        self.dataStore = dataStore
        self.clock = clock
    }

    func authorization() async throws -> WalletAuthorization { try await client.authorization() }

    /// Only a deliberate Connect tap can present Apple's consent UI.
    func connect() async throws {
        guard !isSyncing else { throw WalletError.busy }
        let authorization = try await client.requestAuthorization()
        guard authorization == .authorized else {
            throw authorization == .unavailable ? WalletError.unavailable : WalletError.denied
        }
        try await dataStore.connectWallet()
        _ = try await sync(trigger: .connect)
    }

    func disconnect() async throws { try await dataStore.disconnectWallet() }

    /// Permission is checked even when recent data allows a sync to be deferred.
    /// Losing authorization clears only Wallet imports, never data from another provider.
    func reconcileAuthorization() async throws -> WalletAuthorization {
        let authorization = try await client.authorization()
        let info = try await dataStore.walletConnection()
        if info.isConnected, authorization == .denied || authorization == .notDetermined {
            try await dataStore.disconnectWallet()
        }
        return authorization
    }

    func sync(trigger: SyncTrigger) async throws -> SyncResult {
        guard !isSyncing else { return .deferred(reason: "Wallet sync is already running") }
        isSyncing = true
        defer { isSyncing = false }
        let info = try await dataStore.walletConnection()
        guard info.isConnected else { return .notConnected }
        do {
            let authorization = try await reconcileAuthorization()
            guard authorization == .authorized else {
                if authorization == .unavailable { throw WalletError.unavailable }
                // Report a change so the app reloads after revoked data is purged.
                return .synced(clock())
            }
            let now = clock()
            // Wallet data is on-device: no provider request budget. Manual refresh always reads it.
            if trigger != .manual && trigger != .connect, let last = info.lastSuccess, now.timeIntervalSince(last) < 60 {
                return .deferred(reason: "up to date")
            }
            let accounts = try await client.accounts()
            let balances = try await client.balances()
            let tokens = try await dataStore.walletTokens()
            var changes: [UUID: WalletTransaction.Changes] = [:]
            for account in accounts {
                try Task.checkCancellation()
                changes[account.id] = try await client.transactions(accountID: account.id, token: tokens[account.id])
            }
            try Task.checkCancellation()
            guard try await reconcileAuthorization() == .authorized else { return .synced(clock()) }
            // Account permissions may change while history is being read. Restrict the commit to those still shared.
            let stillShared = Set(try await client.accounts().map(\.id))
            let committed = try await dataStore.applyWalletSync(
                accounts: accounts.filter { stillShared.contains($0.id) }, balances: balances,
                changes: changes, sessionID: info.sessionID, at: now
            )
            return committed ? .synced(now) : .notConnected
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let safe = error as? WalletError ?? .syncFailed
            try? await dataStore.recordWalletFailure(safe.localizedDescription, sessionID: info.sessionID)
            throw safe
        }
    }

    func status() async -> SyncStatusSnapshot {
        guard let info = try? await dataStore.walletConnection() else { return .init() }
        var status = SyncStatusSnapshot()
        status.isConnected = info.isConnected
        status.lastSuccess = info.lastSuccess
        status.lastError = info.lastError
        return status
    }
}
