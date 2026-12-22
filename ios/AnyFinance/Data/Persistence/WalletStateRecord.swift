import Foundation
import SwiftData

@Model
final class WalletStateRecord {
    @Attribute(.unique) var key: String
    var isConnected: Bool
    /// Prevents an in-flight sync from resurrecting data after disconnect/reconnect.
    var sessionID: String
    var lastSuccess: Date?
    var lastError: String?

    init() {
        key = "wallet"
        isConnected = false
        sessionID = UUID().uuidString
    }
}
