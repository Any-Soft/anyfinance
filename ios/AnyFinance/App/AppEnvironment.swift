import SwiftData
import SwiftUI

/// Composition root. `live()` wires the real stack (SwiftData on disk, Keychain, URLSession, file-backed
/// rate limiter); `make(...)` takes every dependency so previews and tests can inject in-memory fakes.
@MainActor
struct AppEnvironment {
    let store: FinanceStore
    let sync: SyncController
    let connection: ConnectionController
    let claimer: any SimpleFINClaiming
    let syncService: any SyncService
    let dataStore: FinanceDataStore
    let plaid: PlaidController
    let linkPresenter: LinkKitPresenter
    let categorization: CategorizationController
    let splitwise: SplitwiseController
    let wallet: WalletController
    let savedFilters: SavedFilterStore
    /// Memory step plus a bounded, fail-soft AI step, for `BGAppRefreshTask`. Sendable, so the scene's background
    /// handler can capture it.
    let backgroundCategorization: @Sendable () async -> Void

    typealias PlaidStorage = PlaidSecretStore & PlaidTrialLedgerStorage

    static func make(
        container: ModelContainer,
        credentials: any SimpleFINCredentialStore,
        http: any HTTPPerforming,
        logStorage: any RequestLogStorage,
        clock: @escaping @Sendable () -> Date = { Date() },
        storageNotice: String? = nil,
        plaidStorage: any PlaidStorage = InMemoryPlaidSecretStore(),
        plaidSettings: any PlaidSettingsStore = InMemoryPlaidSettings(),
        linkPresenter: LinkKitPresenter = LinkKitPresenter(),
        plaidHTTP: (any HTTPPerforming)? = nil,
        categorizer: any TransactionCategorizer = UnavailableCategorizer(),
        categorizationPreferences: any CategorizationPreferences = InMemoryCategorizationPreferences(),
        splitwiseStore: any SplitwiseSecretStore = InMemorySplitwiseStore(),
        splitwiseClient: (@Sendable (SplitwiseAPIKey) -> any SplitwiseAPI)? = nil,
        walletClient: any WalletClient = UnavailableWalletClient(),
        savedFilters: SavedFilterStore = SavedFilterStore(),
        // The built-in demo data. It is generated relative to its own "now"; snapshot tests pass a fixed one.
        demoRepository: MockFinanceRepository = MockFinanceRepository()
    ) -> AppEnvironment {
        let dataStore = FinanceDataStore(modelContainer: container)
        let limiter = RequestRateLimiter(storage: logStorage)
        let client = SimpleFINClient(http: http, limiter: limiter, now: clock)
        let simpleFINService = SimpleFINSyncService(
            credentials: credentials, client: client, limiter: limiter, dataStore: dataStore, clock: clock
        )
        let plaidService = PlaidService(
            secrets: plaidStorage, ledger: plaidStorage, settings: plaidSettings, http: plaidHTTP ?? http,
            dataStore: dataStore, clock: clock
        )
        let walletService = WalletService(client: walletClient, dataStore: dataStore, clock: clock)
        let wallet = WalletController(service: walletService, dataStore: dataStore)
        // Each provider retains its own rate limits; Wallet reads only the local FinanceKit store.
        let syncService = CompositeSyncService(simpleFIN: simpleFINService, plaid: plaidService, wallet: walletService)
        let sync = SyncController(service: syncService)
        let plaid = PlaidController(
            service: plaidService, secrets: plaidStorage, settings: plaidSettings, dataStore: dataStore,
            presenter: linkPresenter, clock: clock
        )
        let demo = demoRepository
        let live = SwiftDataFinanceRepository(dataStore: dataStore)
        let store = FinanceStore(repository: demo, source: .demo)
        let connection = ConnectionController(
            credentials: credentials, store: store, sync: sync, demo: demo, live: live,
            dataStore: dataStore, storageNotice: storageNotice,
            plaidItemsPresent: { [dataStore] in !((try? await dataStore.plaidItems()) ?? []).isEmpty }
        )
        let pipeline = CategorizationPipeline(store: dataStore, categorizer: categorizer)
        let categorization = CategorizationController(pipeline: pipeline, preferences: categorizationPreferences)
        categorization.onApplied = { [store] in
            // Demo data lives in memory only; reloading it would throw away the session's edits.
            if store.dataSource == .synced { await store.load(force: true) }
        }
        sync.afterSyncing = { [categorization] in Task { await categorization.afterSync() } }
        connection.onDataChanged = { [plaid, wallet] in
            await plaid.load()
            await wallet.load()
        }
        sync.onSynced = { [store, connection, plaid, wallet] in
            await connection.handlePlaidChanged()
            await store.load(force: true)
            await connection.refreshDataFlags()
            await plaid.load()
            await wallet.load()
        }
        plaid.onDataChanged = { [store, connection, sync, categorization] in
            await connection.handlePlaidChanged()
            Task { await categorization.afterSync() }
            await store.load(force: true)
            await sync.refreshStatus()
        }
        wallet.onDataChanged = { [store, connection, sync, categorization] in
            await connection.handlePlaidChanged()
            Task { await categorization.afterSync() }
            await store.load(force: true)
            await sync.refreshStatus()
        }
        // Splitwise: the key stays in its Keychain store; the client is built from it at the moment of use.
        let makeSplitwiseClient: @Sendable (SplitwiseAPIKey) -> any SplitwiseAPI =
            splitwiseClient ?? { SplitwiseClient(http: http, apiKey: $0) }
        let splitwise = SplitwiseController(secrets: splitwiseStore, makeClient: makeSplitwiseClient)
        let claimer = SimpleFINConnectionService(
            claimClient: SimpleFINClaimClient(http: http), credentials: credentials
        )
        return AppEnvironment(
            store: store, sync: sync, connection: connection, claimer: claimer,
            syncService: syncService, dataStore: dataStore, plaid: plaid, linkPresenter: linkPresenter,
            categorization: categorization, splitwise: splitwise, wallet: wallet, savedFilters: savedFilters,
            backgroundCategorization: {
                // Only newly imported, unruled rows; history requires an explicit, confirmed retag.
                _ = await pipeline.run(useAI: categorizationPreferences.isAIEnabled, maxAIRows: 36)
            }
        )
    }

    static func live() -> AppEnvironment {
        var notice: String?
        let container: ModelContainer
        do {
            container = try AppSchema.makeContainer()
        } catch {
            notice = "Saved data couldn't be opened, so this session uses temporary storage."
            guard let fallback = try? AppSchema.makeContainer(inMemory: true) else {
                fatalError("SwiftData is unavailable")
            }
            container = fallback
        }
        return make(
            container: container,
            credentials: KeychainSimpleFINStore(),
            http: URLSessionHTTPClient(),
            logStorage: FileRequestLogStorage.standard,
            storageNotice: notice,
            plaidStorage: KeychainPlaidStore(),
            plaidSettings: UserDefaultsPlaidSettings(),
            plaidHTTP: URLSessionHTTPClient.plaid(),
            categorizer: FoundationModelsCategorizer(),
            categorizationPreferences: UserDefaultsCategorizationPreferences(),
            splitwiseStore: KeychainSplitwiseStore(),
            walletClient: FinanceKitClient(),
            savedFilters: SavedFilterStore(defaults: .standard)
        )
    }

    /// In-memory, offline, nothing connected. For previews.
    static func preview() -> AppEnvironment {
        let container: ModelContainer
        if let made = try? AppSchema.makeContainer(inMemory: true) {
            container = made
        } else {
            fatalError("SwiftData is unavailable")
        }
        return make(
            container: container,
            credentials: InMemorySimpleFINCredentialStore(),
            http: OfflineHTTPClient(),
            logStorage: InMemoryRequestLogStorage(),
            splitwiseClient: { _ in FakeSplitwiseClient() }
        )
    }
}

extension View {
    /// Injects every app-wide object the screens read.
    func appEnvironment(_ environment: AppEnvironment) -> some View {
        self
            .environment(environment.store)
            .environment(environment.sync)
            .environment(environment.connection)
            .environment(environment.plaid)
            .environment(environment.linkPresenter)
            .environment(environment.categorization)
            .environment(environment.splitwise)
            .environment(environment.wallet)
            .environment(environment.savedFilters)
            .environment(\.simpleFINClaimer, environment.claimer)
    }
}
