import Foundation

// Wire types for the Plaid endpoints we call (docs/plaid-notes.md §4-§8). Responses decode with
// `.convertFromSnakeCase`, so property names are the camelCase of the JSON keys (`pending_transaction_id` ->
// `pendingTransactionId`). Nearly everything is optional: we take what's there and never crash on a missing field.
// None of these types is ever logged.

/// A JSON number as an exact `Decimal`. Plaid sends amounts as JSON numbers; going through `Double`'s shortest
/// round-trip text ("12.34") gives the exact decimal the server meant, not 12.339999...
struct PlaidNumber: Decodable, Hashable, Sendable {
    let value: Decimal

    init(_ value: Decimal) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let double = try? container.decode(Double.self) {
            value = Self.decimal(from: double)
        } else if let text = try? container.decode(String.self), let parsed = Decimal(string: text) {
            value = parsed
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a number")
        }
    }

    static func decimal(from double: Double) -> Decimal {
        let text = "\(double)"
        if !text.contains("e"), !text.contains("E"),
            let exact = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
        {
            return exact
        }
        return Decimal(double)
    }
}

/// Plaid dates are `YYYY-MM-DD` with no zone. Parsed to local noon so day grouping in any timezone (and across
/// DST) lands on the same calendar day.
enum PlaidDate {
    static func parse(_ text: String?, calendar: Calendar = .current) -> Date? {
        guard let text else { return nil }
        let parts = text.prefix(10).split(separator: "-")
        guard parts.count == 3, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }
}

struct PlaidPersonalFinanceCategory: Decodable, Hashable, Sendable {
    var primary: String?
    var detailed: String?
    var confidenceLevel: String?
}

// MARK: Link + Item

struct PlaidLinkTokenResponse: Decodable, Sendable {
    let linkToken: PlaidSecret
    let expiration: String?
}

struct PlaidExchangeResponse: Decodable, Sendable {
    let accessToken: PlaidSecret
    let itemId: String
}

// MARK: Accounts

struct PlaidAccountDTO: Decodable, Hashable, Sendable {
    struct Balances: Decodable, Hashable, Sendable {
        var available: PlaidNumber?
        var current: PlaidNumber?
        var limit: PlaidNumber?
        var isoCurrencyCode: String?
    }

    let accountId: String
    var name: String?
    var officialName: String?
    var mask: String?
    var type: String?
    var subtype: String?
    var balances: Balances?
}

struct PlaidAccountsResponse: Decodable, Sendable {
    let accounts: [PlaidAccountDTO]
}

// MARK: Transactions

struct PlaidTransactionDTO: Decodable, Hashable, Sendable {
    let accountId: String
    let transactionId: String
    var pendingTransactionId: String?
    /// Plaid sign: positive = money OUT. Negated when stored.
    let amount: PlaidNumber
    var isoCurrencyCode: String?
    /// `YYYY-MM-DD`.
    var date: String?
    var authorizedDate: String?
    var name: String?
    var merchantName: String?
    var pending: Bool?
    var personalFinanceCategory: PlaidPersonalFinanceCategory?
}

struct PlaidSyncResponse: Decodable, Sendable {
    struct Removed: Decodable, Hashable, Sendable {
        let transactionId: String
        var accountId: String?
    }

    var added: [PlaidTransactionDTO]
    var modified: [PlaidTransactionDTO]
    var removed: [Removed]
    var nextCursor: String
    var hasMore: Bool
    var accounts: [PlaidAccountDTO]

    private enum CodingKeys: String, CodingKey {
        case added, modified, removed, nextCursor, hasMore, accounts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        added = try c.decodeIfPresent([PlaidTransactionDTO].self, forKey: .added) ?? []
        modified = try c.decodeIfPresent([PlaidTransactionDTO].self, forKey: .modified) ?? []
        removed = try c.decodeIfPresent([Removed].self, forKey: .removed) ?? []
        nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor) ?? ""
        hasMore = try c.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
        accounts = try c.decodeIfPresent([PlaidAccountDTO].self, forKey: .accounts) ?? []
    }
}
