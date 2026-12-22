import Foundation
import Observation

/// Observable Plaid state for Settings (Items, Trial counter, provider conflicts). Owned by the App
/// (above the size-class switch). All real work is in `PlaidService`; this type orders the steps and keeps
/// user-facing text fixed (no tokens, ids or server text ever reach a message).
@MainActor
@Observable
final class PlaidController {
    private(set) var environment: PlaidEnvironment
    private(set) var redirectURI: String
    private(set) var hasCredentials = false
    private(set) var items: [PlaidItemInfo] = []
    private(set) var ledger = PlaidTrialLedger()
    private(set) var conflicts: [ProviderConflict] = []
    private(set) var isBusy = false
    private(set) var message: String?
    /// Set when Production Link needs the user's confirmation first.
    private(set) var pendingConfirmation: PlaidLinkGate?

    /// Called after Items or data changed (reload the store, connection flags, sync status).
    @ObservationIgnored var onDataChanged: (@MainActor () async -> Void)?

    @ObservationIgnored private let service: PlaidService
    @ObservationIgnored private let secrets: any PlaidSecretStore
    @ObservationIgnored private let settings: any PlaidSettingsStore
    @ObservationIgnored private let dataStore: FinanceDataStore
    @ObservationIgnored private let presenter: any PlaidLinkPresenting
    @ObservationIgnored private let clock: @Sendable () -> Date

    init(
        service: PlaidService, secrets: any PlaidSecretStore, settings: any PlaidSettingsStore,
        dataStore: FinanceDataStore, presenter: any PlaidLinkPresenting,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.service = service
        self.secrets = secrets
        self.settings = settings
        self.dataStore = dataStore
        self.presenter = presenter
        self.clock = clock
        self.environment = settings.environment
        self.redirectURI = settings.redirectURI
        self.hasCredentials = secrets.hasCredentials(for: settings.environment)
    }

    // MARK: Derived

    var linkGate: PlaidLinkGate { PlaidLinkGate.evaluate(environment: environment, ledger: ledger) }
    var trialCounterText: String { "\(ledger.used) of \(PlaidTrialLedger.limit)" }

    var canLink: Bool {
        if case .blocked = linkGate { return false }
        return hasCredentials && !isBusy
    }

    // MARK: Loading

    func load() async {
        ledger = await service.trialLedger()
        hasCredentials = secrets.hasCredentials(for: environment)
        items = (try? await dataStore.plaidItems()) ?? []
        conflicts = (try? await dataStore.pendingProviderConflicts()) ?? []
    }

    /// Demo mode only: show a mock Trial count. Writes to the (in-memory) ledger store.
    func seedDemoLedger(itemIDs: [String]) async {
        await service.seedLedger(productionItemIDs: itemIDs)
        await load()
    }

    // MARK: Settings

    func setEnvironment(_ new: PlaidEnvironment) async {
        settings.environment = new
        environment = new
        pendingConfirmation = nil
        await load()
    }

    func setRedirectURI(_ value: String) {
        settings.redirectURI = value
        redirectURI = settings.redirectURI
    }

    /// Saves to the Keychain for the CURRENT environment. The secret is never shown again.
    @discardableResult
    func saveCredentials(clientID: String, secret: String) async -> Bool {
        let credentials = PlaidClientCredentials(clientID: clientID, secret: secret)
        guard credentials.isComplete else {
            message = "Enter both the client ID and the secret."
            return false
        }
        do {
            try secrets.saveCredentials(credentials, for: environment)
            message = nil
            await load()
            return true
        } catch {
            message = "Couldn't save the credentials to the Keychain."
            return false
        }
    }

    func removeCredentials() async {
        try? secrets.deleteCredentials(for: environment)
        await load()
    }

    // MARK: Link

    /// Link a new bank. Production asks for confirmation and enforces the Trial limit; Sandbox goes straight in.
    func requestLink() async {
        message = nil
        switch linkGate {
        case .allowed:
            await performLink(updateItemID: nil)
        case .confirm:
            pendingConfirmation = linkGate
        case .blocked:
            message = PlaidLinkGate.blockedMessage
        }
    }

    func confirmLink() async {
        pendingConfirmation = nil
        await performLink(updateItemID: nil)
    }

    func cancelConfirmation() { pendingConfirmation = nil }

    /// Reconnect (`ITEM_LOGIN_REQUIRED`): Link in update mode. The access token doesn't change.
    func reconnect(itemID: String) async {
        message = nil
        await performLink(updateItemID: itemID)
    }

    private func performLink(updateItemID: String?) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let linkToken = try await service.createLinkToken(environment: environment, updateItemID: updateItemID)
            switch await presenter.present(linkToken: linkToken) {
            case .cancelled:
                return
            case .failed:
                message = PlaidError.linkFailed.localizedDescription
            case .success(let success):
                let item: PlaidItemInfo
                if let updateItemID {
                    try await service.completeUpdate(itemID: updateItemID)
                    guard let existing = try await dataStore.plaidItems().first(where: { $0.itemID == updateItemID })
                    else { return }
                    item = existing
                } else {
                    item = try await service.completeLink(success, environment: environment)
                }
                // First sync right away (refresh not needed; balances are).
                do {
                    try await service.syncItem(item, trigger: .connect, now: clock())
                } catch {
                    message = error.localizedDescription
                }
            }
        } catch {
            message = error.localizedDescription
        }
        await load()
        await onDataChanged?()
    }

    // MARK: Disconnect

    func disconnect(itemID: String) async {
        message = nil
        do {
            try await service.disconnect(itemID: itemID)
        } catch {
            message = error.localizedDescription
        }
        await load()
        await onDataChanged?()
    }

    // MARK: Provider conflicts

    func resolve(_ conflict: ProviderConflict, owner: AccountProvider) async {
        try? await dataStore.resolveProviderConflict(plaidAccountKey: conflict.plaidAccountKey, owner: owner)
        await load()
        await onDataChanged?()
    }
}
