import Foundation

/// A transaction that was added to Splitwise. Local only (SwiftData `SplitwiseLinkRecord`); the expense itself lives in
/// the user's Splitwise account. Kept after a Disconnect so rows still show the marker.
struct SplitwiseLink: Hashable, Sendable, Identifiable {
    var transactionID: TransactionID
    var expenseID: Int
    /// A real Splitwise group, or nil for a friends-only expense (Splitwise's "group 0").
    var groupID: Int?
    var friendIDs: [Int]
    /// The user's own `owed_share`, in cents (from Splitwise's answer when it gave one).
    var myOwedCents: Int
    var currencyCode: String
    var createdAt: Date
    /// Marked by hand ("Copy & open Splitwise", no API): there is no expense id, group, friends or share, so none of
    /// those fields mean anything and the API (delete, open expense) must never be used for it.
    var isManual = false

    var id: TransactionID { transactionID }
    var myOwedShare: Decimal { Decimal(myOwedCents) / 100 }
    /// The expense's web page; nil for a manual link (there is no expense to open).
    var expenseURL: URL? { isManual ? nil : SplitwiseWeb.expenseURL(id: expenseID) }

    /// A by-hand link: expense id 0, no group, no friends, no share.
    static func manual(transactionID: TransactionID, currencyCode: String, createdAt: Date) -> SplitwiseLink {
        SplitwiseLink(
            transactionID: transactionID, expenseID: 0, groupID: nil, friendIDs: [], myOwedCents: 0,
            currencyCode: currencyCode, createdAt: createdAt, isManual: true
        )
    }
}

enum SplitwiseWeb {
    /// The conventional web page for an expense. Not an OpenAPI field (docs/splitwise.md §7), so it is only ever
    /// opened by the user tapping "Open in Splitwise".
    static func expenseURL(id: Int) -> URL {
        URL(string: "https://secure.splitwise.com/expenses/\(id)") ?? URL(fileURLWithPath: "/")
    }

    /// Where a personal API key is created (docs/splitwise.md §3). We do not issue keys.
    static let appsURL = URL(string: "https://secure.splitwise.com/apps") ?? URL(fileURLWithPath: "/")
}
