import Foundation

/// Link stand-in for previews and demo mode: returns a preset outcome and never presents anything.
@MainActor
final class StaticLinkPresenter: PlaidLinkPresenting {
    var outcome: PlaidLinkOutcome
    private(set) var presentedCount = 0

    init(outcome: PlaidLinkOutcome = .cancelled) { self.outcome = outcome }

    func present(linkToken: PlaidSecret) async -> PlaidLinkOutcome {
        presentedCount += 1
        return outcome
    }
}
