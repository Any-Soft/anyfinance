import Foundation

// Pure helpers used by the SwiftData layer. No SwiftData imports, so they are trivially testable.

/// Identity of a transaction row.
///
/// SimpleFIN transaction ids are unique only WITHIN an account (orgs may reuse ids across accounts), so the
/// dedupe key is the pair (account id, transaction id). The account id is length-prefixed so two different
/// pairs can never concatenate to the same key.
enum TransactionKey {
    static func make(accountID: String, transactionID: String) -> String {
        "\(accountID.utf8.count)|\(accountID)|\(transactionID)"
    }
}

/// SimpleFIN doesn't say what kind of account something is. Best-effort guess from its name; the result
/// is only a default (a user choice wins: `AccountRecord.typeIsUserSet`). Whole words and phrases only, case
/// insensitive, so "Airline Miles" never matches "ira".
enum AccountTypeInference {
    /// Words that name a credit card on their own, whatever else the name says.
    private static let strongCardWords = ["visa", "amex", "discover", "card", "cards", "mastercard", "sapphire"]
    /// Product words that mean a card only when nothing says "bank account" (a "Freedom Checking" or "Platinum
    /// Savings" is a bank account), and "credit" unless it is a credit UNION.
    private static let productCardWords = ["freedom", "infinite", "signature", "platinum", "preferred", "express", "credit"]

    static func infer(name: String) -> AccountType {
        let lowered = name.lowercased()
        let words = lowered.split { !$0.isLetter && !$0.isNumber }.map { String($0) }
        let wordSet = Set(words)

        func hasWord(_ candidates: [String]) -> Bool { candidates.contains { wordSet.contains($0) } }
        /// A phrase of whole words ("credit union" must not match inside "accredit unions").
        func hasPhrase(_ candidates: [String]) -> Bool {
            candidates.contains { phrase in
                let parts = phrase.split(separator: " ").map(String.init)
                guard parts.count <= words.count else { return false }
                return (0...(words.count - parts.count)).contains { start in
                    Array(words[start ..< start + parts.count]) == parts
                }
            }
        }

        // Debit comes first: "Visa Debit" is a bank account, not a card.
        if hasWord(["debit"]) { return .depository }
        let isCreditUnion = hasPhrase(["credit union"])
        let hasBankCue = isCreditUnion || hasWord(["checking", "savings", "deposit", "cd"]) || hasPhrase(["money market"])

        if hasPhrase(["credit card", "mastercard", "american express", "line of credit"]) { return .creditCard }
        if hasWord(strongCardWords) { return .creditCard }
        if !hasBankCue {
            if hasWord(productCardWords) { return .creditCard }
            // "Reserve" alone could be anything ("Federal Reserve"); with Chase it is the card.
            if hasWord(["reserve"]), hasWord(["chase"]) { return .creditCard }
        }
        if hasWord(["mortgage", "loan", "heloc"]) { return .loan }
        if hasWord(["brokerage", "ira", "401k", "roth", "invest", "investment", "retirement", "stock", "stocks"])
            || lowered.contains("401(k)")
        {
            return .investment
        }
        if hasWord(["checking"]) { return .checking }
        if hasWord(["savings", "cd"]) || hasPhrase(["money market"]) { return .savings }
        if hasWord(["deposit"]) || isCreditUnion { return .depository }
        return .other
    }
}

/// Turns raw bank descriptions into a display merchant. Conservative: tidy whitespace, and title-case
/// SHOUTING descriptions. The raw description is always kept separately.
enum MerchantNameCleaner {
    static func clean(_ description: String) -> String {
        let tidy = SimpleFINText.tidy(description, maxLength: 120)
        guard !tidy.isEmpty else { return "Unknown" }
        let hasLowercase = tidy.contains { $0.isLowercase }
        return hasLowercase ? tidy : tidy.capitalized
    }
}

enum RuleEngine {
    /// First matching rule wins (callers pass `ordered` priority). Case- and diacritic-insensitive.
    static func categoryID(merchant: String, description: String, rules: [CategorizationRule]) -> String? {
        firstMatch(merchant: merchant, description: description, rules: rules)?.categoryIDs.first
    }

    static func firstMatch(merchant: String, description: String, accountID: String? = nil, rules: [CategorizationRule]) -> CategorizationRule? {
        for rule in rules {
            guard rule.accountIDs.isEmpty || accountID.map({ rule.accountIDs.contains($0) }) == true else { continue }
            let pattern = rule.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            if pattern.isEmpty {
                if !rule.accountIDs.isEmpty { return rule }
                continue // Never allow an accidental match-everything rule.
            }
            for text in [merchant, description] {
                switch rule.match {
                case .exact:
                    if text.compare(pattern, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
                        return rule
                    }
                case .contains:
                    if text.range(of: pattern, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
                        return rule
                    }
                }
            }
        }
        return nil
    }

    static func ordered(_ rules: [CategorizationRule]) -> [CategorizationRule] {
        rules.sorted {
            switch ($0.priority, $1.priority) {
            case (nil, .some): return true
            case (.some, nil): return false
            case let (.some(left), .some(right)) where left != right: return left < right
            default:
                if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
                return $0.id < $1.id
            }
        }
    }

    static func reordered(_ rules: [CategorizationRule], ids: [String]) -> [CategorizationRule]? {
        guard ids.count == rules.count, Set(ids).count == ids.count, Set(ids) == Set(rules.map(\.id)) else { return nil }
        let lookup = Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0) })
        return ids.enumerated().compactMap { index, id in
            guard var rule = lookup[id] else { return nil }
            rule.priority = index
            return rule
        }
    }

    static func moving(_ rules: [CategorizationRule], from offsets: IndexSet, to destination: Int) -> [CategorizationRule] {
        guard (0...rules.count).contains(destination), offsets.allSatisfy({ rules.indices.contains($0) }) else { return rules }
        let moved = offsets.map { rules[$0] }
        var remaining = rules.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moved, at: destination - offsets.filter { $0 < destination }.count)
        return reordered(rules, ids: remaining.map(\.id)) ?? rules
    }

    /// Preview, the live store and historical writes must agree even when only one field is locked.
    static func applicableActions(of rule: CategorizationRule, to transaction: Transaction,
                                  rules: [CategorizationRule]) -> CategorizationRule? {
        var actions = rule
        if transaction.tagSource == .manual { actions.categoryIDs = [] }
        if transaction.kindIsUserSet { actions.kind = nil }
        guard actions.hasAction,
              firstMatch(merchant: transaction.merchant, description: transaction.originalDescription,
                         accountID: transaction.accountID.rawValue, rules: rules)?.id == rule.id else { return nil }
        return actions
    }
}

/// Builds a net-worth series from per-account balance snapshots.
enum SnapshotSeries {
    struct Entry: Hashable, Sendable {
        let accountID: String
        let timestamp: Date
        let balance: Decimal
    }

    /// One point per day that has any snapshot. Each day's value sums every account's most recent balance
    /// as of that day (accounts carry forward until they report again). Ascending by day.
    static func netWorth(from entries: [Entry], calendar: Calendar = .current) -> [BalancePoint] {
        let sorted = entries.sorted { $0.timestamp < $1.timestamp }
        var latest: [String: Decimal] = [:]
        var points: [BalancePoint] = []
        var index = 0
        while index < sorted.count {
            let day = calendar.startOfDay(for: sorted[index].timestamp)
            while index < sorted.count, calendar.startOfDay(for: sorted[index].timestamp) == day {
                latest[sorted[index].accountID] = sorted[index].balance
                index += 1
            }
            points.append(BalancePoint(date: day, value: latest.values.reduce(Decimal.zero, +)))
        }
        return points
    }
}
