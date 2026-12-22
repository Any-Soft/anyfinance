import Foundation
import Observation

@MainActor
@Observable
final class WalletController {
    private(set) var info = WalletConnectionInfo()
    private(set) var authorization: WalletAuthorization = .notDetermined
    private(set) var isBusy = false
    private(set) var message: String?
    private(set) var conflicts: [WalletConflict] = []
    @ObservationIgnored var onDataChanged: (@MainActor () async -> Void)?
    @ObservationIgnored private let service: WalletService
    @ObservationIgnored private let dataStore: FinanceDataStore

    init(service: WalletService, dataStore: FinanceDataStore) {
        self.service = service
        self.dataStore = dataStore
    }

    var isConnected: Bool { info.isConnected }
    var canConnect: Bool { !isBusy && authorization != .unavailable }
    var statusText: String {
        if isBusy { return "Syncing…" }
        if info.isConnected {
            if let error = info.lastError { return error }
            if info.accountCount == 0 { return "Connected · no accounts shared" }
            return "\(info.accountCount) accounts · \(info.transactionCount) transactions"
        }
        switch authorization {
        case .unavailable: return "Unavailable on this device"
        case .denied: return "Access is off"
        case .authorized, .notDetermined: return "Not connected"
        }
    }

    func load() async {
        do {
            let before = try await dataStore.walletConnection()
            authorization = try await service.reconcileAuthorization()
            info = try await dataStore.walletConnection()
            conflicts = try await dataStore.walletConflicts()
            if before.isConnected && !info.isConnected { await onDataChanged?() }
        } catch {
            message = (error as? WalletError ?? .storageFailed).localizedDescription
        }
    }

    func connect() async {
        await perform { try await self.service.connect() }
    }

    func refresh() async {
        await perform { _ = try await self.service.sync(trigger: .manual) }
    }

    func disconnect() async {
        await perform { try await self.service.disconnect() }
    }

    func resolve(_ conflict: WalletConflict, useWallet: Bool) async {
        await perform { try await self.dataStore.resolveWalletConflict(conflict, useWallet: useWallet) }
    }

    private func perform(_ operation: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do { try await operation() }
        catch is CancellationError { }
        catch { message = (error as? WalletError ?? .syncFailed).localizedDescription }
        await load()
        // Also reload after a failed initial sync: authorized connections with no data must not show demo accounts.
        await onDataChanged?()
    }
}
