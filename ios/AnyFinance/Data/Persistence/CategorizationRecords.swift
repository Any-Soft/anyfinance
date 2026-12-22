import Foundation
import SwiftData

/// "This merchant gets these tags": learned when the user changes or confirms a tag set (milestone 3, a SET since
/// milestone 4). Keyed by the `MerchantNameNormalizer` key, never by display name. One row per merchant; the latest
/// choice wins.
/// Local only, never from a provider. Only touched inside `FinanceDataStore`.
@Model
final class MerchantMemoryRecord {
    @Attribute(.unique) var normalizedMerchant: String
    /// LEGACY single tag (rows from milestone 3). Kept in step with the first of `tagIDs` for older readers; read the
    /// set through `tags`.
    var categoryID: String
    /// The remembered tag ids, in order. Empty on rows written before tag sets: then `categoryID` is the one tag.
    var tagIDs: [String] = []
    var updatedAt: Date

    init(normalizedMerchant: String, tagIDs: [String], updatedAt: Date) {
        self.normalizedMerchant = normalizedMerchant
        self.categoryID = tagIDs.first ?? ""
        self.tagIDs = tagIDs
        self.updatedAt = updatedAt
    }

    /// Migration-free read of the set: a milestone 3 row has only `categoryID`.
    var tags: [String] {
        get { tagIDs.isEmpty ? (categoryID.isEmpty ? [] : [categoryID]) : tagIDs }
        set {
            tagIDs = newValue
            categoryID = newValue.first ?? ""
        }
    }
}
