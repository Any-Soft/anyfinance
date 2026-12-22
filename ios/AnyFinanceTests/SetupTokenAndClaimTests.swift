import Foundation
import Testing
@testable import AnyFinance

@Suite("Setup token")
struct SetupTokenTests {
    @Test func officialDemoTokenDecodesToClaimURL() throws {
        let url = try SetupToken.claimURL(from: TestData.demoToken)
        #expect(url.absoluteString == TestData.demoClaimURL)
    }

    @Test func whitespaceAndWrappedLinesAreIgnored() throws {
        let token = TestData.demoToken
        let wrapped = "  \n" + String(token.prefix(20)) + "\n  " + String(token.dropFirst(20)) + " \t\n"
        #expect(try SetupToken.claimURL(from: wrapped).absoluteString == TestData.demoClaimURL)
    }

    @Test func standardAndURLSafeBase64WithAndWithoutPaddingAllDecode() {
        // Long runs of '>' and '?' force '+' and '/' into the standard alphabet at any alignment.
        let plain = "https://bridge.example/claim/" + String(repeating: ">", count: 16) + String(repeating: "?", count: 16)
        let standard = TestData.base64(plain)
        #expect(standard.contains("+") || standard.contains("/"))
        let urlSafe = standard.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        let variants = [
            standard,
            urlSafe,
            standard.replacingOccurrences(of: "=", with: ""),
            urlSafe.replacingOccurrences(of: "=", with: ""),
        ]
        for variant in variants {
            #expect(SetupToken.decodeBase64(variant) == plain)
        }
    }

    @Test func unpaddedDemoTokenStillDecodes() throws {
        let unpadded = TestData.demoToken.replacingOccurrences(of: "=", with: "")
        #expect(try SetupToken.claimURL(from: unpadded).absoluteString == TestData.demoClaimURL)
    }

    @Test func blankInputIsEmptyToken() {
        #expect(throws: ClaimError.emptyToken) { try SetupToken.claimURL(from: "") }
        #expect(throws: ClaimError.emptyToken) { try SetupToken.claimURL(from: "  \n ") }
    }

    @Test func garbageIsInvalid() {
        for token in ["not base64 !!!", "abcde", "====", "%%%%", TestData.base64("not a url at all")] {
            #expect(throws: ClaimError.invalidToken) { try SetupToken.claimURL(from: token) }
        }
        // Valid Base64 that is not UTF-8.
        let binary = Data([0xFF, 0xFE, 0xFD, 0xFC]).base64EncodedString()
        #expect(throws: ClaimError.invalidToken) { try SetupToken.claimURL(from: binary) }
    }

    @Test func nonHTTPSIsAlwaysRejected() {
        for url in [
            "http://bridge.simplefin.org/simplefin/claim/demo",
            "ftp://bridge.example/claim/x",
            "file:///etc/passwd",
            "bridge.simplefin.org/simplefin/claim/demo",
            "https://",
            "https://user:pw@bridge.example/claim/x",
        ] {
            #expect(throws: ClaimError.invalidToken) { try SetupToken.claimURL(from: TestData.base64(url)) }
        }
    }
}

@Suite("Claim client")
struct ClaimClientTests {
    @Test func postsEmptyBodyAndReturnsTheAccessURL() async throws {
        let http = FakeHTTP(status: 200, body: Data((TestData.accessURLString + "\n").utf8))
        let access = try await SimpleFINClaimClient(http: http).claim(setupToken: "  \(TestData.demoToken)\n")
        #expect(access.baseURL.absoluteString == "https://bridge.example/simplefin")

        let request = try #require(http.requests.first)
        #expect(http.requests.count == 1)
        #expect(request.httpMethod == "POST")
        #expect((request.httpBody ?? Data()).isEmpty)
        #expect(request.url?.absoluteString == TestData.demoClaimURL)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func http403IsRejectedAndTellsTheUserTheTokenMayBeCompromised() async {
        let http = FakeHTTP(status: 403)
        await #expect(throws: ClaimError.rejected) {
            try await SimpleFINClaimClient(http: http).claim(setupToken: TestData.demoToken)
        }
        let message = ClaimError.rejected.localizedDescription.lowercased()
        #expect(message.contains("compromised"))
        #expect(message.contains("disable"))
    }

    @Test func otherStatusesAreGenericAndNeverEchoTheBody() async {
        let http = FakeHTTP(status: 500, body: Data("secret-looking body https://u:p@x.example".utf8))
        await #expect(throws: ClaimError.unexpectedResponse(status: 500)) {
            try await SimpleFINClaimClient(http: http).claim(setupToken: TestData.demoToken)
        }
        #expect(!ClaimError.unexpectedResponse(status: 500).localizedDescription.contains("secret"))
    }

    @Test func badAccessURLBodiesAreRejected() async {
        for body in [
            "http://TESTUSER:TESTPASS@bridge.example/simplefin",   // not HTTPS
            "https://bridge.example/simplefin",                     // no credentials
            "https://TESTUSER@bridge.example/simplefin",            // no password
            "OK",
            "",
        ] {
            let http = FakeHTTP(status: 200, body: Data(body.utf8))
            await #expect(throws: ClaimError.invalidAccessURL) {
                try await SimpleFINClaimClient(http: http).claim(setupToken: TestData.demoToken)
            }
        }
    }

    @Test func networkFailureIsTyped() async {
        let http = FakeHTTP { _ in throw URLError(.timedOut) }
        await #expect(throws: ClaimError.network) {
            try await SimpleFINClaimClient(http: http).claim(setupToken: TestData.demoToken)
        }
    }

    @Test func invalidTokenNeverReachesTheNetwork() async {
        let http = FakeHTTP(status: 200)
        await #expect(throws: ClaimError.invalidToken) {
            try await SimpleFINClaimClient(http: http).claim(setupToken: "garbage!!")
        }
        #expect(http.requests.isEmpty)
    }

    @Test func connectionServiceSavesTheAccessURLToTheCredentialStore() async throws {
        let store = InMemorySimpleFINCredentialStore()
        let http = FakeHTTP(status: 200, body: Data(TestData.accessURLString.utf8))
        let service = SimpleFINConnectionService(claimClient: SimpleFINClaimClient(http: http), credentials: store)
        #expect(!store.hasAccessURL)
        #expect(try await service.claim(setupToken: TestData.demoToken) == .connected)
        #expect(store.hasAccessURL)
        #expect(try store.loadAccessURL()?.baseURL.absoluteString == "https://bridge.example/simplefin")
    }

    @Test func connectionServiceReportsStorageFailureAfterAClaim() async {
        struct FailingStore: SimpleFINCredentialStore {
            var hasAccessURL: Bool { false }
            func loadAccessURL() throws -> SimpleFINAccessURL? { nil }
            func saveAccessURL(_ accessURL: SimpleFINAccessURL) throws { throw CredentialStoreError.keychain(-1) }
            func deleteAccessURL() throws {}
        }
        let http = FakeHTTP(status: 200, body: Data(TestData.accessURLString.utf8))
        let service = SimpleFINConnectionService(claimClient: SimpleFINClaimClient(http: http), credentials: FailingStore())
        await #expect(throws: ClaimError.storageFailed) {
            try await service.claim(setupToken: TestData.demoToken)
        }
    }
}

@Suite("Access URL")
struct AccessURLTests {
    @Test func parsesAndStripsCredentialsFromTheBaseURL() throws {
        let access = try TestData.accessURL()
        #expect(access.baseURL.absoluteString == "https://bridge.example/simplefin")
        #expect(access.baseURL.user == nil)
        #expect(access.baseURL.password == nil)
        #expect(access.authorizationHeaderValue == "Basic " + TestData.base64("TESTUSER:TESTPASS"))
    }

    @Test func percentEncodedCredentialsAreDecodedForTheHeader() throws {
        let access = try #require(SimpleFINAccessURL(parsing: "https://TESTUSER:p%40ss@bridge.example/x"))
        #expect(access.authorizationHeaderValue == "Basic " + TestData.base64("TESTUSER:p@ss"))
    }

    @Test func storageStringRoundTrips() throws {
        let access = try TestData.accessURL()
        let again = try #require(SimpleFINAccessURL(parsing: access.storageString))
        #expect(again == access)
    }

    @Test func rejectsInsecureOrIncompleteURLs() {
        for raw in [
            "http://TESTUSER:TESTPASS@bridge.example/simplefin",
            "https://bridge.example/simplefin",
            "https://TESTUSER@bridge.example/simplefin",
            "https://:TESTPASS@bridge.example/simplefin",
            "https://TESTUSER:TESTPASS@/simplefin",
            "not a url",
            "",
        ] {
            #expect(SimpleFINAccessURL(parsing: raw) == nil)
        }
    }

    @Test func neverRevealsCredentialsWhenPrinted() throws {
        let access = try TestData.accessURL()
        var dumped = ""
        dump(access, to: &dumped)
        let rendered = [String(describing: access), String(reflecting: access), "\(access)", dumped]
        for text in rendered {
            #expect(!text.contains("TESTPASS"))
            #expect(!text.contains("TESTUSER"))
        }
    }
}

@Suite("Server text sanitizing")
struct SanitizerTests {
    @Test func stripsControlAndBidiCharactersAndCollapsesWhitespace() {
        let raw = "Sign-in\u{0007} needed\n\n  now\u{202E}!\u{200B}"
        #expect(SimpleFINText.sanitize(raw) == "Sign-in needed now!")
    }

    @Test func replacesLinksAndEmbeddedCredentials() {
        let text = SimpleFINText.sanitize("See https://TESTUSER:TESTPASS@bridge.example/fix?x=1 or TESTUSER:TESTPASS@host.example now")
        #expect(text == "See [link] or [redacted] now")
        #expect(!text.contains("TESTPASS"))
    }

    @Test func truncatesLongMessages() {
        let text = SimpleFINText.sanitize(String(repeating: "a", count: 500), maxLength: 50)
        #expect(text.count == 50)
        #expect(text.hasSuffix("…"))
    }

    @Test func tidyKeepsNormalDescriptionsIntact() {
        #expect(SimpleFINText.tidy("  AMZN MKTP US*2K4  ") == "AMZN MKTP US*2K4")
    }
}
