import Foundation
import Security

/// Where the SimpleFIN access URL lives. The real implementation is the Keychain; tests and previews
/// use `InMemorySimpleFINCredentialStore`. The access URL is the ONLY thing stored here.
protocol SimpleFINCredentialStore: Sendable {
    /// Cheap presence check for Settings UI (does not return the secret).
    var hasAccessURL: Bool { get }
    func loadAccessURL() throws -> SimpleFINAccessURL?
    /// Insert, or replace on re-claim.
    func saveAccessURL(_ accessURL: SimpleFINAccessURL) throws
    /// Idempotent: deleting a missing item is not an error.
    func deleteAccessURL() throws
}

enum CredentialStoreError: Error, Equatable, Sendable {
    /// Keychain `OSStatus`. The code is not secret; the stored value is never included.
    case keychain(OSStatus)
    case corrupted
}

/// Keychain-backed store (Security.framework, generic password item).
///
/// - `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable by background refresh after the first
///   unlock, never migrates to another device or a backup restore.
/// - `kSecAttrSynchronizable = false`: never synced to iCloud Keychain.
/// - Never logs, prints, or embeds the value in an error.
///
/// Note: unsigned simulator builds (`CODE_SIGNING_ALLOWED=NO`, as in CI) have no Keychain entitlement and
/// return errSecMissingEntitlement, so CI exercises the constants (below) and a fake store, not real I/O.
struct KeychainSimpleFINStore: SimpleFINCredentialStore {
    // Non-secret identifiers.
    static let service = "com.anysoft.anyfinance.simplefin"
    static let account = "access-url"
    /// The one accessibility class this app uses for the item.
    static let accessibility: String = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String

    /// Attributes that identify the item (used for lookup, update and delete).
    static func identityQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            // Match only this-device items; never an iCloud-synced one.
            kSecAttrSynchronizable as String: false,
        ]
    }

    /// Full attribute set for adding the item. Exposed so tests can assert the security attributes.
    static func addAttributes(value: Data) -> [String: Any] {
        var attributes = identityQuery()
        attributes[kSecValueData as String] = value
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        attributes[kSecAttrSynchronizable as String] = false
        return attributes
    }

    var hasAccessURL: Bool {
        var query = Self.identityQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = false
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        // Before first unlock the item exists but can't be read yet.
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    func loadAccessURL() throws -> SimpleFINAccessURL? {
        var query = Self.identityQuery()
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard
                let data = result as? Data,
                let text = String(data: data, encoding: .utf8),
                let accessURL = SimpleFINAccessURL(parsing: text)
            else { throw CredentialStoreError.corrupted }
            return accessURL
        case errSecItemNotFound:
            return nil
        default:
            throw CredentialStoreError.keychain(status)
        }
    }

    func saveAccessURL(_ accessURL: SimpleFINAccessURL) throws {
        let data = Data(accessURL.storageString.utf8)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(Self.identityQuery() as CFDictionary, update as CFDictionary)
        switch updateStatus {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let addStatus = SecItemAdd(Self.addAttributes(value: data) as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw CredentialStoreError.keychain(addStatus) }
        default:
            throw CredentialStoreError.keychain(updateStatus)
        }
    }

    func deleteAccessURL() throws {
        let status = SecItemDelete(Self.identityQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CredentialStoreError.keychain(status)
        }
    }
}

/// Volatile store for previews and tests. Not for production: nothing is persisted.
final class InMemorySimpleFINCredentialStore: SimpleFINCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SimpleFINAccessURL?

    init(_ value: SimpleFINAccessURL? = nil) { self.value = value }

    var hasAccessURL: Bool {
        lock.lock(); defer { lock.unlock() }
        return value != nil
    }

    func loadAccessURL() throws -> SimpleFINAccessURL? {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func saveAccessURL(_ accessURL: SimpleFINAccessURL) throws {
        lock.lock(); defer { lock.unlock() }
        value = accessURL
    }

    func deleteAccessURL() throws {
        lock.lock(); defer { lock.unlock() }
        value = nil
    }
}
