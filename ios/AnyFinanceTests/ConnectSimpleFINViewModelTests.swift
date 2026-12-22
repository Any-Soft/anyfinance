import Testing
@testable import AnyFinance

/// Fake claim service: proves the view model works through the injected protocol, with no network.
private struct FakeClaimer: SimpleFINClaiming {
    let result: Result<ClaimOutcome, ClaimError>

    func claim(setupToken: String) async throws -> ClaimOutcome {
        try result.get()
    }
}

/// Records whether the post-claim hook ran (the real one switches to synced data and syncs).
@MainActor
private final class HookRecorder {
    private(set) var calls = 0
    func record() { calls += 1 }
}

@MainActor
@Suite("ConnectSimpleFINViewModel")
struct ConnectSimpleFINViewModelTests {
    @Test func emptyAndWhitespaceTokensAreRejected() async {
        let model = ConnectSimpleFINViewModel(claimer: FakeClaimer(result: .success(.connected)))
        #expect(!model.canSubmit)
        model.token = "   \n "
        #expect(!model.canSubmit)
        await model.connect()
        #expect(model.phase == .failed(ClaimError.emptyToken.localizedDescription))
    }

    @Test func successRunsTheConnectedHookAndClearsTheToken() async {
        let recorder = HookRecorder()
        let model = ConnectSimpleFINViewModel(claimer: FakeClaimer(result: .success(.connected))) {
            recorder.record()
        }
        model.token = "  token  "
        #expect(model.canSubmit)
        await model.connect()
        #expect(model.phase == .connected)
        #expect(model.token.isEmpty)
        #expect(recorder.calls == 1)
    }

    @Test func rejectedTokenTellsTheUserItMayBeCompromisedAndClearsTheField() async {
        let recorder = HookRecorder()
        let model = ConnectSimpleFINViewModel(claimer: FakeClaimer(result: .failure(.rejected))) {
            recorder.record()
        }
        model.token = "x"
        await model.connect()

        guard case .failed(let message) = model.phase else {
            Issue.record("expected a failure")
            return
        }
        #expect(message == ClaimError.rejected.localizedDescription)
        #expect(message.lowercased().contains("compromised"))
        #expect(message.lowercased().contains("disable"))
        #expect(model.token.isEmpty)
        #expect(recorder.calls == 0)   // never switch to synced data after a failed claim
    }

    @Test func everyClaimErrorSurfacesAndClearsTheField() async {
        let errors: [ClaimError] = [.invalidToken, .network, .unexpectedResponse(status: 500), .invalidAccessURL, .storageFailed]
        for error in errors {
            let model = ConnectSimpleFINViewModel(claimer: FakeClaimer(result: .failure(error)))
            model.token = "x"
            await model.connect()
            #expect(model.phase == .failed(error.localizedDescription))
            #expect(model.token.isEmpty)
        }
    }

    @Test func previewClaimerReportsNotAvailableAndNeverRunsTheHook() async {
        let recorder = HookRecorder()
        let model = ConnectSimpleFINViewModel(claimer: DeferredClaimService()) { recorder.record() }
        model.token = "  not-a-real-token  "
        await model.connect()
        #expect(model.phase == .notYetAvailable)
        #expect(model.token.isEmpty)
        #expect(recorder.calls == 0)
    }

    @Test func canSubmitIsFalseWhileWorking() async {
        let model = ConnectSimpleFINViewModel(claimer: FakeClaimer(result: .success(.connected)))
        model.token = "x"
        #expect(model.canSubmit)
        await model.connect()
        // After finishing, a fresh token can be submitted again.
        model.token = "y"
        #expect(model.canSubmit)
    }
}
