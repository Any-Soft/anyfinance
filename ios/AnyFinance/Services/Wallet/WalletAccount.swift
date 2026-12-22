import Foundation

/// Values crossing the FinanceKit boundary. No framework objects or authorization credentials are persisted.
struct WalletAccount: Sendable, Equatable {
    var id: UUID
    var name: String
    var institution: String
    var currencyCode: String
    var type: AccountType
    var creditLimit: Decimal?

    var key: String { Self.key(id) }
    static func key(_ id: UUID) -> String { "wallet:\(id.uuidString)" }

    struct Balance: Sendable, Equatable {
        var accountID: UUID
        var amount: Decimal
        var available: Decimal?
        var date: Date
    }
}
