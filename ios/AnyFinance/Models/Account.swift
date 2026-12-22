import Foundation

/// SimpleFIN `org` object (id / name / domain), when present in the payload.
struct Institution: Hashable, Sendable {
    let id: String
    var name: String
    var domain: String?
}

/// Who syncs an account. Every account has exactly one provider (never both): see `AccountOwnership`.
/// Raw values are stored in SwiftData.
enum AccountProvider: String, CaseIterable, Hashable, Sendable {
    case simpleFIN = "simplefin"
    case plaid
    case financeKit = "financekit"

    var title: String {
        switch self {
        case .simpleFIN: "SimpleFIN"
        case .plaid: "Plaid"
        case .financeKit: "Apple Wallet"
        }
    }
}

/// Whether an account row counts. When the same real account arrives from both providers, one row is `owned` and
/// the other is `superseded` (kept so later syncs find it instead of re-creating it, but hidden and excluded from
/// net worth). A new Plaid account that matches an existing SimpleFIN one is `undecided` (also hidden) until the
/// user picks a provider.
enum AccountOwnership: String, Hashable, Sendable {
    case owned
    case superseded
    case undecided

    var isVisible: Bool { self == .owned }
}

/// Declaration order is display order on the Accounts screen (design-spec §6.3), except that checking, savings and
/// generic depository accounts share ONE section (`section`), so they sit together under "Depository".
enum AccountType: String, CaseIterable, Hashable, Sendable {
    case creditCard
    case checking
    case savings
    /// Generic bank account (a provider that said "depository" without a subtype, or rows from before checking and
    /// savings existed). Not offered in the picker; shown only when it is the current value.
    case depository
    case investment
    case loan
    case other

    /// The Accounts sections, in display order. Each type maps to exactly one.
    static let sections: [AccountType] = [.creditCard, .depository, .investment, .loan, .other]

    /// What the user can pick in account settings, in the order they are offered.
    static let pickerCases: [AccountType] = [.checking, .savings, .creditCard, .loan, .investment, .other]

    /// The section this type is grouped under: checking and savings fold into `.depository`; the rest are their own.
    var section: AccountType {
        switch self {
        case .checking, .savings, .depository: .depository
        case .creditCard, .investment, .loan, .other: self
        }
    }

    var groupTitle: String {
        switch section {
        case .creditCard: "Credit cards"
        case .investment: "Brokerage"
        case .loan: "Loans"
        case .other: "Other"
        case .depository, .checking, .savings: "Depository"
        }
    }

    var singularTitle: String {
        switch self {
        case .creditCard: "Credit card"
        case .checking: "Checking"
        case .savings: "Savings"
        case .depository: "Depository"
        case .investment: "Brokerage"
        case .loan: "Loan"
        case .other: "Other"
        }
    }

    /// Liabilities carry negative balances (amount owed), matching the SimpleFIN convention
    /// for credit and loan accounts. [UNVERIFIED] per institution; re-check against live data.
    var isLiability: Bool { self == .creditCard || self == .loan }
}

/// Sign rules when the USER changes an account's type (never applied by sync on its own).
enum AccountSign {
    /// The stored balance after a type change. Crossing the liability boundary re-signs it: into a liability the
    /// balance becomes "owed" (negative); out of one it becomes a plain positive balance. It normalizes rather than
    /// blindly negating, so a card the provider already reported as negative is not turned into an asset.
    static func rebalanced(_ balance: Decimal, from old: AccountType, to new: AccountType) -> Decimal {
        guard old.isLiability != new.isLiability else { return balance }
        let magnitude = balance < 0 ? -balance : balance
        return new.isLiability ? -magnitude : magnitude
    }

    /// A balance for an account whose type the USER set: liabilities are always stored as owed (negative), so a
    /// provider that sends an unsigned figure for a card the user reclassified does not flip net worth back.
    static func effective(_ balance: Decimal, type: AccountType, typeIsUserSet: Bool) -> Decimal {
        guard typeIsUserSet, type.isLiability, balance > 0 else { return balance }
        return -balance
    }
}

struct Account: Identifiable, Hashable, Sendable {
    /// Stable SimpleFIN account id. Upsert key during sync.
    let simplefinId: String
    var name: String
    var institution: Institution?
    var type: AccountType
    var currencyCode: String
    /// Signed balance. Liabilities are negative.
    var balance: Decimal
    var availableBalance: Decimal?
    /// Not provided by SimpleFIN; user-entered later. Used for credit utilization.
    var creditLimit: Decimal?
    /// SimpleFIN `balance-date`.
    var balanceDate: Date
    /// Which provider syncs this account. Defaults to SimpleFIN, so M1 call sites are unchanged.
    var provider: AccountProvider = .simpleFIN
    /// Last digits of the account number (Plaid), when known.
    var mask: String?
    /// The provider's own name for the account. Empty when unknown (demo data), in which case `name` is the original.
    var providerName: String = ""
    /// The user renamed the account; sync updates `providerName` but never `name`.
    var nameIsUserSet: Bool = false
    /// Hidden accounts are excluded from net worth and the default lists; they stay reachable from the Hidden section.
    var isHidden: Bool = false
    /// The user chose the type; sync then stops re-guessing it.
    var typeIsUserSet: Bool = false

    var id: AccountID { AccountID(simplefinId) }

    /// The provider's name, shown small under a custom name; nil when there is nothing different to show.
    var originalName: String? {
        guard nameIsUserSet, !providerName.isEmpty, providerName != name else { return nil }
        return providerName
    }

    /// Single grayscale letter for the institution monogram.
    var monogram: String {
        let source = institution?.name ?? name
        return source.first.map { String($0).uppercased() } ?? "?"
    }

    /// 0...n; > 1 means over the limit. Only for accounts with a positive credit limit.
    var utilization: Double? {
        guard type == .creditCard, let limit = creditLimit, limit > 0 else { return nil }
        let owed = balance < 0 ? -balance : 0
        return Double(truncating: (owed / limit) as NSDecimalNumber)
    }
}

/// A section on the Accounts screen. `type` is the SECTION type (`AccountType.section`), so checking and savings
/// accounts share the Depository group.
struct AccountGroup: Identifiable, Hashable, Sendable {
    let type: AccountType
    let accounts: [Account]

    var id: AccountType { type }
    var total: Decimal { accounts.reduce(Decimal.zero) { $0 + $1.balance } }

    /// Groups in section order, skipping empty groups. Accounts keep their input order.
    static func group(_ accounts: [Account]) -> [AccountGroup] {
        AccountType.sections.compactMap { section in
            let members = accounts.filter { $0.type.section == section }
            return members.isEmpty ? nil : AccountGroup(type: section, accounts: members)
        }
    }
}
