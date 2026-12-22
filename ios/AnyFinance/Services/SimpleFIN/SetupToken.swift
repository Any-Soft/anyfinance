import Foundation

/// SimpleFIN setup token → claim URL.
///
/// The token is Base64 of the claim URL. We accept standard and URL-safe alphabets, with or without
/// `=` padding, and ignore whitespace (pasted tokens often wrap). The decoded value must be an `https://`
/// URL with a host; plain HTTP is always rejected.
enum SetupToken {
    /// Decoded text, or nil if the input isn't valid Base64 / UTF-8. Does not validate it as a URL.
    static func decodeBase64(_ raw: String) -> String? {
        var text = raw.filter { !$0.isWhitespace }
        text = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "="))
        guard !text.isEmpty, text.count % 4 != 1 else { return nil }
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        guard let data = Data(base64Encoded: text) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Throws `ClaimError.emptyToken` for blank input and `ClaimError.invalidToken` for anything that
    /// isn't Base64 of an `https://` URL. The token is never included in an error or a log line.
    static func claimURL(from token: String) throws -> URL {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ClaimError.emptyToken }
        guard
            let decoded = decodeBase64(trimmed)?.trimmingCharacters(in: .whitespacesAndNewlines),
            let url = URL(string: decoded),
            url.scheme?.lowercased() == "https",
            let host = url.host, !host.isEmpty,
            url.user == nil
        else { throw ClaimError.invalidToken }
        return url
    }
}
