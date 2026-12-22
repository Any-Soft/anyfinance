import Foundation
import SwiftData
import Testing
@testable import AnyFinance

// Account settings: the type heuristic, user overrides (name, type, hidden) in memory and on disk, and the rule that
// sync never overwrites them. Hermetic: demo data, an in-memory SwiftData store, fake HTTP.

@Suite("Account type inference")
struct AccountTypeInferenceTests {
    private func infer(_ name: String) -> AccountType { AccountTypeInference.infer(name: name) }

    @Test func cardProductNamesAreCreditCards() {
        #expect(infer("Chase Sapphire") == .creditCard)
        #expect(infer("Freedom Unlimited") == .creditCard)
        #expect(infer("Sapphire Reserve") == .creditCard)
        #expect(infer("Chase Reserve") == .creditCard)
        #expect(infer("Amex Platinum") == .creditCard)
        #expect(infer("Preferred Rewards") == .creditCard)
        #expect(infer("Signature Visa") == .creditCard)
        #expect(infer("Credit Builder") == .creditCard)
    }

    @Test func aCreditUnionIsABankNotACard() {
        #expect(infer("Navy Credit Union Checking") == .checking)
        #expect(infer("Credit Union Savings") == .savings)
        #expect(infer("First Credit Union") == .depository)
        // Whole words only: "accredited" is not "credit".
        #expect(infer("Accredited Savings") == .savings)
    }

    @Test func bankAccountsStayBankAccountsEvenWithProductWords() {
        #expect(infer("Visa Debit") == .depository)
        #expect(infer("Debit Mastercard") == .depository)
        #expect(infer("Freedom Checking") == .checking)
        #expect(infer("Preferred Savings") == .savings)
        #expect(infer("Federal Reserve") == .other)
    }

    @Test func checkingSavingsAndTheRestKeepTheirTypes() {
        #expect(infer("Everyday Checking") == .checking)
        #expect(infer("High-Yield Savings") == .savings)
        #expect(infer("Money Market") == .savings)
        #expect(infer("CD 12 month") == .savings)
        #expect(infer("Auto Loan") == .loan)
        #expect(infer("Home Mortgage") == .loan)
        #expect(infer("HELOC") == .loan)
        #expect(infer("Roth IRA") == .investment)
        #expect(infer("401(k) Plan") == .investment)
        #expect(infer("Airline Miles") == .other)
        #expect(infer("Account 1234") == .other)
    }

    @Test func checkingAndSavingsShareTheDepositorySection() {
        #expect(AccountType.checking.section == .depository)
        #expect(AccountType.savings.section == .depository)
        #expect(AccountType.depository.section == .depository)
        #expect(AccountType.checking.groupTitle == "Depository")
        #expect(AccountType.savings.groupTitle == "Depository")
        #expect(AccountType.creditCard.section == .creditCard)
        #expect(Set(AccountType.pickerCases) == [.checking, .savings, .creditCard, .loan, .investment, .other])
    }

    @Test func signRulesNormalizeAcrossTheLiabilityBoundary() {
        // Into a liability: owed = negative, whatever the sign the provider used.
        #expect(AccountSign.rebalanced(420, from: .other, to: .creditCard) == -420)
        #expect(AccountSign.rebalanced(-420, from: .other, to: .creditCard) == -420)
        // Out of one: a plain positive balance.
        #expect(AccountSign.rebalanced(-420, from: .creditCard, to: .checking) == 420)
        // Same side of the boundary: untouched.
        #expect(AccountSign.rebalanced(-420, from: .creditCard, to: .loan) == -420)
        #expect(AccountSign.rebalanced(100, from: .checking, to: .savings) == 100)
        // A provider's unsigned figure for a card the user typed stays "owed".
        #expect(AccountSign.effective(500, type: .creditCard, typeIsUserSet: true) == -500)
        #expect(AccountSign.effective(500, type: .creditCard, typeIsUserSet: false) == 500)
        #expect(AccountSign.effective(500, type: .checking, typeIsUserSet: true) == 500)
    }
}

@MainActor
@Suite("Account settings in the store")
struct AccountSettingsStoreTests {
    private let card = MockData.accountID("meridian")

    private func makeStore() -> FinanceStore { FinanceStore(snapshot: MockData.snapshot()) }

    @Test func demoHasACardSeededAsOther() {
        let store = makeStore()
        let account = store.account(card)
        #expect(account?.type == .other)
        #expect(account?.name == "Meridian Freedom Visa")
        #expect(AccountTypeInference.infer(name: account?.name ?? "") == .creditCard)
        #expect(store.accountGroups.map(\.type).contains(.other))
    }

    @Test func changingToACreditCardRegroupsAndLowersNetWorth() {
        let store = makeStore()
        let before = store.netWorth
        store.setAccountType(.creditCard, for: card)

        let account = store.account(card)
        #expect(account?.type == .creditCard)
        #expect(account?.typeIsUserSet == true)
        #expect(account?.balance == -420)                                  // was +420 sitting in Other
        #expect(store.netWorth == before - 840)                            // the 420 asset became a 420 liability
        #expect(store.accountGroups.first { $0.type == .creditCard }?.accounts.map(\.id).contains(card) == true)
        #expect(!store.accountGroups.map(\.type).contains(.other))        // Other is now empty
    }

    @Test func changingBackOutOfALiabilityFlipsTheBalanceAgain() {
        let store = makeStore()
        let before = store.netWorth
        store.setAccountType(.creditCard, for: card)
        store.setAccountType(.checking, for: card)
        #expect(store.account(card)?.balance == 420)
        #expect(store.netWorth == before)
        // Checking groups under Depository, not as a new section.
        #expect(store.accountGroups.first { $0.type == .depository }?.accounts.map(\.id).contains(card) == true)
        #expect(store.accountGroups.map(\.type) == [.creditCard, .depository, .investment, .loan])
    }

    @Test func switchingBetweenCheckingAndSavingsLeavesTheBalanceAlone() {
        let store = makeStore()
        let checking = MockData.accountID("checking")
        let balance = store.account(checking)?.balance
        let before = store.netWorth
        store.setAccountType(.savings, for: checking)
        #expect(store.account(checking)?.balance == balance)
        #expect(store.netWorth == before)
        #expect(store.account(checking)?.type == .savings)
    }

    @Test func renameKeepsTheProviderNameAndResetRestoresIt() {
        let store = makeStore()
        store.setAccountName("  Primary Card  ", for: card)
        var account = store.account(card)
        #expect(account?.name == "Primary Card")
        #expect(account?.providerName == "Meridian Freedom Visa")
        #expect(account?.nameIsUserSet == true)
        #expect(account?.originalName == "Meridian Freedom Visa")
        #expect(store.accountNameLookup[card] == "Primary Card")

        store.resetAccountName(for: card)
        account = store.account(card)
        #expect(account?.name == "Meridian Freedom Visa")
        #expect(account?.nameIsUserSet == false)
        #expect(account?.originalName == nil)
    }

    @Test func aBlankNameIsAResetNotAnEmptyName() {
        let store = makeStore()
        store.setAccountName("Custom", for: card)
        store.setAccountName("   ", for: card)
        #expect(store.account(card)?.name == "Meridian Freedom Visa")
        #expect(store.account(card)?.nameIsUserSet == false)
    }

    @Test func hiddenAccountsLeaveNetWorthAndTheGroupsButStayListed() {
        let store = makeStore()
        let before = store.netWorth
        store.setAccountHidden(true, for: card)

        #expect(store.netWorth == before - 420)
        #expect(!store.accounts.map(\.id).contains(card))
        #expect(!store.accountGroups.flatMap(\.accounts).map(\.id).contains(card))
        #expect(store.hiddenAccounts.map(\.id) == [card])
        #expect(store.account(card)?.isHidden == true)                    // detail and settings still reach it
        #expect(store.accountNameLookup[card] != nil)                     // its transactions still name it

        store.setAccountHidden(false, for: card)
        #expect(store.netWorth == before)
        #expect(store.hiddenAccounts.isEmpty)
    }

    @Test func viewModelBuildsSettingsAndHiddenRows() {
        let store = makeStore()
        let appState = AppState()
        let viewModel = AccountsViewModel(store: store, appState: appState)

        let settings = viewModel.settings(for: card)
        #expect(settings?.typeChoices.map(\.title) == ["Checking", "Savings", "Credit card", "Loan", "Brokerage", "Other"])
        #expect(settings?.typeChoices.first { $0.isSelected }?.type == .other)
        #expect(settings?.canResetName == false)

        viewModel.rename("Primary Card", for: card)
        #expect(viewModel.settings(for: card)?.canResetName == true)
        #expect(viewModel.settings(for: card)?.originalName == "Meridian Freedom Visa")

        viewModel.setType(.creditCard, for: card)
        viewModel.setHidden(true, for: card)
        #expect(viewModel.hiddenRows.map(\.id) == [card])
        #expect(!viewModel.groups.flatMap(\.rows).map(\.id).contains(card))
        #expect(viewModel.detail(for: card)?.isHidden == true)            // still reachable
        #expect(viewModel.detail(for: card)?.typeTitle == "Credit card")

        viewModel.openSettings(card)
        #expect(appState.accountSettingsID == card)
    }

    @Test func hidingAnAccountRemovesItsTransactionsFromEveryOverviewAndUnhideRestoresThem() {
        let store = VMFixture.store()
        let state = AppState()
        let transactions = TransactionsViewModel(store: store, appState: state)
        let dashboard = DashboardViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let tags = TagsViewModel(store: store, appState: state, now: { VMFixture.now }, calendar: VMFixture.calendar)
        let search = SearchViewModel(store: store, appState: state)
        let original = store.transactions
        let spent = tags.totalSpent
        store.setAccountHidden(true, for: VMFixture.checking.id)

        #expect(store.transactions.isEmpty)
        #expect(transactions.sections.isEmpty)
        #expect(dashboard.recentSections.isEmpty)
        #expect(tags.totalSpent == 0)
        #expect(tags.detail(for: VMFixture.dining.id)?.transactionCount == 0)
        #expect(tags.untaggedSections.isEmpty)
        #expect(search.transactionSections(matching: "Merchant").isEmpty)
        #expect(store.accountTransactions(VMFixture.checking.id).isEmpty)

        store.setAccountHidden(false, for: VMFixture.checking.id)
        #expect(store.transactions == original)
        #expect(tags.totalSpent == spent)
        #expect(!transactions.sections.isEmpty)
    }

    @Test func onlyHiddenAccountsAreExcludedIncludingWhenInitiallyLoadedHidden() {
        var account = VMFixture.checking
        account.isHidden = true
        let hidden = VMFixture.tx("hidden", VMFixture.now, dollars: -10, account: account)
        let visible = VMFixture.tx("visible", VMFixture.now, dollars: -20, account: VMFixture.card)
        let store = VMFixture.store(transactions: [hidden, visible], accounts: [account, VMFixture.card])
        #expect(store.transactions.map(\.id) == [visible.id])
        store.setAccountHidden(false, for: account.id)
        #expect(Set(store.transactions.map(\.id)) == [hidden.id, visible.id])
    }

    @Test func hiddenTransactionEditsAreRetainedWhenTheAccountIsUnhidden() async throws {
        let store = VMFixture.store()
        let id = VMFixture.transactions[0].id
        store.setAccountHidden(true, for: VMFixture.checking.id)
        store.setTags([VMFixture.groceries.id], for: id)
        try await store.setNotes("Keep this note", for: id)
        try await store.setTransactionKind(.transfer, for: id)
        #expect(store.transactions.isEmpty)
        store.setAccountHidden(false, for: VMFixture.checking.id)
        #expect(store.transaction(id)?.tagIDs == [VMFixture.groceries.id])
        #expect(store.transaction(id)?.notes == "Keep this note")
        #expect(store.transaction(id)?.kind == .transfer)
    }

    @Test func tagMaintenanceStillCountsAndUpdatesHiddenHistory() async throws {
        let store = TagFixture.store(TagFixture.spending)
        let tags = TagsViewModel(store: store, appState: AppState())
        store.setAccountHidden(true, for: TagFixture.account.id)
        #expect(tags.usageCount(of: TagFixture.dining.id) == 2)
        #expect(store.allTransactions.count == TagFixture.spending.count)
        let rule = CategorizationRule(pattern: "Merchant t4", match: .exact, categoryID: "dining", id: "hidden-rule")
        try await store.saveRule(rule, applyToExisting: true)
        #expect(store.transactions.isEmpty)
        store.setAccountHidden(false, for: TagFixture.account.id)
        #expect(store.transactions.first(where: { $0.simplefinId == "t4" })?.tagIDs == ["dining"])
    }

    @Test func aGenericDepositoryTypeShowsAsAnExtraChoiceUntilPicked() {
        let store = FinanceStore(snapshot: MockData.snapshot())
        let viewModel = AccountsViewModel(store: store, appState: AppState())
        store.setAccountType(.depository, for: card)
        #expect(viewModel.settings(for: card)?.typeChoices.first?.type == .depository)
        #expect(viewModel.settings(for: card)?.typeChoices.count == 7)
    }
}

@Suite("Account overrides on disk")
struct AccountOverridesPersistenceTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400
    private let key = "ACT-card"

    private func makeStore() throws -> FinanceDataStore {
        FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
    }

    private func set(_ name: String, _ balance: Decimal, id: String = "ACT-card") -> SFAccountSet {
        let account = SFAccount(
            id: id, connectionID: nil, institution: nil, name: name, currency: "USD",
            balance: balance, availableBalance: nil, balanceDate: t0, transactions: []
        )
        return SFAccountSet(protocolVersion: 1, messages: [], accounts: [account])
    }

    private func account(_ store: FinanceDataStore) async throws -> Account {
        try #require(try await store.accounts().first { $0.simplefinId == key })
    }

    @Test func nameTypeAndHiddenSurviveAResyncWhileTheProviderNameUpdates() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        var card = try await account(store)
        #expect(card.type == .other)
        #expect(card.providerName == "Account 1234")

        try await store.setAccountName("Primary Card", forAccountKey: key)
        try await store.setAccountType(.creditCard, forAccountKey: key)
        try await store.setAccountHidden(true, forAccountKey: key)

        _ = try await store.apply(set("Chase Sapphire Reserve", 520), syncedAt: t0 + day, fetchStart: t0 - 90 * day)
        card = try await account(store)
        #expect(card.name == "Primary Card")                                  // the user's name wins
        #expect(card.providerName == "Chase Sapphire Reserve")             // the provider's keeps updating
        #expect(card.nameIsUserSet)
        #expect(card.originalName == "Chase Sapphire Reserve")
        #expect(card.type == .creditCard)
        #expect(card.typeIsUserSet)
        #expect(card.isHidden)
        // The provider sent an unsigned 520 for a card the user typed: it stays owed, so net worth doesn't flip back.
        #expect(card.balance == -520)
    }

    @Test func resettingTheNameLetsTheNextSyncUpdateIt() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        try await store.setAccountName("Mine", forAccountKey: key)
        try await store.resetAccountName(forAccountKey: key)
        var card = try await account(store)
        #expect(card.name == "Account 1234")
        #expect(!card.nameIsUserSet)

        _ = try await store.apply(set("Renamed By Bank", 500), syncedAt: t0 + day, fetchStart: t0 - 90 * day)
        card = try await account(store)
        #expect(card.name == "Renamed By Bank")
        #expect(card.providerName == "Renamed By Bank")
    }

    @Test func aBlankNameOnDiskIsAReset() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        try await store.setAccountName("Mine", forAccountKey: key)
        try await store.setAccountName("  ", forAccountKey: key)
        let card = try await account(store)
        #expect(card.name == "Account 1234")
        #expect(!card.nameIsUserSet)
    }

    @Test func aUserSetTypeIsNeverReinferredButAnUnsetOneIs() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        #expect(try await account(store).type == .other)
        // Not user-set: the next sync re-infers from the provider's name. No balance change.
        _ = try await store.apply(set("Chase Sapphire Reserve", 500), syncedAt: t0 + day, fetchStart: t0 - 90 * day)
        var card = try await account(store)
        #expect(card.type == .creditCard)
        #expect(card.balance == 500)

        try await store.setAccountType(.savings, forAccountKey: key)
        _ = try await store.apply(set("Chase Sapphire Reserve", 500), syncedAt: t0 + 2 * day, fetchStart: t0 - 90 * day)
        card = try await account(store)
        #expect(card.type == .savings)
    }

    @Test func aUserTypeChangeAcrossTheBoundaryFlipsTheBalanceAndTheHistory() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        try await store.setAccountType(.creditCard, forAccountKey: key)
        #expect(try await account(store).balance == -500)
        #expect(try await store.netWorthHistory().map(\.value) == [-500])   // the snapshot was re-signed too

        try await store.setAccountType(.checking, forAccountKey: key)
        #expect(try await account(store).balance == 500)
    }

    @Test func hiddenAccountsLeaveTheHistoryButStayInTheAccountList() async throws {
        let store = try makeStore()
        _ = try await store.apply(set("Account 1234", 500), syncedAt: t0, fetchStart: t0 - 90 * day)
        try await store.setAccountHidden(true, forAccountKey: key)
        #expect(try await store.accounts().map(\.simplefinId) == [key])
        #expect(try await store.netWorthHistory().isEmpty)
        try await store.setAccountHidden(false, forAccountKey: key)
        #expect(try await store.netWorthHistory().map(\.value) == [500])
    }

    @MainActor
    @Test func hiddenTransactionsStaySavedThroughReloadAndSync() async throws {
        let dataStore = try makeStore()
        var initial = set("Checking", 500)
        initial.accounts[0].transactions = [SFTransaction(
            id: "before-hide", posted: t0, amount: -10, description: "Earlier purchase", transactedAt: nil, pending: false
        )]
        _ = try await dataStore.apply(initial, syncedAt: t0, fetchStart: t0 - 90 * day)
        try await dataStore.setAccountHidden(true, forAccountKey: key)
        let store = FinanceStore(repository: SwiftDataFinanceRepository(dataStore: dataStore), source: .synced)
        await store.load()
        #expect(store.transactions.isEmpty)

        var incoming = set("Checking", 480)
        incoming.accounts[0].transactions = [SFTransaction(
            id: "while-hidden", posted: t0 + day, amount: -20, description: "Later purchase", transactedAt: nil, pending: false
        )]
        _ = try await dataStore.apply(incoming, syncedAt: t0 + day, fetchStart: t0 - 90 * day)
        await store.load(force: true)
        #expect(store.transactions.isEmpty)
        #expect(try await dataStore.transactions(accountID: nil).count == 2)
        try await dataStore.setAccountHidden(false, forAccountKey: key)
        await store.load(force: true)
        #expect(Set(store.transactions.map(\.simplefinId)) == ["before-hide", "while-hidden"])
    }

    @Test func backfillSetsProviderNameAndReinfersUntypedAccountsOnly() async throws {
        let container = try AppSchema.makeContainer(inMemory: true)
        let store = FinanceDataStore(modelContainer: container)
        let context = ModelContext(container)
        let legacy = AccountRecord(
            simplefinId: "ACT-old", name: "Chase Sapphire Reserve", currencyCode: "USD", type: .other, balance: -100,
            availableBalance: nil, balanceDate: t0, connectionID: nil, lastSeenAt: t0
        )
        legacy.providerName = ""                       // a row from before account settings
        let typed = AccountRecord(
            simplefinId: "ACT-typed", name: "Freedom Card", currencyCode: "USD", type: .savings, balance: 10,
            availableBalance: nil, balanceDate: t0, connectionID: nil, lastSeenAt: t0
        )
        typed.providerName = ""
        typed.typeIsUserSet = true
        context.insert(legacy)
        context.insert(typed)
        try context.save()

        try await store.backfillProviderFields()
        let accounts = try await store.accounts()
        let old = try #require(accounts.first { $0.simplefinId == "ACT-old" })
        #expect(old.providerName == "Chase Sapphire Reserve")
        #expect(old.type == .creditCard)                    // fixed without waiting for a sync
        #expect(old.balance == -100)                        // and never re-signed
        let kept = try #require(accounts.first { $0.simplefinId == "ACT-typed" })
        #expect(kept.providerName == "Freedom Card")
        #expect(kept.type == .savings)                      // the user's choice is untouched
    }
}

@Suite("Plaid account overrides")
struct PlaidAccountOverridesTests {
    @Test func overridesSurviveAPlaidResyncAndSignUsesTheUsersType() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        for _ in 0..<2 {
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page1")
            try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        }
        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        let key = PlaidTestData.checkingKey
        var account = try #require(try await rig.dataStore.accounts().first { $0.simplefinId == key })
        #expect(account.type == .checking)                  // Plaid subtype "checking"
        #expect(account.balance == 110)

        try await rig.dataStore.setAccountName("Spending", forAccountKey: key)
        try await rig.dataStore.setAccountType(.creditCard, forAccountKey: key)
        try await rig.dataStore.setAccountHidden(true, forAccountKey: key)
        #expect(try await rig.dataStore.accounts().first { $0.simplefinId == key }?.balance == -110)

        try await rig.service.syncItem(item, trigger: .launch, now: rig.clock.now)
        account = try #require(try await rig.dataStore.accounts().first { $0.simplefinId == key })
        #expect(account.name == "Spending")
        #expect(account.providerName == "Plaid Checking")
        #expect(account.type == .creditCard)
        #expect(account.isHidden)
        #expect(account.balance == -110)                    // Plaid sent +110 "current"; the user's type signs it
    }

    @Test func plaidSubtypesMapToCheckingAndSavings() {
        #expect(PlaidAccountMapping.type(plaidType: "depository", subtype: "checking") == .checking)
        #expect(PlaidAccountMapping.type(plaidType: "depository", subtype: "savings") == .savings)
        #expect(PlaidAccountMapping.type(plaidType: "depository", subtype: "money market") == .savings)
        #expect(PlaidAccountMapping.type(plaidType: "depository", subtype: "prepaid") == .depository)
        #expect(PlaidAccountMapping.type(plaidType: "credit", subtype: "credit card") == .creditCard)
    }
}
