import Foundation

/// Non-secret Plaid preferences: environment, redirect URI, and the stable `client_user_id`.
/// `UserDefaults` is fine for these. It must NEVER hold a `client_id`, `secret`, `access_token`, or any token
/// (a test enforces that nothing else is written).
protocol PlaidSettingsStore: Sendable {
    var environment: PlaidEnvironment { get nonmutating set }
    /// Exact HTTPS Universal Link allowlisted in the Plaid Dashboard.
    var redirectURI: String { get nonmutating set }
    /// Stable per-install id sent as `user.client_user_id`. A random UUID, not a secret.
    func clientUserID() -> String
}

final class UserDefaultsPlaidSettings: PlaidSettingsStore, @unchecked Sendable {
    static let defaultRedirectURI = "https://anysoft.ai/anyfinance/plaid/oauth"
    enum Key {
        static let environment = "plaid.environment"
        static let redirectURI = "plaid.redirectURI"
        static let clientUserID = "plaid.clientUserID"
        static let all = [environment, redirectURI, clientUserID]
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var environment: PlaidEnvironment {
        get { defaults.string(forKey: Key.environment).flatMap(PlaidEnvironment.init(rawValue:)) ?? .sandbox }
        set { defaults.set(newValue.rawValue, forKey: Key.environment) }
    }

    var redirectURI: String {
        get {
            let saved = defaults.string(forKey: Key.redirectURI)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return saved.flatMap { $0.isEmpty ? nil : $0 } ?? Self.defaultRedirectURI
        }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.redirectURI) }
    }

    func clientUserID() -> String {
        if let existing = defaults.string(forKey: Key.clientUserID), !existing.isEmpty { return existing }
        let created = UUID().uuidString
        defaults.set(created, forKey: Key.clientUserID)
        return created
    }
}

/// Volatile settings for tests and previews.
final class InMemoryPlaidSettings: PlaidSettingsStore, @unchecked Sendable {
    private let lock = NSLock()
    private var env: PlaidEnvironment = .sandbox
    private var redirect = ""
    private var userID = "TEST-CLIENT-USER-ID"

    init() {}

    var environment: PlaidEnvironment {
        get { lock.withLock { env } }
        set { lock.withLock { env = newValue } }
    }

    var redirectURI: String {
        get { lock.withLock { redirect } }
        set { lock.withLock { redirect = newValue } }
    }

    func clientUserID() -> String { lock.withLock { userID } }
}
