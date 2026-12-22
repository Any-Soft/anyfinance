import Foundation

/// Everything that can go wrong talking to Splitwise. Messages are fixed strings plus Splitwise's own validation text
/// (already stripped of the key and length-limited by the client). Never embeds the API key, a URL or a header.
enum SplitwiseError: Error, Equatable, Sendable, LocalizedError {
    case notConnected
    /// 401: the key is wrong, expired or revoked.
    case unauthorized
    /// 403: a permission or plan restriction (docs/splitwise.md §2: Splitwise may require Pro).
    case forbidden
    case notFound
    /// 429: `retryAfter` is seconds, already bounded.
    case rateLimited(retryAfter: Int)
    /// 400, or 200 with a non-empty `errors`, or `success: false`.
    case rejected([String])
    case network
    case malformedResponse
    case badStatus(Int)
    case storageFailed

    var errorDescription: String? {
        switch self {
        case .notConnected:
            "Splitwise isn't connected. Paste your API key in Settings."
        case .unauthorized:
            "Splitwise didn't accept this API key. It may be wrong or revoked. Paste a new key in Settings."
        case .forbidden:
            "Splitwise refused this request (HTTP 403). Your account or plan may not allow API access, and Splitwise says it may require Splitwise Pro."
        case .notFound:
            "Splitwise couldn't find that (HTTP 404)."
        case .rateLimited(let seconds):
            "Splitwise is rate limiting requests. Try again in about \(seconds) seconds."
        case .rejected(let messages):
            messages.isEmpty
                ? "Splitwise didn't accept it."
                : "Splitwise didn't accept it: " + messages.joined(separator: "; ")
        case .network:
            "Couldn't reach Splitwise. Check your connection and try again."
        case .malformedResponse:
            "Splitwise returned an answer this app couldn't read."
        case .badStatus(let status):
            "Splitwise returned an unexpected response (HTTP \(status))."
        case .storageFailed:
            "The key couldn't be saved to this device's Keychain."
        }
    }
}
