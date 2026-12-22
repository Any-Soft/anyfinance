import Foundation

struct RuleDraft {
    enum MatchBy: String, CaseIterable, Identifiable {
        case account, title, both

        var id: Self { self }
        var title: String {
            switch self {
            case .account: "Account/card"
            case .title: "Title"
            case .both: "Both"
            }
        }
        var usesAccount: Bool { self != .title }
        var usesTitle: Bool { self != .account }
        var explanation: String {
            switch self {
            case .account: "Match all transactions from any selected account or card."
            case .title: "Match the merchant or original description across all accounts."
            case .both: "The title must match within one of the selected accounts or cards."
            }
        }
    }

    let id: String
    let createdAt: Date
    let priority: Int?
    var matchBy: MatchBy
    var pattern: String
    var match: CategorizationRule.Match
    var categoryIDs: [CategoryID]
    var kind: TransactionKind?
    var accountIDs: Set<AccountID>

    init(rule: CategorizationRule? = nil) {
        id = rule?.id ?? UUID().uuidString
        createdAt = rule?.createdAt ?? .now
        priority = rule?.priority
        pattern = rule?.pattern ?? ""
        match = rule?.match ?? .contains
        categoryIDs = rule?.tagIDs ?? []
        kind = rule?.kind
        accountIDs = Set((rule?.accountIDs ?? []).map { AccountID($0) })
        if pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            matchBy = .account
        } else {
            matchBy = accountIDs.isEmpty ? .title : .both
        }
    }

    init(transaction: Transaction) {
        self.init()
        let merchant = transaction.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        pattern = merchant.isEmpty ? transaction.originalDescription : merchant
        match = .exact
        categoryIDs = transaction.tagIDs
        accountIDs = [transaction.accountID]
        matchBy = pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .account : .both
    }

    var rule: CategorizationRule? {
        let text = matchBy.usesTitle ? pattern.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let accounts = matchBy.usesAccount ? accountIDs.map(\.rawValue).sorted() : []
        guard kind != nil || !categoryIDs.isEmpty,
              !matchBy.usesTitle || !text.isEmpty,
              !matchBy.usesAccount || !accounts.isEmpty else { return nil }
        return CategorizationRule(pattern: text, match: match, categoryIDs: categoryIDs.map(\.rawValue),
                                  kind: kind, id: id, name: "", createdAt: createdAt,
                                  accountIDs: accounts, priority: priority)
    }

    func accountSummary(in accounts: [Account]) -> String {
        guard !accountIDs.isEmpty else { return "Choose" }
        if accountIDs.count == 1, let id = accountIDs.first {
            return accounts.first { $0.id == id }?.name ?? "Unavailable account"
        }
        return "\(accountIDs.count) selected"
    }

    func applicableTransactions(in transactions: [Transaction], rules: [CategorizationRule]) -> [Transaction] {
        guard let rule else { return [] }
        let ordered = RuleEngine.ordered(rules.filter { $0.id != id } + [rule])
        return transactions.filter { RuleEngine.applicableActions(of: rule, to: $0, rules: ordered) != nil }
            .sorted { $0.postedDate > $1.postedDate }
    }
}
