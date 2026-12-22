import Foundation
import SwiftData

// Milestone 5: the local link between a transaction and the Splitwise expense made from it. Touched only inside
// `FinanceDataStore` (extension in FinanceDataStore+Splitwise.swift). Nothing here is secret (the API key lives only in
// the Keychain). Every attribute has a default, so adding this model is a lightweight migration.
//
// IDENTITY
//   SplitwiseLinkRecord.transactionKey    TransactionKey (the same composite `TransactionRecord.uniqueKey` uses)
//
// Keyed by plain string rather than a relationship, like `TransactionTagRecord`, so a removed transaction never leaves
// a dangling reference the store can't clean up by key. One link per transaction: "Add again" replaces it.

@Model
final class SplitwiseLinkRecord {
    @Attribute(.unique) var transactionKey: String = ""
    var expenseID: Int = 0
    /// 0 = a friends-only expense (Splitwise's "group 0").
    var groupID: Int = 0
    var friendIDs: [Int] = []
    var myOwedCents: Int = 0
    var currencyCode: String = ""
    var createdAt: Date = Date.distantPast
    /// Marked by hand (no API, no expense id). New attribute with a default: lightweight migration.
    var isManual: Bool = false

    init(
        transactionKey: String, expenseID: Int, groupID: Int, friendIDs: [Int], myOwedCents: Int,
        currencyCode: String, createdAt: Date, isManual: Bool = false
    ) {
        self.transactionKey = transactionKey
        self.expenseID = expenseID
        self.groupID = groupID
        self.friendIDs = friendIDs
        self.myOwedCents = myOwedCents
        self.currencyCode = currencyCode
        self.createdAt = createdAt
        self.isManual = isManual
    }

    func toDomain() -> SplitwiseLink {
        SplitwiseLink(
            transactionID: TransactionID(transactionKey), expenseID: expenseID,
            groupID: groupID == 0 ? nil : groupID, friendIDs: friendIDs,
            myOwedCents: myOwedCents, currencyCode: currencyCode, createdAt: createdAt, isManual: isManual
        )
    }

    func apply(_ link: SplitwiseLink) {
        expenseID = link.expenseID
        groupID = link.groupID ?? 0
        friendIDs = link.friendIDs
        myOwedCents = link.myOwedCents
        currencyCode = link.currencyCode
        createdAt = link.createdAt
        isManual = link.isManual
    }
}
