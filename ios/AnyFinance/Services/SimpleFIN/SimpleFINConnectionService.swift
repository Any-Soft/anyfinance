import Foundation

/// The real `SimpleFINClaiming`: claim the setup token on-device, then save the access URL in the
/// credential store (Keychain in production). Syncing right after is done by the caller (the Connect
/// view model's `onConnected`), so this type stays free of UI and SwiftData.
///
/// The setup token is never stored; the access URL goes only to the credential store.
struct SimpleFINConnectionService: SimpleFINClaiming {
    let claimClient: SimpleFINClaimClient
    let credentials: any SimpleFINCredentialStore

    func claim(setupToken: String) async throws -> ClaimOutcome {
        let accessURL = try await claimClient.claim(setupToken: setupToken)
        do {
            try credentials.saveAccessURL(accessURL)
        } catch {
            // The token is single-use and is now spent; tell the user to make a new one.
            throw ClaimError.storageFailed
        }
        return .connected
    }
}
