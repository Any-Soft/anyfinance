import Foundation
import Testing
@testable import AnyFinance

@Suite("Plaid Trial counter and link gating")
struct PlaidTrialTests {
    @Test func gateRules() {
        var ledger = PlaidTrialLedger()
        #expect(PlaidLinkGate.evaluate(environment: .sandbox, ledger: ledger) == .allowed)
        #expect(PlaidLinkGate.evaluate(environment: .production, ledger: ledger) == .confirm(used: 0, isLastSlot: false))
        for i in 1...19 { ledger.recordProductionItem("item-\(i)") }
        // The 20th (last) slot still asks, and says so.
        let last = PlaidLinkGate.evaluate(environment: .production, ledger: ledger)
        #expect(last == .confirm(used: 19, isLastSlot: true))
        #expect(PlaidLinkGate.confirmationMessage(used: 19, isLastSlot: true).contains("last slot"))
        #expect(PlaidLinkGate.confirmationMessage(used: 2, isLastSlot: false).contains("will NOT free the slot"))
        ledger.recordProductionItem("item-20")
        #expect(PlaidLinkGate.evaluate(environment: .production, ledger: ledger) == .blocked(used: 20))
        // Sandbox is never blocked, even with the Trial full.
        #expect(PlaidLinkGate.evaluate(environment: .sandbox, ledger: ledger) == .allowed)
        // Recording the same Item twice doesn't double count.
        ledger.recordProductionItem("item-20")
        #expect(ledger.used == 20)
    }

    @Test func sandboxExchangeDoesNotIncrement() async throws {
        let rig = try PlaidRig()
        try await rig.linkItem(environment: .sandbox)
        #expect(await rig.service.trialLedger().used == 0)
    }

    @Test func productionIncrementsOnlyAfterASuccessfulExchange() async throws {
        let rig = try PlaidRig(environment: .production)
        // A failed exchange uses no slot and stores no token.
        try rig.server.enqueue("/item/public_token/exchange", status: 400, "plaid_error_login_required")
        let success = PlaidLinkSuccess(publicToken: PlaidSecret("FAKE-PUBLIC-TOKEN-1"), institutionID: nil, institutionName: nil)
        await #expect(throws: PlaidError.self) {
            _ = try await rig.service.completeLink(success, environment: .production)
        }
        #expect(await rig.service.trialLedger().used == 0)
        #expect(rig.secrets.storedItemIDs.isEmpty)

        try await rig.linkItem(environment: .production)
        #expect(await rig.service.trialLedger().used == 1)
        // The ledger lives in its own store (Keychain in production), separate from preferences.
        #expect(try rig.secrets.load().productionItemIDs == [PlaidTestData.itemID])
    }

    @Test func linkingIsBlockedAtTwentyWithoutTouchingTheNetwork() async throws {
        let rig = try PlaidRig(environment: .production)
        await rig.service.seedLedger(productionItemIDs: (1...20).map { "item-\($0)" })
        await #expect(throws: PlaidError.trialLimitReached) {
            _ = try await rig.service.createLinkToken(environment: .production)
        }
        #expect(rig.http.requests.isEmpty)
        // Sandbox still works.
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        _ = try await rig.service.createLinkToken(environment: .sandbox)
    }

    @Test func removingAnItemDeletesTheTokenButNeverFreesASlot() async throws {
        let rig = try PlaidRig(environment: .production)
        let item = try await rig.linkItem(environment: .production)
        #expect(await rig.service.trialLedger().used == 1)

        try rig.server.enqueue("/item/remove", "plaid_ok")
        try await rig.service.disconnect(itemID: item.itemID)

        #expect(rig.requests("/item/remove").count == 1)
        #expect(!rig.secrets.hasAccessToken(itemID: item.itemID))
        #expect(try await rig.dataStore.plaidItems().isEmpty)
        #expect(await rig.service.trialLedger().used == 1)          // still 1 of 20
        #expect(await rig.service.trialLedger().remaining == 19)
    }

    @Test func aFailedRemoveKeepsTheTokenSoItCanBeRetried() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try rig.server.enqueue("/item/remove", status: 500, "plaid_ok")
        await #expect(throws: PlaidError.self) { try await rig.service.disconnect(itemID: item.itemID) }
        #expect(rig.secrets.hasAccessToken(itemID: item.itemID))
        #expect(try await rig.dataStore.plaidItems().count == 1)
    }

    @Test func aTokenSaveFailureStillBurnsTheSlotAndSaysSo() async throws {
        let rig = try PlaidRig(environment: .production)
        rig.secrets.failsTokenWrites = true
        try rig.server.enqueue("/item/public_token/exchange", "plaid_exchange")
        let success = PlaidLinkSuccess(publicToken: PlaidSecret("FAKE-PUBLIC-TOKEN-1"), institutionID: nil, institutionName: nil)
        await #expect(throws: PlaidError.storageFailed) {
            _ = try await rig.service.completeLink(success, environment: .production)
        }
        #expect(await rig.service.trialLedger().used == 1)           // Plaid created the Item; the slot is gone
    }
}

@MainActor
@Suite("Plaid controller: confirm, block, reconnect")
struct PlaidControllerTests {
    private func makeController(
        _ rig: PlaidRig, outcome: PlaidLinkOutcome = .cancelled
    ) -> (PlaidController, StaticLinkPresenter) {
        let presenter = StaticLinkPresenter(outcome: outcome)
        let controller = PlaidController(
            service: rig.service, secrets: rig.secrets, settings: rig.settings, dataStore: rig.dataStore,
            presenter: presenter, clock: rig.clock.asClosure
        )
        return (controller, presenter)
    }

    @Test func productionLinkAsksForConfirmationBeforeAnythingHappens() async throws {
        let rig = try PlaidRig(environment: .production)
        let (controller, presenter) = makeController(rig)
        await controller.load()
        await controller.requestLink()

        #expect(controller.pendingConfirmation == .confirm(used: 0, isLastSlot: false))
        #expect(presenter.presentedCount == 0)
        #expect(rig.http.requests.isEmpty)

        // Confirm: now a link token is requested and Link is presented.
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        await controller.confirmLink()
        #expect(controller.pendingConfirmation == nil)
        #expect(presenter.presentedCount == 1)
        #expect(rig.requests("/link/token/create").count == 1)
        #expect(controller.trialCounterText == "0 of 20")           // cancelled in Link: no slot used
    }

    @Test func sandboxLinkSkipsConfirmationAndDoesNotCountAgainstTheTrial() async throws {
        let rig = try PlaidRig(environment: .sandbox)
        let success = PlaidLinkSuccess(publicToken: PlaidSecret("FAKE-PUBLIC-TOKEN-1"), institutionID: "ins_fake", institutionName: "Plaid Test Bank")
        let (controller, presenter) = makeController(rig, outcome: .success(success))
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        try rig.server.enqueue("/item/public_token/exchange", "plaid_exchange")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        await controller.load()
        await controller.requestLink()

        #expect(controller.pendingConfirmation == nil)
        #expect(presenter.presentedCount == 1)
        #expect(controller.items.count == 1)
        #expect(controller.trialCounterText == "0 of 20")
        #expect(try await rig.dataStore.transactions(accountID: nil).count == 2)   // first sync ran right after linking
    }

    @Test func productionLinkCountsOnlyAfterTheExchange() async throws {
        let rig = try PlaidRig(environment: .production)
        let success = PlaidLinkSuccess(publicToken: PlaidSecret("FAKE-PUBLIC-TOKEN-1"), institutionID: "ins_fake", institutionName: "Plaid Test Bank")
        let (controller, _) = makeController(rig, outcome: .success(success))
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        try rig.server.enqueue("/item/public_token/exchange", "plaid_exchange")
        await controller.load()
        await controller.requestLink()
        await controller.confirmLink()
        #expect(controller.trialCounterText == "1 of 20")
        #expect(controller.items.first?.environment == .production)
    }

    @Test func blockedAtTwentyShowsAnExplanationAndNeverStartsLink() async throws {
        let rig = try PlaidRig(environment: .production)
        await rig.service.seedLedger(productionItemIDs: (1...20).map { "item-\($0)" })
        let (controller, presenter) = makeController(rig)
        await controller.load()
        #expect(!controller.canLink)
        await controller.requestLink()
        #expect(controller.message == PlaidLinkGate.blockedMessage)
        #expect(controller.pendingConfirmation == nil)
        #expect(presenter.presentedCount == 0)
        #expect(rig.http.requests.isEmpty)
    }

    @Test func reconnectRunsLinkInUpdateModeAndKeepsTheAccessToken() async throws {
        let rig = try PlaidRig()
        let item = try await rig.linkItem()
        try await rig.dataStore.setPlaidItemError(itemID: item.itemID, code: PlaidAPIError.loginRequired)
        let success = PlaidLinkSuccess(publicToken: PlaidSecret("FAKE-PUBLIC-TOKEN-2"), institutionID: nil, institutionName: nil)
        let (controller, presenter) = makeController(rig, outcome: .success(success))
        try rig.server.enqueue("/link/token/create", "plaid_link_token")
        try rig.server.enqueue("/transactions/sync", "plaid_sync_page2")
        await controller.load()
        #expect(controller.items.first?.needsReconnect == true)
        await controller.reconnect(itemID: item.itemID)

        #expect(presenter.presentedCount == 1)
        let body = try PlaidRig.json(try #require(rig.requests("/link/token/create").first))
        #expect(body["access_token"] as? String == PlaidTestData.accessToken)
        #expect(body["products"] == nil)
        // No second exchange: the token is unchanged, the error is cleared.
        #expect(rig.requests("/item/public_token/exchange").count == 1)
        #expect(controller.items.first?.needsReconnect == false)
        #expect(try rig.secrets.loadAccessToken(itemID: item.itemID)?.reveal() == PlaidTestData.accessToken)
    }
}
