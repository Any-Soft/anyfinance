import Foundation
import Security

/// Where Plaid secrets live. The real implementation is the Keychain; tests use `InMemoryPlaidSecretStore`.
/// Holds ONLY: the per-environment `client_id` + `secret`, and each Item's `access_token` keyed by `item_id`.
/// (`item_id` is not a secret; it is only the lookup key.)
protocol PlaidSecretStore: Sendable {
    func hasCredentials(for environment: PlaidEnvironment) -> Bool
    func loadCredentials(for environment: PlaidEnvironment) throws -> PlaidClientCredentials?
    func saveCredentials(_ credentials: PlaidClientCredentials, for environment: PlaidEnvironment) throws
    /// Idempotent.
    func deleteCredentials(for environment: PlaidEnvironment) throws

    func hasAccessToken(itemID: String) -> Bool
    func loadAccessToken(itemID: String) throws -> PlaidSecret?
    func saveAccessToken(_ token: PlaidSecret, itemID: String) throws
    /// Idempotent.
    func deleteAccessToken(itemID: String) throws
}

/// Non-secret, but it must survive reinstalls: the Trial cap is lifetime. Keychain items outlive an app delete,
/// a `UserDefaults` value does not. Holds a list of Production `item_id`s ever created.
protocol PlaidTrialLedgerStorage: Sendable {
    func load() throws -> PlaidTrialLedger
    func save(_ ledger: PlaidTrialLedger) throws
}

// MARK: - Keychain

/// Keychain-backed `PlaidSecretStore` (generic password items), same rules as `KeychainSimpleFINStore`:
/// - `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (background refresh can read it after first unlock; it
///   never migrates to another device or a backup restore).
/// - `kSecAttrSynchronizable = false` (never iCloud Keychain).
/// - Never logs or embeds a value in an error.
///
/// Items: service `com.anysoft.anyfinance.plaid`; account `credentials.<environment>` (JSON of client id + secret)
/// or `access-token.<item_id>`.
///
/// Unsigned simulator builds (CODE_SIGNING_ALLOWED=NO, as in CI) have no Keychain entitlement, so CI exercises
/// the attribute builders below and a fake store, not real Keychain I/O.
struct KeychainPlaidStore: PlaidSecretStore, PlaidTrialLedgerStorage {
    static let service = "com.anysoft.anyfinance.plaid"
    static let ledgerAccount = "trial-ledger"
    static let accessibility: String = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

    static func credentialsAccount(_ environment: PlaidEnvironment) -> String { "credentials.\(environment.rawValue)" }
    static func accessTokenAccount(itemID: String) -> String { "access-token.\(itemID)" }

    static func identityQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false,
        ]
    }

    /// Full attribute set for adding an item. Exposed so tests can assert the security attributes.
    static func addAttributes(account: String, value: Data) -> [String: Any] {
        var attributes = identityQuery(account: account)
        attributes[kSecValueData as String] = value
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecAttrSynchronizable as String] = false
        return attributes
    }

    // MARK: Generic item helpers

    private func exists(account: String) -> Bool {
        var query = Self.identityQuery(account: account)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = false
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    private func read(account: String) throws -> Data? {
        var query = Self.identityQuery(account: account)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw CredentialStoreError.corrupted }
            return data
        case errSecItemNotFound:
            return nil
        default:
            throw CredentialStoreError.keychain(status)
        }
    }

    private func write(account: String, data: Data) throws {
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(Self.identityQuery(account: account) as CFDictionary, update as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let addStatus = SecItemAdd(Self.addAttributes(account: account, value: data) as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw CredentialStoreError.keychain(addStatus) }
        default:
            throw CredentialStoreError.keychain(updateStatus)
        }
    }

    private func remove(account: String) throws {
        let status = SecItemDelete(Self.identityQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.keychain(status)
        }
    }

    // MARK: Credentials

    private struct StoredCredentials: Codable {
        var clientID: String
        var secret: String
    }

    func hasCredentials(for environment: PlaidEnvironment) -> Bool {
        exists(account: Self.credentialsAccount(environment))
    }

    func loadCredentials(for environment: PlaidEnvironment) throws -> PlaidClientCredentials? {
        guard let data = try read(account: Self.credentialsAccount(environment)) else { return nil }
        guard let stored = try? JSONDecoder().decode(StoredCredentials.self, from: data) else {
            throw CredentialStoreError.corrupted
        }
        return PlaidClientCredentials(clientID: stored.clientID, secret: stored.secret)
    }

    func saveCredentials(_ credentials: PlaidClientCredentials, for environment: PlaidEnvironment) throws {
        let stored = StoredCredentials(clientID: credentials.clientID.reveal(), secret: credentials.secret.reveal())
        let data = try JSONEncoder().encode(stored)
        try write(account: Self.credentialsAccount(environment), data: data)
    }

    func deleteCredentials(for environment: PlaidEnvironment) throws {
        try remove(account: Self.credentialsAccount(environment))
    }

    // MARK: Access tokens

    func hasAccessToken(itemID: String) -> Bool {
        exists(account: Self.accessTokenAccount(itemID: itemID))
    }

    func loadAccessToken(itemID: String) throws -> PlaidSecret? {
        guard let data = try read(account: Self.accessTokenAccount(itemID: itemID)) else { return nil }
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else { throw CredentialStoreError.corrupted }
        return PlaidSecret(text)
    }

    func saveAccessToken(_ token: PlaidSecret, itemID: String) throws {
        try write(account: Self.accessTokenAccount(itemID: itemID), data: Data(token.reveal().utf8))
    }

    func deleteAccessToken(itemID: String) throws {
        try remove(account: Self.accessTokenAccount(itemID: itemID))
    }

    // MARK: Trial ledger

    func load() throws -> PlaidTrialLedger {
        guard let data = try read(account: Self.ledgerAccount) else { return PlaidTrialLedger() }
        guard let ledger = try? JSONDecoder().decode(PlaidTrialLedger.self, from: data) else {
            throw CredentialStoreError.corrupted
        }
        return ledger
    }

    func save(_ ledger: PlaidTrialLedger) throws {
        try write(account: Self.ledgerAccount, data: try JSONEncoder().encode(ledger))
    }
}

// MARK: - In-memory fakes

/// Volatile store for previews and tests. Nothing is persisted.
final class InMemoryPlaidSecretStore: PlaidSecretStore, PlaidTrialLedgerStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: [PlaidEnvironment: PlaidClientCredentials] = [:]
    private var tokens: [String: PlaidSecret] = [:]
    private var ledger = PlaidTrialLedger()
    /// Tests can make writes fail to exercise storage-failure paths.
    var failsTokenWrites = false

    init() {}

    func hasCredentials(for environment: PlaidEnvironment) -> Bool {
        lock.withLock { credentials[environment] != nil }
    }

    func loadCredentials(for environment: PlaidEnvironment) throws -> PlaidClientCredentials? {
        lock.withLock { credentials[environment] }
    }

    func saveCredentials(_ value: PlaidClientCredentials, for environment: PlaidEnvironment) throws {
        lock.withLock { credentials[environment] = value }
    }

    func deleteCredentials(for environment: PlaidEnvironment) throws {
        lock.withLock { credentials[environment] = nil }
    }

    func hasAccessToken(itemID: String) -> Bool {
        lock.withLock { tokens[itemID] != nil }
    }

    func loadAccessToken(itemID: String) throws -> PlaidSecret? {
        lock.withLock { tokens[itemID] }
    }

    func saveAccessToken(_ token: PlaidSecret, itemID: String) throws {
        if failsTokenWrites { throw CredentialStoreError.keychain(errSecIO) }
        lock.withLock { tokens[itemID] = token }
    }

    func deleteAccessToken(itemID: String) throws {
        lock.withLock { tokens[itemID] = nil }
    }

    /// Test inspection: every item id that currently has a token.
    var storedItemIDs: Set<String> { lock.withLock { Set(tokens.keys) } }

    func load() throws -> PlaidTrialLedger { lock.withLock { ledger } }
    func save(_ value: PlaidTrialLedger) throws { lock.withLock { ledger = value } }
}
