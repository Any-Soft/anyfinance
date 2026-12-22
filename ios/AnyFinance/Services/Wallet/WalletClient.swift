import Foundation

enum WalletAuthorization: Sendable, Equatable {
    case unavailable, notDetermined, denied, authorized
}

protocol WalletClient: Sendable {
    func authorization() async throws -> WalletAuthorization
    func requestAuthorization() async throws -> WalletAuthorization
    func accounts() async throws -> [WalletAccount]
    func balances() async throws -> [WalletAccount.Balance]
    func transactions(accountID: UUID, token: Data?) async throws -> WalletTransaction.Changes
}

/// Previews and explicit DemoMode never prompt for or read real Wallet data.
struct UnavailableWalletClient: WalletClient {
    func authorization() async throws -> WalletAuthorization { .unavailable }
    func requestAuthorization() async throws -> WalletAuthorization { .unavailable }
    func accounts() async throws -> [WalletAccount] { throw WalletError.unavailable }
    func balances() async throws -> [WalletAccount.Balance] { throw WalletError.unavailable }
    func transactions(accountID: UUID, token: Data?) async throws -> WalletTransaction.Changes { throw WalletError.unavailable }
}
