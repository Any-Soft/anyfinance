import Foundation
import Security

/// Where the Splitwise API key lives. The real implementation is the Keychain; tests use `InMemorySplitwiseStore`.
/// The profile (id + display name) is not secret; it sits beside the key so Settings can say "Connected as …"
/// without a network call, and is deleted with it.
protocol SplitwiseSecretStore: Sendable {
    func hasKey() -> Bool
    func loadKey() throws -> SplitwiseAPIKey?
    func saveKey(_ key: SplitwiseAPIKey) throws
    /// Idempotent.
    func deleteKey() throws

    func loadProfile() throws -> SplitwiseProfile?
    func saveProfile(_ profile: SplitwiseProfile) throws
    /// Idempotent.
    func deleteProfile() throws
}

/// Keychain-backed `SplitwiseSecretStore` (generic password items), same rules as `KeychainPlaidStore`:
/// - `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (never migrates to another device or a backup restore).
/// - `kSecAttrSynchronizable = false` (never iCloud Keychain).
/// - Never logs a value or embeds one in an error.
///
/// Items: service `com.anysoft.anyfinance.splitwise`; account `api-key` or `profile`. Unsigned simulator builds have
/// no Keychain entitlement, so CI pins the attribute builders below and uses the in-memory fake for behaviour.
struct KeychainSplitwiseStore: SplitwiseSecretStore {
    static let service = "com.anysoft.anyfinance.splitwise"
    static let keyAccount = "api-key"
    static let profileAccount = "profile"
    static let accessibility: String = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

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
        guard status == errSecSuccess || status == errSecItemNotFound else { throw CredentialStoreError.keychain(status) }
    }

    func hasKey() -> Bool {
        var query = Self.identityQuery(account: Self.keyAccount)
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = false
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    func loadKey() throws -> SplitwiseAPIKey? {
        guard let data = try read(account: Self.keyAccount) else { return nil }
        guard let text = String(data: data, encoding: .utf8), let key = SplitwiseAPIKey(text) else {
            throw CredentialStoreError.corrupted
        }
        return key
    }

    func saveKey(_ key: SplitwiseAPIKey) throws {
        try write(account: Self.keyAccount, data: Data(key.reveal().utf8))
    }

    func deleteKey() throws { try remove(account: Self.keyAccount) }

    func loadProfile() throws -> SplitwiseProfile? {
        guard let data = try read(account: Self.profileAccount) else { return nil }
        guard let profile = try? JSONDecoder().decode(SplitwiseProfile.self, from: data) else {
            throw CredentialStoreError.corrupted
        }
        return profile
    }

    func saveProfile(_ profile: SplitwiseProfile) throws {
        try write(account: Self.profileAccount, data: try JSONEncoder().encode(profile))
    }

    func deleteProfile() throws { try remove(account: Self.profileAccount) }
}

/// Volatile store for previews, demo mode and tests. Nothing is persisted.
final class InMemorySplitwiseStore: SplitwiseSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: SplitwiseAPIKey?
    private var profile: SplitwiseProfile?
    /// Tests can make writes fail to exercise the storage-failure path.
    var failsKeyWrites = false

    init() {}

    func hasKey() -> Bool { lock.withLock { key != nil } }
    func loadKey() throws -> SplitwiseAPIKey? { lock.withLock { key } }

    func saveKey(_ value: SplitwiseAPIKey) throws {
        if failsKeyWrites { throw CredentialStoreError.keychain(errSecIO) }
        lock.withLock { key = value }
    }

    func deleteKey() throws { lock.withLock { key = nil } }
    func loadProfile() throws -> SplitwiseProfile? { lock.withLock { profile } }
    func saveProfile(_ value: SplitwiseProfile) throws { lock.withLock { profile = value } }
    func deleteProfile() throws { lock.withLock { profile = nil } }
}
