import Foundation

/// The personal API key. Never printed, logged or dumped: `description`, `debugDescription` and the reflection
/// mirror are redacted, so `print`, `dump` and interpolation can't leak it. Read it with `reveal()` only at the point
/// of use (the Authorization header, or a Keychain write). Deliberately not `Codable`.
struct SplitwiseAPIKey: Sendable, Hashable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let value: String

    /// Trims whitespace; nil when blank or when it contains whitespace / control characters inside (a pasted
    /// sentence, or anything that could break out of a header).
    init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || $0.value < 0x20 || $0.value == 0x7F })
        else { return nil }
        value = trimmed
    }

    func reveal() -> String { value }

    var description: String { "SplitwiseAPIKey(redacted)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// Non-secret facts about the connected account, kept next to the key so Settings can say "Connected as …" offline.
struct SplitwiseProfile: Codable, Equatable, Hashable, Sendable {
    var id: Int
    var displayName: String
}
