import Foundation
import Observation

/// Observable state for categorization chrome (Settings), and the entry points that start a run. Owned by the App,
/// above the size-class switch, like `SyncController`.
///
/// Runs one at a time. A request that arrives mid-run is remembered and served once the current run ends, so rows
/// that arrived during a long AI pass are not forgotten.
@MainActor
@Observable
final class CategorizationController {
    enum Phase: Equatable {
        case idle
        /// `total` is 0 until the model step knows how many transactions it will ask about.
        case running(done: Int, total: Int)
        case finished(applied: Int)
        /// AI was wanted but the model cannot run. The note is Settings-ready.
        case unavailable(String)
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastOutcome: CategorizationOutcome?
    /// Why the model can't run, when it can't (nil = fine or not checked yet).
    private(set) var availabilityNote: String?
    private(set) var isAIEnabled: Bool

    /// Called after a run changed rows, so the app can reload. Set once by the app composition.
    @ObservationIgnored var onApplied: (@MainActor () async -> Void)?

    @ObservationIgnored private let pipeline: CategorizationPipeline
    @ObservationIgnored private let preferences: any CategorizationPreferences
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var rerunRequested = false

    init(pipeline: CategorizationPipeline, preferences: any CategorizationPreferences) {
        self.pipeline = pipeline
        self.preferences = preferences
        self.isAIEnabled = preferences.isAIEnabled
    }

    var isBusy: Bool { if case .running = phase { true } else { false } }

    // MARK: Settings

    func setAIEnabled(_ enabled: Bool) {
        isAIEnabled = enabled
        preferences.isAIEnabled = enabled
    }

    func refreshAvailability() async {
        availabilityNote = await pipeline.categorizer.unavailabilityNote
    }

    /// The model note, or a plain statement that AI is off. Nil when there is nothing to say.
    var modelNote: String? {
        if let issue = lastOutcome?.issue { return issue.message }
        if case .unavailable(let note) = phase { return note }
        return isAIEnabled ? availabilityNote : "Automatic AI tagging is off. Your saved rules still run during sync."
    }

    /// One line under the buttons.
    var statusText: String? {
        switch phase {
        case .idle:
            return nil
        case .running(let done, let total):
            return total > 0 ? "Tagging \(done) of \(total)…" : "Tagging…"
        case .finished(let applied):
            if applied > 0 { return "Tagged \(applied) \(applied == 1 ? "transaction" : "transactions")" }
            return (lastOutcome?.remaining ?? 0) == 0 ? "No transactions to tag" : "No new tags found"
        case .unavailable:
            // The reason is `modelNote`, shown right below.
            return "No new tags: the on-device model isn't available."
        case .failed:
            let applied = lastOutcome?.applied ?? 0
            return applied > 0 ? "Tagged \(applied); some transactions couldn't be tagged." : "AI tagging couldn't finish."
        }
    }

    // MARK: Entry points

    /// Destructive bulk action: UI must obtain confirmation before entering this path.
    func retagAllWithAI() async {
        guard !isRunning else { return }
        await run(scope: .allWithoutRules)
    }

    /// Importers have already run explicit rules. Eligibility is consumed even with the toggle off.
    func afterSync() async {
        await run(scope: .newTransactions)
    }

    // MARK: Run

    private func run(scope: CategorizationScope) async {
        guard !isRunning else {
            rerunRequested = true
            return
        }
        isRunning = true
        phase = .running(done: 0, total: 0)
        await refreshAvailability()

        let outcome = await pipeline.run(useAI: scope == .allWithoutRules || isAIEnabled, scope: scope) { [weak self] done, total in
            await self?.setProgress(done: done, total: total)
        }
        lastOutcome = outcome

        if let issue = outcome.issue {
            phase = .failed(issue.message)
        } else if outcome.aiUnavailable, outcome.applied == 0, outcome.remaining > 0, let note = availabilityNote {
            phase = .unavailable(note)
        } else {
            phase = .finished(applied: outcome.applied)
        }
        isRunning = false
        if outcome.applied > 0 { await onApplied?() }

        if rerunRequested {
            rerunRequested = false
            await run(scope: .newTransactions)
        }
    }

    private func setProgress(done: Int, total: Int) {
        phase = .running(done: done, total: total)
    }
}
