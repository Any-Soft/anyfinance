import Foundation

/// Demo mode and previews: sample groups and friends, no network, no key. Everything here is fictional.
struct FakeSplitwiseClient: SplitwiseAPI {
    static let demoKey = SplitwiseAPIKey("DEMO-NOT-A-REAL-KEY")
    static let demoUser = SplitwiseUser(id: 1, firstName: "Demo", lastName: "User", email: "demo@example.invalid", defaultCurrency: "USD")

    private static let alex = SplitwisePerson(id: 2, firstName: "Alex", lastName: "Rivera", email: "alex@example.invalid")
    private static let sam = SplitwisePerson(id: 3, firstName: "Sam", lastName: "Lee", email: "sam@example.invalid")
    private static let jordan = SplitwisePerson(id: 4, firstName: "Jordan", lastName: "Park", email: "jordan@example.invalid")
    private static let me = SplitwisePerson(id: 1, firstName: "Demo", lastName: "User", email: "demo@example.invalid")

    func currentUser() async throws -> SplitwiseUser { Self.demoUser }

    func groups() async throws -> [SplitwiseGroup] {
        [
            SplitwiseGroup(id: 101, name: "Apartment", members: [Self.me, Self.alex, Self.sam]),
            SplitwiseGroup(id: 102, name: "Weekend trip", members: [Self.me, Self.jordan]),
        ]
    }

    func friends() async throws -> [SplitwisePerson] { [Self.alex, Self.sam, Self.jordan] }

    func categories() async throws -> [SplitwiseCategory] {
        [
            SplitwiseCategory(id: 1, name: "Food and drink", subcategories: [
                SplitwiseSubcategory(id: 11, name: "Dining out"),
                SplitwiseSubcategory(id: 12, name: "Groceries"),
            ]),
            SplitwiseCategory(id: 2, name: "General", subcategories: [
                SplitwiseSubcategory(id: 21, name: "Other"),
            ]),
        ]
    }

    func createExpense(_ request: SplitwiseCreateExpenseRequest) async throws -> SplitwiseCreatedExpense {
        let mine: Int
        switch request.shape {
        case .byShares(_, let shares):
            mine = shares.first { $0.userID == Self.demoUser.id }?.owedCents ?? 0
        case .equalGroup(let groupID):
            let count = (try await groups()).first { $0.id == groupID }?.members.count ?? 2
            mine = request.costCents / max(count, 1)
        }
        let shares = [SplitwiseExpenseShare(
            userID: Self.demoUser.id, paidShare: SplitwiseMoney.string(cents: request.costCents),
            owedShare: SplitwiseMoney.string(cents: mine)
        )]
        return SplitwiseCreatedExpense(id: Int(Date().timeIntervalSince1970), currencyCode: request.currencyCode, users: shares)
    }

    func deleteExpense(id: Int) async throws -> SplitwiseDeleteOutcome { .deleted }
}
