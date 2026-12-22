import Foundation

/// The real sync: load the access URL from the credential store, check the guards (min interval, daily
/// cap), make ONE `/accounts` call, upsert into SwiftData, snapshot balances, and record the outcome.
///
/// Guards, in order, none of which touch the network:
/// 1. no access URL → `.notConnected`
/// 2. a successful sync is too recent for this trigger → `.deferred("Up to date")`
/// 3. daily cap spent (rolling 24 h) → `.deferred` with when the next sync is allowed
///
/// Window: from the last success minus a 3-day overlap (so pending→posted changes are re-seen), or 90 days
/// back on the first sync, never older than 90 days. [UNVERIFIED] the bridge's maximum range; 90 days is
/// the commonly documented limit.
actor SimpleFINSyncService: SyncService {
    static let initialLookback: TimeInterval = 90 * 24 * 60 * 60
    static let overlap: TimeInterval = 3 * 24 * 60 * 60

    private let credentials: any SimpleFINCredentialStore
    private let client: SimpleFINClient
    private let limiter: RequestRateLimiter
    private let dataStore: FinanceDataStore
    private let clock: @Sendable () -> Date

    init(
        credentials: any SimpleFINCredentialStore,
        client: SimpleFINClient,
        limiter: RequestRateLimiter,
        dataStore: FinanceDataStore,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.credentials = credentials
        self.client = client
        self.limiter = limiter
        self.dataStore = dataStore
        self.clock = clock
    }

    func sync(trigger: SyncTrigger) async throws -> SyncResult {
        let now = clock()
        let sessionID = await dataStore.simpleFINSyncSession()

        let accessURL: SimpleFINAccessURL
        do {
            guard let stored = try credentials.loadAccessURL() else { return .notConnected }
            accessURL = stored
        } catch {
            throw SimpleFINFetchError.credentialsUnavailable
        }

        let state = (try? await dataStore.syncState()) ?? SyncStateSnapshot()
        if let last = state.lastSuccess, now.timeIntervalSince(last) < trigger.minimumInterval {
            return .deferred(reason: "up to date")
        }

        let limit = await limiter.status(at: now)
        guard limit.canSync else {
            return .deferred(reason: Self.limitReason(limit.nextAllowed))
        }

        let earliest = now.addingTimeInterval(-Self.initialLookback)
        let start = max(state.lastSuccess.map { $0.addingTimeInterval(-Self.overlap) } ?? earliest, earliest)

        do {
            let set = try await client.fetchAccounts(accessURL: accessURL, startDate: start, endDate: now)
            do {
                guard try await dataStore.applySimpleFINSync(set, sessionID: sessionID, syncedAt: now, fetchStart: start) else {
                    return .notConnected
                }
            } catch {
                throw SimpleFINFetchError.storage
            }
            return .synced(now)
        } catch let error as SimpleFINFetchError {
            if case .rateLimited(let next) = error {
                return .deferred(reason: Self.limitReason(next))
            }
            let recorded = try? await dataStore.recordSimpleFINFailure(sessionID: sessionID, at: now, message: error.localizedDescription)
            if recorded == false { return .notConnected }
            throw error
        }
    }

    func status() async -> SyncStatusSnapshot {
        let now = clock()
        let state = (try? await dataStore.syncState()) ?? SyncStateSnapshot()
        let limit = await limiter.status(at: now)
        return SyncStatusSnapshot(
            isConnected: credentials.hasAccessURL,
            lastSuccess: state.lastSuccess,
            lastError: state.lastError,
            warnings: state.warnings,
            requestsUsed: limit.used,
            requestLimit: limit.limit,
            nextAllowed: limit.nextAllowed
        )
    }

    private static func limitReason(_ next: Date?) -> String {
        guard let next else { return "daily request limit reached" }
        return "daily request limit reached; next sync after \(next.formatted(date: .omitted, time: .shortened))"
    }
}
