import Foundation
import Observation

/// What the "Add to Splitwise" sheet needs to start.
struct SplitwisePickerData: Sendable {
    var me: SplitwiseProfile
    var groups: [SplitwiseGroup]
    var friends: [SplitwisePerson]
    var categories: [SplitwiseCategory]
}

/// Observable Splitwise state for Settings and the transaction detail. Owned by the App (above the size-class switch).
/// All network goes through a `SplitwiseAPI` built from the Keychain key at the moment of use, so the key never sits
/// in a long-lived property. Messages are fixed strings (see `SplitwiseError`): no key, no URL.
///
/// Nothing here can block the rest of the app: every call is async, fails into a message, and touches no other feature.
@MainActor
@Observable
final class SplitwiseController {
    enum State: Equatable {
        case disconnected
        case connected(SplitwiseProfile)
    }

    private(set) var state: State = .disconnected
    private(set) var isBusy = false
    /// The last Settings-visible problem (a rejected key, a Keychain failure).
    private(set) var message: String?
    /// A saved key was refused (401). Settings asks for a new one; nothing is deleted automatically.
    private(set) var keyRejected = false
    /// A call came back 403: the key may be fine but the plan doesn't allow API access (Splitwise Pro). Add to Splitwise
    /// then uses copy & open. Cleared on a successful connect or a disconnect.
    private(set) var planRestricted = false

    @ObservationIgnored private let secrets: any SplitwiseSecretStore
    @ObservationIgnored private let makeClient: @Sendable (SplitwiseAPIKey) -> any SplitwiseAPI

    init(secrets: any SplitwiseSecretStore, makeClient: @escaping @Sendable (SplitwiseAPIKey) -> any SplitwiseAPI) {
        self.secrets = secrets
        self.makeClient = makeClient
        if secrets.hasKey(), let profile = try? secrets.loadProfile() { state = .connected(profile) }
    }

    // MARK: Derived

    var isConnected: Bool { if case .connected = state { true } else { false } }
    var profile: SplitwiseProfile? { if case .connected(let profile) = state { profile } else { nil } }

    /// Which "Add to Splitwise" path applies right now.
    var addMode: SplitwiseAddMode {
        SplitwiseAddMode.select(isConnected: isConnected, keyRejected: keyRejected, planRestricted: planRestricted)
    }

    /// "Connected as Demo User" / "Not connected".
    var statusText: String {
        if let profile { return "Connected as \(profile.displayName)" }
        return "Not connected"
    }

    // MARK: Connect / disconnect

    /// Verifies the key with `get_current_user`; only a key Splitwise accepts is saved.
    @discardableResult
    func connect(key text: String) async -> Bool {
        guard let key = SplitwiseAPIKey(text) else {
            message = "Paste your Splitwise API key (one line, no spaces)."
            return false
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let user = try await makeClient(key).currentUser()
            do {
                try secrets.saveKey(key)
                try secrets.saveProfile(user.profile)
            } catch {
                try? secrets.deleteKey()
                message = SplitwiseError.storageFailed.errorDescription
                return false
            }
            state = .connected(user.profile)
            keyRejected = false
            planRestricted = false
            message = nil
            return true
        } catch {
            // A 403 on connect still shows its message, and means the app keeps working without the API.
            if error as? SplitwiseError == .forbidden { planRestricted = true }
            message = describe(error)
            return false
        }
    }

    /// Deletes the Keychain item. Local expense links stay so rows still show the marker.
    func disconnect() {
        do {
            try secrets.deleteKey()
            try secrets.deleteProfile()
            state = .disconnected
            keyRejected = false
            planRestricted = false
            message = nil
        } catch {
            message = "Couldn't remove the saved key from the Keychain."
        }
    }

    /// A key is saved but its profile isn't (the profile write failed once): look it up again. Offline is fine.
    func load() async {
        guard !isConnected, secrets.hasKey(), let key = try? secrets.loadKey() else { return }
        if let user = try? await makeClient(key).currentUser() {
            try? secrets.saveProfile(user.profile)
            state = .connected(user.profile)
        }
    }

    // MARK: Calls (each throws `SplitwiseError`)

    /// Groups, friends and categories for the sheet. Categories are optional: if they fail the sheet still works.
    func loadPickerData() async throws -> SplitwisePickerData {
        guard let profile else { throw SplitwiseError.notConnected }
        let api = try client()
        do {
            // One at a time: Splitwise's limits are conservative and not published.
            let groups = try await api.groups()
            let friends = try await api.friends()
            let categories = (try? await api.categories()) ?? []
            return SplitwisePickerData(me: profile, groups: groups, friends: friends, categories: categories)
        } catch {
            throw note(error)
        }
    }

    func createExpense(_ request: SplitwiseCreateExpenseRequest) async throws -> SplitwiseCreatedExpense {
        let api = try client()
        do { return try await api.createExpense(request) } catch { throw note(error) }
    }

    func deleteExpense(id: Int) async throws -> SplitwiseDeleteOutcome {
        let api = try client()
        do { return try await api.deleteExpense(id: id) } catch { throw note(error) }
    }

    /// A user-facing sentence for any error.
    func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Something went wrong talking to Splitwise."
    }

    // MARK: Plumbing

    private func client() throws -> any SplitwiseAPI {
        guard isConnected, let key = try? secrets.loadKey() else { throw SplitwiseError.notConnected }
        return makeClient(key)
    }

    /// Remembers a refused key, and normalizes any non-Splitwise error (transport, decoding) into a message-safe one.
    private func note(_ error: Error) -> Error {
        if error is CancellationError { return error }
        guard let splitwise = error as? SplitwiseError else { return SplitwiseError.network }
        if splitwise == .unauthorized {
            keyRejected = true
            message = splitwise.errorDescription
        }
        if splitwise == .forbidden { planRestricted = true }
        return splitwise
    }
}
