import Foundation

struct WalletConnectionInfo: Sendable, Equatable {
    var isConnected = false
    var sessionID = ""
    var lastSuccess: Date?
    var lastError: String?
    var accountCount = 0
    var transactionCount = 0
}
