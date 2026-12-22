import Foundation
import Testing
@testable import AnyFinance

@Suite("SimpleFIN /accounts client")
struct SimpleFINClientTests {
    private let v1Body: Data

    init() throws {
        v1Body = try Fixture.data("simplefin_v1_basic")
    }

    private func makeClient(
        _ http: FakeHTTP, clock: TestClock = TestClock(), storage: InMemoryRequestLogStorage = InMemoryRequestLogStorage()
    ) -> (client: SimpleFINClient, limiter: RequestRateLimiter) {
        let limiter = RequestRateLimiter(storage: storage)
        return (SimpleFINClient(http: http, limiter: limiter, now: clock.asClosure), limiter)
    }

    // MARK: Request shape

    @Test func buildsTheDocumentedRequest() throws {
        let access = try TestData.accessURL()
        let request = try #require(SimpleFINClient.makeRequest(
            accessURL: access,
            startDate: Date(timeIntervalSince1970: 1_700_000_000),
            endDate: Date(timeIntervalSince1970: 1_700_086_400),
            includePending: true,
            version: nil
        ))
        #expect(request.httpMethod == "GET")
        let url = try #require(request.url)
        #expect(url.scheme == "https")
        #expect(url.path == "/simplefin/accounts")
        #expect(url.query == "start-date=1700000000&end-date=1700086400&pending=1")
        // Credentials travel in the header, never in the URL.
        #expect(url.user == nil)
        #expect(url.password == nil)
        #expect(!url.absoluteString.contains("TESTPASS"))
        #expect(request.value(forHTTPHeaderField: "Authorization") == access.authorizationHeaderValue)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func versionAndPendingAreOptional() throws {
        let access = try TestData.accessURL()
        let request = try #require(SimpleFINClient.makeRequest(
            accessURL: access, startDate: TestData.t0.addingTimeInterval(-86_400), endDate: TestData.t0,
            includePending: false, version: 2
        ))
        let query = try #require(request.url?.query)
        #expect(query.contains("version=2"))
        #expect(!query.contains("pending"))
    }

    @Test func trailingSlashInTheAccessURLIsHandled() throws {
        let access = try #require(SimpleFINAccessURL(parsing: "https://TESTUSER:TESTPASS@bridge.example/simplefin/"))
        let request = try #require(SimpleFINClient.makeRequest(
            accessURL: access, startDate: TestData.t0, endDate: TestData.t0, includePending: true, version: nil
        ))
        #expect(request.url?.path == "/simplefin/accounts")
    }

    // MARK: Status handling

    @Test func status200ParsesTheBody() async throws {
        let (client, _) = makeClient(FakeHTTP(status: 200, body: v1Body))
        let set = try await client.fetchAccounts(
            accessURL: TestData.accessURL(), startDate: TestData.t0.addingTimeInterval(-1000), endDate: TestData.t0
        )
        #expect(set.accounts.count == 2)
    }

    @Test func status402And403AndOthersMapToTypedErrors() async throws {
        let access = try TestData.accessURL()
        let cases: [(Int, SimpleFINFetchError)] = [
            (402, .paymentRequired), (403, .authFailed), (500, .badStatus(500)), (429, .badStatus(429)),
        ]
        for (status, expected) in cases {
            let (client, _) = makeClient(FakeHTTP(status: status, body: v1Body))
            await #expect(throws: expected) {
                try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
            }
        }
    }

    @Test func malformedBodyIsTyped() async throws {
        let (client, _) = makeClient(FakeHTTP(status: 200, body: Data("nope".utf8)))
        let access = try TestData.accessURL()
        await #expect(throws: SimpleFINFetchError.malformedResponse) {
            try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
        }
    }

    // MARK: Counting against the cap

    @Test func everyHTTPResponseCountsEvenErrors() async throws {
        let (client, limiter) = makeClient(FakeHTTP(status: 403))
        let access = try TestData.accessURL()
        _ = try? await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
        #expect(await limiter.status(at: TestData.t0).used == 1)
    }

    @Test func connectionsThatNeverLeftTheDeviceDoNotCount() async throws {
        let (client, limiter) = makeClient(FakeHTTP { _ in throw URLError(.notConnectedToInternet) })
        let access = try TestData.accessURL()
        await #expect(throws: SimpleFINFetchError.network(mayHaveReachedServer: false)) {
            try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
        }
        #expect(await limiter.status(at: TestData.t0).used == 0)
    }

    @Test func timeoutsMayHaveReachedTheServerSoTheyCount() async throws {
        let (client, limiter) = makeClient(FakeHTTP { _ in throw URLError(.timedOut) })
        let access = try TestData.accessURL()
        await #expect(throws: SimpleFINFetchError.network(mayHaveReachedServer: true)) {
            try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
        }
        #expect(await limiter.status(at: TestData.t0).used == 1)
    }

    @Test func the25thRequestInAWindowIsRefusedWithoutTouchingTheNetwork() async throws {
        let http = FakeHTTP(status: 200, body: v1Body)
        let clock = TestClock()
        let (client, limiter) = makeClient(http, clock: clock)
        let access = try TestData.accessURL()

        for _ in 0..<24 {
            _ = try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
            clock.advance(60)   // 24 requests over 24 minutes
        }
        #expect(http.requests.count == 24)

        do {
            _ = try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
            Issue.record("the 25th request should have been refused")
        } catch let error as SimpleFINFetchError {
            guard case .rateLimited(let next) = error else {
                Issue.record("expected .rateLimited, got \(error)")
                return
            }
            // Next slot frees when the FIRST request is 24 h old.
            #expect(next == TestData.t0.addingTimeInterval(24 * 3600))
        }
        #expect(http.requests.count == 24)
        #expect(await limiter.status(at: clock.now).used == 24)

        // A day later the window has moved on.
        clock.advance(24 * 3600)
        _ = try await client.fetchAccounts(accessURL: access, startDate: TestData.t0, endDate: TestData.t0)
        #expect(http.requests.count == 25)
    }
}

@Suite("Rate limiter")
struct RateLimiterTests {
    private let t0 = TestData.t0

    @Test func startsWithTheFullBudget() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())
        let status = await limiter.status(at: t0)
        #expect(status.limit == 24)
        #expect(status.used == 0)
        #expect(status.remaining == 24)
        #expect(status.canSync)
        #expect(status.nextAllowed == nil)
    }

    @Test func allows24AndDenies25() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())
        for index in 0..<23 { await limiter.recordRequest(at: t0.addingTimeInterval(Double(index))) }
        #expect(await limiter.canSync(at: t0.addingTimeInterval(100)))
        #expect(await limiter.remaining(at: t0.addingTimeInterval(100)) == 1)

        await limiter.recordRequest(at: t0.addingTimeInterval(23))   // 24th
        let now = t0.addingTimeInterval(100)
        #expect(await limiter.canSync(at: now) == false)
        #expect(await limiter.remaining(at: now) == 0)
        #expect(await limiter.nextAllowed(at: now) == t0.addingTimeInterval(24 * 3600))
    }

    @Test func aNewWindowResetsEverything() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())
        for _ in 0..<24 { await limiter.recordRequest(at: t0) }
        #expect(await limiter.canSync(at: t0.addingTimeInterval(24 * 3600 - 1)) == false)
        let later = t0.addingTimeInterval(24 * 3600)
        #expect(await limiter.canSync(at: later))
        #expect(await limiter.remaining(at: later) == 24)
        #expect(await limiter.nextAllowed(at: later) == nil)
    }

    @Test func windowRollsSlotBySlot() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())
        for index in 0..<24 { await limiter.recordRequest(at: t0.addingTimeInterval(Double(index) * 600)) }
        // Just after the first request is a day old, exactly one slot is free.
        let now = t0.addingTimeInterval(24 * 3600 + 1)
        #expect(await limiter.remaining(at: now) == 1)
        #expect(await limiter.canSync(at: now))
        // And the next one after that frees 10 minutes later.
        await limiter.recordRequest(at: now)
        #expect(await limiter.canSync(at: now) == false)
        #expect(await limiter.nextAllowed(at: now) == t0.addingTimeInterval(600 + 24 * 3600))
    }

    @Test func timestampsPersistAcrossInstances() async {
        let storage = InMemoryRequestLogStorage()
        let first = RequestRateLimiter(storage: storage)
        for _ in 0..<24 { await first.recordRequest(at: t0) }
        let second = RequestRateLimiter(storage: storage)
        #expect(await second.canSync(at: t0.addingTimeInterval(60)) == false)
    }

    @Test func fileStorageRoundTripsTimestamps() throws {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "anyfinance-test-\(UUID().uuidString)")
            .appending(path: "requests.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let storage = FileRequestLogStorage(url: url)
        #expect(try storage.load().isEmpty)
        try storage.save([t0, t0.addingTimeInterval(5)])
        #expect(try storage.load() == [t0, t0.addingTimeInterval(5)])
    }

    @Test func aClockMovedBackwardCannotLockTheUserOutForLongerThanOneWindow() async {
        let limiter = RequestRateLimiter(storage: InMemoryRequestLogStorage())
        // 24 requests stamped a week in the "future" relative to the corrected clock.
        for _ in 0..<24 { await limiter.recordRequest(at: t0.addingTimeInterval(7 * 24 * 3600)) }
        #expect(await limiter.canSync(at: t0) == false)
        #expect(await limiter.canSync(at: t0.addingTimeInterval(24 * 3600)))
    }
}
