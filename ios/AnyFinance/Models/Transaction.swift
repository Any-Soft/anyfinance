import Foundation

// Note: this module-level `Transaction` shadows `SwiftUI.Transaction` inside AnyFinance.
// Spell it `SwiftUI.Transaction` if the animation type is ever needed.

enum PostingStatus: Hashable, Sendable {
    case pending
    case posted
}

enum TransactionKind: String, CaseIterable, Hashable, Codable, Sendable {
    case regular
    case income
    case transfer

    var title: String {
        switch self {
        case .regular: "Regular"
        case .income: "Income"
        case .transfer: "Transfer"
        }
    }
}

struct Transaction: Identifiable, Hashable, Sendable {
    /// SimpleFIN transaction id. Unique only WITHIN its account (orgs may reuse ids across accounts),
    /// so identity is `id` below, which includes the account.
    let simplefinId: String
    var accountID: AccountID
    /// Signed amount. Negative = money out, positive = money in (SimpleFIN convention).
    var amount: Decimal
    var currencyCode: String
    /// Date used for display and day grouping. Maps from SimpleFIN `posted`
    /// (falling back to `transacted_at` while pending; mapped in the sync step), unless the user chose another day.
    var postedDate: Date
    /// The day the user chose, kept even when the bank's date later matches it; nil while `postedDate` is the bank's.
    private(set) var dateOverride: CalendarDay?
    /// The bank's date while `dateOverride` is set; nil while `postedDate` is the bank's.
    private(set) var bankDate: Date?
    /// SimpleFIN `pending`.
    var isPending: Bool
    /// Editable display name (merchant). Starts as the cleaned bank description.
    var merchant: String
    /// SimpleFIN `description`, untouched.
    var originalDescription: String
    /// The tags, in display order (the first is the "primary" one). Empty = no tags.
    var tags: [TaggedAssignment]
    /// The user chose this set (possibly the empty "No tags"): nothing automatic may touch it.
    var tagsAreUserSet: Bool
    var kind: TransactionKind
    var kindIsUserSet = false
    var kindRuleID: String?
    var kindRuleTitle: String?
    var notes: String?

    /// `categoryID` / `categorySource` are the single-tag spelling kept for call sites that have one tag; `tags`
    /// wins when given. A `.manual` source with no tag means "the user cleared the tags".
    init(
        simplefinId: String, accountID: AccountID, amount: Decimal, currencyCode: String, postedDate: Date,
        isPending: Bool, merchant: String, originalDescription: String,
        categoryID: CategoryID? = nil, categorySource: CategorySource? = nil, tags: [TaggedAssignment]? = nil,
        kind: TransactionKind, notes: String? = nil
    ) {
        self.simplefinId = simplefinId
        self.accountID = accountID
        self.amount = amount
        self.currencyCode = currencyCode
        self.postedDate = postedDate
        self.isPending = isPending
        self.merchant = merchant
        self.originalDescription = originalDescription
        if let tags {
            self.tags = tags
            self.tagsAreUserSet = categorySource == .manual || tags.contains { $0.source == .manual }
        } else if let categoryID {
            self.tags = [TaggedAssignment(tagID: categoryID, source: categorySource ?? .rule)]
            self.tagsAreUserSet = categorySource == .manual
        } else {
            self.tags = []
            self.tagsAreUserSet = categorySource == .manual
        }
        self.kind = kind
        self.notes = notes
    }

    /// Per-account composite (`TransactionKey`): what SwiftUI selection, navigation and persistence key on.
    var id: TransactionID {
        TransactionID(TransactionKey.make(accountID: accountID.rawValue, transactionID: simplefinId))
    }
    /// The date the bank reported, whether or not the user moved the transaction.
    var originalDate: Date { bankDate ?? postedDate }
    var status: PostingStatus { isPending ? .pending : .posted }
    var isInflow: Bool { amount > 0 }
    var tagIDs: [CategoryID] { tags.map(\.tagID) }
    /// First manual tag, else the first tag: for call sites that still want one tag.
    var primaryTagID: CategoryID? { (tags.first { $0.source == .manual } ?? tags.first)?.tagID }
    /// Read-only single-tag spelling of `primaryTagID`.
    var categoryID: CategoryID? { primaryTagID }
    /// Why the tag set is what it is: `.manual` when the user chose it (even "No tags"), else the automatic source of
    /// its first tag; nil with no tags.
    var tagSource: CategorySource? {
        if tagsAreUserSet || tags.contains(where: { $0.source == .manual }) { return .manual }
        return tags.first?.source
    }
    var categorySource: CategorySource? { tagSource }
    /// AI-assigned tags without a manual override; retained as provenance for merchant learning.
    var isSuggested: Bool { tagSource == .suggestion && !tags.isEmpty }

    /// Moves the transaction to `day`, or back to the bank's date for nil. `timeZone` must be the one the day is
    /// grouped in; `FinanceStore` resolves loaded overrides in its own calendar's.
    mutating func setDateOverride(_ day: CalendarDay?, timeZone: TimeZone = .current) {
        let original = originalDate
        dateOverride = day
        postedDate = day?.date(in: timeZone) ?? original
        bankDate = day == nil ? nil : original
    }

    mutating func setKind(_ kind: TransactionKind, rule: CategorizationRule? = nil) {
        self.kind = kind
        kindIsUserSet = rule == nil
        kindRuleID = rule?.id
        kindRuleTitle = rule?.title
    }

    /// Replaces the set with the user's choice (possibly empty): manual and locked.
    mutating func setManualTags(_ ids: [CategoryID]) {
        tags = Self.unique(ids).map { TaggedAssignment(tagID: $0, source: .manual) }
        tagsAreUserSet = true
    }
    /// Replaces the set with an automatic one (memory / suggestion). Only for sets the policy allows.
    mutating func setAutomaticTags(_ ids: [CategoryID], source: CategorySource, rule: CategorizationRule? = nil) {
        tags = Self.unique(ids).map {
            TaggedAssignment(tagID: $0, source: source,
                             ruleID: source == .rule ? rule?.id : nil,
                             ruleTitle: source == .rule ? rule?.title : nil)
        }
        tagsAreUserSet = false
    }

    static func unique(_ ids: [CategoryID]) -> [CategoryID] {
        var seen = Set<CategoryID>()
        return ids.filter { seen.insert($0).inserted }
    }
}

/// One day's worth of transactions for the grouped list.
struct TransactionDay: Identifiable, Hashable, Sendable {
    let day: Date
    let transactions: [Transaction]

    var id: Date { day }

    /// Net movement for the day, ignoring transfers between the user's own accounts.
    var total: Decimal {
        transactions.reduce(Decimal.zero) { $0 + ($1.kind == .transfer ? 0 : $1.amount) }
    }

    /// Newest day first; newest transaction first within a day.
    static func group(_ transactions: [Transaction], calendar: Calendar = .current) -> [TransactionDay] {
        let grouped = Dictionary(grouping: transactions) { calendar.startOfDay(for: $0.postedDate) }
        return grouped.keys.sorted(by: >).map { day in
            let sorted = (grouped[day] ?? []).sorted { $0.postedDate > $1.postedDate }
            return TransactionDay(day: day, transactions: sorted)
        }
    }
}
