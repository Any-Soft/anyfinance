import BackgroundTasks
import Foundation

/// Optional `BGAppRefreshTask` sync.
///
/// Registration is done by the SwiftUI scene modifier `.backgroundTask(.appRefresh(identifier))` in
/// `AnyFinanceApp`. The identifier is declared in `Info.plist` (`BGTaskSchedulerPermittedIdentifiers`) along
/// with `UIBackgroundModes = fetch`. Each run schedules the next one first, then syncs; the sync itself still
/// goes through `SimpleFINSyncService`, so the daily cap and the 3-hour background minimum apply.
enum BackgroundRefresh {
    static let identifier = "ai.anysoft.anyfinance.refresh"

    /// Ask the system for a run no sooner than this. At most ~4 a day, far under the ~24/day cap.
    static let earliestInterval: TimeInterval = 6 * 60 * 60

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: earliestInterval)
        // Submission can legitimately fail (Background App Refresh off, simulator): then there is no refresh.
        // `submit(_:)` is deprecated in iOS 27.0; the completion-handler form keeps this synchronous. Errors ignored.
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }
    }

    /// `categorize` runs after the sync: merchant memory always, the model only if available, fail-soft and bounded.
    /// It checks for cancellation between chunks, so an expiring background task is never held hostage.
    static func run(_ service: any SyncService, categorize: (@Sendable () async -> Void)? = nil) async {
        schedule()
        _ = try? await service.sync(trigger: .background)
        await categorize?()
    }
}
