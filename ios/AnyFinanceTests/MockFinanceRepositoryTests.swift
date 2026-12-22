import Foundation
import Testing
@testable import AnyFinance

@Suite("MockFinanceRepository")
struct MockFinanceRepositoryTests {
    private let repository = MockFinanceRepository(now: Date(timeIntervalSince1970: 1_800_000_000))

    @Test func returnsRichAccounts() async throws {
        let accounts = try await repository.accounts()
        #expect(accounts.count >= 5)
        #expect(Set(accounts.map(\.id)).count == accounts.count)
        // Every section renders: cards, depository (checking + savings), brokerage, loans and one card seeded as Other.
        let types = Set(accounts.map(\.type))
        #expect(types.isSuperset(of: [.creditCard, .checking, .savings, .investment, .loan, .other]))
    }

    @Test func returnsAboutThirtyTransactionsWithUniqueIDs() async throws {
        let transactions = try await repository.transactions()
        #expect(transactions.count >= 30)
        #expect(Set(transactions.map(\.id)).count == transactions.count)
    }

    @Test func transactionsReferenceKnownAccountsAndCategories() async throws {
        let accounts = Set(try await repository.accounts().map(\.id))
        let categories = Set(try await repository.categories().map(\.id))
        for transaction in try await repository.transactions() {
            #expect(accounts.contains(transaction.accountID))
            for tagID in transaction.tagIDs {
                #expect(categories.contains(tagID))
            }
        }
    }

    @Test func categoriesUseEveryTagHueOnce() async throws {
        let categories = try await repository.categories()
        #expect(categories.count == 10)   // the 8 defaults plus two demo-only extras
        #expect(Set(categories.map(\.color)) == Set(TagColor.allCases))
    }

    @Test func everyCategoryHasItsOwnEmoji() async throws {
        let categories = try await repository.categories()
        #expect(categories.allSatisfy { !$0.emoji.isEmpty && $0.emoji != Category.uncategorizedEmoji })
        #expect(Set(categories.map(\.emoji)).count == categories.count)
    }

    @Test func hasAMonthOfHistoryBeforeThisMonthForComparison() async throws {
        let transactions = try await repository.transactions()
        let oldest = transactions.map(\.postedDate).min() ?? Date()
        #expect(Date(timeIntervalSince1970: 1_800_000_000).timeIntervalSince(oldest) > 50 * 86_400)
    }

    @Test func accountFilterOnlyReturnsThatAccount() async throws {
        let checking = MockData.accountID("checking")
        let transactions = try await repository.transactions(accountID: checking)
        #expect(!transactions.isEmpty)
        #expect(transactions.allSatisfy { $0.accountID == checking })
    }

    @Test func historyEndsAtCurrentNetWorth() async throws {
        let accounts = try await repository.accounts()
        let history = try await repository.netWorthHistory()
        let netWorth = accounts.reduce(Decimal.zero) { $0 + $1.balance }
        #expect(history.count == 365)
        #expect(history.last?.value == netWorth)
        #expect(history == history.sorted { $0.date < $1.date })
    }

    @Test func noMockTransactionIsInTheFuture() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for transaction in try await repository.transactions() {
            #expect(transaction.postedDate <= now)
        }
    }

    @Test func hasPendingTransferAndIncomeExamples() async throws {
        let transactions = try await repository.transactions()
        #expect(transactions.contains { $0.isPending })
        #expect(transactions.contains { $0.kind == .transfer })
        #expect(transactions.contains { $0.isInflow })
    }
}

@MainActor
@Suite("FinanceStore")
struct FinanceStoreTests {
    @Test func loadsAndDerivesTotals() async {
        let store = FinanceStore(repository: MockFinanceRepository())
        #expect(store.loadState == .idle)
        await store.load()
        #expect(store.loadState == .loaded)
        #expect(!store.accounts.isEmpty)
        #expect(store.accountGroups.map(\.type) == [.creditCard, .depository, .investment, .loan, .other])
        #expect(store.netWorth == store.accounts.reduce(Decimal.zero) { $0 + $1.balance })
    }

}
