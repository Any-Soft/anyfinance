import Foundation
import Testing
@testable import AnyFinance

@Suite("Plaid redirect configuration")
struct PlaidSettingsTests {
    @Test func newAndPreviouslyEmptySettingsUseTheDeployedCallback() throws {
        let suite = "plaid-redirect-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = UserDefaultsPlaidSettings(defaults: defaults)
        let callback = "https://anysoft.ai/anyfinance/plaid/oauth"
        #expect(settings.redirectURI == callback)
        defaults.set("   ", forKey: UserDefaultsPlaidSettings.Key.redirectURI)
        #expect(settings.redirectURI == callback)
        // Initial linking and reconnecting must send the identical, allowlisted URL.
        let initial = PlaidLinkTokenRequest.initial(userID: "test", redirectURI: settings.redirectURI)
        let update = PlaidLinkTokenRequest.update(userID: "test", redirectURI: settings.redirectURI, accessToken: PlaidSecret("test"))
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let initialJSON = try #require(JSONSerialization.jsonObject(with: encoder.encode(initial)) as? [String: Any])
        let updateJSON = try #require(JSONSerialization.jsonObject(with: encoder.encode(update)) as? [String: Any])
        #expect(initialJSON["redirect_uri"] as? String == callback)
        #expect(updateJSON["redirect_uri"] as? String == callback)
    }

    @Test func existingCustomRedirectIsPreserved() throws {
        let suite = "plaid-redirect-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("https://example.invalid/existing", forKey: UserDefaultsPlaidSettings.Key.redirectURI)
        let settings = UserDefaultsPlaidSettings(defaults: defaults)
        #expect(settings.redirectURI == "https://example.invalid/existing")
        settings.redirectURI = "  https://example.invalid/updated  "
        #expect(settings.redirectURI == "https://example.invalid/updated")
    }
}
