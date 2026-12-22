import Foundation
import Observation

/// State machine for the Connect SimpleFIN screen. It validates input and delegates to an injected
/// `SimpleFINClaiming` (production: claim on-device → save the access URL in the Keychain), then runs
/// `onConnected` (production: switch to synced data and sync immediately). It never touches the network or
/// Keychain itself, so it is testable with fakes.
///
/// Security: this type never logs, prints, or persists the token. The field is cleared after EVERY attempt,
/// success or failure: a setup token is single-use, so after a 200 or a 403 it is spent either way.
@MainActor
@Observable
final class ConnectSimpleFINViewModel {
    enum Phase: Equatable {
        case idle
        case working
        /// Connected and the first sync was kicked off.
        case connected
        /// Preview/stub claimers only (`DeferredClaimService`); the real claimer never returns this.
        case notYetAvailable
        case failed(String)
    }

    var token = ""
    private(set) var phase: Phase = .idle

    @ObservationIgnored private let claimer: any SimpleFINClaiming
    @ObservationIgnored private let onConnected: (@MainActor () async -> Void)?

    init(claimer: any SimpleFINClaiming, onConnected: (@MainActor () async -> Void)? = nil) {
        self.claimer = claimer
        self.onConnected = onConnected
    }

    var trimmedToken: String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSubmit: Bool {
        !trimmedToken.isEmpty && phase != .working
    }

    func connect() async {
        let candidate = trimmedToken
        guard !candidate.isEmpty else {
            phase = .failed(ClaimError.emptyToken.localizedDescription)
            return
        }
        guard phase != .working else { return }
        phase = .working
        let claimer = self.claimer
        do {
            let outcome = try await claimer.claim(setupToken: candidate)
            token = ""
            switch outcome {
            case .connected:
                await onConnected?()
                phase = .connected
            case .notYetAvailable:
                phase = .notYetAvailable
            }
        } catch is CancellationError {
            token = ""
            phase = .idle
        } catch {
            token = ""
            phase = .failed(error.localizedDescription)
        }
    }
}
