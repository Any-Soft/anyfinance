import Foundation

struct WalletConflict: Identifiable, Sendable, Equatable {
    var walletAccountKey: String
    var walletName: String
    var existingAccountKey: String
    var existingName: String
    var existingProvider: AccountProvider
    var id: String { walletAccountKey }
}
