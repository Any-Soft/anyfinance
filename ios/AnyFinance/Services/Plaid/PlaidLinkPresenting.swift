import Observation
import SwiftUI
#if canImport(LinkKit)
import LinkKit
#endif

enum PlaidLinkOutcome: Sendable {
    case success(PlaidLinkSuccess)
    case cancelled
    case failed
}

/// The seam between the app and Plaid's Link SDK. Unit tests inject a fake that returns a fixture outcome; they
/// never import or present LinkKit. `LinkKitPresenter` is the only type that touches the SDK.
@MainActor
protocol PlaidLinkPresenting: AnyObject {
    /// Presents Link for a `link_token` (new Item or update mode) and returns when Link finishes.
    func present(linkToken: PlaidSecret) async -> PlaidLinkOutcome
}

/// LinkKit 7 (SPM `https://github.com/plaid/plaid-link-ios-spm`, product `LinkKit`), session-based API:
/// `LinkTokenConfiguration` + `Plaid.createPlaidLinkSession`, presented in a SwiftUI sheet.
///
/// Verified against LinkKit 7.4's public interface. The SDK resumes OAuth automatically when iOS brings
/// the app back through its Universal Link; retain the same session until onSuccess/onExit.
@MainActor
@Observable
final class LinkKitPresenter: PlaidLinkPresenting {
    var isPresented = false

    #if canImport(LinkKit)
    @ObservationIgnored private var session: PlaidLinkSession?
    #endif
    @ObservationIgnored private var continuation: CheckedContinuation<PlaidLinkOutcome, Never>?

    func present(linkToken: PlaidSecret) async -> PlaidLinkOutcome {
        #if canImport(LinkKit)
        guard continuation == nil else { return .failed }
        return await withCheckedContinuation { (continuation: CheckedContinuation<PlaidLinkOutcome, Never>) in
            self.continuation = continuation
            let configuration = LinkTokenConfiguration(
                token: linkToken.reveal(),
                onSuccess: { [weak self] success in
                    let result = PlaidLinkSuccess(
                        publicToken: PlaidSecret(success.publicToken),
                        institutionID: success.metadata.institution.id,
                        institutionName: success.metadata.institution.name
                    )
                    Task { @MainActor in self?.finish(.success(result)) }
                },
                onExit: { [weak self] exit in
                    let failed = exit.error != nil
                    Task { @MainActor in self?.finish(failed ? .failed : .cancelled) }
                },
                onEvent: { _ in },
                onLoad: { }
            )
            do {
                session = try Plaid.createPlaidLinkSession(configuration: configuration)
                isPresented = true
            } catch {
                finish(.failed)
            }
        }
        #else
        return .failed
        #endif
    }

    @ViewBuilder func sheetContent() -> some View {
        #if canImport(LinkKit)
        if let session { session.sheet() }
        #endif
    }

    /// Called when the sheet is dismissed by the system (swipe down).
    func sheetDismissed() {
        finish(.cancelled)
    }

    private func finish(_ outcome: PlaidLinkOutcome) {
        isPresented = false
        #if canImport(LinkKit)
        session = nil
        #endif
        let pending = continuation
        continuation = nil
        pending?.resume(returning: outcome)
    }
}

/// Presents Link above Settings, which is already a sheet. The session lives in AppEnvironment across folds.
struct PlaidLinkHost: ViewModifier {
    @Bindable var presenter: LinkKitPresenter

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $presenter.isPresented, onDismiss: { presenter.sheetDismissed() }) {
                presenter.sheetContent()
            }
    }
}
