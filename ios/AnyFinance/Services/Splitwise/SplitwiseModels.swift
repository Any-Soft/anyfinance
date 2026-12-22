import Foundation

// Decoded Splitwise answers (docs/splitwise.md §4). Only the fields we use; everything else is ignored. Names can be
// null in the real API, so they are optional.

struct SplitwisePerson: Decodable, Equatable, Hashable, Identifiable, Sendable {
    let id: Int
    let firstName: String?
    let lastName: String?
    let email: String?

    init(id: Int, firstName: String?, lastName: String?, email: String? = nil) {
        self.id = id
        self.firstName = firstName
        self.lastName = lastName
        self.email = email
    }

    private enum CodingKeys: String, CodingKey { case id, firstName = "first_name", lastName = "last_name", email }

    /// "First Last", else the first name, else the email, else a neutral label.
    var displayName: String { SplitwiseName.display(first: firstName, last: lastName, email: email) }
}

enum SplitwiseName {
    static func display(first: String?, last: String?, email: String?) -> String {
        let first = first?.trimmingCharacters(in: .whitespaces) ?? ""
        let last = last?.trimmingCharacters(in: .whitespaces) ?? ""
        if !first.isEmpty, !last.isEmpty { return "\(first) \(last)" }
        if !first.isEmpty { return first }
        if !last.isEmpty { return last }
        if let email, !email.isEmpty { return email }
        return "Splitwise user"
    }
}

struct SplitwiseUser: Decodable, Equatable, Hashable, Sendable {
    let id: Int
    let firstName: String?
    let lastName: String?
    let email: String?
    let defaultCurrency: String?

    private enum CodingKeys: String, CodingKey {
        case id, firstName = "first_name", lastName = "last_name", email, defaultCurrency = "default_currency"
    }

    var displayName: String { SplitwiseName.display(first: firstName, last: lastName, email: email) }
    var profile: SplitwiseProfile { SplitwiseProfile(id: id, displayName: displayName) }
}

struct SplitwiseGroup: Decodable, Equatable, Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
    let members: [SplitwisePerson]

    init(id: Int, name: String, members: [SplitwisePerson]) {
        self.id = id
        self.name = name
        self.members = members
    }

    private enum CodingKeys: String, CodingKey { case id, name, members }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = (try? container.decode(String.self, forKey: .name)) ?? "Group"
        members = (try? container.decode([SplitwisePerson].self, forKey: .members)) ?? []
    }

    /// Splitwise lists "expenses not in a group" as group 0. It is not a group the user can pick.
    static let nonGroupID = 0
}

struct SplitwiseSubcategory: Decodable, Equatable, Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
}

struct SplitwiseCategory: Decodable, Equatable, Hashable, Identifiable, Sendable {
    let id: Int
    let name: String
    let subcategories: [SplitwiseSubcategory]

    init(id: Int, name: String, subcategories: [SplitwiseSubcategory]) {
        self.id = id
        self.name = name
        self.subcategories = subcategories
    }

    private enum CodingKeys: String, CodingKey { case id, name, subcategories }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        subcategories = (try? container.decode([SplitwiseSubcategory].self, forKey: .subcategories)) ?? []
    }

    /// The default for a new expense. Only SUBcategories are valid on create, and ids are not hard-coded:
    /// "Other" under "General", else a "General" subcategory anywhere, else the first "Other". Nil = leave it unset.
    static func defaultSubcategoryID(in categories: [SplitwiseCategory]) -> Int? {
        func match(_ a: String, _ b: String) -> Bool { a.compare(b, options: .caseInsensitive) == .orderedSame }
        if let parent = categories.first(where: { match($0.name, "General") }),
           let other = parent.subcategories.first(where: { match($0.name, "Other") }) {
            return other.id
        }
        for parent in categories {
            if let general = parent.subcategories.first(where: { match($0.name, "General") }) { return general.id }
        }
        for parent in categories {
            if let other = parent.subcategories.first(where: { match($0.name, "Other") }) { return other.id }
        }
        return nil
    }
}

struct SplitwiseExpenseShare: Decodable, Equatable, Hashable, Sendable {
    let userID: Int
    let paidShare: String?
    let owedShare: String?

    private enum CodingKeys: String, CodingKey { case userID = "user_id", paidShare = "paid_share", owedShare = "owed_share" }
}

/// The expense Splitwise created (first element of `expenses`).
struct SplitwiseCreatedExpense: Decodable, Equatable, Hashable, Sendable {
    let id: Int
    let currencyCode: String?
    let users: [SplitwiseExpenseShare]

    init(id: Int, currencyCode: String?, users: [SplitwiseExpenseShare]) {
        self.id = id
        self.currencyCode = currencyCode
        self.users = users
    }

    private enum CodingKeys: String, CodingKey { case id, currencyCode = "currency_code", users }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        currencyCode = try? container.decode(String.self, forKey: .currencyCode)
        users = (try? container.decode([SplitwiseExpenseShare].self, forKey: .users)) ?? []
    }

    /// The user's own owed share in cents, from the response.
    func owedCents(for userID: Int) -> Int? {
        users.first { $0.userID == userID }?.owedShare.flatMap(SplitwiseMoney.parseHundredths)
    }
}

enum SplitwiseDeleteOutcome: Equatable, Sendable {
    case deleted
    /// Splitwise says it no longer exists (deleted elsewhere). Callers still clear their local link.
    case alreadyDeleted
}

// MARK: - Tolerant JSON for `errors`

/// `errors` in Splitwise answers is an object whose shape varies (`{"base": ["…"]}`, `{"expense": ["…"]}`, sometimes
/// a bare array or string), and is `{}` on success. This reads any of them.
indirect enum SplitwiseLooseJSON: Decodable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([SplitwiseLooseJSON])
    case object([String: SplitwiseLooseJSON])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([SplitwiseLooseJSON].self) { self = .array(value) }
        else if let value = try? container.decode([String: SplitwiseLooseJSON].self) { self = .object(value) }
        else { self = .null }
    }

    var isEmpty: Bool {
        switch self {
        case .null: true
        case .string(let value): value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .array(let values): values.allSatisfy(\.isEmpty)
        case .object(let values): values.values.allSatisfy(\.isEmpty)
        case .number, .bool: false
        }
    }

    /// One readable line per message. `base` messages stand alone; other keys read "key: message".
    var messages: [String] {
        func flatten(_ value: SplitwiseLooseJSON, prefix: String?) -> [String] {
            switch value {
            case .null: return []
            case .string(let text):
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return [] }
                return [prefix.map { "\($0): \(trimmed)" } ?? trimmed]
            case .number(let number): return [prefix.map { "\($0): \(number)" } ?? "\(number)"]
            case .bool(let flag): return [prefix.map { "\($0): \(flag)" } ?? "\(flag)"]
            case .array(let values): return values.flatMap { flatten($0, prefix: prefix) }
            case .object(let values):
                return values.keys.sorted().flatMap { key in
                    flatten(values[key] ?? .null, prefix: key == "base" ? prefix : key)
                }
            }
        }
        return flatten(self, prefix: nil)
    }
}
