import Foundation
import SwiftData

/// Minimal local marker preventing a deleted import from returning on sync. No transaction contents are retained.
@Model
final class TransactionDeletionRecord {
    @Attribute(.unique) var uniqueKey: String = ""
    var accountKey: String = ""
    var providerRaw: String = ""

    init(uniqueKey: String, accountKey: String, providerRaw: String) {
        self.uniqueKey = uniqueKey
        self.accountKey = accountKey
        self.providerRaw = providerRaw
    }
}
