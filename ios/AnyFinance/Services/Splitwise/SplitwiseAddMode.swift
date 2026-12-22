import Foundation

/// Which "Add to Splitwise" path to take. The API needs a working key AND a plan that allows API writes (Splitwise's
/// self-serve API now effectively needs Splitwise Pro), so the default is manual: copy the details, open the app.
enum SplitwiseAddMode: Equatable, Sendable {
    case api
    case manual(Reason)

    /// Why manual mode is in use.
    enum Reason: Equatable, Sendable {
        /// No key saved: the normal, expected case.
        case noKey
        /// 401: the saved key was refused.
        case keyRejected
        /// 403: the key works but the plan doesn't allow API writes.
        case planRestricted

        /// One sentence for the sheet and the detail.
        var explanation: String {
            switch self {
            case .noKey:
                "Add it by hand: copy the details and paste them into Splitwise."
            case .keyRejected:
                "Splitwise didn't accept your API key. You can still add it by hand: copy the details and paste them into Splitwise."
            case .planRestricted:
                "Splitwise's API needs Splitwise Pro. You can still add it by hand: copy the details and paste them into Splitwise."
            }
        }
    }

    var isManual: Bool { if case .manual = self { true } else { false } }
    var reason: Reason? { if case .manual(let reason) = self { reason } else { nil } }

    /// A rejected key or a restricted plan beats "connected": the API path would only fail again.
    static func select(isConnected: Bool, keyRejected: Bool, planRestricted: Bool) -> SplitwiseAddMode {
        if !isConnected { return .manual(.noKey) }
        if keyRejected { return .manual(.keyRejected) }
        if planRestricted { return .manual(.planRestricted) }
        return .api
    }

    /// The reason to offer manual mode after an API call failed with `error`; nil for errors the API flow should keep
    /// showing normally (network, rate limit, validation, ...).
    static func fallbackReason(for error: SplitwiseError) -> Reason? {
        switch error {
        case .unauthorized: .keyRejected
        case .forbidden: .planRestricted
        case .notConnected: .noKey
        case .notFound, .rateLimited, .rejected, .network, .malformedResponse, .badStatus, .storageFailed: nil
        }
    }
}
