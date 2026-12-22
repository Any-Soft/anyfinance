import Foundation
import SwiftData
import Testing
@testable import AnyFinance

@Suite("SimpleFIN disconnect cleanup")
struct SimpleFINDisconnectTests {
    @Test func removesOnlySimpleFINDataAndRetainsOtherProvidersAndRules() async throws {
        let rig = try PlaidRig()
        let store = rig.dataStore
        try await store.seedCategoriesIfNeeded()
        let tag = try #require(try await store.categories().first?.id)
        _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: TestData.t0, fetchStart: .distantPast)
        let sfTransaction = try #require(try await store.transactions(accountID: nil).first)
        try await store.setTags([tag], source: .manual, forTransactionKey: sfTransaction.id.rawValue)
        try await store.saveManualSplitwiseLink(forTransactionKey: sfTransaction.id.rawValue, currencyCode: "USD", createdAt: TestData.t0)
        let rule = CategorizationRule(pattern: "Coffee", match: .contains, categoryID: tag.rawValue, accountIDs: [sfTransaction.accountID.rawValue])
        try await store.saveRule(rule, applyToExisting: false)
        let item = try await rig.linkItem()
        try await store.applyPlaidBalances(itemID: item.itemID, accounts: PlaidRig.decode(PlaidAccountsResponse.self, "plaid_balances").accounts, at: TestData.t0)
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        try await rig.service.syncItem(item, trigger: .launch, now: TestData.t0)
        try await store.connectWallet()
        let wallet = WalletTestData.account()
        let session = try await store.walletConnection().sessionID
        try await store.applyWalletSync(accounts: [wallet], balances: [.init(accountID: wallet.id, amount: -50, date: TestData.t0)],
                                        changes: [wallet.id: .init(upserted: [WalletTestData.transaction(account: wallet)], token: Data([7]))],
                                        sessionID: session, at: TestData.t0)
        let otherAccounts = try await store.accounts().filter { $0.provider != .simpleFIN }
        let otherAccountIDs = Set(otherAccounts.map(\.id))
        let otherTransactions = try await store.transactions(accountID: nil).filter { otherAccountIDs.contains($0.accountID) }
        let otherKeys = Set(otherTransactions.map { $0.id.rawValue })
        let otherTagMap = try await store.tagMap().filter { otherKeys.contains($0.key) }
        let cursor = try await store.plaidCursor(itemID: item.itemID)

        try await store.removeSimpleFINData()
        #expect(try await store.accounts() == otherAccounts)
        #expect(try await store.transactions(accountID: nil) == otherTransactions)
        #expect(try await store.tagMap() == otherTagMap)
        #expect(try await store.rules() == [rule])
        #expect(try await store.categories().count == 8)
        #expect(try await store.splitwiseLinks().isEmpty)
        #expect(try await store.plaidCursor(itemID: item.itemID) == cursor)
        #expect(try await store.plaidItems().count == 1)
        #expect(rig.secrets.hasAccessToken(itemID: item.itemID))
        #expect(try await store.walletTokens()[wallet.id] == Data([7]))
        #expect(try await store.walletConnection().isConnected)
        #expect(try await store.hasSimpleFINData() == false)
        #expect(try await store.simpleFINLeftoverCount() == 0)
        try await store.removeSimpleFINData() // Idempotent retry.
        #expect(try await store.accounts() == otherAccounts)
    }

    @Test(arguments: [false, true])
    func removingSimpleFINRestoresThePlaidDuplicate(chooseSimpleFIN: Bool) async throws {
        let rig = try PlaidRig()
        _ = try await rig.dataStore.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: TestData.t0, fetchStart: .distantPast)
        let item = try await rig.linkItem(institution: "Example Bank")
        let twin = try PlaidRig.accountDTO("twin", name: "Everyday Checking", current: 100)
        try await rig.dataStore.applyPlaidBalances(itemID: item.itemID, accounts: [twin], at: TestData.t0)
        if chooseSimpleFIN { try await rig.dataStore.resolveProviderConflict(plaidAccountKey: "plaid:twin", owner: .simpleFIN) }
        try await rig.dataStore.removeSimpleFINData()
        #expect(try await rig.dataStore.accounts().map(\.simplefinId) == ["plaid:twin"])
        #expect(try await rig.dataStore.pendingProviderConflicts().isEmpty)
    }

    @Test(arguments: [200, 403]) @MainActor
    func anInFlightResponseCannotRestoreRemovedDataOrStatus(status: Int) async throws {
        let http = PausedSimpleFINHTTP(status: status, body: try Fixture.data("simplefin_v1_basic"))
        let credentials = InMemorySimpleFINCredentialStore(try TestData.accessURL())
        let env = AppEnvironment.make(container: try AppSchema.makeContainer(inMemory: true), credentials: credentials,
                                      http: http, logStorage: InMemoryRequestLogStorage())
        await env.connection.bootstrap()
        let request = Task { await env.sync.requestSync(trigger: .connect) }
        await http.waitForRequest()
        await env.connection.disconnect()
        // A reconnect using the same access URL must still reject the previous session's response.
        try credentials.saveAccessURL(TestData.accessURL())
        await http.release()
        await request.value
        #expect(try await env.dataStore.accounts().isEmpty)
        #expect(try await env.dataStore.transactions(accountID: nil).isEmpty)
        #expect(try await env.dataStore.syncState().lastSuccess == nil)
        #expect(try await env.dataStore.syncState().lastError == nil)
    }

    @Test func survivingPlaidAndWalletDuplicatesAreNotBothCounted() async throws {
        let rig = try PlaidRig()
        let store = rig.dataStore
        _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: TestData.t0, fetchStart: .distantPast)
        let item = try await rig.linkItem(institution: "Example Bank")
        try await store.applyPlaidBalances(itemID: item.itemID,
            accounts: [PlaidRig.accountDTO("twin", name: "Everyday Checking", current: 100)], at: TestData.t0)
        try await store.connectWallet()
        var wallet = WalletTestData.account()
        wallet.name = "Everyday Checking"
        wallet.institution = "Example Bank"
        let session = try await store.walletConnection().sessionID
        try await store.applyWalletSync(accounts: [wallet], balances: [], changes: [:], sessionID: session, at: TestData.t0)
        try await store.removeSimpleFINData()
        #expect(try await store.accounts().map(\.simplefinId) == ["plaid:twin"])
        let conflict = try #require(try await store.walletConflicts().first)
        #expect(conflict.existingProvider == .plaid)
        try await store.resolveWalletConflict(conflict, useWallet: true)
        #expect(try await store.accounts().map(\.simplefinId) == [wallet.key])
    }
}

private actor PausedSimpleFINHTTP: HTTPPerforming {
    let status: Int
    let body: Data
    private var pending: CheckedContinuation<Void, Never>?
    private var observer: CheckedContinuation<Void, Never>?

    init(status: Int, body: Data) { self.status = status; self.body = body }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        await withCheckedContinuation { continuation in
            pending = continuation
            observer?.resume()
            observer = nil
        }
        let url = try #require(request.url)
        let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
        return (body, response)
    }

    func waitForRequest() async {
        if pending != nil { return }
        await withCheckedContinuation { observer = $0 }
    }

    func release() { pending?.resume(); pending = nil }
}

extension FinanceDataStore {
    fileprivate func simpleFINLeftoverCount() throws -> Int {
        let accounts = try modelContext.fetch(FetchDescriptor<AccountRecord>()).filter { $0.provider == .simpleFIN }
        let transactions = try modelContext.fetch(FetchDescriptor<TransactionRecord>()).filter { $0.providerRaw == "simplefin" }
        let snapshots = try modelContext.fetch(FetchDescriptor<BalanceSnapshotRecord>()).filter { $0.accountSimplefinId.hasPrefix("ACT-") }
        return accounts.count + transactions.count + snapshots.count
    }
}
