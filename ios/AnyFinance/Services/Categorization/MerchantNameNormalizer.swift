import Foundation

/// A MATCHING KEY for a merchant, not a display name. `MerchantNameCleaner` (display) is unrelated and unchanged.
///
/// Two bank descriptions of the same merchant ("SQ *BLUE BOTTLE 0423 SF", "Blue Bottle") must produce the same
/// key, because the key is what merchant memory is stored under. The design rule is **prefer a missed merge to a
/// false merge**: a wrong merge would tag an unrelated merchant, a missed one just costs one more tap. So
/// anything ambiguous ("IN", "OR", an unknown small-town name) is left in the key.
///
/// Steps (all case- and diacritic-insensitive, no SwiftData, no locale):
///   1. strip processor / wallet prefixes (`SQ *`, `TST*`, `SP *`, `PAYPAL *`, `PP*`, `POS`, `POS DEBIT`, `DEBIT`,
///      `CREDIT`, `VISA`, `MC`, `AMEX`, `PURCHASE`, `CHK`, `ACH`, a leading `*`)
///   2. strip store / terminal numbers (`#1234`, `STORE 0423`)
///   3. punctuation becomes spaces (apostrophes vanish), whitespace collapses
///   4. strip trailing location and numbers: ZIP / store numbers (all-digit tokens), city abbreviations
///      (`SF`), US state codes, and a recognised city before the state (`SAN FRANCISCO CA`, `SEATTLE WA`)
///
/// Empty or punctuation-only input yields `""` (the "no key" value). Callers must never store or look up memory
/// under an empty key, so unrelated unknowns are never lumped together.
enum MerchantNameNormalizer {
    static func normalize(_ raw: String) -> String {
        var text = raw
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Prefixes. Looped because they stack ("pos debit sq *x"). A strip that would empty the text is ignored.
        var previous: String
        repeat {
            previous = text
            text = removingPrefix(starPrefix, from: text)
            text = removingPrefix(wordPrefix, from: text)
            text = removingPrefix(leadingStars, from: text)
        } while text != previous

        // 2. Store / terminal numbers anywhere in the text.
        text = text.replacingOccurrences(of: "#\\s*[a-z0-9]+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\bstore\\s*\\d+\\b", with: " ", options: .regularExpression)

        // 3. Punctuation to spaces. Apostrophes are removed first so "joe's" stays one word.
        text = text.replacingOccurrences(of: "['’`]", with: "", options: .regularExpression)
        text = String(text.map { $0.isLetter || $0.isNumber ? $0 : " " })
        var tokens = text.split(separator: " ").map(String.init)

        // 4. Trailing numbers and location.
        trimTrailing(&tokens)
        return tokens.joined(separator: " ")
    }

    /// The key for a transaction: the bank description is the better signal (it is what repeats), the display
    /// merchant is the fallback. The placeholder name "Unknown" is never a key.
    static func key(description: String, merchant: String) -> String {
        let fromDescription = normalize(description)
        if !fromDescription.isEmpty { return fromDescription }
        let fromMerchant = normalize(merchant)
        return fromMerchant == "unknown" ? "" : fromMerchant
    }

    // MARK: Prefixes

    private static let starPrefix = "^(?:sq|tst|sp|pp|paypal)\\s*\\*\\s*"
    private static let wordPrefix =
        "^(?:pos debit|pos purchase|debit card|check card|checkcard|purchase|pos|debit|credit|visa|mc|amex|chk|ach)\\b[\\s\\-:]*"
    private static let leadingStars = "^\\*+\\s*"

    private static func removingPrefix(_ pattern: String, from text: String) -> String {
        guard let range = text.range(of: pattern, options: .regularExpression) else { return text }
        let rest = text.replacingCharacters(in: range, with: "").trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? text : rest
    }

    // MARK: Trailing location

    private static func trimTrailing(_ tokens: inout [String]) {
        var changed = true
        while changed, tokens.count > 1 {
            changed = false
            guard let last = tokens.last else { break }

            if last.allSatisfy(\.isNumber) {
                // ZIP codes, store and terminal numbers, trip ids.
                tokens.removeLast()
                changed = true
            } else if cityAbbreviations.contains(last) {
                tokens.removeLast()
                changed = true
            } else if states.contains(last) {
                let cityLength = cityLength(endingAt: tokens.count - 2, in: tokens)
                // "IN", "OR", "ME" ... are also words: only a state when a known city comes right before it.
                guard !ambiguousStates.contains(last) || cityLength > 0 else { break }
                let drop = 1 + cityLength
                if tokens.count - drop >= 1 {
                    tokens.removeLast(drop)
                } else {
                    tokens.removeLast()   // "new york ny" -> "new york": keep something to key on
                }
                changed = true
            }
        }
    }

    /// 2 for "SAN FRANCISCO", 1 for a listed single-word city, else 0. Only recognised cities are ever dropped.
    private static func cityLength(endingAt index: Int, in tokens: [String]) -> Int {
        guard index >= 0, index < tokens.count else { return 0 }
        if index >= 1, cityPrefixes.contains(tokens[index - 1]) { return 2 }
        return cities.contains(tokens[index]) ? 1 : 0
    }

    private static let states: Set<String> = [
        "al", "ak", "az", "ar", "ca", "co", "ct", "de", "dc", "fl", "ga", "hi", "id", "il", "in", "ia", "ks", "ky", "la",
        "me", "md", "ma", "mi", "mn", "ms", "mo", "mt", "ne", "nv", "nh", "nj", "nm", "ny", "nc", "nd", "oh", "ok", "or",
        "pa", "ri", "sc", "sd", "tn", "tx", "ut", "vt", "va", "wa", "wv", "wi", "wy",
    ]

    /// State codes that are also common words or names. These only count right after a recognised city.
    private static let ambiguousStates: Set<String> = [
        "al", "co", "de", "hi", "id", "in", "la", "ma", "me", "mt", "oh", "ok", "or", "pa", "sd", "ne",
    ]

    private static let cityAbbreviations: Set<String> = ["sf", "nyc", "sj", "atl", "pdx"]

    private static let cityPrefixes: Set<String> = [
        "san", "santa", "los", "las", "new", "fort", "ft", "st", "saint", "el", "mount", "mt", "port", "north", "south",
        "east", "west", "palo", "salt", "daly", "redwood", "menlo", "culver", "long", "mountain", "simi", "walnut",
    ]

    private static let cities: Set<String> = [
        "seattle", "portland", "austin", "chicago", "boston", "denver", "houston", "dallas", "atlanta", "miami",
        "oakland", "berkeley", "brooklyn", "manhattan", "philadelphia", "phoenix", "orlando", "nashville", "charlotte",
        "detroit", "minneapolis", "pittsburgh", "sacramento", "cambridge", "somerville", "bellevue", "redmond",
        "kirkland", "sunnyvale", "cupertino", "fremont", "alameda", "emeryville", "richmond", "tacoma", "spokane",
        "raleigh", "durham", "tampa", "baltimore", "columbus", "cleveland", "cincinnati", "indianapolis", "milwaukee",
        "madison", "honolulu", "anchorage", "albuquerque", "tucson", "scottsdale", "tempe", "boulder", "brookline",
        "newark", "burlingame", "belmont",
    ]
}
