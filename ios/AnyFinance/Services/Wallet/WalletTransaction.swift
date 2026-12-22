import Foundation

struct WalletTransaction: Sendable, Equatable {
    var id: UUID
    var accountID: UUID
    var amount: Decimal
    var currencyCode: String
    var date: Date
    var postedDate: Date?
    var merchant: String
    var description: String
    var isPending: Bool
    var kind: TransactionKind

    struct Changes: Sendable {
        var upserted: [WalletTransaction] = []
        var deleted: Set<UUID> = []
        var token: Data?
        /// True after a fresh history enumeration, including recovery from an invalid history token.
        var replacesHistory = false
    }
}
