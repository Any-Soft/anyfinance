import Foundation

// Pure mapping helpers: Plaid values -> this app's model. No SwiftData, no network, trivially testable.

/// Maps `personal_finance_category` (`primary` / `detailed`) onto the app's existing eight default categories
/// (the eight tag hues, design-spec §9.5). No new categories or colors are invented. The raw Plaid values are kept
/// on the transaction record regardless of what this returns.
///
/// Ids are the seeded defaults from `MockData`, which double as the real default set.
enum PlaidCategoryMapper {
    private static func id(_ key: String) -> String { MockData.categoryID(key).rawValue }

    /// nil only when Plaid sent no primary category at all (the transaction stays uncategorized).
    static func categoryID(primary: String?, detailed: String?) -> String? {
        guard let primary, !primary.isEmpty else { return nil }
        let detail = detailed ?? ""
        switch primary {
        case "INCOME":
            return id("income")
        case "FOOD_AND_DRINK":
            return detail.contains("GROCERIES") ? id("groceries") : id("dining")
        case "TRANSPORTATION", "TRAVEL":
            return id("transport")
        case "RENT_AND_UTILITIES":
            return id("utilities")
        case "GENERAL_MERCHANDISE", "HOME_IMPROVEMENT", "PERSONAL_CARE":
            return id("shopping")
        case "ENTERTAINMENT":
            if detail.contains("TV_AND_MOVIES") || detail.contains("MUSIC_AND_AUDIO") { return id("subscriptions") }
            return id("other")
        case "GENERAL_SERVICES":
            return detail.contains("SUBSCRIPTION") || detail.contains("TELEPHONE") || detail.contains("INTERNET")
                ? id("subscriptions") : id("other")
        default:
            // TRANSFER_IN/OUT, LOAN_PAYMENTS, BANK_FEES, MEDICAL, GOVERNMENT_AND_NON_PROFIT, OTHER, unknown.
            return id("other")
        }
    }

    static func kind(primary: String?, amount: Decimal) -> TransactionKind {
        if primary == "TRANSFER_IN" || primary == "TRANSFER_OUT" { return .transfer }
        return amount > 0 ? .income : .regular
    }
}

enum PlaidAccountMapping {
    /// App account key. Namespaced so a Plaid `account_id` can never equal a SimpleFIN account id.
    static func key(accountID: String) -> String { "plaid:\(accountID)" }

    static func type(plaidType: String?, subtype: String?) -> AccountType {
        switch plaidType {
        case "credit": return .creditCard
        case "loan": return .loan
        case "investment", "brokerage": return .investment
        case "depository":
            // Plaid subtypes: checking stays checking; savings-like products (savings, money market, CD, cash
            // management) are savings; anything else is a plain depository account.
            switch subtype?.lowercased() {
            case "checking": return .checking
            case "savings", "money market", "cd", "cash management": return .savings
            default: return .depository
            }
        default:
            return .other
        }
    }

    /// Plaid `balances.current` is the amount OWED for credit and loan accounts (positive). The app stores
    /// liabilities as negative balances (SimpleFIN convention), so those are negated.
    static func signedBalance(current: Decimal, type: AccountType) -> Decimal {
        type.isLiability ? -current : current
    }

    static func currency(_ code: String?) -> String {
        guard let code, code.count == 3, code.allSatisfy(\.isLetter) else { return "USD" }
        return code.uppercased()
    }

    /// Last four digits, or nil.
    static func normalizedMask(_ mask: String?) -> String? {
        guard let mask else { return nil }
        let digits = mask.filter(\.isNumber)
        return digits.count >= 4 ? String(digits.suffix(4)) : nil
    }
}

/// One account as the matcher sees it.
struct AccountMatchCandidate: Hashable, Sendable {
    var key: String
    var name: String
    var mask: String?
    var institutionName: String?
}

/// Decides whether a newly linked Plaid account is "the same account" as an existing SimpleFIN one
/// (docs/plaid-notes.md §11). A match only ever triggers a question to the user, never an automatic merge.
///
/// Rule: institution names fuzzy-match (when both are known) AND
///   - if both accounts have a last-4 mask: the masks are equal; otherwise
///   - the normalized account names match.
/// SimpleFIN has no mask field, so one is read from the account name when it ends in four digits
/// ("Everyday Checking (1234)", "Visa x9876", "...4321").
enum AccountMatcher {
    static func candidates(for plaid: AccountMatchCandidate, among existing: [AccountMatchCandidate]) -> [AccountMatchCandidate] {
        existing.filter { isSameAccount(plaid, $0) }
    }

    static func isSameAccount(_ plaid: AccountMatchCandidate, _ other: AccountMatchCandidate) -> Bool {
        guard institutionsMatch(plaid.institutionName, other.institutionName) else { return false }
        let plaidMask = PlaidAccountMapping.normalizedMask(plaid.mask) ?? extractMask(fromName: plaid.name)
        let otherMask = PlaidAccountMapping.normalizedMask(other.mask) ?? extractMask(fromName: other.name)
        if let plaidMask, let otherMask {
            return plaidMask == otherMask
        }
        return namesMatch(plaid.name, other.name)
    }

    /// A trailing four-digit token, optionally wrapped or prefixed: "(1234)", "x1234", "...1234", "#1234", "*1234".
    static func extractMask(fromName name: String) -> String? {
        guard let last = name.split(whereSeparator: { $0.isWhitespace }).last else { return nil }
        let stripped = last.trimmingCharacters(in: CharacterSet(charactersIn: "()[]xX*•.…#-"))
        guard stripped.count == 4, stripped.allSatisfy(\.isNumber) else { return nil }
        return stripped
    }

    private static let institutionNoise: Set<String> = [
        "bank", "banks", "na", "n", "a", "the", "of", "financial", "credit", "union", "inc", "corp", "company", "co",
        "usa", "us", "federal", "fsb", "group",
    ]

    static func normalizedInstitution(_ name: String) -> String {
        words(name).filter { !institutionNoise.contains($0) }.joined()
    }

    static func institutionsMatch(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return true }   // unknown on one side: let the name / mask decide
        let left = normalizedInstitution(a)
        let right = normalizedInstitution(b)
        if left.isEmpty || right.isEmpty { return true }
        if left == right { return true }
        let (short, long) = left.count <= right.count ? (left, right) : (right, left)
        return short.count >= 4 && long.contains(short)
    }

    static func normalizedName(_ name: String) -> String {
        var tokens = words(name)
        // Drop a trailing mask token ("1234") so "Checking (1234)" == "Checking".
        if let last = tokens.last, last.count == 4, last.allSatisfy(\.isNumber) { tokens.removeLast() }
        return tokens.filter { $0 != "account" }.joined()
    }

    static func namesMatch(_ a: String, _ b: String) -> Bool {
        let left = normalizedName(a)
        let right = normalizedName(b)
        guard !left.isEmpty, !right.isEmpty else { return false }
        if left == right { return true }
        let (short, long) = left.count <= right.count ? (left, right) : (right, left)
        return short.count >= 6 && long.contains(short)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }
}
