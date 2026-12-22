import Foundation
import Observation

// Sync seam used by the UI. `SimpleFINSyncService` is the real implementation; `DeferredSyncService`
// remains as a do-nothing stand-in for previews.

/// What started a sync. Decides how soon after the last success another one may run.
enum SyncTrigger: Hashable, Sendable {
    /// App launch.
    case launch
    /// Pull-to-refresh, the toolbar Sync button, Settings "Sync now".
    case manual
    /// `BGAppRefreshTask`.
    case background
    /// Right after a successful claim; always runs.
    case connect

    /// Minimum gap since the last SUCCESSFUL sync. Keeps launches, pull-to-refresh spam, and background
    /// wakeups from burning the ~24/day budget. (design-spec §8.6: show "Up to date" instead of calling.)
    var minimumInterval: TimeInterval {
        switch self {
        case .launch: 15 * 60
        case .manual: 60
        case .background: 3 * 60 * 60
        case .connect: 0
        }
    }
}

enum SyncResult: Hashable, Sendable {
    case synced(Date)
    case notConnected
    /// Skipped on purpose, e.g. the daily request budget is spent or a sync just ran.
    case deferred(reason: String)
}

/// Everything chrome needs to describe sync honestly.
struct SyncStatusSnapshot: Equatable, Sendable {
    var isConnected = false
    var lastSuccess: Date?
    /// Last failure, already sanitized (fixed strings only).
    var lastError: String?
    /// Server-reported warnings from the last sync, already sanitized.
    var warnings: [String] = []
    var requestsUsed = 0
    var requestLimit = RequestRateLimiter.defaultLimit
    var nextAllowed: Date?

    var requestsRemaining: Int { max(requestLimit - requestsUsed, 0) }
}

protocol SyncService: Sendable {
    func sync(trigger: SyncTrigger) async throws -> SyncResult
    func status() async -> SyncStatusSnapshot
}

/// Stand-in: there is no connection, so there is nothing to sync.
struct DeferredSyncService: SyncService {
    func sync(trigger: SyncTrigger) async throws -> SyncResult { .notConnected }
    func status() async -> SyncStatusSnapshot { SyncStatusSnapshot() }
}

/// Observable sync state for chrome (sidebar footer, Settings). Owned by the App, above the size-class switch.
@MainActor
@Observable
final class SyncController {
    enum Phase: Hashable {
        case notConnected
        case idle
        case syncing
        case deferred(String)
        case failed(String)
    }

    /// SimpleFIN's published budget (~24 requests per day).
    static let dailyRequestLimit = RequestRateLimiter.defaultLimit

    private(set) var phase: Phase = .notConnected
    private(set) var snapshot = SyncStatusSnapshot()

    /// Starts optional categorization after a successful sync, before the data reload. Set by the app composition.
    @ObservationIgnored var afterSyncing: (@MainActor () async -> Void)?

    /// Called after a successful sync so data can be reloaded. Set once by the app composition.
    @ObservationIgnored var onSynced: (@MainActor () async -> Void)?

    @ObservationIgnored private let service: any SyncService

    init(service: any SyncService) {
        self.service = service
    }

    var lastSync: Date? { snapshot.lastSuccess }

    func requestSync(trigger: SyncTrigger = .manual) async {
        guard phase != .syncing else { return }
        phase = .syncing
        let service = self.service
        var didSync = false
        do {
            switch try await service.sync(trigger: trigger) {
            case .synced:
                phase = .idle
                didSync = true
            case .notConnected:
                phase = .notConnected
            case .deferred(let reason):
                phase = .deferred(reason)
            }
        } catch is CancellationError {
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
        }
        await refreshStatus()
        if didSync {
            await afterSyncing?()
            await onSynced?()
        }
    }

    /// Re-reads persisted status (last sync, request budget, connection) without touching the network.
    func refreshStatus() async {
        let service = self.service
        snapshot = await service.status()
        if phase != .syncing {
            if !snapshot.isConnected {
                phase = .notConnected
            } else if phase == .notConnected {
                phase = .idle
            }
        }
    }

    /// One short line for chrome.
    var statusDescription: String {
        switch phase {
        case .notConnected: "No accounts connected"
        case .syncing: "Syncing…"
        case .deferred(let reason): "Sync deferred: \(reason)"
        case .failed(let message): "Sync failed: \(message)"
        case .idle:
            if let error = snapshot.lastError {
                "Last sync failed: \(error)"
            } else if let lastSync {
                "Last sync \(lastSync.formatted(.relative(presentation: .named)))"
            } else {
                "Connected, not synced yet"
            }
        }
    }

    var requestBudgetDescription: String {
        "\(snapshot.requestsUsed) of \(snapshot.requestLimit) in the last 24 hours"
    }
}
