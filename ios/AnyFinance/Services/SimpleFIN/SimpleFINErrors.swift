import Foundation

/// Failures while talking to `/accounts` or persisting its result. Messages are fixed strings:
/// they never embed server text, URLs, or credentials, so they are safe to show and to store.
enum SimpleFINFetchError: Error, Equatable, Sendable, LocalizedError {
    /// The Keychain item couldn't be read (e.g. device not yet unlocked after boot).
    case credentialsUnavailable
    /// The stored access URL isn't a valid `https://user:password@host/...` URL.
    case invalidAccessURL
    /// Local daily cap reached. No network call was made.
    case rateLimited(nextAllowed: Date?)
    /// HTTP 402.
    case paymentRequired
    /// HTTP 403: the access URL was revoked or is wrong.
    case authFailed
    case badStatus(Int)
    case malformedResponse
    /// `mayHaveReachedServer` decides whether the attempt counts against the daily cap.
    case network(mayHaveReachedServer: Bool)
    /// SwiftData save/fetch failed after a successful download.
    case storage

    var errorDescription: String? {
        switch self {
        case .credentialsUnavailable:
            "The saved SimpleFIN access couldn't be read yet. Unlock the device and try again."
        case .invalidAccessURL:
            "The saved SimpleFIN access is invalid. Reconnect with a new setup token."
        case .rateLimited:
            "SimpleFIN's daily request limit has been reached."
        case .paymentRequired:
            "SimpleFIN says payment is required. Check your SimpleFIN Bridge subscription."
        case .authFailed:
            "SimpleFIN rejected the saved access. It may have been revoked. Reconnect with a new setup token."
        case .badStatus(let status):
            "SimpleFIN returned an unexpected response (HTTP \(status))."
        case .malformedResponse:
            "SimpleFIN returned data this app couldn't read."
        case .network:
            "Couldn't reach SimpleFIN. Check your connection."
        case .storage:
            "Couldn't save the synced data on this device."
        }
    }
}
