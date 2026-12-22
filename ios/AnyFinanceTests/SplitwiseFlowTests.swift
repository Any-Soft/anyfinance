import Foundation
import Security
import Testing
@testable import AnyFinance

private let enUS = Locale(identifier: "en_US")

// MARK: - Keychain (fake and attribute pinning)

@Suite("Splitwise Keychain store configuration")
struct SplitwiseKeychainConfigurationTests {
    // The real Keychain isn't exercised: unsigned simulator builds (CODE_SIGNING_ALLOWED=NO) have no Keychain
    // entitlement. These pin the security attributes, like CredentialStoreTests does for SimpleFIN.

    @Test func itemIsAfterFirstUnlockThisDeviceOnly() {
        let attributes = KeychainSplitwiseStore.addAttributes(account: KeychainSplitwiseStore.keyAccount, value: Data("x".utf8))
        #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        #expect(KeychainSplitwiseStore.accessibility == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func itemIsNeverSynchronizedToICloud() {
        for account in [KeychainSplitwiseStore.keyAccount, KeychainSplitwiseStore.profileAccount] {
            let add = KeychainSplitwiseStore.addAttributes(account: account, value: Data("x".utf8))
            #expect(add[kSecAttrSynchronizable as String] as? Bool == false)
            let identity = KeychainSplitwiseStore.identityQuery(account: account)
            #expect(identity[kSecAttrSynchronizable as String] as? Bool == false)
        }
    }

    @Test func itemIsAGenericPasswordWithFixedNonSecretIdentifiers() {
        let attributes = KeychainSplitwiseStore.addAttributes(account: KeychainSplitwiseStore.keyAccount, value: Data("x".utf8))
        #expect(attributes[kSecClass as String] as? String == kSecClassGenericPassword as String)
        #expect(attributes[kSecAttrService as String] as? String == "com.anysoft.anyfinance.splitwise")
        #expect(attributes[kSecAttrAccount as String] as? String == "api-key")
        #expect(attributes[kSecValueData as String] as? Data == Data("x".utf8))
        #expect(KeychainSplitwiseStore.keyAccount != KeychainSplitwiseStore.profileAccount)
    }

    @Test func nothingElseSneaksIntoTheAttributes() {
        let attributes = KeychainSplitwiseStore.addAttributes(account: KeychainSplitwiseStore.keyAccount, value: Data("x".utf8))
        let expected: Set<String> = [
            kSecClass as String, kSecAttrService as String, kSecAttrAccount as String,
            kSecAttrSynchronizable as String, kSecValueData as String, kSecAttrAccessible as String,
        ]
        #expect(Set(attributes.keys) == expected)
    }
}

@Suite("Splitwise secret store (fake)")
struct SplitwiseSecretStoreFakeTests {
    @Test func saveLoadReplaceDelete() throws {
        let store = InMemorySplitwiseStore()
        #expect(!store.hasKey())
        #expect(try store.loadKey() == nil)

        let first = try #require(SplitwiseAPIKey("first-key"))
        try store.saveKey(first)
        try store.saveProfile(SplitwiseProfile(id: 1, displayName: "A B"))
        #expect(store.hasKey())
        #expect(try store.loadKey() == first)
        #expect(try store.loadProfile()?.displayName == "A B")

        try store.saveKey(try #require(SplitwiseAPIKey("second-key")))
        #expect(try store.loadKey()?.reveal() == "second-key")

        try store.deleteKey()
        try store.deleteProfile()
        #expect(!store.hasKey())
        #expect(try store.loadProfile() == nil)
        // Deleting again is not an error.
        try store.deleteKey()
        try store.deleteProfile()
    }
}

// MARK: - Controller: connect, disconnect, errors

@MainActor
@Suite("Splitwise controller")
struct SplitwiseControllerTests {
    @Test func connectVerifiesTheKeyThenSavesItAndShowsTheName() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_current_user", fixture: "splitwise_current_user")
        let controller = try rig.controller()
        #expect(!controller.isConnected)
        #expect(controller.statusText == "Not connected")

        let ok = await controller.connect(key: "  \(SplitwiseTestData.key)\n")
        #expect(ok)
        #expect(controller.isConnected)
        #expect(controller.statusText == "Connected as Test Person")
        #expect(try rig.secrets.loadKey()?.reveal() == SplitwiseTestData.key)
        #expect(try rig.secrets.loadProfile() == SplitwiseProfile(id: 111, displayName: "Test Person"))
        #expect(controller.message == nil)
        #expect(rig.server.paths == ["get_current_user"])
    }

    @Test func aRefusedKeyIsNotSavedAndDoesNotCrash() async throws {
        let rig = SplitwiseRig()
        try rig.server.enqueue("get_current_user", status: 401, fixture: "splitwise_error_401")
        let controller = try rig.controller()
        let ok = await controller.connect(key: "WRONG-KEY-999")
        #expect(!ok)
        #expect(!controller.isConnected)
        #expect(!rig.secrets.hasKey())
        #expect(controller.message == SplitwiseError.unauthorized.errorDescription)
        #expect(controller.message?.contains("WRONG-KEY-999") == false)
        #expect(!controller.isBusy)
    }

    @Test func aRefusedReplacementKeepsTheWorkingOne() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_current_user", status: 401, fixture: "splitwise_error_401")
        #expect(await controller.connect(key: "WRONG-KEY-999") == false)
        #expect(try rig.secrets.loadKey()?.reveal() == SplitwiseTestData.key)
        #expect(controller.isConnected)
    }

    @Test func blankKeyMakesNoRequest() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller()
        #expect(await controller.connect(key: "   ") == false)
        #expect(rig.server.requests.isEmpty)
        #expect(controller.message != nil)
    }

    @Test func offlineConnectSaysSoAndSavesNothing() async throws {
        let rig = SplitwiseRig()
        rig.server.failure = URLError(.notConnectedToInternet)
        let controller = try rig.controller()
        #expect(await controller.connect(key: SplitwiseTestData.key) == false)
        #expect(controller.message == SplitwiseError.network.errorDescription)
        #expect(!rig.secrets.hasKey())
    }

    @Test func aKeychainFailureLeavesItDisconnected() async throws {
        let rig = SplitwiseRig()
        rig.secrets.failsKeyWrites = true
        try rig.server.enqueue("get_current_user", fixture: "splitwise_current_user")
        let controller = try rig.controller()
        #expect(await controller.connect(key: SplitwiseTestData.key) == false)
        #expect(!controller.isConnected)
        #expect(controller.message == SplitwiseError.storageFailed.errorDescription)
    }

    @Test func aSavedKeyReconnectsOnLaunchWithoutTheNetwork() throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        #expect(controller.isConnected)
        #expect(controller.statusText == "Connected as Test Person")
        #expect(rig.server.requests.isEmpty)
    }

    @Test func disconnectDeletesTheKeyAndLaterCallsExplain() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        controller.disconnect()
        #expect(!controller.isConnected)
        #expect(!rig.secrets.hasKey())
        #expect(try rig.secrets.loadProfile() == nil)
        await #expect(throws: SplitwiseError.notConnected) { _ = try await controller.loadPickerData() }
        await #expect(throws: SplitwiseError.notConnected) { _ = try await controller.deleteExpense(id: 1) }
        #expect(rig.server.requests.isEmpty)
    }

    @Test func a401LaterMarksTheKeyRejectedButKeepsIt() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("delete_expense/5", status: 401, fixture: "splitwise_error_401")
        await #expect(throws: SplitwiseError.unauthorized) { _ = try await controller.deleteExpense(id: 5) }
        #expect(controller.keyRejected)
        #expect(rig.secrets.hasKey())
        #expect(controller.isConnected)
    }

    @Test func pickerDataLoadsGroupsFriendsAndCategoriesInOrder() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        try rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        try rig.server.enqueue("get_categories", fixture: "splitwise_categories")
        let data = try await controller.loadPickerData()
        #expect(rig.server.paths == ["get_groups", "get_friends", "get_categories"])
        #expect(data.groups.map(\.id) == [501, 502])
        #expect(data.friends.count == 3)
        #expect(data.me.id == 111)
    }

    @Test func categoriesFailingDoesNotBlockTheSheet() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        try rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        rig.server.enqueue("get_categories", status: 500, body: "")
        let data = try await controller.loadPickerData()
        #expect(data.categories.isEmpty)
        #expect(data.groups.count == 2)
    }
}

// MARK: - The sheet's form model

@MainActor
@Suite("Add to Splitwise form")
struct SplitwiseSheetModelTests {
    final class Created: @unchecked Sendable { var links: [SplitwiseLink] = [] }

    private func make(
        amount: String = "-68.30", rig: SplitwiseRig = SplitwiseRig(), created: Created = Created()
    ) async throws -> (SplitwiseSheetModel, SplitwiseRig, Created) {
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        try rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        try rig.server.enqueue("get_categories", fixture: "splitwise_categories")
        let model = SplitwiseSheetModel(
            transactionID: "tx-1", merchant: "Din Tai Fung", amount: Decimal(string: amount) ?? 0, currencyCode: "USD",
            date: Date(timeIntervalSince1970: 1_800_000_000), controller: controller,
            onCreated: { created.links.append($0) }, now: { TestData.t0 }, locale: enUS, calendar: splitwiseCalendar("UTC")
        )
        await model.load()
        return (model, rig, created)
    }

    @Test func isPrefilledFromTheTransaction() async throws {
        let (model, _, _) = try await make()
        #expect(model.costText == "68.30")
        #expect(model.descriptionText == "Din Tai Fung")
        #expect(model.currencyCode == "USD")
        #expect(model.date == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(model.payerIsMe)
        #expect(model.method == .equal)
        // "Other" under "General", looked up by name.
        #expect(model.categoryID == 19)
        #expect(model.categoryName == "Other")
    }

    @Test func aCreditAmountIsStillAPositiveCost() async throws {
        let (model, _, _) = try await make(amount: "12.5")
        #expect(model.costText == "12.50")
    }

    @Test func needsSomeoneToSplitWith() async throws {
        let (model, _, _) = try await make()
        #expect(!model.canSubmit)
        #expect(model.validationMessage == "Pick a group or at least one friend to split with.")
        model.setAudience(.group)
        #expect(!model.canSubmit)
    }

    @Test func friendsMakeANonGroupByShareExpenseAndRecordTheLink() async throws {
        let (model, rig, created) = try await make()
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        model.toggleFriend(SplitwiseTestData.alexID)
        #expect(model.canSubmit)
        #expect(model.validationMessage == nil)
        #expect(model.shareRows.map(\.owedText) == ["$34.15", "$34.15"])

        #expect(await model.submit())
        let body = try SplitwiseRig.json(try #require(rig.server.requests("create_expense").first))
        #expect(body["group_id"] as? Int == 0)
        #expect(body["split_equally"] == nil)
        #expect(body["cost"] as? String == "68.30")
        #expect(body["users__0__user_id"] as? Int == 111)
        #expect(body["users__0__paid_share"] as? String == "68.30")
        #expect(body["users__0__owed_share"] as? String == "34.15")
        #expect(body["users__1__user_id"] as? Int == 222)
        #expect(body["category_id"] as? Int == 19)

        let link = try #require(created.links.first)
        #expect(link.expenseID == 987_654)
        #expect(link.transactionID == "tx-1")
        #expect(link.groupID == nil)
        #expect(link.friendIDs == [222])
        #expect(link.myOwedCents == 3415)
        #expect(link.currencyCode == "USD")
        // Done: it can't be submitted twice.
        #expect(!model.canSubmit)
        #expect(await model.submit() == false)
        #expect(rig.server.requests("create_expense").count == 1)
    }

    @Test func aGroupWithMeAsPayerUsesTheEqualGroupShape() async throws {
        let (model, rig, created) = try await make()
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        model.setAudience(.group)
        model.selectGroup(SplitwiseTestData.apartmentID)
        #expect(model.participantIDs.sorted() == [111, 222, 333])
        #expect(model.usesEqualGroupShape)
        #expect(await model.submit())
        let body = try SplitwiseRig.json(try #require(rig.server.requests("create_expense").first))
        #expect(body["split_equally"] as? Bool == true)
        #expect(body["group_id"] as? Int == 501)
        #expect(!body.keys.contains { $0.hasPrefix("users__") })
        #expect(created.links.first?.groupID == 501)
        #expect(created.links.first?.friendIDs == [])
    }

    @Test func aDifferentPayerSwitchesAGroupToShares() async throws {
        let (model, rig, _) = try await make()
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        model.setAudience(.group)
        model.selectGroup(SplitwiseTestData.apartmentID)
        model.setPayer(SplitwiseTestData.alexID)
        #expect(!model.usesEqualGroupShape)
        #expect(await model.submit())
        let body = try SplitwiseRig.json(try #require(rig.server.requests("create_expense").first))
        #expect(body["split_equally"] == nil)
        #expect(body["group_id"] as? Int == 501)
        // 68.30 / 3 = 22.76 r 2: the payer (Alex, 222) then the lowest other id (me, 111) take the extra cents.
        var paid: [Int: String] = [:]
        var owed: [Int: String] = [:]
        for index in 0..<3 {
            let id = try #require(body["users__\(index)__user_id"] as? Int)
            paid[id] = body["users__\(index)__paid_share"] as? String
            owed[id] = body["users__\(index)__owed_share"] as? String
        }
        #expect(paid == [111: "0.00", 222: "68.30", 333: "0.00"])
        #expect(owed == [111: "22.77", 222: "22.77", 333: "22.76"])
    }

    @Test func aGroupIsNeverTheNonGroupBucket() async throws {
        let (model, _, _) = try await make()
        #expect(!model.groups.contains { $0.id == 0 })
        #expect(model.visibleGroups.map(\.name) == ["Apartment", "Trip"])
    }

    @Test func searchFiltersGroupsAndFriends() async throws {
        let (model, _, _) = try await make()
        model.query = "sam"
        #expect(model.visibleFriends.map(\.displayName) == ["Sam Lee"])
        model.query = "trip"
        #expect(model.visibleGroups.map(\.name) == ["Trip"])
    }

    @Test func exactAmountsMustAddUpToTheCent() async throws {
        let (model, rig, _) = try await make(amount: "-25")
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        model.toggleFriend(SplitwiseTestData.alexID)
        model.setMethod(.exact)
        // Starts from the equal split: 12.50 / 12.50.
        #expect(model.exactAmount(for: 111) == "12.50")
        model.setExactAmount("10", for: 111)
        model.setExactAmount("14", for: 222)
        #expect(!model.canSubmit)
        #expect(model.validationMessage == "Amounts are $1.00 short of the total.")
        #expect(await model.submit() == false)
        #expect(rig.server.requests("create_expense").isEmpty)

        model.setExactAmount("15", for: 222)
        #expect(model.canSubmit)
        #expect(await model.submit())
        let body = try SplitwiseRig.json(try #require(rig.server.requests("create_expense").first))
        #expect(body["users__0__owed_share"] as? String == "10.00")
        #expect(body["users__1__owed_share"] as? String == "15.00")
        #expect(body["users__0__paid_share"] as? String == "25.00")
        #expect(body["users__1__paid_share"] as? String == "0.00")
    }

    @Test func percentagesConvertToAmountsThatSumToTheCost() async throws {
        let (model, rig, _) = try await make(amount: "-10")
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        model.toggleFriend(SplitwiseTestData.alexID)
        model.toggleFriend(SplitwiseTestData.samID)
        model.setMethod(.percent)
        model.setPercent("33.33", for: 111)
        model.setPercent("33.33", for: 222)
        model.setPercent("33.33", for: 333)
        #expect(model.validationMessage == "Percentages add up to 99.99%, not 100%.")
        model.setPercent("33.34", for: 333)
        #expect(model.validationMessage == nil)
        #expect(model.shareRows.compactMap(\.owedText) == ["$3.34", "$3.33", "$3.33"])
        #expect(await model.submit())
        let body = try SplitwiseRig.json(try #require(rig.server.requests("create_expense").first))
        var owedTotal = 0
        for index in 0..<3 { owedTotal += SplitwiseMoney.parseHundredths(body["users__\(index)__owed_share"] as? String ?? "") ?? -1 }
        #expect(owedTotal == 1000)
    }

    @Test func aBlankDescriptionBlocksSubmit() async throws {
        let (model, _, _) = try await make()
        model.toggleFriend(SplitwiseTestData.alexID)
        model.descriptionText = "   "
        #expect(!model.canSubmit)
        #expect(model.validationMessage == "Enter a description.")
    }

    @Test func aNoteIsSentAsDetailsAndOptional() async throws {
        let (model, _, _) = try await make()
        model.toggleFriend(SplitwiseTestData.alexID)
        #expect(model.makeRequest()?.details == nil)
        model.note = "  birthday  "
        #expect(model.makeRequest()?.details == "birthday")
    }

    @Test func aCreateErrorKeepsTheSheetOpenAndRecordsNothing() async throws {
        let (model, rig, created) = try await make()
        try rig.server.enqueue("create_expense", status: 200, fixture: "splitwise_create_errors")
        model.toggleFriend(SplitwiseTestData.alexID)
        #expect(await model.submit() == false)
        #expect(model.errorMessage?.contains("different than the total cost") == true)
        #expect(created.links.isEmpty)
        // Still usable: fix and retry.
        try rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        #expect(model.canSubmit)
        #expect(await model.submit())
        #expect(created.links.count == 1)
    }

    @Test func loadFailureIsAMessageNotACrash() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        rig.server.enqueue("get_groups", status: 401, body: "{\"error\":\"nope\"}")
        let model = SplitwiseSheetModel(
            transactionID: "tx-1", merchant: "X", amount: -5, currencyCode: "USD", date: .now,
            controller: controller, onCreated: { _ in }
        )
        await model.load()
        #expect(model.loadState == .failed(SplitwiseError.unauthorized.errorDescription ?? ""))
        #expect(!model.canSubmit)
    }
}

// MARK: - Duplicates, the marker, remove

@MainActor
@Suite("Splitwise links on transactions")
struct SplitwiseLinkFlowTests {
    private struct LinkEnv {
        let store: FinanceStore
        let viewModel: TransactionsViewModel
        let controller: SplitwiseController
        let rig: SplitwiseRig
        let linked: TransactionID
        let unlinked: TransactionID
    }

    private func make(connected: Bool = true) throws -> LinkEnv {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: connected)
        let snapshot = MockData.snapshot()
        let store = FinanceStore(snapshot: snapshot)
        let linked = try #require(snapshot.splitwiseLinks.first { !$0.isManual }?.transactionID)
        let marked = Set(snapshot.splitwiseLinks.map(\.transactionID))
        let unlinked = try #require(snapshot.transactions.first { !marked.contains($0.id) && $0.kind == .regular }?.id)
        let viewModel = TransactionsViewModel(store: store, appState: AppState(), splitwise: controller, locale: enUS)
        return LinkEnv(store: store, viewModel: viewModel, controller: controller, rig: rig, linked: linked, unlinked: unlinked)
    }

    @Test func demoDataHasOneReviewedDinnerAlreadyInSplitwise() throws {
        let snapshot = MockData.snapshot()
        // Din Tai Fung (through the API) plus one marked by hand.
        #expect(snapshot.splitwiseLinks.count == 2)
        #expect(snapshot.splitwiseLinks.filter(\.isManual).count == 1)
        let link = try #require(snapshot.splitwiseLinks.first { !$0.isManual })
        let transaction = try #require(snapshot.transactions.first { $0.id == link.transactionID })
        #expect(transaction.merchant == "Din Tai Fung")
        #expect(link.expenseID == SplitwiseTestData.demoExpenseID)
    }

    @Test func aLinkedRowShowsTheMarkerAndOthersDoNot() throws {
        let f = try make()
        let rows = f.viewModel.sections.flatMap(\.rows)
        #expect(rows.first { $0.id == f.linked }?.isInSplitwise == true)
        #expect(rows.first { $0.id == f.unlinked }?.isInSplitwise == false)
        // The API-linked dinner and the by-hand demo lunch.
        #expect(rows.filter(\.isInSplitwise).count == 2)
    }

    @Test func detailSaysInSplitwiseWithYourShare() throws {
        let f = try make()
        let detail = try #require(f.viewModel.detail(for: f.linked))
        #expect(detail.splitwise.isLinked)
        #expect(detail.splitwise.summary == "In Splitwise \u{00B7} your share $34.15")
        #expect(detail.splitwise.expenseURL?.absoluteString == "https://secure.splitwise.com/expenses/4200001")
        #expect(detail.splitwise.canAddAgain)
        #expect(detail.splitwise.canRemove)
        #expect(!detail.splitwise.canAdd)
        #expect(detail.splitwise.note == nil)
    }

    @Test func anUnlinkedDetailCanAddWhenConnectedAndExplainsWhenNot() throws {
        let connected = try make()
        let detail = try #require(connected.viewModel.detail(for: connected.unlinked))
        #expect(detail.splitwise.canAdd)
        #expect(detail.splitwise.summary == nil)

        let disconnected = try make(connected: false)
        let other = try #require(disconnected.viewModel.detail(for: disconnected.unlinked))
        // Not connected is manual mode (copy & open): Add works, and there is nothing to apologise for.
        #expect(other.splitwise.canAdd)
        #expect(other.splitwise.note == nil)
    }

    @Test func aLinkedTransactionRefusesASilentSecondAdd() throws {
        let f = try make()
        #expect(f.viewModel.beginSplitwiseAdd(f.linked) == nil)
        #expect(f.viewModel.splitwiseMessage?.contains("already in Splitwise") == true)
        #expect(f.rig.server.requests.isEmpty)
    }

    @Test func addAgainIsTheExplicitPath() throws {
        let f = try make()
        #expect(f.viewModel.beginSplitwiseAdd(f.linked, confirmedAddAgain: true) != nil)
        #expect(f.viewModel.beginSplitwiseAdd(f.unlinked) != nil)
    }

    @Test func addAgainReplacesTheStoredLinkWithTheNewExpense() async throws {
        let f = try make()
        try f.rig.server.enqueue("get_groups", fixture: "splitwise_groups")
        try f.rig.server.enqueue("get_friends", fixture: "splitwise_friends")
        try f.rig.server.enqueue("get_categories", fixture: "splitwise_categories")
        try f.rig.server.enqueue("create_expense", fixture: "splitwise_create_ok")
        let sheet = try #require(f.viewModel.beginSplitwiseAdd(f.linked, confirmedAddAgain: true))
        await sheet.load()
        sheet.toggleFriend(SplitwiseTestData.alexID)
        #expect(await sheet.submit())
        // One link per transaction: the latest. The old expense stays in Splitwise unless the user removed it.
        #expect(f.store.splitwiseLink(for: f.linked)?.expenseID == 987_654)
        #expect(f.store.splitwiseLinks.count == 2)
    }

    @Test func disconnectedRefusesToAddOrRemoveButKeepsTheLink() async throws {
        let f = try make(connected: false)
        #expect(f.viewModel.beginSplitwiseAdd(f.unlinked) == nil)
        #expect(f.viewModel.splitwiseMessage == SplitwiseError.notConnected.errorDescription)
        f.viewModel.splitwiseMessage = nil

        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.viewModel.splitwiseMessage == SplitwiseError.notConnected.errorDescription)
        #expect(f.store.splitwiseLink(for: f.linked) != nil)
        let detail = try #require(f.viewModel.detail(for: f.linked))
        #expect(detail.splitwise.isLinked)
        #expect(!detail.splitwise.canRemove)
        #expect(!detail.splitwise.canAddAgain)
        #expect(detail.splitwise.note?.contains("disconnected") == true)
        #expect(f.rig.server.requests.isEmpty)
    }

    @Test func disconnectingKeepsTheMarker() throws {
        let f = try make()
        f.controller.disconnect()
        let rows = f.viewModel.sections.flatMap(\.rows)
        #expect(rows.first { $0.id == f.linked }?.isInSplitwise == true)
    }

    @Test func removeDeletesThenClearsTheLocalLink() async throws {
        let f = try make()
        try f.rig.server.enqueue("delete_expense/\(SplitwiseTestData.demoExpenseID)", fixture: "splitwise_delete_ok")
        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.rig.server.paths == ["delete_expense/\(SplitwiseTestData.demoExpenseID)"])
        #expect(f.rig.server.requests.first?.httpMethod == "POST")
        #expect(f.store.splitwiseLink(for: f.linked) == nil)
        #expect(f.viewModel.splitwiseMessage == nil)
        let row = f.viewModel.sections.flatMap(\.rows).first { $0.id == f.linked }
        #expect(row?.isInSplitwise == false)
    }

    @Test func removeStillClearsWhenSplitwiseSaysItIsAlreadyGone() async throws {
        let f = try make()
        try f.rig.server.enqueue("delete_expense/\(SplitwiseTestData.demoExpenseID)", fixture: "splitwise_delete_gone")
        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.store.splitwiseLink(for: f.linked) == nil)
        #expect(f.viewModel.splitwiseMessage == nil)
    }

    @Test func aFailedRemoveKeepsTheLinkAndExplains() async throws {
        let f = try make()
        try f.rig.server.enqueue("delete_expense/\(SplitwiseTestData.demoExpenseID)", fixture: "splitwise_delete_failed")
        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.store.splitwiseLink(for: f.linked) != nil)
        #expect(f.viewModel.splitwiseMessage?.contains("You can't delete this expense") == true)
    }

    @Test func offlineRemoveKeepsTheLinkAndExplains() async throws {
        let f = try make()
        f.rig.server.failure = URLError(.notConnectedToInternet)
        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.store.splitwiseLink(for: f.linked) != nil)
        #expect(f.viewModel.splitwiseMessage == SplitwiseError.network.errorDescription)
        #expect(!f.viewModel.isRemovingFromSplitwise)
    }

    @Test func rateLimitedRemoveSaysTryAgainAndKeepsTheLink() async throws {
        let f = try make()
        f.rig.server.enqueue("delete_expense/\(SplitwiseTestData.demoExpenseID)", status: 429, body: "{}", headers: ["Retry-After": "4"])
        await f.viewModel.removeFromSplitwise(f.linked)
        #expect(f.store.splitwiseLink(for: f.linked) != nil)
        #expect(f.viewModel.splitwiseMessage?.contains("Try again in about 4 seconds") == true)
        // POSTs are not retried.
        #expect(f.rig.server.requests.count == 1)
    }
}

// MARK: - Persistence

@Suite("Splitwise link persistence")
struct SplitwisePersistenceTests {
    private func store() throws -> FinanceDataStore {
        FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
    }

    private func link(_ key: String, expense: Int = 10, owed: Int = 500, group: Int? = nil) -> SplitwiseLink {
        SplitwiseLink(
            transactionID: TransactionID(key), expenseID: expense, groupID: group, friendIDs: [2, 3],
            myOwedCents: owed, currencyCode: "USD", createdAt: TestData.t0
        )
    }

    @Test func schemaRegistersTheLinkRecord() {
        #expect(AppSchema.models.contains { ObjectIdentifier($0) == ObjectIdentifier(SplitwiseLinkRecord.self) })
    }

    @Test func saveReadReplaceDelete() async throws {
        let store = try store()
        try await store.saveSplitwiseLink(link("a", expense: 10))
        #expect(try await store.splitwiseLinks() == [link("a", expense: 10)])
        #expect(try await store.splitwiseLink(forTransactionKey: "a")?.friendIDs == [2, 3])

        // "Add again" replaces: one link per transaction.
        try await store.saveSplitwiseLink(link("a", expense: 11, owed: 700, group: 501))
        let all = try await store.splitwiseLinks()
        #expect(all.count == 1)
        #expect(all.first?.expenseID == 11)
        #expect(all.first?.groupID == 501)
        #expect(all.first?.myOwedCents == 700)

        try await store.deleteSplitwiseLink(forTransactionKey: "a")
        #expect(try await store.splitwiseLinks().isEmpty)
        // Idempotent.
        try await store.deleteSplitwiseLink(forTransactionKey: "a")
    }

    @Test func aFriendsOnlyLinkHasNoGroup() async throws {
        let store = try store()
        try await store.saveSplitwiseLink(link("a"))
        #expect(try await store.splitwiseLink(forTransactionKey: "a")?.groupID == nil)
    }

    @Test func aPendingToPostedMoveKeepsTheLink() async throws {
        let store = try store()
        try await store.saveSplitwiseLink(link("pending", expense: 77))
        try await store.moveSplitwiseLink(fromKey: "pending", toKey: "posted")
        #expect(try await store.splitwiseLink(forTransactionKey: "pending") == nil)
        #expect(try await store.splitwiseLink(forTransactionKey: "posted")?.expenseID == 77)
    }

    @Test func repositoryRoundTripsThroughTheStore() async throws {
        let repository = SwiftDataFinanceRepository(dataStore: try store())
        try await repository.saveSplitwiseLink(link("a"))
        #expect(try await repository.splitwiseLinks().count == 1)
        try await repository.deleteSplitwiseLink(for: "a")
        #expect(try await repository.splitwiseLinks().isEmpty)
    }
}

// MARK: - Demo

@MainActor
@Suite("Splitwise demo mode")
struct SplitwiseDemoTests {
    @Test func demoIsConnectedAsAFictionalUserWithNoNetwork() async throws {
        let environment = AppEnvironment.demo()
        #expect(environment.splitwise.isConnected)
        #expect(environment.splitwise.statusText == "Connected as Demo User")
        let data = try await environment.splitwise.loadPickerData()
        #expect(data.groups.map(\.name) == ["Apartment", "Weekend trip"])
        #expect(data.friends.count == 3)
        #expect(!data.groups.contains { $0.id == 0 })
    }

    @Test func demoCanCreateAndRemoveWithoutTheNetwork() async throws {
        let environment = AppEnvironment.demo()
        let request = SplitwiseCreateExpenseRequest(
            costCents: 6830, description: "Dinner", details: nil, date: .now, currencyCode: "USD", categoryID: nil,
            shape: .byShares(groupID: 0, shares: [
                SplitwiseShare(userID: 1, paidCents: 6830, owedCents: 3415), SplitwiseShare(userID: 2, paidCents: 0, owedCents: 3415),
            ])
        )
        let created = try await environment.splitwise.createExpense(request)
        #expect(created.owedCents(for: 1) == 3415)
        #expect(try await environment.splitwise.deleteExpense(id: created.id) == .deleted)
    }

    @Test func previewIsDisconnectedButHasAFakeClient() async throws {
        let environment = AppEnvironment.preview()
        #expect(!environment.splitwise.isConnected)
        #expect(await environment.splitwise.connect(key: "any-preview-key"))
        #expect(environment.splitwise.statusText == "Connected as Demo User")
    }
}
