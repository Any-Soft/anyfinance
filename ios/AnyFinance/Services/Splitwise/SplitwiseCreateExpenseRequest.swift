import Foundation

/// A value that can sit in the flat JSON object `create_expense` takes. Strings, integers, and booleans only.
enum SplitwiseJSONValue: Encodable, Equatable, Sendable {
    case string(String)
    case int(Int)
    case bool(Bool)

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        }
    }
}

/// `date` for Splitwise: ISO 8601 date-time in UTC, at NOON local time of the transaction's calendar day, so the
/// expense lands on the same day whatever the time zone (midnight local would slip a day east of UTC).
enum SplitwiseDate {
    static func string(for date: Date, calendar: Calendar = .current) -> String {
        var parts = calendar.dateComponents([.year, .month, .day], from: date)
        parts.hour = 12
        parts.minute = 0
        parts.second = 0
        let noon = calendar.date(from: parts) ?? date
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return formatter.string(from: noon)
    }
}

/// The body of `POST /create_expense` (docs/splitwise.md §5). Two documented shapes:
/// - equal group split: `split_equally: true` + a real `group_id`; Splitwise assumes the caller paid.
/// - by shares: `group_id` (0 = no group) + flattened `users__{i}__user_id / paid_share / owed_share`.
struct SplitwiseCreateExpenseRequest: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        case equalGroup(groupID: Int)
        case byShares(groupID: Int, shares: [SplitwiseShare])
    }

    var costCents: Int
    var description: String
    var details: String?
    var date: Date
    var currencyCode: String
    /// A SUBcategory id, or nil to leave it to Splitwise.
    var categoryID: Int?
    var shape: Shape
    var calendar: Calendar = .current

    /// Equal-group only when a real group is picked, the split is equal, and the payer is the current user.
    /// Everything else (friends, a different payer, exact, percent) is by shares with locally computed amounts.
    static func shape(
        groupID: Int?, method: SplitwiseSplitMethod, payerID: Int, meID: Int, shares: [SplitwiseShare]
    ) -> Shape {
        if let groupID, groupID != SplitwiseGroup.nonGroupID, method == .equal, payerID == meID {
            return .equalGroup(groupID: groupID)
        }
        return .byShares(groupID: groupID ?? SplitwiseGroup.nonGroupID, shares: shares)
    }

    /// The flat JSON object, cost and shares as 2-decimal STRINGS.
    var fields: [String: SplitwiseJSONValue] {
        var out: [String: SplitwiseJSONValue] = [
            "cost": .string(SplitwiseMoney.string(cents: costCents)),
            "description": .string(description),
            "date": .string(SplitwiseDate.string(for: date, calendar: calendar)),
            "currency_code": .string(currencyCode),
        ]
        if let details, !details.isEmpty { out["details"] = .string(details) }
        if let categoryID { out["category_id"] = .int(categoryID) }
        switch shape {
        case .equalGroup(let groupID):
            out["group_id"] = .int(groupID)
            out["split_equally"] = .bool(true)
        case .byShares(let groupID, let shares):
            out["group_id"] = .int(groupID)
            for (index, share) in shares.enumerated() {
                out["users__\(index)__user_id"] = .int(share.userID)
                out["users__\(index)__paid_share"] = .string(SplitwiseMoney.string(cents: share.paidCents))
                out["users__\(index)__owed_share"] = .string(SplitwiseMoney.string(cents: share.owedCents))
            }
        }
        return out
    }

    func body() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(fields)
    }
}
