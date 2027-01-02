import Foundation
import SwiftData

// SwiftData persistence models. They are classes for the store; the rest of the app keeps using the
// plain value types in Models/ (`Account`, `Transaction`, `Category`), mapped by `toDomain()`.
// Records are only touched inside `FinanceDataStore` (a `@ModelActor`), never from views.
//
// IDENTITY (dedupe keys; see also `TransactionKey`):
//   InstitutionRecord.key          v1 org.id ?? org.domain ?? sfin-url, or v2 conn_id
//   AccountRecord.simplefinId      the app-wide account key. SimpleFIN accounts: the SimpleFIN account id (unchanged
//                                  from M1). Plaid accounts: "plaid:<account_id>" (namespaced, so ids can't collide).
//                                  The provider's own id is `providerAccountId`; `providerRaw` says which provider.
//   TransactionRecord.uniqueKey    (account id, transaction id): transaction ids are only unique per account
//   CategoryRecord.id / RuleRecord.id   local ids (categories and rules never come from SimpleFIN)
//   TagGroupRecord.id              local id
//   TransactionTagRecord.assignmentKey   "<transaction uniqueKey>|<tag id>": one row per tag on a transaction

@Model
final class InstitutionRecord {
    @Attribute(.unique) var key: String
    var name: String
    var domain: String?
    var sfinURL: String?
    var url: String?
    @Relationship(inverse: \AccountRecord.institution) var accounts: [AccountRecord] = []

    init(key: String, name: String, domain: String?, sfinURL: String?, url: String?) {
        self.key = key
        self.name = name
        self.domain = domain
        self.sfinURL = sfinURL
        self.url = url
    }
}

@Model
final class AccountRecord {
    @Attribute(.unique) var simplefinId: String
    var name: String
    var currencyCode: String
    var typeRaw: String
    /// True once the user has chosen the type; sync then stops re-guessing it.
    var typeIsUserSet: Bool
    var balance: Decimal
    var availableBalance: Decimal?
    var creditLimit: Decimal?
    var balanceDate: Date
    var connectionID: String?
    var lastSeenAt: Date
    // Milestone 2. New attributes carry defaults so SwiftData migrates existing stores lightly: old rows read as
    // `simplefin` / `owned`, and `providerAccountId` is backfilled from `simplefinId` (`backfillProviderFields`).
    /// `AccountProvider.rawValue`. Exactly one provider owns an account.
    var providerRaw: String = "simplefin"
    /// The provider's own account id (SimpleFIN account id, or Plaid `account_id`).
    var providerAccountId: String = ""
    /// Plaid Item this account belongs to (Plaid accounts only).
    var plaidItemID: String?
    /// Encoded FinanceKit history cursor; advanced atomically with its imported transactions.
    var walletTransactionToken: Data?
    /// Last digits of the account number when the provider gives them.
    var mask: String?
    /// `AccountOwnership.rawValue`. Only `owned` accounts are shown and counted in net worth.
    var ownershipRaw: String = "owned"
    /// For `superseded` / `undecided`: the app key of the other provider's account for the same real account.
    var matchedAccountKey: String?
    // Milestone 4: user overrides sync never overwrites. Defaults keep the migration lightweight; `providerName` is
    // backfilled from `name` once (`backfillAccountFields`).
    /// The provider's own name. Sync always refreshes it; `name` follows it only until the user renames (`nameIsUserSet`).
    var providerName: String = ""
    var nameIsUserSet: Bool = false
    /// Excluded from net worth and default lists; still synced.
    var isHidden: Bool = false
    @Relationship var institution: InstitutionRecord?
    @Relationship(deleteRule: .cascade, inverse: \BalanceSnapshotRecord.account)
    var snapshots: [BalanceSnapshotRecord] = []
    @Relationship(deleteRule: .cascade, inverse: \TransactionRecord.account)
    var transactions: [TransactionRecord] = []

    init(
        simplefinId: String, name: String, currencyCode: String, type: AccountType,
        balance: Decimal, availableBalance: Decimal?, balanceDate: Date,
        connectionID: String?, lastSeenAt: Date
    ) {
        self.simplefinId = simplefinId
        self.providerAccountId = simplefinId
        self.name = name
        self.providerName = name
        self.currencyCode = currencyCode
        self.typeRaw = type.rawValue
        self.typeIsUserSet = false
        self.balance = balance
        self.availableBalance = availableBalance
        self.creditLimit = nil
        self.balanceDate = balanceDate
        self.connectionID = connectionID
        self.lastSeenAt = lastSeenAt
    }

    func toDomain() -> Account {
        Account(
            simplefinId: simplefinId,
            name: name,
            institution: institution.map { Institution(id: $0.key, name: $0.name, domain: $0.domain) },
            type: AccountType(rawValue: typeRaw) ?? .other,
            currencyCode: currencyCode,
            balance: balance,
            availableBalance: availableBalance,
            creditLimit: creditLimit,
            balanceDate: balanceDate,
            provider: AccountProvider(rawValue: providerRaw) ?? .simpleFIN,
            mask: mask,
            providerName: providerName,
            nameIsUserSet: nameIsUserSet,
            isHidden: isHidden,
            typeIsUserSet: typeIsUserSet
        )
    }

    var type: AccountType {
        get { AccountType(rawValue: typeRaw) ?? .other }
        set { typeRaw = newValue.rawValue }
    }

    var provider: AccountProvider {
        get { AccountProvider(rawValue: providerRaw) ?? .simpleFIN }
        set { providerRaw = newValue.rawValue }
    }

    var ownership: AccountOwnership {
        get { AccountOwnership(rawValue: ownershipRaw) ?? .owned }
        set { ownershipRaw = newValue.rawValue }
    }
}

/// One row per account per successful sync: balance history for the net-worth chart.
@Model
final class BalanceSnapshotRecord {
    var accountSimplefinId: String
    var timestamp: Date
    var balance: Decimal
    var availableBalance: Decimal?
    var account: AccountRecord?

    init(accountSimplefinId: String, timestamp: Date, balance: Decimal, availableBalance: Decimal?) {
        self.accountSimplefinId = accountSimplefinId
        self.timestamp = timestamp
        self.balance = balance
        self.availableBalance = availableBalance
    }
}

@Model
final class TransactionRecord {
    @Attribute(.unique) var uniqueKey: String
    /// SimpleFIN transaction id (unique only within the account).
    var simplefinId: String
    /// Denormalised so fetches can filter by account without faulting the relationship.
    var accountSimplefinId: String
    var amount: Decimal
    var currencyCode: String
    /// The bank's date. Sync refreshes it and uses it for pruning; a user's choice lives in `dateOverride`.
    var postedDate: Date
    /// `CalendarDay.storage` of the day the user chose, or nil for the bank's. Sync never writes it.
    var dateOverride: String?
    var transactedAt: Date?
    var isPending: Bool
    /// SimpleFIN `description`; refreshed on every sync.
    var originalDescription: String
    /// Display name. Follows the description until the user edits it (`merchantIsUserSet`).
    var merchant: String
    var merchantIsUserSet: Bool
    /// LEGACY (single tag, before milestone 4). New writes go to `TransactionTagRecord`; `backfillTagAssignments` copies
    /// a leftover value into a join row and clears it. Nothing reads it except that backfill.
    var categoryID: String?
    /// True once the user chose the tag SET (even the empty "No tags"); rules, memory, AI and sync then leave it alone.
    var categoryIsUserSet: Bool
    var kindRaw: String
    /// Manual transaction type survives provider corrections. Default preserves existing stores.
    var kindIsUserSet: Bool = false
    /// The type and the tags may have different provenance, including no tags at all.
    var kindRuleID: String?
    var kindRuleTitle: String?
    var hasLocalKind: Bool { kindIsUserSet || kindRuleID != nil }
    var notes: String?
    var firstSeenAt: Date
    /// Nil on migrated history; only newly imported records are eligible for automatic AI.
    var aiTaggingPending: Bool? = nil
    /// Changes on every tag edit, including choosing the same tags again.
    var tagRevision: UUID? = nil
    /// `AccountProvider.rawValue` of the account this came from.
    var providerRaw: String = "simplefin"
    /// Plaid: the id of the pending transaction this posted one replaced (`pending_transaction_id`).
    var plaidPendingTransactionId: String?
    /// Plaid `personal_finance_category` as received, kept for debugging and re-mapping.
    var plaidCategoryPrimary: String?
    var plaidCategoryDetailed: String?
    // Milestone 3. Default so existing stores migrate lightly. Empty = written before sources existed; read it
    // through `categorySource`, which resolves that case (see `CategorySource.resolve`).
    /// LEGACY: `CategorySource.rawValue` of the single `categoryID`. Per-tag sources now live on `TransactionTagRecord`.
    var categorySourceRaw: String = ""
    var account: AccountRecord?

    init(
        uniqueKey: String, simplefinId: String, accountSimplefinId: String, amount: Decimal,
        currencyCode: String, postedDate: Date, transactedAt: Date?, isPending: Bool,
        originalDescription: String, merchant: String, categoryID: String?, kind: TransactionKind,
        firstSeenAt: Date
    ) {
        self.uniqueKey = uniqueKey
        self.simplefinId = simplefinId
        self.accountSimplefinId = accountSimplefinId
        self.amount = amount
        self.currencyCode = currencyCode
        self.postedDate = postedDate
        self.transactedAt = transactedAt
        self.isPending = isPending
        self.originalDescription = originalDescription
        self.merchant = merchant
        self.merchantIsUserSet = false
        self.categoryID = categoryID
        self.categoryIsUserSet = false
        self.kindRaw = kind.rawValue
        self.notes = nil
        self.firstSeenAt = firstSeenAt
        self.aiTaggingPending = true
    }

    /// Resolved legacy source (only used by the one-time backfill): nil for an uncategorized row; legacy rows resolve to
    /// `manual` / `rule`, never `suggestion`.
    var legacyCategorySource: CategorySource? {
        CategorySource.resolve(raw: categorySourceRaw, hasCategory: categoryID != nil, isUserSet: categoryIsUserSet)
    }

    func setKind(_ kind: TransactionKind, rule: CategorizationRule? = nil) {
        kindRaw = kind.rawValue
        kindIsUserSet = rule == nil
        kindRuleID = rule?.id
        kindRuleTitle = rule?.title
        // Invalidate any pending AI response based on the previous type.
        tagRevision = UUID()
    }

    func toDomain(tags: [TaggedAssignment] = []) -> Transaction {
        var transaction = Transaction(
            simplefinId: simplefinId,
            accountID: AccountID(accountSimplefinId),
            amount: amount,
            currencyCode: currencyCode,
            postedDate: postedDate,
            isPending: isPending,
            merchant: merchant,
            originalDescription: originalDescription,
            categorySource: categoryIsUserSet ? .manual : nil,
            tags: tags,
            kind: TransactionKind(rawValue: kindRaw) ?? .regular,
            notes: notes
        )
        transaction.setDateOverride(dateOverride.flatMap(CalendarDay.init(storage:)))
        transaction.kindIsUserSet = kindIsUserSet
        transaction.kindRuleID = kindRuleID
        transaction.kindRuleTitle = kindRuleTitle
        return transaction
    }
}

@Model
final class CategoryRecord {
    @Attribute(.unique) var id: String
    var name: String
    var colorRaw: String
    /// Optional so rows seeded before emoji existed still load (lightweight migration); nil falls back to the default.
    var emoji: String?
    var sortOrder: Int
    /// `TagGroupRecord.id`, or nil = ungrouped. Plain id (not a relationship) so deleting a group just clears it.
    var groupID: String?
    /// nil preserves inclusion for stores created before this setting existed.
    var includesInSpending: Bool?

    init(id: String, name: String, color: TagColor, emoji: String?, sortOrder: Int, groupID: String? = nil, includesInSpending: Bool = true) {
        self.id = id
        self.name = name
        self.colorRaw = color.rawValue
        self.emoji = emoji
        self.sortOrder = sortOrder
        self.groupID = groupID
        self.includesInSpending = includesInSpending
    }

    func toDomain() -> Category {
        Category(
            id: CategoryID(id),
            name: name,
            color: TagColor(rawValue: colorRaw) ?? .gray,
            emoji: emoji,
            groupID: groupID.map { TagGroupID($0) },
            includesInSpending: includesInSpending ?? true
        )
    }
}

/// A name rule assigns a complete tag set. The original single-tag column remains for migration.
/// Edited in Settings; applied during sync or explicitly to existing transactions.
@Model
final class RuleRecord {
    @Attribute(.unique) var id: String
    var name: String
    var pattern: String
    var matchRaw: String
    var categoryID: String
    var categoryIDs: [String] = []
    var kindRaw: String?
    var accountIDs: [String] = []
    var createdAt: Date
    var priority: Int? = nil

    init(id: String = UUID().uuidString, name: String, pattern: String, match: CategorizationRule.Match, categoryID: String, createdAt: Date) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.matchRaw = match.rawValue
        self.categoryID = categoryID
        self.createdAt = createdAt
    }

    func toRule() -> CategorizationRule {
        CategorizationRule(
            pattern: pattern,
            match: CategorizationRule.Match(rawValue: matchRaw) ?? .contains,
            categoryIDs: categoryIDs.isEmpty && !categoryID.isEmpty ? [categoryID] : categoryIDs,
            kind: kindRaw.flatMap(TransactionKind.init(rawValue:)),
            id: id, name: name, createdAt: createdAt, accountIDs: accountIDs, priority: priority
        )
    }
}

/// Single row: when sync last worked, and the last (sanitized) problem.
@Model
final class SyncStateRecord {
    @Attribute(.unique) var key: String
    var lastSuccess: Date?
    var lastAttempt: Date?
    var lastError: String?
    var warnings: [String]

    init(key: String = "default") {
        self.key = key
        self.warnings = []
    }
}
