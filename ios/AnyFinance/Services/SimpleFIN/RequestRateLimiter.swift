import Foundation

/// Where request timestamps are kept. A file (or in memory for tests). NEVER the Keychain, and
/// nothing stored here is sensitive: just a list of times.
protocol RequestLogStorage: Sendable {
    func load() throws -> [Date]
    func save(_ dates: [Date]) throws
}

/// JSON array of epoch seconds in Application Support.
struct FileRequestLogStorage: RequestLogStorage {
    let url: URL

    static var standard: FileRequestLogStorage {
        FileRequestLogStorage(url: URL.applicationSupportDirectory.appending(path: "sync-requests.json"))
    }

    func load() throws -> [Date] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let seconds = try JSONDecoder().decode([Double].self, from: Data(contentsOf: url))
        return seconds.map { Date(timeIntervalSince1970: $0) }
    }

    func save(_ dates: [Date]) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(dates.map(\.timeIntervalSince1970))
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Volatile storage for previews and tests.
final class InMemoryRequestLogStorage: RequestLogStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var dates: [Date]

    init(_ dates: [Date] = []) { self.dates = dates }

    func load() throws -> [Date] {
        lock.lock(); defer { lock.unlock() }
        return dates
    }

    func save(_ dates: [Date]) throws {
        lock.lock(); defer { lock.unlock() }
        self.dates = dates
    }
}

struct RateLimitStatus: Equatable, Sendable {
    let limit: Int
    let used: Int
    /// When the next request is allowed; nil if one is allowed now.
    let nextAllowed: Date?

    var remaining: Int { max(limit - used, 0) }
    var canSync: Bool { used < limit }
}

/// Local bookkeeping for SimpleFIN's ~24 `/accounts` requests per day.
///
/// WINDOW: a rolling 24 hours, not a calendar day. SimpleFIN doesn't publish which it enforces, and a
/// calendar-day counter would allow 48 requests across a midnight boundary. A rolling window never
/// exceeds 24 in ANY 24-hour span, so it is safe under either interpretation.
///
/// `SimpleFINClient` reserves a slot before each call, then records or releases it when the call ends, so
/// overlapping calls can't pass the cap together. Only actual HTTP calls are recorded; local validation
/// failures never are.
actor RequestRateLimiter {
    static let defaultLimit = 24
    static let defaultWindow: TimeInterval = 24 * 60 * 60

    private let storage: any RequestLogStorage
    private let limit: Int
    private let window: TimeInterval
    private var timestamps: [Date]
    /// Slots held by calls still in progress. Memory only: they become timestamps once the call counts.
    private var reserved = 0

    init(
        storage: any RequestLogStorage,
        limit: Int = RequestRateLimiter.defaultLimit,
        window: TimeInterval = RequestRateLimiter.defaultWindow
    ) {
        self.storage = storage
        self.limit = limit
        self.window = window
        self.timestamps = (try? storage.load()) ?? []
    }

    /// Reserved slots count as used, as if their requests were made `now`.
    func status(at now: Date) -> RateLimitStatus {
        let live = liveTimestamps(at: now) + Array(repeating: now, count: reserved)
        var next: Date?
        if live.count >= limit, limit > 0 {
            // The request whose expiry frees a slot: with `used` entries and a cap of `limit`,
            // it is the (used - limit)th oldest.
            next = live[live.count - limit].addingTimeInterval(window)
        }
        return RateLimitStatus(limit: limit, used: live.count, nextAllowed: next)
    }

    func canSync(at now: Date) -> Bool { status(at: now).canSync }
    func remaining(at now: Date) -> Int { status(at: now).remaining }
    func nextAllowed(at now: Date) -> Date? { status(at: now).nextAllowed }

    /// Checks the cap and takes a slot in one step. Returns nil if a slot was reserved, otherwise the
    /// status that refused it. Every reservation must end in exactly one `recordReservedRequest(at:)`
    /// or `releaseReservation()`.
    func reserveRequest(at now: Date) -> RateLimitStatus? {
        let status = status(at: now)
        guard status.canSync else { return status }
        reserved += 1
        return nil
    }

    /// The reserved call counted: turn its slot into a timestamp.
    func recordReservedRequest(at now: Date) {
        releaseReservation()
        recordRequest(at: now)
    }

    /// The reserved call didn't count: give its slot back.
    func releaseReservation() {
        assert(reserved > 0, "released a slot that was never reserved")
        reserved = max(reserved - 1, 0)
    }

    func recordRequest(at now: Date) {
        timestamps = liveTimestamps(at: now) + [now]
        try? storage.save(timestamps)
    }

    /// Timestamps still inside the window, oldest first. Future-dated entries (the clock was moved
    /// back) are clamped to `now` ONCE, in place, so they age normally from then on and can't lock the
    /// user out for longer than one window. Callers must pass non-decreasing `now` values.
    private func liveTimestamps(at now: Date) -> [Date] {
        timestamps = timestamps.map { min($0, now) }
        return timestamps.filter { now.timeIntervalSince($0) < window }.sorted()
    }
}
