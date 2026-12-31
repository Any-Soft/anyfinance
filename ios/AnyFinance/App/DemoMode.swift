import SwiftUI

/// Debug-only demo mode for CI screenshots (docs/screenshots.md). Launch arguments:
///
///   -DemoMode                      in-memory, offline, built-in fictional data; no Keychain, no network, no sync
///   -ForcedSizeClass compact|regular   overrides the horizontal size class (fallback when the Duo fold pose can't be set)
///   -DemoScreen <name>             dashboard | transactions | transaction-detail | accounts | accounts-net-worth | tags | recurring | settings
///   -DemoOlderTransaction          adds one transaction two months back (UI test only)
///
/// The whole thing is compiled out of release builds (`#if DEBUG`), so a normal launch can never enter it.
/// Nothing here is real: institutions are fictional, and the "configured" Plaid credentials are obviously fake
/// placeholder strings that only ever live in an in-memory store.
enum DemoMode {
    #if DEBUG
    private static let arguments = ProcessInfo.processInfo.arguments

    static var isEnabled: Bool { arguments.contains("-DemoMode") }

    private static func value(after flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    static var forcedSizeClass: UserInterfaceSizeClass? {
        guard isEnabled else { return nil }
        switch value(after: "-ForcedSizeClass") {
        case "compact": return .compact
        case "regular": return .regular
        default: return nil
        }
    }

    static var screen: String? { isEnabled ? value(after: "-DemoScreen") : nil }

    /// The usual data spans 58 days, which some dates (such as December 31) fit into two calendar months.
    static var includesOlderTransaction: Bool { isEnabled && arguments.contains("-DemoOlderTransaction") }
    #else
    static var isEnabled: Bool { false }
    static var forcedSizeClass: UserInterfaceSizeClass? { nil }
    static var screen: String? { nil }
    static var includesOlderTransaction: Bool { false }
    #endif

    /// Navigates to the requested screen once demo data has loaded.
    @MainActor
    static func route(_ appState: AppState, store: FinanceStore) {
        guard isEnabled, let screen else { return }
        switch screen {
        case "dashboard":
            appState.select(.dashboard)
        case "transactions":
            appState.select(.transactions)
        case "transaction-detail":
            appState.select(.transactions)
            appState.selectedTransactionID = store.transactions.first?.id
        case "accounts", "accounts-net-worth":
            appState.select(.accounts)
            // Open an account detail with Back returning to Accounts.
            appState.selectedAccountID = store.accounts.first(where: { $0.name == "Everyday Checking" })?.id
                ?? store.accounts.first?.id
        case "tags":
            appState.select(.tags)
            // Open a tag detail with Back returning to Tags.
            appState.selectedTagID = store.categories.first(where: { $0.name == "Dining" })?.id ?? store.categories.first?.id
        case "recurring":
            appState.select(.recurring)
        case "settings":
            appState.select(.settings)
        default:
            break
        }
    }
}

extension AppEnvironment {
    /// Fully fake environment for demo mode: in-memory data, offline HTTP, in-memory secret store.
    /// The demo data is dated relative to `now` on `calendar`. Demo mode uses the real date; snapshot tests pin both
    /// so their images never change with the day, month or time zone.
    static func demo(now: Date = .now, calendar: Calendar = .current) -> AppEnvironment {
        guard let container = try? AppSchema.makeContainer(inMemory: true) else { fatalError("SwiftData is unavailable") }
        let plaidStorage = InMemoryPlaidSecretStore()
        let settings = InMemoryPlaidSettings()
        settings.environment = .production
        settings.redirectURI = "https://example.invalid/plaid/oauth"
        // Splitwise: connected as a fictional user, with sample groups and friends, and no network.
        let splitwiseStore = InMemorySplitwiseStore()
        if let key = FakeSplitwiseClient.demoKey {
            try? splitwiseStore.saveKey(key)
            try? splitwiseStore.saveProfile(FakeSplitwiseClient.demoUser.profile)
        }
        return make(
            container: container, credentials: InMemorySimpleFINCredentialStore(), http: OfflineHTTPClient(),
            logStorage: InMemoryRequestLogStorage(), plaidStorage: plaidStorage, plaidSettings: settings,
            categorizer: UnavailableCategorizer(note: "AI tagging is disabled in demo mode. Run AnyFinance normally on a compatible device to suggest tags for your synced transactions."),
            splitwiseStore: splitwiseStore, splitwiseClient: { _ in FakeSplitwiseClient() },
            demoRepository: MockFinanceRepository(now: now, calendar: calendar,
                                                  includesOlderTransaction: DemoMode.includesOlderTransaction)
        )
    }

    /// Shows the Plaid settings in a "configured, 3 of 20 used" state, with fake placeholders. Never real values.
    func seedDemoPlaidState() async {
        _ = await plaid.saveCredentials(clientID: "DEMO-NOT-A-REAL-CLIENT-ID", secret: "DEMO-NOT-A-REAL-SECRET")
        _ = try? await dataStore.upsertPlaidItem(itemID: "demo-item-1", institutionID: nil,
            institutionName: "Summit Bank", environment: .production, products: ["transactions"], at: .now)
        _ = try? await dataStore.upsertPlaidItem(itemID: "demo-item-2", institutionID: nil,
            institutionName: "Orchard Bank", environment: .production, products: ["transactions"], at: .now)
        try? await dataStore.markPlaidItemSynced(itemID: "demo-item-1", at: .now)
        try? await dataStore.setPlaidItemError(itemID: "demo-item-2", code: "ITEM_LOGIN_REQUIRED")
        await plaid.seedDemoLedger(itemIDs: ["demo-item-1", "demo-item-2", "demo-item-3"])
    }
}
