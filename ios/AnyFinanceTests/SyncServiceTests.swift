import Foundation
import SwiftData
import Testing
@testable import AnyFinance

private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func next() -> Int { lock.withLock { count += 1; return count } }
}

/// `SimpleFINSyncService` with fakes end to end: credentials → guards → fake HTTP → SwiftData.
@Suite("Sync orchestration")
struct SyncServiceTests {
    private struct Rig {
        let http: FakeHTTP
        let clock: TestClock
        let credentials: InMemorySimpleFINCredentialStore
        let limiterStorage: InMemoryRequestLogStorage
        let limiter: RequestRateLimiter
        let dataStore: FinanceDataStore
        let service: SimpleFINSyncService
    }

    private func makeRig(
        http: FakeHTTP, connected: Bool = true, limiterStorage: InMemoryRequestLogStorage = InMemoryRequestLogStorage()
    ) throws -> Rig {
        let clock = TestClock()
        let access: SimpleFINAccessURL? = try connected ? TestData.accessURL() : nil
        let credentials = InMemorySimpleFINCredentialStore(access)
        let limiter = RequestRateLimiter(storage: limiterStorage)
        let dataStore = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        let client = SimpleFINClient(http: http, limiter: limiter, now: clock.asClosure)
        let service = SimpleFINSyncService(
            credentials: credentials, client: client, limiter: limiter, dataStore: dataStore, clock: clock.asClosure
        )
        return Rig(
            http: http, clock: clock, credentials: credentials, limiterStorage: limiterStorage,
            limiter: limiter, dataStore: dataStore, service: service
        )
    }

    private func fixtureHTTP(_ name: String = "simplefin_v1_basic", status: Int = 200) throws -> FakeHTTP {
        FakeHTTP(status: status, body: try Fixture.data(name))
    }

    private func query(_ request: URLRequest, _ name: String) -> String? {
        URLComponents(url: request.url ?? URL(fileURLWithPath: "/"), resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }

    @Test func notConnectedDoesNothing() async throws {
        let rig = try makeRig(http: try fixtureHTTP(), connected: false)
        #expect(try await rig.service.sync(trigger: .manual) == .notConnected)
        #expect(rig.http.requests.isEmpty)
        #expect(await rig.service.status().isConnected == false)
    }

    @Test func firstSyncFetches90DaysAndStoresEverything() async throws {
        let rig = try makeRig(http: try fixtureHTTP())
        let result = try await rig.service.sync(trigger: .launch)
        #expect(result == .synced(rig.clock.now))

        let request = try #require(rig.http.requests.first)
        #expect(rig.http.requests.count == 1)
        #expect(query(request, "pending") == "1")
        #expect(query(request, "end-date") == String(Int(rig.clock.now.timeIntervalSince1970)))
        #expect(query(request, "start-date") == String(Int(rig.clock.now.timeIntervalSince1970 - 90 * 86_400)))
        #expect(request.url?.path == "/simplefin/accounts")

        #expect(try await rig.dataStore.accounts().count == 2)
        #expect(try await rig.dataStore.transactions(accountID: nil).count == 4)
        let status = await rig.service.status()
        #expect(status.isConnected)
        #expect(status.lastSuccess == rig.clock.now)
        #expect(status.requestsUsed == 1)
        #expect(status.requestsRemaining == 23)
        // The fixture's server error is kept as a sanitized warning.
        #expect(status.warnings == ["Example Bank: sign-in needs attention please re-authenticate"])
    }

    @Test func aRecentSuccessDefersWithoutCallingTheNetwork() async throws {
        let rig = try makeRig(http: try fixtureHTTP())
        _ = try await rig.service.sync(trigger: .manual)

        rig.clock.advance(30)   // inside the 60 s manual minimum
        #expect(try await rig.service.sync(trigger: .manual) == .deferred(reason: "up to date"))
        // Launch has a longer minimum than manual.
        rig.clock.advance(120)
        #expect(try await rig.service.sync(trigger: .launch) == .deferred(reason: "up to date"))
        #expect(rig.http.requests.count == 1)
    }

    @Test func laterSyncsOverlapTheLastSuccessByThreeDays() async throws {
        let rig = try makeRig(http: try fixtureHTTP())
        _ = try await rig.service.sync(trigger: .manual)
        let firstSuccess = rig.clock.now
        rig.clock.advance(3_600)
        _ = try await rig.service.sync(trigger: .manual)

        let second = try #require(rig.http.requests.last)
        #expect(rig.http.requests.count == 2)
        #expect(query(second, "start-date") == String(Int(firstSuccess.timeIntervalSince1970 - 3 * 86_400)))
        // Same payload twice: still 4 rows.
        #expect(try await rig.dataStore.transactions(accountID: nil).count == 4)
    }

    @Test func connectAlwaysRuns() async throws {
        let rig = try makeRig(http: try fixtureHTTP())
        _ = try await rig.service.sync(trigger: .manual)
        #expect(try await rig.service.sync(trigger: .connect) == .synced(rig.clock.now))
        #expect(rig.http.requests.count == 2)
    }

    @Test func aSpentDailyBudgetDefersWithoutCallingTheNetwork() async throws {
        let clock = TestClock()
        let used = (0..<24).map { clock.now.addingTimeInterval(-Double($0) * 600) }
        let rig = try makeRig(http: try fixtureHTTP(), limiterStorage: InMemoryRequestLogStorage(used))
        guard case .deferred(let reason) = try await rig.service.sync(trigger: .connect) else {
            Issue.record("expected a deferral")
            return
        }
        #expect(reason.contains("daily request limit"))
        #expect(rig.http.requests.isEmpty)
        let status = await rig.service.status()
        #expect(status.requestsRemaining == 0)
        #expect(status.nextAllowed != nil)
    }

    @Test func authFailureIsRecordedAndLeavesDataAlone() async throws {
        let rig = try makeRig(http: FakeHTTP(status: 403))
        await #expect(throws: SimpleFINFetchError.authFailed) {
            try await rig.service.sync(trigger: .manual)
        }
        let status = await rig.service.status()
        #expect(status.lastSuccess == nil)
        #expect(status.lastError == SimpleFINFetchError.authFailed.localizedDescription)
        #expect(status.requestsUsed == 1)   // the server did answer
        #expect(try await rig.dataStore.accounts().isEmpty)
        // The Keychain item is NOT deleted automatically.
        #expect(rig.credentials.hasAccessURL)
    }

    @Test func paymentRequiredIsTyped() async throws {
        let rig = try makeRig(http: FakeHTTP(status: 402))
        await #expect(throws: SimpleFINFetchError.paymentRequired) {
            try await rig.service.sync(trigger: .manual)
        }
    }

    @Test func offlineFailsWithoutSpendingBudget() async throws {
        let rig = try makeRig(http: FakeHTTP { _ in throw URLError(.notConnectedToInternet) })
        await #expect(throws: SimpleFINFetchError.network(mayHaveReachedServer: false)) {
            try await rig.service.sync(trigger: .manual)
        }
        #expect(await rig.service.status().requestsUsed == 0)
    }

    @Test func aSuccessfulSyncClearsTheEarlierError() async throws {
        let body = try Fixture.data("simplefin_v1_basic")
        let counter = CallCounter()
        let rig = try makeRig(http: FakeHTTP { _ in counter.next() == 1 ? (500, Data()) : (200, body) })

        await #expect(throws: SimpleFINFetchError.badStatus(500)) {
            try await rig.service.sync(trigger: .manual)
        }
        #expect(await rig.service.status().lastError != nil)
        #expect(await rig.service.status().lastSuccess == nil)

        _ = try await rig.service.sync(trigger: .manual)
        let status = await rig.service.status()
        #expect(status.lastError == nil)
        #expect(status.lastSuccess == rig.clock.now)
        #expect(status.requestsUsed == 2)
    }

    @Test func v2ResponsesSyncToo() async throws {
        let rig = try makeRig(http: try fixtureHTTP("simplefin_v2_basic"))
        _ = try await rig.service.sync(trigger: .manual)
        let accounts = try await rig.dataStore.accounts()
        #expect(accounts.map(\.simplefinId) == ["ACT-2001"])
        #expect(accounts.first?.institution?.name == "Example Credit Union")
        #expect(await rig.service.status().warnings.count == 2)
    }

    @Test func malformedResponsesAreRecordedNotStored() async throws {
        let rig = try makeRig(http: FakeHTTP(status: 200, body: Data("<html>oops</html>".utf8)))
        await #expect(throws: SimpleFINFetchError.malformedResponse) {
            try await rig.service.sync(trigger: .manual)
        }
        #expect(try await rig.dataStore.accounts().isEmpty)
        #expect(await rig.service.status().lastError == SimpleFINFetchError.malformedResponse.localizedDescription)
    }
}

/// App-level wiring with in-memory fakes: claim → Keychain(fake) → sync → synced data on screen.
@MainActor
@Suite("Connection controller")
struct ConnectionControllerTests {
    private func makeEnvironment(
        credentials: InMemorySimpleFINCredentialStore = InMemorySimpleFINCredentialStore()
    ) throws -> (env: AppEnvironment, http: FakeHTTP, credentials: InMemorySimpleFINCredentialStore) {
        let accounts = try Fixture.data("simplefin_v1_basic")
        let http = FakeHTTP { request in
            request.httpMethod == "POST"
                ? (200, Data(TestData.accessURLString.utf8))
                : (200, accounts)
        }
        let env = AppEnvironment.make(
            container: try AppSchema.makeContainer(inMemory: true),
            credentials: credentials,
            http: http,
            logStorage: InMemoryRequestLogStorage(),
            clock: TestClock().asClosure
        )
        return (env, http, credentials)
    }

    @Test func firstLaunchShowsHonestDemoData() async throws {
        let (env, http, _) = try makeEnvironment()
        await env.connection.bootstrap()
        await env.sync.requestSync(trigger: .launch)

        #expect(env.store.dataSource == .demo)
        #expect(!env.store.accounts.isEmpty)
        #expect(!env.connection.isConnected)
        #expect(env.connection.sourceDescription == "Demo data (not connected)")
        #expect(env.sync.phase == .notConnected)
        #expect(http.requests.isEmpty)   // no access URL → no network
        // Default categories were seeded for the synced store.
        #expect(try await env.dataStore.categories().count == 8)
    }

    @Test func claimThenImmediateSyncShowsRealData() async throws {
        let (env, http, credentials) = try makeEnvironment()
        await env.connection.bootstrap()

        let connection = env.connection
        let model = ConnectSimpleFINViewModel(claimer: env.claimer) { await connection.handleConnected() }
        model.token = TestData.demoToken
        await model.connect()

        #expect(model.phase == .connected)
        #expect(model.token.isEmpty)
        #expect(credentials.hasAccessURL)
        #expect(connection.isConnected)
        #expect(env.store.dataSource == .synced)
        #expect(env.store.accounts.map(\.name).sorted() == ["Everyday Checking", "Rewards Visa"])
        #expect(env.store.transactions.count == 4)
        #expect(connection.hasSyncedData)
        #expect(connection.sourceDescription == "Synced from SimpleFIN")
        #expect(env.sync.lastSync != nil)

        // 1 claim POST + 1 /accounts GET.
        #expect(http.requests.map { $0.httpMethod ?? "" } == ["POST", "GET"])
    }

    @Test func disconnectDeletesCredentialsAndSimpleFINImportsImmediately() async throws {
        let (env, _, credentials) = try makeEnvironment()
        await env.connection.bootstrap()
        await env.connection.handleConnected_forTests(credentials)

        await env.connection.disconnect()
        #expect(!credentials.hasAccessURL)
        #expect(!env.connection.isConnected)
        #expect(!env.connection.hasSyncedData)
        #expect(!env.connection.hasSimpleFINData)
        #expect(env.store.dataSource == .demo)
        #expect(try await env.dataStore.accounts().isEmpty)
        #expect(try await env.dataStore.transactions(accountID: nil).isEmpty)
        #expect(try await env.dataStore.syncState().lastSuccess == nil)
    }

    @Test func relaunchWithAStoredAccessURLUsesSyncedData() async throws {
        let existing = InMemorySimpleFINCredentialStore(try TestData.accessURL())
        let (env, http, _) = try makeEnvironment(credentials: existing)
        await env.connection.bootstrap()
        #expect(env.store.dataSource == .synced)
        #expect(env.connection.isConnected)

        await env.sync.requestSync(trigger: .launch)
        #expect(http.requests.count == 1)
        #expect(env.store.accounts.count == 2)
    }

    @Test func rejectedTokenLeavesNothingConnected() async throws {
        let http = FakeHTTP(status: 403)
        let credentials = InMemorySimpleFINCredentialStore()
        let env = AppEnvironment.make(
            container: try AppSchema.makeContainer(inMemory: true), credentials: credentials, http: http,
            logStorage: InMemoryRequestLogStorage()
        )
        await env.connection.bootstrap()
        let model = ConnectSimpleFINViewModel(claimer: env.claimer) { await env.connection.handleConnected() }
        model.token = TestData.demoToken
        await model.connect()

        #expect(model.token.isEmpty)
        guard case .failed(let message) = model.phase else {
            Issue.record("expected a failure")
            return
        }
        #expect(message.lowercased().contains("compromised"))
        #expect(!credentials.hasAccessURL)
        #expect(!env.connection.isConnected)
        #expect(env.store.dataSource == .demo)
    }
}

extension ConnectionController {
    /// Test helper: save the fake access URL, then run the same hook the Connect flow runs.
    fileprivate func handleConnected_forTests(_ credentials: InMemorySimpleFINCredentialStore) async {
        if let url = SimpleFINAccessURL(parsing: TestData.accessURLString) {
            try? credentials.saveAccessURL(url)
        }
        await handleConnected()
    }
}
