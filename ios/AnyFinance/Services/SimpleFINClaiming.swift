import SwiftUI

// SimpleFIN setup-token claim: the seam for the next step.
//
// This part only defines the protocol and a stub. The real service (Base64-decode the token, POST to
// the claim URL, store the returned access URL in the Keychain) is injected later through
// `EnvironmentValues.simpleFINClaimer`, and `ConnectSimpleFINViewModel` does not change.
//
// Rules for every implementation (AGENTS.md, Security):
// - Never log or print the setup token, the claim URL, or the access URL.
// - Never persist the setup token. The access URL goes to the Keychain only.

enum ClaimOutcome: Hashable, Sendable {
    /// Token claimed and the access URL stored.
    case connected
    /// This build validates input but does not claim yet.
    case notYetAvailable
}

enum ClaimError: Error, Hashable, Sendable, LocalizedError {
    case emptyToken
    /// Not valid Base64, or not an `https://` claim URL.
    case invalidToken
    /// HTTP 403: token missing or already claimed.
    case rejected
    case network
    /// Any other HTTP status (status code only; never the body or URL).
    case unexpectedResponse(status: Int)
    /// 200, but the body isn't an `https://user:password@host/...` URL.
    case invalidAccessURL
    /// Claimed, but the Keychain write failed.
    case storageFailed

    var errorDescription: String? {
        switch self {
        case .emptyToken:
            "Paste a setup token first."
        case .invalidToken:
            "That doesn't look like a SimpleFIN setup token."
        case .rejected:
            "SimpleFIN rejected this token (HTTP 403): it was missing or has already been claimed. "
                + "If you didn't claim it yourself, it may be compromised: disable that token in your "
                + "SimpleFIN Bridge account and create a new one."
        case .network:
            "Couldn't reach SimpleFIN. Check your connection and try again."
        case .unexpectedResponse(let status):
            "SimpleFIN returned an unexpected response (HTTP \(status)). Try again later."
        case .invalidAccessURL:
            "SimpleFIN returned something that isn't a valid secure access URL."
        case .storageFailed:
            "The token was claimed, but the access couldn't be saved securely on this device. "
                + "Create a new setup token and try again."
        }
    }
}

protocol SimpleFINClaiming: Sendable {
    func claim(setupToken: String) async throws -> ClaimOutcome
}

/// Placeholder used until the on-device claim exists. Does nothing and touches no network.
struct DeferredClaimService: SimpleFINClaiming {
    func claim(setupToken: String) async throws -> ClaimOutcome {
        .notYetAvailable
    }
}

private struct SimpleFINClaimerKey: EnvironmentKey {
    static let defaultValue: any SimpleFINClaiming = DeferredClaimService()
}

extension EnvironmentValues {
    var simpleFINClaimer: any SimpleFINClaiming {
        get { self[SimpleFINClaimerKey.self] }
        set { self[SimpleFINClaimerKey.self] = newValue }
    }
}
