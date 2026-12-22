import Foundation

/// A detail pushed above the current destination at either width.
enum DetailRoute: Hashable {
    case account(AccountID)
    case tag(CategoryID)
    case untaggedTransactions
}
