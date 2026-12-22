import Foundation

// Plain value types the UI reads for Plaid data (SwiftData records never leave `FinanceDataStore`).
// Money uses the app convention everywhere: positive = money in, negative = money out.

struct PlaidItemInfo: Identifiable, Hashable, Sendable {
    let itemID: String
    var institutionName: String
    var environment: PlaidEnvironment
    var lastSyncAt: Date?
    var errorCode: String?
    var warning: String?
    var accountCount: Int

    var id: String { itemID }
    var needsReconnect: Bool { errorCode == PlaidAPIError.loginRequired }
}

/// A newly linked Plaid account that looks like an existing SimpleFIN account. The user picks one owner.
struct ProviderConflict: Identifiable, Hashable, Sendable {
    /// App key of the new Plaid account.
    let plaidAccountKey: String
    var plaidName: String
    var plaidMask: String?
    var plaidInstitution: String?
    /// App key of the existing SimpleFIN account.
    var simpleFINAccountKey: String
    var simpleFINName: String
    var simpleFINInstitution: String?

    var id: String { plaidAccountKey }
}
