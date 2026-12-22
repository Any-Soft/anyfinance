import Foundation

/// Plaid's error body: `{ "error_type", "error_code", "error_message", ... }`. Only the type and code are kept;
/// the human-readable text shown to the user comes from fixed strings below, never from the server body.
struct PlaidAPIError: Error, Equatable, Hashable, Sendable {
    let httpStatus: Int
    let errorType: String
    let errorCode: String

    static let loginRequired = "ITEM_LOGIN_REQUIRED"
    static let mutationDuringPagination = "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION"

    var isLoginRequired: Bool { errorCode == Self.loginRequired }
    var isMutationDuringPagination: Bool { errorCode == Self.mutationDuringPagination }

    /// Item is already gone at Plaid, so a local disconnect can proceed.
    var isItemAlreadyRemoved: Bool {
        errorCode == "ITEM_NOT_FOUND" || errorCode == "INVALID_ACCESS_TOKEN"
    }
}

/// Everything that can go wrong talking to Plaid. Messages are fixed strings: no URLs, tokens, ids or server text.
enum PlaidError: Error, Equatable, Sendable, LocalizedError {
    case missingCredentials(PlaidEnvironment)
    case missingAccessToken
    case network
    case malformedResponse
    case badStatus(Int)
    case api(PlaidAPIError)
    case trialLimitReached
    case storageFailed
    case linkFailed
    case syncRetriesExhausted

    var errorDescription: String? {
        switch self {
        case .missingCredentials(let environment):
            "Enter your Plaid client ID and \(environment.title) secret in Settings first."
        case .missingAccessToken:
            "The saved access for this bank is missing from the Keychain. Disconnect it and link it again."
        case .network:
            "Couldn't reach Plaid. Check your connection and try again."
        case .malformedResponse:
            "Plaid returned a response this app couldn't read."
        case .badStatus(let status):
            "Plaid returned an unexpected response (HTTP \(status))."
        case .api(let error):
            Self.message(for: error)
        case .trialLimitReached:
            PlaidLinkGate.blockedMessage
        case .storageFailed:
            "The bank was linked, but its access couldn't be saved securely on this device."
        case .linkFailed:
            "Plaid Link couldn't finish. Try again."
        case .syncRetriesExhausted:
            "Plaid kept changing the data while syncing. Pull to refresh to try again."
        }
    }

    private static func message(for error: PlaidAPIError) -> String {
        switch error.errorCode {
        case PlaidAPIError.loginRequired:
            return "This bank needs you to sign in again. Use Reconnect in Settings."
        case "INVALID_API_KEYS", "INVALID_CLIENT_ID", "INVALID_SECRET", "UNAUTHORIZED_ENVIRONMENT":
            return "Plaid rejected the saved client ID or secret for this environment. Check them in Settings."
        case "RATE_LIMIT_EXCEEDED":
            return "Plaid is rate limiting requests. Try again in a few minutes."
        case "INVALID_REDIRECT_URI", "INVALID_FIELD":
            return "Plaid rejected the redirect URI. It must be an HTTPS Universal Link allowlisted in the Plaid Dashboard."
        default:
            return "Plaid reported a problem (\(error.errorCode.prefix(60)))."
        }
    }
}
