import Foundation

/// Text hygiene for anything that came from the SimpleFIN server.
enum SimpleFINText {
    /// Removes control and invisible formatting characters (including bidi overrides), turns any
    /// whitespace run into one space, trims, and truncates. For names and descriptions.
    static func tidy(_ raw: String, maxLength: Int = 500) -> String {
        truncate(normalize(raw), maxLength: maxLength)
    }

    /// `tidy`, plus URLs and `user:pass@host` fragments replaced with placeholders, so a server-supplied
    /// message can never put a link or a credential on screen. Use for every error/warning string.
    static func sanitize(_ raw: String, maxLength: Int = 200) -> String {
        var text = normalize(raw)
        text = text.replacingOccurrences(
            of: #"(?i)\b[a-z][a-z0-9+.\-]*://\S*"#, with: "[link]", options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\S+:\S+@\S+"#, with: "[redacted]", options: .regularExpression
        )
        return truncate(text, maxLength: maxLength)
    }

    private static func normalize(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .format:
                continue
            case .control:
                if scalar == "\n" || scalar == "\r" || scalar == "\t" { scalars.append(" ") }
            case .lineSeparator, .paragraphSeparator:
                scalars.append(" ")
            default:
                scalars.append(scalar)
            }
        }
        return String(scalars).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func truncate(_ text: String, maxLength: Int) -> String {
        guard maxLength > 1, text.count > maxLength else { return text }
        return String(text.prefix(maxLength - 1)) + "…"
    }
}
