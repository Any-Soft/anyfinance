import FinanceKit
import Foundation
import SwiftData
import Testing
@testable import AnyFinance

/// Hermetic sync-contract tests only. The live app uses FinanceKitClient and never these fixtures.
@Suite("Apple Wallet persistence")
struct WalletPersistenceTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func store() throws -> FinanceDataStore {
        FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
    }

    @Test func signsAndTransactionKindsFollowFinanceKit() {
        #expect(FinanceKitClient.signed(25, indicator: .debit) == -25)
        #expect(FinanceKitClient.signed(25, indicator: .credit) == 25)
        #expect(FinanceKitClient.signed(-25, indicator: .debit) == -25)
        #expect(FinanceKitClient.kind(.transfer, amount: 100) == .transfer)
        #expect(FinanceKitClient.kind(.refund, amount: 20) == .regular)
        #expect(FinanceKitClient.kind(.directDeposit, amount: 20) == .income)
        #expect(FinanceKitClient.kind(.pointOfSale, amount: -20) == .regular)
    }

    @Test func repeatedSyncPreservesManualEditsAndDoesNotDuplicate() async throws {
        let store = try store()
        try await store.seedCategoriesIfNeeded()
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let account = WalletTestData.account()
        var transaction = WalletTestData.transaction(account: account)
        let balance = WalletAccount.Balance(accountID: account.id, amount: -250, date: date)
        let token = Data([1])
        let update = WalletTransaction.Changes(upserted: [transaction], token: token, replacesHistory: true)
        try await store.applyWalletSync(accounts: [account], balances: [balance], changes: [account.id: update], sessionID: session, at: date)
        let tags = try await store.categories().prefix(2).map(\.id)
        let key = TransactionKey.make(accountID: account.key, transactionID: transaction.id.uuidString)
        try await store.setTags(tags, source: .manual, forTransactionKey: key)
        try await store.setNotes("Family dinner", forTransactionKey: key)
        try await store.setTransactionKind(.transfer, forTransactionKey: key)
        try await store.setUserEdits(accountKey: account.key, transactionID: transaction.id.uuidString, merchant: "My merchant", categoryID: nil)
        transaction.merchant = "Provider renamed it"
        transaction.amount = -30
        transaction.isPending = false
        let changed = WalletTransaction.Changes(upserted: [transaction], token: Data([2]))
        try await store.applyWalletSync(accounts: [account], balances: [balance], changes: [account.id: changed], sessionID: session, at: date + 60)
        let rows = try await store.transactions(accountID: nil)
        #expect(rows.count == 1)
        #expect(rows.first?.merchant == "My merchant")
        #expect(rows.first?.amount == -30)
        #expect(rows.first?.isPending == false)
        #expect(rows.first?.tagIDs == tags)
        #expect(rows.first?.notes == "Family dinner")
        #expect(rows.first?.kind == .transfer)
        #expect(try await store.walletTokens()[account.id] == Data([2]))
        #expect(try await store.snapshotCount() == 1)
        #expect(try await store.accounts().first?.provider == .financeKit)
        #expect(try await store.accounts().first?.balance == -250)
        // Wallet transactions do not leave separate learned merchant data behind.
        #expect(try await store.merchantMemoryCount() == 0)
    }

    @Test func rulesApplyEverySelectedTagWithProvenance() async throws {
        let store = try store()
        try await store.seedCategoriesIfNeeded()
        let tags = try await store.categories().prefix(2).map(\.id)
        let rule = CategorizationRule(pattern: "Cafe", match: .contains, categoryIDs: tags.map(\.rawValue), name: "Coffee")
        try await store.saveRule(rule, applyToExisting: false)
        try await store.connectWallet()
        let account = WalletTestData.account()
        let row = WalletTestData.transaction(account: account)
        let session = try await store.walletConnection().sessionID
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [row])], sessionID: session, at: date)
        let saved = try #require(try await store.transactions(accountID: nil).first)
        #expect(saved.tagIDs == tags)
        #expect(saved.tags.allSatisfy { $0.source == .rule && $0.ruleID == rule.id })
    }

    @Test func typeOnlyRulesSurviveWalletRefreshAndLeaveTagsAlone() async throws {
        let store = try store()
        let rule = CategorizationRule(pattern: "Cafe", match: .contains, kind: .transfer)
        try await store.saveRule(rule, applyToExisting: false)
        try await store.connectWallet()
        let account = WalletTestData.account()
        let row = WalletTestData.transaction(account: account)
        let session = try await store.walletConnection().sessionID
        for _ in 0..<2 {
            try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [row])],
                                            sessionID: session, at: date)
            let saved = try #require(try await store.transactions(accountID: nil).first)
            #expect(saved.kind == .transfer)
            #expect(saved.kindRuleID == rule.id)
            #expect(saved.tags.isEmpty)
        }
    }

    @Test func deletionAndFullResyncRemoveOnlyMissingRowsAndTheirTags() async throws {
        let store = try store()
        try await store.seedCategoriesIfNeeded()
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let account = WalletTestData.account()
        let first = WalletTestData.transaction(account: account)
        let second = WalletTestData.transaction(account: account)
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [first, second])], sessionID: session, at: date)
        let tags = try await store.categories().prefix(1).map(\.id)
        let key = TransactionKey.make(accountID: account.key, transactionID: first.id.uuidString)
        try await store.setTags(tags, source: .manual, forTransactionKey: key)
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(upserted: [second], replacesHistory: true)], sessionID: session, at: date + 60)
        #expect(try await store.transactions(accountID: nil).map(\.simplefinId) == [second.id.uuidString])
        #expect(try await store.tagMap()[key] == nil)
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(deleted: [second.id])], sessionID: session, at: date + 120)
        #expect(try await store.transactions(accountID: nil).isEmpty)
    }

    @Test func disconnectKeepsOtherProvidersAndRejectsInFlightWrites() async throws {
        let store = try store()
        _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: date, fetchStart: .distantPast)
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let account = WalletTestData.account()
        let changes = [account.id: WalletTransaction.Changes(upserted: [WalletTestData.transaction(account: account)])]
        try await store.applyWalletSync(accounts: [account], balances: [.init(accountID: account.id, amount: -50, date: date)], changes: changes, sessionID: session, at: date)
        try await store.disconnectWallet()
        #expect(try await store.accounts().count == 2)
        #expect(try await store.transactions(accountID: nil).count == 4)
        #expect(try await store.walletConnection().isConnected == false)
        #expect(try await store.walletTokens().isEmpty)
        let committed = try await store.applyWalletSync(accounts: [account], balances: [], changes: changes, sessionID: session, at: date + 30)
        #expect(!committed)
        try await store.connectWallet()
        let oldSessionCommitted = try await store.applyWalletSync(accounts: [account], balances: [], changes: changes, sessionID: session, at: date + 40)
        #expect(!oldSessionCommitted)
        #expect(try await store.walletConnection().accountCount == 0)
    }

    @Test func withdrawnAccountIsPurgedWithoutRemovingOtherWalletAccounts() async throws {
        let store = try store()
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let first = WalletTestData.account()
        let second = WalletTestData.account()
        try await store.applyWalletSync(accounts: [first, second], balances: [], changes: [first.id: .init(upserted: [WalletTestData.transaction(account: first)])], sessionID: session, at: date)
        try await store.applyWalletSync(accounts: [second], balances: [], changes: [:], sessionID: session, at: date + 60)
        #expect(try await store.accounts().map(\.simplefinId) == [second.key])
        #expect(try await store.transactions(accountID: nil).isEmpty)
    }

    @Test func duplicateRequiresChoiceAndDisconnectRestoresExistingSource() async throws {
        let store = try store()
        _ = try await store.apply(Fixture.accountSet("simplefin_v1_basic"), syncedAt: date, fetchStart: .distantPast)
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        var account = WalletTestData.account()
        account.name = "Everyday Checking"
        account.institution = "Example Bank"
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [:], sessionID: session, at: date)
        #expect(try await store.accounts().count == 2)
        let conflict = try #require(try await store.walletConflicts().first)
        try await store.resolveWalletConflict(conflict, useWallet: true)
        #expect(try await store.accounts().count == 2)
        #expect(try await store.accounts().contains { $0.provider == .financeKit })
        try await store.disconnectWallet()
        #expect(try await store.accounts().count == 2)
        #expect(try await store.accounts().allSatisfy { $0.provider == .simpleFIN })
    }

    @Test func eraseAllInvalidatesWalletHistoryButKeepsConnection() async throws {
        let store = try store()
        try await store.connectWallet()
        let session = try await store.walletConnection().sessionID
        let account = WalletTestData.account()
        try await store.applyWalletSync(accounts: [account], balances: [], changes: [account.id: .init(token: Data([1]))], sessionID: session, at: date)
        try await store.eraseSyncedData()
        #expect(try await store.walletTokens().isEmpty)
        #expect(try await store.walletConnection().isConnected)
        #expect(try await store.walletConnection().sessionID != session)
    }
}

@Suite("Apple Wallet sync")
struct WalletServiceTests {
    @Test func disconnectedServiceNeverReadsFinancialData() async throws {
        let store = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        let client = TestWalletClient()
        let service = WalletService(client: client, dataStore: store)
        #expect(try await service.sync(trigger: .manual) == .notConnected)
        #expect(await client.readCount == 0)
        #expect(await client.requestCount == 0)
    }

    @Test func failedHistoryLeavesDataAndCursorUntouched() async throws {
        let store = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        let client = TestWalletClient()
        let service = WalletService(client: client, dataStore: store)
        try await service.connect()
        let before = try await store.walletTokens()
        await client.setFailHistory(true)
        await #expect(throws: WalletError.self) { try await service.sync(trigger: .manual) }
        #expect(try await store.walletTokens() == before)
        #expect(try await store.transactions(accountID: nil).count == 1)
        #expect(try await store.walletConnection().lastError != nil)
    }

    @Test func revokedAuthorizationDeletesImportsEvenWithinThrottleInterval() async throws {
        let store = FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
        let client = TestWalletClient()
        let service = WalletService(client: client, dataStore: store)
        try await service.connect()
        await client.setAuthorization(.denied)
        _ = try await service.sync(trigger: .launch)
        #expect(try await store.accounts().isEmpty)
        #expect(try await store.transactions(accountID: nil).isEmpty)
        #expect(try await store.walletConnection().isConnected == false)
    }

    @Test(arguments: [false, true]) @MainActor
    func walletOnlyConnectionUsesSyncedRepositoryAndBlocksSplitwise(splitwiseConnected: Bool) async throws {
        let env = try makeEnvironment(splitwiseConnected: splitwiseConnected)
        await env.connection.bootstrap()
        await env.wallet.connect()
        #expect(env.wallet.isConnected)
        #expect(env.store.dataSource == .synced)
        #expect(env.connection.hasWalletConnection)
        #expect(env.connection.sourceDescription == "Synced from Apple Wallet")
        #expect(env.sync.snapshot.lastSuccess != nil)
        #expect(env.connection.simpleFINSyncState.lastSuccess == nil)
        let row = try #require(env.store.transactions.first)
        let model = TransactionsViewModel(store: env.store, appState: AppState(), splitwise: env.splitwise)
        #expect(env.splitwise.isConnected == splitwiseConnected)
        #expect(!model.splitwiseDetail(for: row).canAdd)
        #expect(!model.splitwiseDetail(for: row).canAddAgain)
        #expect(model.splitwiseDetail(for: row).note?.contains("can't be shared") == true)
        #expect(model.beginSplitwiseAdd(row.id) == nil)
        #expect(model.beginSplitwiseAddSheet(row.id) == nil)
        #expect(model.beginSplitwiseAddSheet(row.id, confirmedAddAgain: true) == nil)
        #expect(model.splitwiseMessage?.contains("can't be shared") == true)
        await env.connection.disconnect()
        #expect(env.store.dataSource == .synced)
        #expect(env.store.accounts.count == 1)
    }

    @Test @MainActor func authorizedEmptyWalletNeverFallsBackToDemo() async throws {
        let client = TestWalletClient()
        await client.setAccounts([])
        let env = try makeEnvironment(client: client)
        await env.connection.bootstrap()
        await env.wallet.connect()
        #expect(env.store.dataSource == .synced)
        #expect(env.store.accounts.isEmpty)
        #expect(env.wallet.statusText == "Connected · no accounts shared")
    }

    @MainActor private func makeEnvironment(client: TestWalletClient = TestWalletClient(), splitwiseConnected: Bool = false) throws -> AppEnvironment {
        let secrets = InMemorySplitwiseStore()
        if splitwiseConnected {
            try secrets.saveKey(#require(SplitwiseAPIKey("wallet-isolation-test-key")))
            try secrets.saveProfile(SplitwiseProfile(id: 1, displayName: "Test User"))
        }
        return AppEnvironment.make(container: try AppSchema.makeContainer(inMemory: true), credentials: InMemorySimpleFINCredentialStore(),
                                   http: OfflineHTTPClient(), logStorage: InMemoryRequestLogStorage(),
                                   splitwiseStore: secrets, walletClient: client)
    }
}

enum WalletTestData {
    static func account() -> WalletAccount {
        WalletAccount(id: UUID(), name: "Wallet test card", institution: "Wallet test institution", currencyCode: "USD", type: .creditCard)
    }
    static func transaction(account: WalletAccount) -> WalletTransaction {
        WalletTransaction(id: UUID(), accountID: account.id, amount: -20, currencyCode: "USD", date: .now,
                          merchant: "Cafe", description: "CAFE", isPending: true, kind: .regular)
    }
}

private actor TestWalletClient: WalletClient {
    var state: WalletAuthorization = .authorized
    var accountRows = [WalletTestData.account()]
    var failHistory = false
    var readCount = 0
    var requestCount = 0
    private var transactionRows: [UUID: WalletTransaction] = [:]
    func setAuthorization(_ value: WalletAuthorization) { state = value }
    func setFailHistory(_ value: Bool) { failHistory = value }
    func setAccounts(_ value: [WalletAccount]) { accountRows = value }
    func authorization() async throws -> WalletAuthorization { state }
    func requestAuthorization() async throws -> WalletAuthorization { requestCount += 1; return state }
    func accounts() async throws -> [WalletAccount] { readCount += 1; return accountRows }
    func balances() async throws -> [WalletAccount.Balance] { [] }
    func transactions(accountID: UUID, token: Data?) async throws -> WalletTransaction.Changes {
        if failHistory { throw WalletError.syncFailed }
        guard let account = accountRows.first(where: { $0.id == accountID }) else { return .init() }
        if transactionRows[accountID] == nil { transactionRows[accountID] = WalletTestData.transaction(account: account) }
        return .init(upserted: transactionRows[accountID].map { [$0] } ?? [], token: Data([1]), replacesHistory: token == nil)
    }
}
