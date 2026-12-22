import Foundation
import Security
import Testing
@testable import AnyFinance

@Suite("Keychain store configuration")
struct KeychainConfigurationTests {
    // The real Keychain isn't exercised here: unsigned simulator builds (CODE_SIGNING_ALLOWED=NO) have no
    // Keychain entitlement. These tests pin the security-relevant attributes instead.

    @Test func itemIsAfterFirstUnlockThisDeviceOnly() {
        let attributes = KeychainSimpleFINStore.addAttributes(value: Data("x".utf8))
        let accessible = attributes[kSecAttrAccessible as String] as? String
        #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(KeychainSimpleFINStore.accessibility == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func itemIsNeverSynchronizedToICloud() {
        let add = KeychainSimpleFINStore.addAttributes(value: Data("x".utf8))
        #expect(add[kSecAttrSynchronizable as String] as? Bool == false)
        // The lookup/update/delete query is pinned to non-synchronizable items too.
        let identity = KeychainSimpleFINStore.identityQuery()
        #expect(identity[kSecAttrSynchronizable as String] as? Bool == false)
    }

    @Test func itemIsAGenericPasswordWithFixedNonSecretIdentifiers() {
        let attributes = KeychainSimpleFINStore.addAttributes(value: Data("x".utf8))
        #expect(attributes[kSecClass as String] as? String == kSecClassGenericPassword as String)
        #expect(attributes[kSecAttrService as String] as? String == KeychainSimpleFINStore.service)
        #expect(attributes[kSecAttrAccount as String] as? String == KeychainSimpleFINStore.account)
        #expect(attributes[kSecValueData as String] as? Data == Data("x".utf8))
        #expect(KeychainSimpleFINStore.service == "com.anysoft.anyfinance.simplefin")
        #expect(!KeychainSimpleFINStore.service.contains("://"))
        #expect(!KeychainSimpleFINStore.account.contains("://"))
    }

    @Test func nothingElseSneaksIntoTheAttributes() {
        let attributes = KeychainSimpleFINStore.addAttributes(value: Data("x".utf8))
        let keys = Set(attributes.keys)
        let expected: Set<String> = [
            kSecClass as String, kSecAttrService as String, kSecAttrAccount as String,
            kSecAttrSynchronizable as String, kSecValueData as String, kSecAttrAccessible as String,
        ]
        #expect(keys == expected)
    }
}

@Suite("Credential store (fake)")
struct CredentialStoreFakeTests {
    @Test func saveLoadReplaceDelete() throws {
        let store = InMemorySimpleFINCredentialStore()
        #expect(!store.hasAccessURL)
        #expect(try store.loadAccessURL() == nil)

        let first = try TestData.accessURL()
        try store.saveAccessURL(first)
        #expect(store.hasAccessURL)
        #expect(try store.loadAccessURL() == first)

        // Re-claim replaces.
        let second = try #require(SimpleFINAccessURL(parsing: "https://OTHER:SECRET@bridge.example/other"))
        try store.saveAccessURL(second)
        #expect(try store.loadAccessURL() == second)

        try store.deleteAccessURL()
        #expect(!store.hasAccessURL)
        // Deleting again is not an error.
        try store.deleteAccessURL()
    }
}
