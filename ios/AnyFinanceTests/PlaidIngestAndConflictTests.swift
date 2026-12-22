import Foundation
import Testing
@testable import AnyFinance

@Suite("Plaid ingest: balances")
struct PlaidIngestTests {
    private func amount(_ s: String) -> Decimal { Decimal(string: s)! }

    private func seededRig() async throws -> (PlaidRig, PlaidItemInfo) {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        let accounts = try PlaidRig.decode(PlaidAccountsResponse.self, "plaid_balances").accounts
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: accounts, at: rig.clock.now)
        return (rig, item)
    }

    @Test func balanceGetUpdatesBalancesAndWritesSnapshots() async throws {
        let (rig, item) = try await seededRig()
        #expect(try await rig.dataStore.snapshotCount() == 2)
        var checking = try #require(try await rig.dataStore.accounts().first { $0.name == "Plaid Checking" })
        #expect(checking.balance == amount("1200"))
        #expect(checking.availableBalance == amount("1190"))

        let newer = [try PlaidRig.accountDTO("acct-1", name: "Plaid Checking", current: 1500)]
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: newer, at: rig.clock.now.addingTimeInterval(3600))
        checking = try #require(try await rig.dataStore.accounts().first { $0.name == "Plaid Checking" })
        #expect(checking.balance == amount("1500"))
        #expect(try await rig.dataStore.snapshotCount() == 3)
        #expect(try await rig.dataStore.accounts().count == 2)         // upsert, not duplicate
    }

    @Test func eraseResetsCursorsSoTheNextSyncRedownloads() async throws {
        let (rig, item) = try await seededRig()
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == "cursor-2")
        try await rig.dataStore.eraseSyncedData()
        #expect(try await rig.dataStore.plaidCursor(itemID: item.itemID) == nil)
        #expect(try await rig.dataStore.plaidItems().count == 1)    // the Item (and its Keychain token) stay
        #expect(try await rig.dataStore.accounts().isEmpty)
    }
}

@Suite("One provider per account")
struct ProviderConflictTests {
    private let t0 = Date(timeIntervalSince1970: 1_767_300_000)

    /// SimpleFIN fixture: "Everyday Checking" at "Example Bank", id ACT-1001.
    private func rigWithSimpleFIN() async throws -> (PlaidRig, PlaidItemInfo) {
        let rig = try PlaidRig()
        _ = try await rig.dataStore.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0, fetchStart: t0 - 90 * 86_400)
        let item = try await rig.linkItem(institution: "Example Bank")
        return (rig, item)
    }

    private func netWorth(_ rig: PlaidRig) async throws -> Decimal {
        try await rig.dataStore.accounts().reduce(Decimal.zero) { $0 + $1.balance }
    }

    @Test func aMatchingPlaidAccountIsHeldBackAndNeverDoubleCounted() async throws {
        let (rig, item) = try await rigWithSimpleFIN()
        let before = try await netWorth(rig)
        let twin = try PlaidRig.accountDTO("acct-twin", name: "Everyday Checking", current: 999)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: t0)

        let conflicts = try await rig.dataStore.pendingProviderConflicts()
        #expect(conflicts.count == 1)
        #expect(conflicts[0].simpleFINAccountKey == "ACT-1001")
        #expect(conflicts[0].plaidAccountKey == "plaid:acct-twin")
        // Undecided: not listed, not in net worth, not in the history series.
        #expect(try await rig.dataStore.accounts().count == 2)
        #expect(try await netWorth(rig) == before)
        let history = try await rig.dataStore.netWorthHistory()
        #expect(history.last?.value == before)
    }

    @Test func choosingPlaidHidesTheSimpleFINRowAndLaterSyncsRespectIt() async throws {
        let (rig, item) = try await rigWithSimpleFIN()
        let twin = try PlaidRig.accountDTO("acct-twin", name: "Everyday Checking", current: 999)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: t0)
        try await rig.dataStore.resolveProviderConflict(plaidAccountKey: "plaid:acct-twin", owner: .plaid)

        var visible = try await rig.dataStore.accounts()
        #expect(visible.contains { $0.provider == .plaid && $0.name == "Everyday Checking" })
        #expect(!visible.contains { $0.simplefinId == "ACT-1001" })
        #expect(visible.count == 2)                                  // Plaid checking + the SimpleFIN card
        #expect(try await rig.dataStore.pendingProviderConflicts().isEmpty)
        // Its transactions are hidden too.
        #expect(try await rig.dataStore.transactions(accountID: AccountID("ACT-1001")).isEmpty)

        // Both providers sync again: nothing is recreated, nothing resurfaces.
        _ = try await rig.dataStore.apply(try Fixture.accountSet("simplefin_v1_basic"), syncedAt: t0 + 3600, fetchStart: t0 - 90 * 86_400)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: t0 + 3600)
        visible = try await rig.dataStore.accounts()
        #expect(visible.count == 2)
        #expect(!visible.contains { $0.simplefinId == "ACT-1001" })
        #expect(try await rig.dataStore.pendingProviderConflicts().isEmpty)
    }

    @Test func choosingSimpleFINHidesThePlaidRowForGood() async throws {
        let (rig, item) = try await rigWithSimpleFIN()
        let twin = try PlaidRig.accountDTO("acct-twin", name: "Everyday Checking", current: 999)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: t0)
        try await rig.dataStore.resolveProviderConflict(plaidAccountKey: "plaid:acct-twin", owner: .simpleFIN)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: t0 + 60)

        let visible = try await rig.dataStore.accounts()
        #expect(visible.count == 2)
        #expect(visible.allSatisfy { $0.provider == .simpleFIN })
        #expect(try await rig.dataStore.pendingProviderConflicts().isEmpty)
    }

    @Test func aDifferentAccountIsNotAConflict() async throws {
        let (rig, item) = try await rigWithSimpleFIN()
        let other = try PlaidRig.accountDTO("acct-other", name: "Holiday Fund", mask: "7777", current: 50)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [other], at: t0)
        #expect(try await rig.dataStore.pendingProviderConflicts().isEmpty)
        #expect(try await rig.dataStore.accounts().count == 3)
    }

    @Test func matcherUsesInstitutionThenMaskThenName() {
        func c(_ name: String, mask: String? = nil, inst: String?) -> AccountMatchCandidate {
            AccountMatchCandidate(key: name, name: name, mask: mask, institutionName: inst)
        }
        // Both have a mask (SimpleFIN's is read from the name): equal masks match even if the names differ.
        #expect(AccountMatcher.isSameAccount(
            c("Total Checking", mask: "1234", inst: "Chase"), c("Everyday (1234)", inst: "JPMorgan Chase Bank, N.A.")))
        // Both have a mask and they differ: no match, even with identical names.
        #expect(!AccountMatcher.isSameAccount(
            c("Savings", mask: "1111", inst: "Example Bank"), c("Savings x2222", inst: "Example Bank")))
        // Only one side has a mask: fall back to the normalized name.
        #expect(AccountMatcher.isSameAccount(
            c("Everyday Checking Account", inst: "Example Bank"), c("everyday checking", inst: "EXAMPLE BANK")))
        #expect(!AccountMatcher.isSameAccount(
            c("Everyday Checking", inst: "Example Bank"), c("Everyday Checking", inst: "Other Credit Union")))
        #expect(AccountMatcher.extractMask(fromName: "Visa …4321") == "4321")
        #expect(AccountMatcher.extractMask(fromName: "Visa") == nil)
        #expect(AccountMatcher.institutionsMatch("Bank of America", "Bank of America, N.A."))
    }
}
