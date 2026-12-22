import Foundation
import SwiftData

// Milestone 2 SwiftData models for Plaid. Touched only inside `FinanceDataStore` (extension in
// PlaidDataStore.swift); the rest of the app uses the value types in Models/PlaidDomain.swift.
// Nothing here is secret: access tokens live only in the Keychain, keyed by `PlaidItemRecord.itemID`.
//
// IDENTITY
//   PlaidItemRecord.itemID                     Plaid item_id

/// One connection to one institution. `cursor` is the `/transactions/sync` cursor and is written only after a
/// whole pagination loop succeeded, in the same save as the transactions it produced.
@Model
final class PlaidItemRecord {
    @Attribute(.unique) var itemID: String
    var institutionID: String?
    var institutionName: String
    var environmentRaw: String
    var cursor: String?
    var lastSyncAt: Date?
    /// e.g. `ITEM_LOGIN_REQUIRED`. While set, syncs skip this Item until Reconnect succeeds.
    var errorCode: String?
    /// Last non-fatal, sanitized note (a product the bank doesn't offer, etc.).
    var warning: String?
    var products: [String]
    var createdAt: Date

    init(
        itemID: String, institutionID: String?, institutionName: String, environment: PlaidEnvironment,
        products: [String], createdAt: Date
    ) {
        self.itemID = itemID
        self.institutionID = institutionID
        self.institutionName = institutionName
        self.environmentRaw = environment.rawValue
        self.products = products
        self.createdAt = createdAt
    }

    var environment: PlaidEnvironment { PlaidEnvironment(rawValue: environmentRaw) ?? .sandbox }

    func toInfo(accountCount: Int) -> PlaidItemInfo {
        PlaidItemInfo(
            itemID: itemID, institutionName: institutionName, environment: environment,
            lastSyncAt: lastSyncAt, errorCode: errorCode, warning: warning, accountCount: accountCount
        )
    }
}
