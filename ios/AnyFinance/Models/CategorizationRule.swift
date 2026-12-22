import Foundation

/// New rules take priority. An explicit drag order and identity survive edits.
struct CategorizationRule: Identifiable, Hashable, Sendable {
    enum Match: String, CaseIterable, Identifiable, Sendable {
        case exact, contains
        var id: Self { self }
        var title: String { self == .exact ? "Exactly matches" : "Contains" }
    }

    let id: String
    var name: String
    var pattern: String
    var match: Match
    /// An empty tag list or nil type leaves that field alone.
    var categoryIDs: [String]
    var kind: TransactionKind?
    /// Empty means all accounts. Keep unavailable IDs so removing an account never broadens a rule.
    var accountIDs: [String]
    let createdAt: Date
    /// Nil rules are newly created (newest first), ahead of manually ordered rules.
    var priority: Int?

    init(pattern: String, match: Match, categoryID: String,
         id: String = UUID().uuidString, name: String = "", createdAt: Date = .now, accountIDs: [String] = [], priority: Int? = nil) {
        self.init(pattern: pattern, match: match, categoryIDs: [categoryID], id: id, name: name, createdAt: createdAt, accountIDs: accountIDs, priority: priority)
    }

    init(pattern: String, match: Match, categoryIDs: [String] = [], kind: TransactionKind? = nil,
         id: String = UUID().uuidString, name: String = "", createdAt: Date = .now, accountIDs: [String] = [], priority: Int? = nil) {
        self.id = id
        self.name = name
        self.pattern = pattern
        self.match = match
        self.categoryIDs = Transaction.unique(categoryIDs.map { CategoryID($0) }).map(\.rawValue)
        self.kind = kind
        self.accountIDs = Array(Set(accountIDs)).sorted()
        self.createdAt = createdAt
        self.priority = priority
    }

    var title: String { pattern.isEmpty ? "Selected accounts" : pattern }

    func summary(in accounts: [Account]) -> String {
        if !pattern.isEmpty { return "\(match.title) “\(pattern)”" }
        let names = accountIDs.map { id in accounts.first { $0.id.rawValue == id }?.name ?? "Unavailable account" }
        return names.joined(separator: ", ")
    }

    /// Compatibility for existing single-tag callers and saved rules.
    var categoryID: String {
        get { categoryIDs.first ?? "" }
        set { categoryIDs = [newValue] }
    }

    var tagIDs: [CategoryID] { categoryIDs.map { CategoryID($0) } }
    var hasAction: Bool { kind != nil || !categoryIDs.isEmpty }

    func validated(knownTags: Set<CategoryID>) throws -> Self {
        var rule = self
        rule.pattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rule.pattern.isEmpty || !accountIDs.isEmpty else { throw RuleValidationError.emptyPattern }
        guard hasAction else { throw RuleValidationError.missingAction }
        guard tagIDs.allSatisfy(knownTags.contains) else { throw RuleValidationError.missingTag }
        rule.categoryIDs = Transaction.unique(tagIDs).map(\.rawValue)
        return rule
    }
}
