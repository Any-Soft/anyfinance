import Foundation
import Security
import Testing
@testable import AnyFinance

@Suite("Plaid client: request shapes")
struct PlaidClientTests {
    @Test func initialLinkTokenRequestShape() async throws {
        let rig = try PlaidRig()
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        let token = try await rig.service.createLinkToken(environment: .sandbox)
        #expect(token.reveal() == "FAKE-LINK-TOKEN-1")

        let request = try #require(rig.requests("/link/token/create").first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.host == "sandbox.plaid.com")
        let body = try PlaidRig.json(request)
        #expect(body["client_name"] as? String == "AnyFinance")
        #expect(body["language"] as? String == "en")
        #expect(body["country_codes"] as? [String] == ["US"])
        #expect(body["products"] as? [String] == ["transactions"])
        // Transactions only: no investments / liabilities products, required or optional.
        #expect(body["optional_products"] == nil)
        #expect(body["additional_consented_products"] == nil)
        #expect(body["redirect_uri"] as? String == "https://example.invalid/plaid/oauth")
        #expect((body["user"] as? [String: Any])?["client_user_id"] as? String == "TEST-CLIENT-USER-ID")
        // No server, so no webhook; and no credentials or tokens in the body (credentials ride in headers).
        #expect(body["webhook"] == nil)
        #expect(body["access_token"] == nil)
        #expect(body["secret"] == nil)
        #expect(body["client_id"] == nil)
        #expect(request.value(forHTTPHeaderField: "PLAID-CLIENT-ID") == PlaidTestData.clientID)
        #expect(request.value(forHTTPHeaderField: "PLAID-SECRET") == PlaidTestData.secret)
    }

    @Test func emptyRedirectURIIsOmitted() async throws {
        let rig = try PlaidRig(redirectURI: "")
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        _ = try await rig.service.createLinkToken(environment: .sandbox)
        let body = try PlaidRig.json(try #require(rig.requests("/link/token/create").first))
        #expect(body["redirect_uri"] == nil)
    }

    @Test func updateModeUsesTheAccessTokenAndNoProducts() async throws {
        let rig = try PlaidRig()
        try await rig.linkItem()
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        _ = try await rig.service.createLinkToken(environment: .sandbox, updateItemID: PlaidTestData.itemID)

        let body = try PlaidRig.json(try #require(rig.requests("/link/token/create").first))
        #expect(body["access_token"] as? String == PlaidTestData.accessToken)
        #expect(body["products"] == nil)
        #expect(body["optional_products"] == nil)
        #expect(body["redirect_uri"] as? String == "https://example.invalid/plaid/oauth")
        #expect(body["webhook"] == nil)
    }

    @Test func updateModeWithoutAStoredTokenFailsBeforeTheNetwork() async throws {
        let rig = try PlaidRig()
        await #expect(throws: PlaidError.missingAccessToken) {
            _ = try await rig.service.createLinkToken(environment: .sandbox, updateItemID: "item-unknown")
        }
        #expect(rig.http.requests.isEmpty)
    }

    @Test func productionUsesTheProductionHost() async throws {
        let rig = try PlaidRig(environment: .production)
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        _ = try await rig.service.createLinkToken(environment: .production)
        #expect(rig.http.requests.first?.url?.host == "production.plaid.com")
    }

    @Test func missingCredentialsFailBeforeTheNetwork() async throws {
        let rig = try PlaidRig()
        try rig.secrets.deleteCredentials(for: .production)
        await #expect(throws: PlaidError.missingCredentials(.production)) {
            _ = try await rig.service.createLinkToken(environment: .production)
        }
        #expect(rig.http.requests.isEmpty)
    }

    @Test func apiErrorsKeepOnlyTypeAndCode() async throws {
        let rig = try PlaidRig()
        try rig.server.enqueue("/link/token/create", status: 400, "plaid_error_login_required")
        do {
            _ = try await rig.service.createLinkToken(environment: .sandbox)
            Issue.record("expected an error")
        } catch let error as PlaidError {
            guard case .api(let api) = error else { Issue.record("expected .api"); return }
            #expect(api.errorCode == "ITEM_LOGIN_REQUIRED")
            #expect(api.isLoginRequired)
            #expect(api.httpStatus == 400)
        }
    }

    @Test func refreshAllowsAtLeastNinetySeconds() {
        #expect(PlaidClient.refreshTimeout >= 90)
        let client = PlaidClient(
            http: OfflineHTTPClient(), environment: .sandbox,
            credentials: PlaidClientCredentials(clientID: "a", secret: "b")
        )
        let request = client.makeRequest(path: "/transactions/refresh", body: Data(), timeout: PlaidClient.refreshTimeout)
        #expect(request.timeoutInterval >= 90)
        #expect(request.url?.scheme == "https")
    }
}

@Suite("Plaid secrets, tokens and redaction")
struct PlaidSecretTests {
    @Test func keychainItemsAreAfterFirstUnlockThisDeviceOnlyAndNotSynced() {
        for account in [
            KeychainPlaidStore.credentialsAccount(.production),
            KeychainPlaidStore.accessTokenAccount(itemID: "item-x"),
            KeychainPlaidStore.ledgerAccount,
        ] {
            let attributes = KeychainPlaidStore.addAttributes(account: account, value: Data("x".utf8))
            #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
            #expect(attributes[kSecAttrSynchronizable as String] as? Bool == false)
            #expect(KeychainPlaidStore.identityQuery(account: account)[kSecAttrSynchronizable as String] as? Bool == false)
            #expect(attributes[kSecClass as String] as? String == kSecClassGenericPassword as String)
            let keys = Set(attributes.keys)
            let expected: Set<String> = [
                kSecClass as String, kSecAttrService as String, kSecAttrAccount as String,
                kSecAttrSynchronizable as String, kSecValueData as String, kSecAttrAccessible as String,
            ]
            #expect(keys == expected)
        }
        #expect(KeychainPlaidStore.accessibility == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func accessTokensAreKeyedByItemID() async throws {
        let rig = try PlaidRig()
        try await rig.linkItem()
        let stored = try #require(try rig.secrets.loadAccessToken(itemID: PlaidTestData.itemID))
        #expect(stored.reveal() == PlaidTestData.accessToken)
        #expect(rig.secrets.storedItemIDs == [PlaidTestData.itemID])
        #expect(KeychainPlaidStore.accessTokenAccount(itemID: PlaidTestData.itemID) == "access-token.item-test-1")
        // The exchange request carried the public token; the token itself never went anywhere but the store.
        let body = try PlaidRig.json(try #require(rig.requests("/item/public_token/exchange").first))
        #expect(body["public_token"] as? String == PlaidTestData.publicToken)
    }

    @Test func secretsRedactInEveryDescription() throws {
        let secret = PlaidSecret(PlaidTestData.secret)
        let credentials = PlaidClientCredentials(clientID: PlaidTestData.clientID, secret: PlaidTestData.secret)
        let update = PlaidLinkTokenRequest.update(userID: "u", redirectURI: "", accessToken: PlaidSecret(PlaidTestData.accessToken))
        var dumped = ""
        dump((secret, credentials), to: &dumped)
        let texts = [
            "\(secret)", String(reflecting: secret), "\(credentials)", String(reflecting: credentials),
            "\(update)", String(reflecting: update), dumped,
        ]
        for text in texts {
            #expect(!text.contains(PlaidTestData.secret))
            #expect(!text.contains(PlaidTestData.clientID))
            #expect(!text.contains(PlaidTestData.accessToken))
        }
        #expect(secret.description == "PlaidSecret(redacted)")
    }

    @Test func errorMessagesNeverContainTokens() {
        let errors: [PlaidError] = [
            .missingAccessToken, .network, .malformedResponse, .badStatus(500), .storageFailed, .linkFailed,
            .api(PlaidAPIError(httpStatus: 400, errorType: "ITEM_ERROR", errorCode: "ITEM_LOGIN_REQUIRED")),
        ]
        for error in errors {
            let text = error.localizedDescription
            #expect(!text.contains(PlaidTestData.accessToken))
            #expect(!text.contains(PlaidTestData.secret))
        }
    }

    @MainActor
    @Test func credentialsAreNeverWrittenToUserDefaults() async throws {
        let rig = try PlaidRig()
        let suite = "plaid-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = UserDefaultsPlaidSettings(defaults: defaults)
        let controller = PlaidController(
            service: rig.service, secrets: rig.secrets, settings: settings, dataStore: rig.dataStore,
            presenter: StaticLinkPresenter()
        )
        await controller.setEnvironment(.production)
        controller.setRedirectURI("https://example.invalid/plaid/oauth")
        #expect(await controller.saveCredentials(clientID: "FAKE_CLIENT_ID_2", secret: "FAKE_SECRET_2"))
        try await rig.linkItem()

        // Only the three non-secret keys exist, and no stored value contains a credential or token.
        let everything = "\(defaults.dictionaryRepresentation())" + "\(UserDefaults.standard.dictionaryRepresentation())"
        for secret in ["FAKE_SECRET_2", "FAKE_CLIENT_ID_2", PlaidTestData.accessToken, PlaidTestData.secret] {
            #expect(!everything.contains(secret))
        }
        let nonSystem = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("plaid.") }
        #expect(Set(nonSystem).isSubset(of: Set(UserDefaultsPlaidSettings.Key.all)))
        #expect(controller.hasCredentials)
    }
}
