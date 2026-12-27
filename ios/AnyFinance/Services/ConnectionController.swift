import Foundation
import Observation

/// App-level connect / disconnect / erase, and the demo-vs-synced decision. Owned by the App (above the
/// size-class switch).
///
/// FIRST LAUNCH (nothing connected, nothing synced): the app shows the built-in DEMO data, and Settings says
/// so plainly ("Demo data (not connected)"). Once connected, or once any synced data exists on the device,
/// the app shows only real synced data (never a mix with the demo).
///
/// DISCONNECT removes SimpleFIN's access URL and imports. Other providers and user-created tags/rules stay.
/// Disconnecting does not revoke the token at SimpleFIN; that is done in the SimpleFIN Bridge account.
@MainActor
@Observable
final class ConnectionController {
    private(set) var isConnected: Bool
    /// True when SwiftData holds synced accounts (so "Clear imported data" is meaningful).
    private(set) var hasSyncedData = false
    private(set) var hasSimpleFINData = false
    private(set) var simpleFINSyncState = SyncStateSnapshot()
    private(set) var isDisconnecting = false
    private(set) var isErasingData = false
    private(set) var dataRemovalError: String?
    /// Last problem from SimpleFIN disconnect (fixed strings only).
    private(set) var errorMessage: String?
    /// Set when the on-disk store couldn't be opened and a temporary one is in use.
    let storageNotice: String?

    /// True when at least one Plaid Item is linked.
    private(set) var hasPlaidItems = false
    private(set) var hasWalletConnection = false
    var hasAnyConnection: Bool { isConnected || hasPlaidItems || hasWalletConnection }

    /// Launch and App Intents can both ask for the first load; later callers wait for the same run.
    @ObservationIgnored private var bootstrapTask: Task<Void, Never>?
    @ObservationIgnored var onDataChanged: (@MainActor () async -> Void)?
    @ObservationIgnored private let plaidItemsPresent: (@Sendable () async -> Bool)?
    @ObservationIgnored private let credentials: any SimpleFINCredentialStore
    @ObservationIgnored private let store: FinanceStore
    @ObservationIgnored private let sync: SyncController
    @ObservationIgnored private let demo: any FinanceRepository
    @ObservationIgnored private let live: any FinanceRepository
    @ObservationIgnored private let dataStore: FinanceDataStore

    init(
        credentials: any SimpleFINCredentialStore,
        store: FinanceStore,
        sync: SyncController,
        demo: any FinanceRepository,
        live: any FinanceRepository,
        dataStore: FinanceDataStore,
        storageNotice: String? = nil,
        plaidItemsPresent: (@Sendable () async -> Bool)? = nil
    ) {
        self.plaidItemsPresent = plaidItemsPresent
        self.credentials = credentials
        self.store = store
        self.sync = sync
        self.demo = demo
        self.live = live
        self.dataStore = dataStore
        self.storageNotice = storageNotice
        self.isConnected = credentials.hasAccessURL
    }

    /// Runs once at launch, before the first sync: seeds categories, picks the data source, loads it.
    /// Every caller returns only after the data source has been chosen and loaded, so Siri and Shortcuts never read
    /// a store the launch is still preparing. Never starts a network sync.
    func bootstrap() async {
        if let bootstrapTask { return await bootstrapTask.value }
        let task = Task { await performBootstrap() }
        bootstrapTask = task
        await task.value
    }

    private func performBootstrap() async {
        try? await dataStore.seedCategoriesIfNeeded()
        try? await dataStore.backfillProviderFields()
        isConnected = credentials.hasAccessURL
        hasPlaidItems = await plaidItemsPresent?() ?? false
        await refreshDataFlags()
        if hasAnyConnection || hasSyncedData {
            await store.use(live, source: .synced)
        } else {
            await store.use(demo, source: .demo)
        }
        await sync.refreshStatus()
    }

    /// Called by the Connect flow after the access URL was saved: switch to real data and sync now.
    func handleConnected() async {
        isConnected = true
        errorMessage = nil
        await store.use(live, source: .synced)
        await sync.requestSync(trigger: .connect)
        await refreshDataFlags()
    }

    /// Called after a Plaid Item was linked, reconnected or disconnected.
    func handlePlaidChanged() async {
        hasPlaidItems = await plaidItemsPresent?() ?? false
        await refreshDataFlags()
        if hasAnyConnection || hasSyncedData {
            await store.use(live, source: .synced)
        } else if !isConnected {
            await store.use(demo, source: .demo)
        }
        await sync.refreshStatus()
    }

    /// Deletes SimpleFIN access and imports, then reloads the remaining providers immediately.
    func disconnect() async {
        guard !isDisconnecting else { return }
        isDisconnecting = true
        defer { isDisconnecting = false }
        do {
            try credentials.deleteAccessURL()
        } catch {
            errorMessage = "Couldn't remove the saved SimpleFIN access from the Keychain."
            return
        }
        isConnected = false
        do {
            try await dataStore.removeSimpleFINData()
            errorMessage = nil
        } catch {
            errorMessage = "SimpleFIN is disconnected, but its imported data could not be removed. Try removing it again."
        }
        await handlePlaidChanged()
        await onDataChanged?()
    }

    /// Deletes imported data from all providers (not categories or rules).
    func eraseSyncedData() async {
        guard !isErasingData else { return }
        isErasingData = true
        dataRemovalError = nil
        defer { isErasingData = false }
        do {
            try await dataStore.eraseSyncedData()
        } catch {
            dataRemovalError = "Couldn't clear the imported data. Please try again."
        }
        await refreshDataFlags()
        if hasAnyConnection {
            await store.use(live, source: .synced)
        } else if !hasSyncedData {
            await store.use(demo, source: .demo)
        }
        await sync.refreshStatus()
        await onDataChanged?()
    }

    func refreshDataFlags() async {
        let accounts = (try? await dataStore.accounts()) ?? []
        hasSyncedData = !accounts.isEmpty
        hasSimpleFINData = (try? await dataStore.hasSimpleFINData()) ?? false
        simpleFINSyncState = (try? await dataStore.syncState()) ?? SyncStateSnapshot()
        hasWalletConnection = (try? await dataStore.walletConnection().isConnected) ?? false
    }

    /// What Settings shows for "Source".
    var sourceDescription: String {
        switch store.dataSource {
        case .demo: "Demo data (not connected)"
        case .synced:
            sourceProviders.isEmpty ? "Synced data (disconnected)" : "Synced from \(sourceProviders.formatted(.list(type: .and)))"
        }
    }

    private var sourceProviders: [String] {
        var providers: [String] = []
        if isConnected { providers.append("SimpleFIN") }
        if hasPlaidItems { providers.append("Plaid") }
        if hasWalletConnection { providers.append("Apple Wallet") }
        return providers
    }
}
