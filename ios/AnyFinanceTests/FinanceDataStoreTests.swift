import Foundation
import SwiftData
import Testing
@testable import AnyFinance

/// Upsert / dedupe against a real (in-memory) SwiftData store, fed fixture JSON.
@Suite("FinanceDataStore upsert")
struct FinanceDataStoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_767_300_000)
    private let day: TimeInterval = 86_400

    private func makeStore() throws -> FinanceDataStore {
        FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
    }

    private func transaction(_ store: FinanceDataStore, account: AccountID, _ id: String) async throws -> Transaction {
        let all = try await store.transactions(accountID: account)
        return try #require(all.first { $0.simplefinId == id })
    }

    // MARK: Insert

    @Test func firstApplyInsertsAccountsTransactionsAndSnapshots() async throws {
        let store = try makeStore()
        let summary = try await store.apply(
            try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day
        )
        #expect(summary.accounts == 2)
        #expect(summary.insertedTransactions == 4)
        #expect(summary.updatedTransactions == 0)
        #expect(summary.snapshots == 2)

        let accounts = try await store.accounts()
        #expect(accounts.count == 2)
        let checking = try #require(accounts.first { $0.simplefinId == "ACT-1001" })
        #expect(checking.balance == Decimal(123_456) / 100)
        #expect(checking.institution?.name == "Example Bank")
        #expect(checking.type == .checking)          // grouped under Depository with savings
        #expect(checking.type.section == .depository)
        #expect(accounts.first { $0.simplefinId == "ACT-1002" }?.type == .creditCard)

        #expect(try await store.transactions(accountID: nil).count == 4)
        let pending = try await transaction(store, account: "ACT-1001", "TX-3")
        #expect(pending.isPending)
        // posted == 0: the date falls back to transacted_at.
        #expect(pending.postedDate == Date(timeIntervalSince1970: 1_767_200_000))
        #expect(pending.merchant == "Blue Bottle Coffee")
        #expect(pending.originalDescription == "BLUE BOTTLE COFFEE")
    }

    // MARK: Dedupe

    @Test func applyingTheSameFixtureTwiceDoesNotDuplicateAnything() async throws {
        let store = try makeStore()
        let set = try Fixture.accountSet("simplefin_v1_basic")
        _ = try await store.apply(set, syncedAt: t0, fetchStart: t0 - 90 * day)
        let second = try await store.apply(set, syncedAt: t0 + 3600, fetchStart: t0 - 90 * day)

        #expect(try await store.accounts().count == 2)
        #expect(try await store.transactions(accountID: nil).count == 4)
        #expect(second.insertedTransactions == 0)
        #expect(second.updatedTransactions == 0)
        // One snapshot per account per successful sync.
        #expect(try await store.snapshotCount() == 4)
    }

    @Test func changedBalancesNamesAmountsDescriptionsAndPendingFlagsUpdateInPlace() async throws {
        let store = try makeStore()
        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day)
        let summary = try await store.apply(
            try Fixture.accountSet("simplefin_v1_updated"), syncedAt: t0 + day, fetchStart: t0 - 90 * day
        )

        // Counts unchanged.
        #expect(try await store.accounts().count == 2)
        #expect(try await store.transactions(accountID: nil).count == 4)
        #expect(summary.insertedTransactions == 0)
        #expect(summary.updatedTransactions == 2)   // TX-1 (amount, description) and TX-3 (pending → posted)

        // Values updated.
        let account = try #require(try await store.accounts().first { $0.simplefinId == "ACT-1001" })
        #expect(account.name == "Everyday Checking (Primary)")
        #expect(account.balance == Decimal(130_010) / 100)
        #expect(account.availableBalance == Decimal(129_000) / 100)
        #expect(account.balanceDate == Date(timeIntervalSince1970: 1_767_312_000))

        let edited = try await transaction(store, account: "ACT-1001", "TX-1")
        #expect(edited.amount == Decimal(-3500) / 100)
        #expect(edited.originalDescription == "WHOLEFDS MKT 10432 SF")
        #expect(edited.merchant == "Wholefds Mkt 10432 Sf")

        let posted = try await transaction(store, account: "ACT-1001", "TX-3")
        #expect(!posted.isPending)
        #expect(posted.postedDate == Date(timeIntervalSince1970: 1_767_225_000))
    }

    @Test func transactionIDsReusedAcrossAccountsStayTwoRows() async throws {
        let store = try makeStore()
        let set = try Fixture.accountSet("simplefin_v1_reused_ids")
        _ = try await store.apply(set, syncedAt: t0, fetchStart: t0 - 90 * day)

        let all = try await store.transactions(accountID: nil)
        #expect(all.count == 4)
        #expect(Set(all.map(\.id)).count == 4)   // distinct per-account composite ids

        let checking = try await store.transactions(accountID: "ACT-3001")
        let savings = try await store.transactions(accountID: "ACT-3002")
        #expect(checking.count == 2)
        #expect(savings.count == 2)
        #expect(try await transaction(store, account: "ACT-3001", "TX-1").amount == -10)
        #expect(try await transaction(store, account: "ACT-3002", "TX-1").amount == 5)

        // Re-syncing keeps them apart.
        _ = try await store.apply(set, syncedAt: t0 + 60, fetchStart: t0 - 90 * day)
        #expect(try await store.transactions(accountID: nil).count == 4)
    }

    @Test func duplicateIDsInsideOnePayloadCollapseToOneRow() async throws {
        let store = try makeStore()
        var set = try Fixture.accountSet("simplefin_v1_basic")
        let duplicate = set.accounts[0].transactions[0]
        set.accounts[0].transactions.append(duplicate)
        _ = try await store.apply(set, syncedAt: t0, fetchStart: t0 - 90 * day)
        #expect(try await store.transactions(accountID: "ACT-1001").count == 3)
    }

    // MARK: Pending pruning

    @Test func pendingRowsTheServerStoppedReportingAreRemovedButPostedRowsAreKept() async throws {
        let store = try makeStore()
        let first = try Fixture.accountSet("simplefin_v2_basic").withoutMessages
        _ = try await store.apply(first, syncedAt: t0, fetchStart: t0 - 90 * day)
        #expect(try await store.transactions(accountID: "ACT-2001").count == 2)

        var later = first
        later.accounts[0].transactions.removeAll { $0.id == "T-2" }   // the pending one is gone
        let summary = try await store.apply(later, syncedAt: t0 + 3600, fetchStart: t0 - 90 * day)
        #expect(summary.prunedPending == 1)
        let remaining = try await store.transactions(accountID: "ACT-2001")
        #expect(remaining.map(\.simplefinId) == ["T-1"])
    }

    @Test func aResponseWithServerErrorsNeverPrunes() async throws {
        let store = try makeStore()
        let full = try Fixture.accountSet("simplefin_v2_basic")   // carries errlist entries
        _ = try await store.apply(full, syncedAt: t0, fetchStart: t0 - 90 * day)

        var partial = full
        partial.accounts[0].transactions.removeAll { $0.id == "T-2" }
        let summary = try await store.apply(partial, syncedAt: t0 + 3600, fetchStart: t0 - 90 * day)
        #expect(summary.prunedPending == 0)
        #expect(try await store.transactions(accountID: "ACT-2001").count == 2)
    }

    @Test func pendingRowsOutsideTheFetchWindowAreNotPruned() async throws {
        let store = try makeStore()
        let first = try Fixture.accountSet("simplefin_v2_basic").withoutMessages
        _ = try await store.apply(first, syncedAt: t0, fetchStart: t0 - 90 * day)

        var later = first
        later.accounts[0].transactions.removeAll { $0.id == "T-2" }
        // Window starts AFTER the pending row's date, so its absence says nothing.
        let summary = try await store.apply(later, syncedAt: t0 + 3600, fetchStart: t0 + 1800)
        #expect(summary.prunedPending == 0)
    }

    // MARK: User state survives sync


    @Test func nameRulesCategorizeNewTransactions() async throws {
        let store = try makeStore()
        try await store.seedCategoriesIfNeeded()
        try await store.addRule(name: "Payroll", pattern: "payroll", match: .contains, categoryID: "CAT-mock-income", at: t0)
        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day)
        let payroll = try await transaction(store, account: "ACT-1001", "TX-2")
        let appliedRule = try #require(try await store.rules().first)
        #expect(payroll.tags == [TaggedAssignment(tagID: "CAT-mock-income", source: .rule,
                                                ruleID: appliedRule.id, ruleTitle: "payroll")])
        #expect(try await transaction(store, account: "ACT-1001", "TX-1").tags.isEmpty)
    }

    // MARK: History, categories, state, erase

    @Test func netWorthHistoryHasOnePointPerSyncDay() async throws {
        let store = try makeStore()
        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day)
        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_updated"), syncedAt: t0 + 2 * day, fetchStart: t0 - 90 * day)
        let history = try await store.netWorthHistory()
        #expect(history.count == 2)
        #expect(history[0].value == Decimal(123_456 - 41_219) / 100)
        #expect(history[1].value == Decimal(130_010 - 41_219) / 100)
    }

    @Test func categoriesSeedOnceAndSurviveErase() async throws {
        let store = try makeStore()
        try await store.seedCategoriesIfNeeded()
        try await store.seedCategoriesIfNeeded()
        let seeded = try await store.categories()
        #expect(seeded.count == 8)
        #expect(Set(seeded.map(\.color)) == Set(TagColor.allCases))

        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day)
        try await store.recordSyncSuccess(at: t0, warnings: ["careful"])
        let row = try #require(try await store.transactions(accountID: nil).first)
        try await store.saveManualSplitwiseLink(forTransactionKey: row.id.rawValue, currencyCode: "USD", createdAt: t0)
        try await store.eraseSyncedData()
        #expect(try await store.splitwiseLinks().isEmpty)

        #expect(try await store.accounts().isEmpty)
        #expect(try await store.transactions(accountID: nil).isEmpty)
        #expect(try await store.snapshotCount() == 0)
        #expect(try await store.syncState() == SyncStateSnapshot())
        #expect(try await store.categories().count == 8)
    }

    @Test func syncStateRecordsSuccessAndFailure() async throws {
        let store = try makeStore()
        #expect(try await store.syncState() == SyncStateSnapshot())

        try await store.recordSyncSuccess(at: t0, warnings: ["w1"])
        var state = try await store.syncState()
        #expect(state.lastSuccess == t0)
        #expect(state.warnings == ["w1"])
        #expect(state.lastError == nil)

        try await store.recordSyncFailure(at: t0 + 60, message: "nope")
        state = try await store.syncState()
        #expect(state.lastSuccess == t0)          // success time is kept
        #expect(state.lastAttempt == t0 + 60)
        #expect(state.lastError == "nope")

        try await store.recordSyncSuccess(at: t0 + 120, warnings: [])
        #expect(try await store.syncState().lastError == nil)
    }

    @Test func repositoryReadsThroughTheStore() async throws {
        let store = try makeStore()
        _ = try await store.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * day)
        let repository = SwiftDataFinanceRepository(dataStore: store)
        #expect(try await repository.accounts().count == 2)
        #expect(try await repository.transactions().count == 4)
        let tx = try #require(try await repository.transactions(accountID: "ACT-1002").first)
    }
}

extension SFAccountSet {
    /// Same data with no server errors (so pruning is allowed).
    fileprivate var withoutMessages: SFAccountSet {
        var copy = self
        copy.messages = []
        return copy
    }
}

@Suite("Persistence helpers")
struct PersistenceSupportTests {
    @Test func transactionKeysAreUnambiguous() {
        #expect(TransactionKey.make(accountID: "a|b", transactionID: "c") != TransactionKey.make(accountID: "a", transactionID: "b|c"))
        #expect(TransactionKey.make(accountID: "A1", transactionID: "T") != TransactionKey.make(accountID: "A2", transactionID: "T"))
        #expect(TransactionKey.make(accountID: "A1", transactionID: "T") == TransactionKey.make(accountID: "A1", transactionID: "T"))
    }

    @Test func domainTransactionIDIsThePerAccountKey() {
        let tx = Transaction(
            simplefinId: "TX-1", accountID: "ACT-1", amount: 1, currencyCode: "USD", postedDate: TestData.t0,
            isPending: false, merchant: "m", originalDescription: "m", categoryID: nil, kind: .regular, notes: nil
        )
        #expect(tx.id.rawValue == TransactionKey.make(accountID: "ACT-1", transactionID: "TX-1"))
    }

    @Test func accountTypeInference() {
        #expect(AccountTypeInference.infer(name: "Everyday Checking") == .checking)
        #expect(AccountTypeInference.infer(name: "High-Yield Savings") == .savings)
        #expect(AccountTypeInference.infer(name: "Rewards Visa") == .creditCard)
        #expect(AccountTypeInference.infer(name: "Summit Cash Card") == .creditCard)
        #expect(AccountTypeInference.infer(name: "Visa Debit") == .depository)
        #expect(AccountTypeInference.infer(name: "Auto Loan") == .loan)
        #expect(AccountTypeInference.infer(name: "Roth IRA") == .investment)
        #expect(AccountTypeInference.infer(name: "Individual Brokerage") == .investment)
        #expect(AccountTypeInference.infer(name: "Airline Miles") == .other)   // "ira" inside a word is not an IRA
        #expect(AccountTypeInference.infer(name: "Mystery") == .other)
    }

    @Test func merchantCleaning() {
        #expect(MerchantNameCleaner.clean("  WHOLEFDS   MKT 10432 ") == "Wholefds Mkt 10432")
        #expect(MerchantNameCleaner.clean("Blue Bottle Coffee") == "Blue Bottle Coffee")
        #expect(MerchantNameCleaner.clean("   ") == "Unknown")
    }

    @Test func ruleMatching() {
        let rules = [
            CategorizationRule(pattern: "uber", match: .contains, categoryID: "transport"),
            CategorizationRule(pattern: "Netflix", match: .exact, categoryID: "subs"),
            CategorizationRule(pattern: "  ", match: .contains, categoryID: "never"),
        ]
        #expect(RuleEngine.categoryID(merchant: "Uber Trip", description: "UBER *TRIP", rules: rules) == "transport")
        #expect(RuleEngine.categoryID(merchant: "NETFLIX", description: "x", rules: rules) == "subs")
        #expect(RuleEngine.categoryID(merchant: "Netflix Inc", description: "x", rules: rules) == nil)
        #expect(RuleEngine.categoryID(merchant: "Other", description: "x", rules: rules) == nil)
        #expect(RuleEngine.categoryID(merchant: "Other", description: "x", rules: []) == nil)
    }

    @Test func snapshotSeriesCarriesAccountsForward() {
        let calendar = Calendar(identifier: .gregorian)
        let day1 = Date(timeIntervalSince1970: 1_767_300_000)
        let day2 = day1.addingTimeInterval(86_400)
        let series = SnapshotSeries.netWorth(
            from: [
                .init(accountID: "A", timestamp: day1, balance: 100),
                .init(accountID: "B", timestamp: day1.addingTimeInterval(60), balance: 50),
                .init(accountID: "A", timestamp: day2, balance: 120),   // B carries forward
            ],
            calendar: calendar
        )
        #expect(series.map(\.value) == [150, 170])
        #expect(series[0].date < series[1].date)
        #expect(SnapshotSeries.netWorth(from: [], calendar: calendar).isEmpty)
    }
}
