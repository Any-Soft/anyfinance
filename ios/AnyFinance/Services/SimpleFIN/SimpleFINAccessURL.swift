import Foundation

/// The SimpleFIN access URL: `https://user:password@host/path`. It IS a credential.
///
/// - Only ever persisted in the Keychain (`SimpleFINCredentialStore`), via `storageString`.
/// - Never logged: `description`, `debugDescription` and the reflection mirror are all redacted, so
///   `print`, `dump`, and string interpolation can't leak it.
/// - `baseURL` has the credentials stripped; requests authenticate with an `Authorization` header,
///   so the credentials never appear in a request URL either.
struct SimpleFINAccessURL: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// `https://host/path`, no user or password.
    let baseURL: URL
    private let username: String
    private let password: String

    /// Fails unless the string is an `https://` URL with a non-empty host, user, and password.
    init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            var components = URLComponents(string: trimmed),
            components.scheme?.lowercased() == "https",
            let host = components.host, !host.isEmpty,
            let user = components.user, !user.isEmpty,
            let password = components.password, !password.isEmpty
        else { return nil }
        components.user = nil
        components.password = nil
        components.fragment = nil
        guard let base = components.url else { return nil }
        self.baseURL = base
        self.username = user
        self.password = password
    }

    /// Value for the HTTP `Authorization` header (Basic).
    var authorizationHeaderValue: String {
        "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    /// Full URL including credentials. ONLY for writing to the Keychain.
    var storageString: String {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else { return "" }
        components.user = username
        components.password = password
        return components.string ?? ""
    }

    var description: String { "SimpleFINAccessURL(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
