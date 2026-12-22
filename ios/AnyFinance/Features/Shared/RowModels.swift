import Foundation

// Builders from domain values to the display models the design-system components draw. All pure: no SwiftUI.

extension AmountKind {
    init(transactionKind: TransactionKind) {
        self = transactionKind == .transfer ? .transfer : .transaction
    }
}

extension TagPillModel {
    /// `nil` is the neutral "No tags" pill.
    init(category: Category?) {
        guard let category else {
            self = .uncategorized
            return
        }
        self.init(emoji: category.emoji, name: category.name, color: category.color)
    }

    /// Tag pills only represent tags; transaction type is shown beside the amount and in details.
    static func pills(for transaction: Transaction, categories: [CategoryID: Category]) -> [TagPillModel] {
        transaction.tagIDs.compactMap { id in
            categories[id].map {
                TagPillModel(emoji: $0.emoji, name: $0.name, color: $0.color)
            }
        }
    }

    /// First pill only (single-tag spelling, for call sites that have one category).
    init(transaction: Transaction, category: Category?) {
        if let category {
            self.init(category: category)
        } else {
            self = .uncategorized
        }
    }
}

/// Which of a transaction's pills a row draws, and which collapse into one "+N" pill. Up to two pills fit the dense one
/// line rows; when even two don't fit, the row falls back to one pill plus "+N", then to "+N" alone,
/// before it would ever wrap. A single tag is never hidden.
struct TagPillLayout: Hashable, Sendable {
    enum Density: CaseIterable, Sendable {
        /// Up to two pills, then "+N" for the rest.
        case full
        /// One pill, then "+N".
        case compact
        /// "+N" only (all tags collapsed).
        case countOnly
    }

    static let fullLimit = 2

    let visible: [TagPillModel]
    let hidden: [TagPillModel]

    init(_ tags: [TagPillModel], density: Density) {
        let limit: Int
        switch density {
        case .full: limit = Self.fullLimit
        case .compact: limit = 1
        // Hiding the only tag would leave the row saying nothing: one tag always shows.
        case .countOnly: limit = tags.count <= 1 ? 1 : 0
        }
        visible = Array(tags.prefix(limit))
        hidden = Array(tags.dropFirst(limit))
    }

    /// The "+N" count; 0 means no overflow pill.
    var overflowCount: Int { hidden.count }
}

extension TransactionRowModel {
    init(
        _ transaction: Transaction, categories: [CategoryID: Category], accountName: String?, isInSplitwise: Bool = false
    ) {
        self.init(
            id: transaction.id,
            merchant: transaction.merchant,
            accountName: accountName,
            tags: TagPillModel.pills(for: transaction, categories: categories),
            amount: transaction.amount,
            currencyCode: transaction.currencyCode,
            isPending: transaction.isPending,
            amountKind: AmountKind(transactionKind: transaction.kind),
            isInSplitwise: isInSplitwise
        )
    }

    /// Single-tag spelling (previews and older call sites).
    init(_ transaction: Transaction, category: Category?, accountName: String?) {
        self.init(
            id: transaction.id,
            merchant: transaction.merchant,
            accountName: accountName,
            tags: category.map { [TagPillModel(category: $0)] } ?? [],
            amount: transaction.amount,
            currencyCode: transaction.currencyCode,
            isPending: transaction.isPending,
            amountKind: AmountKind(transactionKind: transaction.kind)
        )
    }
}

extension AccountRowModel {
    init(_ account: Account) {
        self.init(
            id: account.id,
            name: account.name,
            subtitle: [account.institution?.name, account.type.singularTitle].compactMap { $0 }.joined(separator: " · "),
            monogram: account.monogram,
            isHidden: account.isHidden,
            balance: account.balance,
            currencyCode: account.currencyCode,
            utilizationText: account.utilization.map { "\($0.formatted(.percent.precision(.fractionLength(0)))) used" }
        )
    }
}
