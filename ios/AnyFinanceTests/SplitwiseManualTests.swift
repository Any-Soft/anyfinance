import Foundation
import Testing
@testable import AnyFinance

// No-API mode (docs/splitwise.md, "No-API mode"): share text, mode selection, error fallback, the by-hand sheet, manual
// links. Hermetic: a fake pasteboard/opener, the fake HTTP door, in-memory SwiftData.

private let enUS = Locale(identifier: "en_US")
private let utc = splitwiseCalendar("UTC")

private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    utc.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) ?? .distantPast
}

private let nov14 = day(2026, 11, 14)

private func text(
    _ description: String = "Din Tai Fung", amount: Decimal = Decimal(string: "84.20") ?? 0, currency: String = "USD",
    date: Date = day(2026, 11, 12), note: String? = nil, locale: Locale = enUS
) -> String {
    SplitwiseShareText.format(
        description: description, amount: amount, currencyCode: currency, date: date, note: note,
        calendar: utc, locale: locale, now: nov14
    )
}

// MARK: - Pure logic

@Suite("Splitwise share text")
struct SplitwiseShareTextTests {
    @Test func basicLine() {
        #expect(text() == "Din Tai Fung, $84.20, Nov 12")
    }

    @Test func yearAppearsOnlyWhenNotTheCurrentYear() {
        #expect(text(date: day(2025, 11, 12)) == "Din Tai Fung, $84.20, Nov 12, 2025")
        #expect(text(date: day(2026, 1, 3)) == "Din Tai Fung, $84.20, Jan 3")
    }

    @Test func aNoteGoesOnASecondLine() {
        #expect(text(note: "birthday dinner") == "Din Tai Fung, $84.20, Nov 12\nbirthday dinner")
    }

    @Test func whitespaceIsTrimmedAndABlankNoteIsDropped() {
        #expect(text("  Din Tai Fung \n", note: "  \n ") == "Din Tai Fung, $84.20, Nov 12")
        #expect(text(note: "\n  split 3 ways  ") == "Din Tai Fung, $84.20, Nov 12\nsplit 3 ways")
    }

    @Test func anEmptyDescriptionFallsBackToExpense() {
        #expect(text("   ") == "Expense, $84.20, Nov 12")
        #expect(text("") == "Expense, $84.20, Nov 12")
    }

    @Test func theAmountIsAlwaysPositiveWithTwoDecimals() {
        #expect(text(amount: Decimal(string: "-84.2") ?? 0) == "Din Tai Fung, $84.20, Nov 12")
        #expect(text(amount: 12) == "Din Tai Fung, $12.00, Nov 12")
        #expect(text(amount: Decimal(string: "1234.5") ?? 0).contains("$1,234.50"))
    }

    @Test func aNonDollarCurrencyIsDeterministicForTheLocale() {
        #expect(text(currency: "EUR") == "Din Tai Fung, \u{20AC}84.20, Nov 12")
    }

    @Test func theDateUsesTheInjectedCalendarsTimeZone() {
        // 23:30 UTC on Nov 12 is already Nov 13 in Tokyo.
        let late = utc.date(from: DateComponents(year: 2026, month: 11, day: 12, hour: 23, minute: 30)) ?? .distantPast
        let tokyo = splitwiseCalendar("Asia/Tokyo")
        let out = SplitwiseShareText.format(
            description: "X", amount: 1, currencyCode: "USD", date: late, calendar: tokyo, locale: enUS, now: nov14
        )
        #expect(out == "X, $1.00, Nov 13")
    }
}

@Suite("Splitwise add mode")
struct SplitwiseAddModeTests {
    @Test func selectionCoversEveryCombination() {
        for connected in [false, true] {
            for rejected in [false, true] {
                for restricted in [false, true] {
                    let mode = SplitwiseAddMode.select(isConnected: connected, keyRejected: rejected, planRestricted: restricted)
                    if !connected {
                        #expect(mode == .manual(.noKey))
                    } else if rejected {
                        #expect(mode == .manual(.keyRejected))
                    } else if restricted {
                        #expect(mode == .manual(.planRestricted))
                    } else {
                        #expect(mode == .api)
                    }
                }
            }
        }
    }

    @Test func everyReasonHasAnExplanationAndPlanRestrictedMentionsPro() {
        let reasons: [SplitwiseAddMode.Reason] = [.noKey, .keyRejected, .planRestricted]
        for reason in reasons { #expect(!reason.explanation.isEmpty) }
        #expect(SplitwiseAddMode.Reason.planRestricted.explanation
                == "Splitwise's API needs Splitwise Pro. You can still add it by hand: copy the details and paste them into Splitwise.")
        #expect(SplitwiseAddMode.manual(.noKey).isManual)
        #expect(!SplitwiseAddMode.api.isManual)
        #expect(SplitwiseAddMode.api.reason == nil)
    }

    @Test func everyErrorMapsToTheRightFallback() {
        let table: [(SplitwiseError, SplitwiseAddMode.Reason?)] = [
            (.unauthorized, .keyRejected), (.forbidden, .planRestricted), (.notConnected, .noKey),
            (.notFound, nil), (.rateLimited(retryAfter: 5), nil), (.rejected(["bad"]), nil), (.network, nil),
            (.malformedResponse, nil), (.badStatus(503), nil), (.storageFailed, nil),
        ]
        for (error, expected) in table { #expect(SplitwiseAddMode.fallbackReason(for: error) == expected) }
    }

    @Test func openTargetIsTheAppOrTheAppStore() {
        #expect(SplitwiseAppLink.openTarget(canOpenApp: true).absoluteString == "splitwise://")
        #expect(SplitwiseAppLink.openTarget(canOpenApp: false).absoluteString == "https://apps.apple.com/us/app/splitwise/id458023433")
        #expect(SplitwiseAppLink.scheme == "splitwise")
        // Bare scheme only: no host, path or query that could pretend to prefill anything.
        #expect((SplitwiseAppLink.appURL.host ?? "").isEmpty)
        #expect(SplitwiseAppLink.appURL.path.isEmpty)
        #expect(SplitwiseAppLink.appURL.query == nil)
    }
}

// MARK: - Manual sheet model

@MainActor
private final class FakeHandoff: SplitwiseHandoff {
    var copied: [String] = []
    var opened: [URL] = []
    var appInstalled = true
    private(set) var canOpenAsked: [URL] = []
    func copy(_ text: String) { copied.append(text) }
    func canOpen(_ url: URL) -> Bool { canOpenAsked.append(url); return appInstalled }
    func open(_ url: URL) { opened.append(url) }
}

@MainActor
@Suite("Splitwise manual sheet")
struct SplitwiseManualSheetTests {
    private func make(
        _ handoff: FakeHandoff, amount: Decimal = Decimal(string: "-84.20") ?? 0, reason: SplitwiseAddMode.Reason? = nil,
        marked: @escaping @MainActor (SplitwiseLink) -> Void = { _ in }
    ) -> SplitwiseManualSheetModel {
        SplitwiseManualSheetModel(
            transactionID: "t1", merchant: "Din Tai Fung", amount: amount, currencyCode: "USD", date: day(2026, 11, 12),
            reason: reason, handoff: handoff, onMarked: marked, now: { nov14 }, locale: enUS, calendar: utc
        )
    }

    @Test func prefillsMerchantAndAbsoluteAmountAndPreviewsTheText() {
        let model = make(FakeHandoff())
        #expect(model.descriptionText == "Din Tai Fung")
        #expect(model.costText == "84.20")
        #expect(model.shareText == "Din Tai Fung, $84.20, Nov 12")
        #expect(model.canCopy)
        #expect(model.reasonText == nil)
    }

    @Test func editsChangeThePreviewLive() {
        let model = make(FakeHandoff())
        model.costText = "90"
        model.descriptionText = " Dinner "
        model.note = "with Alex"
        #expect(model.shareText == "Dinner, $90.00, Nov 12\nwith Alex")
    }

    @Test func anInvalidAmountDisablesCopy() {
        let handoff = FakeHandoff()
        let model = make(handoff)
        for bad in ["", "0", "abc", "1.234"] {
            model.costText = bad
            #expect(model.shareText == nil)
            #expect(!model.canCopy)
            #expect(model.validationMessage != nil)
            #expect(!model.copyAndOpen())
        }
        #expect(handoff.copied.isEmpty)
        #expect(handoff.opened.isEmpty)
    }

    @Test func copyAndOpenCopiesTheTextThenOpensTheApp() {
        let handoff = FakeHandoff()
        let model = make(handoff)
        #expect(model.copyAndOpen())
        #expect(handoff.copied == ["Din Tai Fung, $84.20, Nov 12"])
        #expect(handoff.opened.map(\.absoluteString) == ["splitwise://"])
        #expect(handoff.canOpenAsked == [SplitwiseAppLink.appURL])
        #expect(model.didCopy)
    }

    @Test func copyAndOpenFallsBackToTheAppStoreWhenTheAppIsMissing() {
        let handoff = FakeHandoff()
        handoff.appInstalled = false
        _ = make(handoff).copyAndOpen()
        #expect(handoff.opened == [SplitwiseAppLink.appStoreURL])
    }

    @Test func markAddedCreatesAManualLinkOnce() {
        var links: [SplitwiseLink] = []
        let model = make(FakeHandoff()) { links.append($0) }
        model.markAdded()
        model.markAdded()
        #expect(links.count == 1)
        let link = links[0]
        #expect(link.isManual)
        #expect(link.transactionID == "t1")
        #expect(link.expenseID == 0)
        #expect(link.groupID == nil)
        #expect(link.friendIDs.isEmpty)
        #expect(link.myOwedCents == 0)
        #expect(link.currencyCode == "USD")
        #expect(link.createdAt == nov14)
        #expect(link.expenseURL == nil)
    }

    @Test func aFallbackShowsItsReason() {
        #expect(make(FakeHandoff(), reason: .planRestricted).reasonText?.contains("Splitwise Pro") == true)
    }
}

// MARK: - Controller: planRestricted

@MainActor
@Suite("Splitwise controller plan restriction")
struct SplitwisePlanRestrictionTests {
    @Test func a403OnACallSetsPlanRestrictedAndSwitchesToManual() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        #expect(controller.addMode == .api)
        rig.server.enqueue("get_groups", status: 403, body: "{}")
        await #expect(throws: SplitwiseError.forbidden) { _ = try await controller.loadPickerData() }
        #expect(controller.planRestricted)
        #expect(!controller.keyRejected)
        #expect(controller.isConnected)
        #expect(controller.addMode == .manual(.planRestricted))
    }

    @Test func a403OnCreateAlsoSetsIt() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        rig.server.enqueue("create_expense", status: 403, body: "{}")
        let request = SplitwiseCreateExpenseRequest(
            costCents: 100, description: "x", details: nil, date: nov14, currencyCode: "USD", categoryID: nil,
            shape: .equalGroup(groupID: 1), calendar: utc
        )
        await #expect(throws: SplitwiseError.forbidden) { _ = try await controller.createExpense(request) }
        #expect(controller.addMode == .manual(.planRestricted))
    }

    @Test func aTransientErrorDoesNotSwitchModes() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        rig.server.enqueue("get_groups", status: 404, body: "{}")
        _ = try? await controller.loadPickerData()
        #expect(!controller.planRestricted)
        #expect(controller.addMode == .api)
    }

    @Test func a401SelectsKeyRejected() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        try rig.server.enqueue("get_groups", status: 401, fixture: "splitwise_error_401")
        _ = try? await controller.loadPickerData()
        #expect(controller.addMode == .manual(.keyRejected))
    }

    @Test func connectFailingWith403ShowsTheMessageAndIsNotConnected() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller()
        rig.server.enqueue("get_current_user", status: 403, body: "{}")
        #expect(await controller.connect(key: SplitwiseTestData.key) == false)
        #expect(controller.message == SplitwiseError.forbidden.errorDescription)
        #expect(!controller.isConnected)
        #expect(!rig.secrets.hasKey())
        #expect(controller.addMode == .manual(.noKey))
    }

    @Test func aSuccessfulConnectClearsIt() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller()
        rig.server.enqueue("get_current_user", status: 403, body: "{}")
        _ = await controller.connect(key: SplitwiseTestData.key)
        #expect(controller.planRestricted)
        try rig.server.enqueue("get_current_user", fixture: "splitwise_current_user")
        #expect(await controller.connect(key: SplitwiseTestData.key))
        #expect(!controller.planRestricted)
        #expect(controller.addMode == .api)
    }

    @Test func disconnectClearsIt() async throws {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: true)
        rig.server.enqueue("get_groups", status: 403, body: "{}")
        _ = try? await controller.loadPickerData()
        #expect(controller.planRestricted)
        controller.disconnect()
        #expect(!controller.planRestricted)
        #expect(controller.addMode == .manual(.noKey))
    }
}

// MARK: - Transactions view model: routing and manual links

@MainActor
@Suite("Splitwise manual links on transactions")
struct SplitwiseManualLinkFlowTests {
    private struct Env {
        let store: FinanceStore
        let viewModel: TransactionsViewModel
        let controller: SplitwiseController
        let rig: SplitwiseRig
        let handoff: FakeHandoff
        let apiLinked: TransactionID
        let manualLinked: TransactionID
        let unlinked: TransactionID
    }

    private func make(connected: Bool) throws -> Env {
        let rig = SplitwiseRig()
        let controller = try rig.controller(connected: connected)
        let snapshot = MockData.snapshot()
        let store = FinanceStore(snapshot: snapshot)
        let api = try #require(snapshot.splitwiseLinks.first { !$0.isManual }?.transactionID)
        let manual = try #require(snapshot.splitwiseLinks.first { $0.isManual }?.transactionID)
        let marked = Set(snapshot.splitwiseLinks.map(\.transactionID))
        let unlinked = try #require(snapshot.transactions.first { !marked.contains($0.id) && $0.kind == .regular }?.id)
        let handoff = FakeHandoff()
        let viewModel = TransactionsViewModel(
            store: store, appState: AppState(), splitwise: controller, handoff: handoff, locale: enUS
        )
        return Env(
            store: store, viewModel: viewModel, controller: controller, rig: rig, handoff: handoff,
            apiLinked: api, manualLinked: manual, unlinked: unlinked
        )
    }

    @Test func demoHasBothMarkerKinds() throws {
        let f = try make(connected: true)
        let rows = f.viewModel.sections.flatMap(\.rows)
        #expect(rows.first { $0.id == f.apiLinked }?.isInSplitwise == true)
        #expect(rows.first { $0.id == f.manualLinked }?.isInSplitwise == true)
        #expect(f.store.transaction(f.manualLinked)?.merchant == "Sweetgreen")
    }

    @Test func notConnectedAddOpensTheManualSheetWithoutANetworkCall() throws {
        let f = try make(connected: false)
        guard case .manual(let sheet)? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the manual sheet"); return
        }
        #expect(sheet.reason == .noKey)
        #expect(f.viewModel.splitwiseMessage == nil)
        #expect(f.rig.server.requests.isEmpty)
    }

    @Test func connectedAddOpensTheAPISheet() throws {
        let f = try make(connected: true)
        guard case .api? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the API sheet"); return
        }
    }

    @Test func aRestrictedPlanOpensTheManualSheetWithItsReason() async throws {
        let f = try make(connected: true)
        f.rig.server.enqueue("get_groups", status: 403, body: "{}")
        _ = try? await f.controller.loadPickerData()
        guard case .manual(let sheet)? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the manual sheet"); return
        }
        #expect(sheet.reason == .planRestricted)
        let detail = try #require(f.viewModel.detail(for: f.unlinked))
        #expect(detail.splitwise.canAdd)
        #expect(detail.splitwise.note == SplitwiseAddMode.Reason.planRestricted.explanation)
    }

    @Test func theAPISheetOffersManualAfter403AndCarriesTheDetailsOver() async throws {
        let f = try make(connected: true)
        f.rig.server.enqueue("get_groups", status: 403, body: "{}")
        guard case .api(let api)? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the API sheet"); return
        }
        api.descriptionText = "Edited name"
        api.costText = "12.34"
        api.note = "a note"
        await api.load()
        #expect(api.fallbackReason == .planRestricted)
        let manual = f.viewModel.manualSheet(carrying: api, reason: try #require(api.fallbackReason))
        #expect(manual.descriptionText == "Edited name")
        #expect(manual.costText == "12.34")
        #expect(manual.note == "a note")
        #expect(manual.date == api.date)
        #expect(manual.transactionID == api.transactionID)
        #expect(manual.reason == .planRestricted)
    }

    @Test func otherAPIFailuresDoNotOfferManual() async throws {
        let f = try make(connected: true)
        f.rig.server.enqueue("get_groups", status: 404, body: "{}")
        guard case .api(let api)? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the API sheet"); return
        }
        await api.load()
        #expect(api.fallbackReason == nil)
        if case .failed = api.loadState {} else { Issue.record("expected a failed load") }
    }

    @Test func markingAddsAManualLinkThatShowsInTheDetail() throws {
        let f = try make(connected: false)
        guard case .manual(let sheet)? = f.viewModel.beginSplitwiseAddSheet(f.unlinked) else {
            Issue.record("expected the manual sheet"); return
        }
        sheet.markAdded()
        #expect(f.store.splitwiseLink(for: f.unlinked)?.isManual == true)
        let detail = try #require(f.viewModel.detail(for: f.unlinked))
        #expect(detail.splitwise.isLinked && detail.splitwise.isManual)
        #expect(detail.splitwise.summary == "Marked as added to Splitwise")
        #expect(detail.splitwise.expenseURL == nil)
        #expect(!detail.splitwise.canRemove)
        #expect(detail.splitwise.canUnmark)
        #expect(detail.splitwise.canAddAgain)
        #expect(f.viewModel.sections.flatMap(\.rows).first { $0.id == f.unlinked }?.isInSplitwise == true)
    }

    @Test func aManualLinkNeverCallsTheAPIToRemove() async throws {
        let f = try make(connected: true)
        await f.viewModel.removeFromSplitwise(f.manualLinked)
        #expect(f.rig.server.requests.isEmpty)
        #expect(f.store.splitwiseLink(for: f.manualLinked) != nil)
        #expect(f.viewModel.splitwiseMessage == nil)
    }

    @Test func unmarkClearsLocallyWithoutANetworkCall() throws {
        let f = try make(connected: true)
        f.viewModel.unmarkSplitwise(f.manualLinked)
        #expect(f.store.splitwiseLink(for: f.manualLinked) == nil)
        #expect(f.rig.server.requests.isEmpty)
    }

    @Test func unmarkIgnoresAnAPILink() throws {
        let f = try make(connected: true)
        f.viewModel.unmarkSplitwise(f.apiLinked)
        #expect(f.store.splitwiseLink(for: f.apiLinked) != nil)
    }

    @Test func addAgainOnAManualLinkReopensTheManualSheetEvenWhenConnected() throws {
        let f = try make(connected: true)
        #expect(f.viewModel.beginSplitwiseAddSheet(f.manualLinked) == nil)
        guard case .manual? = f.viewModel.beginSplitwiseAddSheet(f.manualLinked, confirmedAddAgain: true) else {
            Issue.record("expected the manual sheet"); return
        }
    }

    @Test func openingSplitwiseFromAManualLinkOpensTheAppOrTheStore() throws {
        let f = try make(connected: false)
        f.viewModel.openSplitwiseApp()
        f.handoff.appInstalled = false
        f.viewModel.openSplitwiseApp()
        #expect(f.handoff.opened == [SplitwiseAppLink.appURL, SplitwiseAppLink.appStoreURL])
    }

    @Test func aManualLinkWorksWhileDisconnected() throws {
        let f = try make(connected: false)
        let detail = try #require(f.viewModel.detail(for: f.manualLinked))
        #expect(detail.splitwise.canAddAgain)
        #expect(detail.splitwise.canUnmark)
        #expect(detail.splitwise.note == nil)
    }
}

// MARK: - Persistence

@Suite("Splitwise manual link persistence")
struct SplitwiseManualPersistenceTests {
    private func store() throws -> FinanceDataStore {
        FinanceDataStore(modelContainer: try AppSchema.makeContainer(inMemory: true))
    }

    @Test func aManualLinkRoundTripsAndUnmarksLocally() async throws {
        let store = try store()
        try await store.saveManualSplitwiseLink(forTransactionKey: "a", currencyCode: "USD", createdAt: nov14)
        let link = try #require(try await store.splitwiseLink(forTransactionKey: "a"))
        #expect(link.isManual)
        #expect(link.expenseID == 0)
        #expect(link.groupID == nil)
        #expect(link.friendIDs.isEmpty)
        #expect(link.myOwedCents == 0)
        #expect(link.expenseURL == nil)
        try await store.deleteSplitwiseLink(forTransactionKey: "a")
        #expect(try await store.splitwiseLinks().isEmpty)
    }

    @Test func anAPILinkIsNotManualAndKeepsItsURL() async throws {
        let store = try store()
        try await store.saveSplitwiseLink(SplitwiseLink(
            transactionID: "b", expenseID: 9, groupID: nil, friendIDs: [2], myOwedCents: 100, currencyCode: "USD",
            createdAt: nov14
        ))
        let link = try #require(try await store.splitwiseLink(forTransactionKey: "b"))
        #expect(!link.isManual)
        #expect(link.expenseURL?.absoluteString == "https://secure.splitwise.com/expenses/9")
    }

    @Test func markingManuallyReplacesAnAPILink() async throws {
        let store = try store()
        try await store.saveSplitwiseLink(SplitwiseLink(
            transactionID: "c", expenseID: 9, groupID: 5, friendIDs: [], myOwedCents: 100, currencyCode: "USD", createdAt: nov14
        ))
        try await store.saveManualSplitwiseLink(forTransactionKey: "c", currencyCode: "USD", createdAt: nov14)
        let all = try await store.splitwiseLinks()
        #expect(all.count == 1)
        #expect(all[0].isManual && all[0].expenseID == 0 && all[0].groupID == nil)
    }
}
