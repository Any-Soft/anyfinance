import Foundation

// Protocol-level value types: a version-neutral view of a SimpleFIN `/accounts` response
// (v1 "Account Set" and v2 connections/errlist both normalise to these).
// Amounts are `Decimal`, parsed from their decimal strings, never via `Double`.

/// Who holds the account. v1: the inline `org` object. v2: the account's `connections[]` entry.
struct SFInstitution: Hashable, Sendable {
    /// Stable key: v1 `org.id` ?? `org.domain` ?? `sfin-url`; v2 `conn_id`.
    let key: String
    var name: String?
    var domain: String?
    var sfinURL: String?
    var url: String?
}

struct SFTransaction: Hashable, Sendable {
    /// Unique only WITHIN its account; orgs may reuse ids across accounts.
    let id: String
    /// nil when the server reports 0 (pending).
    var posted: Date?
    /// Positive = money into the account.
    var amount: Decimal
    var description: String
    var transactedAt: Date?
    var pending: Bool
}

struct SFAccount: Hashable, Sendable {
    let id: String
    var connectionID: String?
    var institution: SFInstitution?
    var name: String
    /// ISO code, or a custom-currency URL per the protocol (kept as sent).
    var currency: String
    var balance: Decimal
    var availableBalance: Decimal?
    var balanceDate: Date?
    var transactions: [SFTransaction]
}

/// A server-reported problem (v1 `errors[]` string or v2 `errlist[]` entry). `message` is already sanitized.
struct SFServerMessage: Hashable, Sendable {
    var code: String?
    var message: String
    var connectionID: String?
    var accountID: String?
}

struct SFAccountSet: Hashable, Sendable {
    /// 1 or 2, inferred from the response shape.
    var protocolVersion: Int
    var messages: [SFServerMessage]
    var accounts: [SFAccount]
}
