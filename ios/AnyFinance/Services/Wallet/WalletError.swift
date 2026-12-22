import Foundation

enum WalletError: LocalizedError {
    case unavailable, denied, busy, syncFailed, storageFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: "Apple Wallet financial data isn't available on this device. Use an eligible iPhone with supported accounts in Wallet."
        case .denied: "Wallet access is off. Allow Wallet access for AnyFinance in iOS Settings, then connect again."
        case .busy: "Wallet is already syncing. Please try again when it finishes."
        case .syncFailed: "Couldn't sync Apple Wallet. Check Wallet access in Settings and try again."
        case .storageFailed: "Couldn't save the Wallet connection on this device. Please try again."
        }
    }
}
