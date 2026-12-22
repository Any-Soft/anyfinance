import Foundation

/// Which Plaid host (and which `secret`) a request uses. Items never move between environments.
/// Trial-plan traffic is `.production`; `.sandbox` is free, unlimited, and does not count against the Trial cap.
enum PlaidEnvironment: String, CaseIterable, Identifiable, Hashable, Sendable, Codable {
    case sandbox
    case production

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sandbox: "Sandbox"
        case .production: "Production"
        }
    }

    /// docs/plaid-notes.md §4. HTTPS only; TLS 1.2+; no certificate pinning.
    var baseURL: URL {
        switch self {
        case .sandbox: URL(string: "https://sandbox.plaid.com")!
        case .production: URL(string: "https://production.plaid.com")!
        }
    }

    /// Only Production Items use a lifetime Trial slot.
    var countsAgainstTrial: Bool { self == .production }
}

/// A string that must never be printed, logged or dumped: Plaid `client_id`, `secret`, `access_token`,
/// `public_token`, `link_token`. `description`, `debugDescription` and the reflection mirror are redacted, so
/// `print`, `dump` and string interpolation can't leak it. Read the value with `reveal()` only at the point of use
/// (an HTTP header or body, or a Keychain write).
struct PlaidSecret: Sendable, Hashable, Decodable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let value: String

    init(_ value: String) { self.value = value }

    /// Decodable only (API responses). Deliberately not Encodable, so a secret can't be serialized by accident.
    init(from decoder: Decoder) throws {
        value = try decoder.singleValueContainer().decode(String.self)
    }

    func reveal() -> String { value }
    var isEmpty: Bool { value.isEmpty }

    var description: String { "PlaidSecret(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// The app's Plaid developer credentials for one environment (Sandbox and Production use different secrets).
/// Keychain only (see `PlaidSecretStore`).
struct PlaidClientCredentials: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let clientID: PlaidSecret
    let secret: PlaidSecret

    init(clientID: String, secret: String) {
        self.clientID = PlaidSecret(clientID.trimmingCharacters(in: .whitespacesAndNewlines))
        self.secret = PlaidSecret(secret.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var isComplete: Bool { !clientID.isEmpty && !secret.isEmpty }

    var description: String { "PlaidClientCredentials(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
