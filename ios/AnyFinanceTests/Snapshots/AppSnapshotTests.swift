import SwiftUI
import Testing
@testable import AnyFinance

/// Whole-screen images of the app on demo data. Every scenario (`SnapshotScenario`) is captured on every canvas
/// that applies (`SnapshotCanvas`): normal iPhone, iPad portrait and landscape, and iPhone Duo folded, unfolded
/// portrait and unfolded landscape. 8 scenarios on 6 canvases plus the hidden sidebar on the 4 regular-width
/// canvases: 52 images.
///
/// Names are `<scenario><Canvas><Appearance>` (`SnapshotScenario.snapshotName(on:)`). Setup and the pinned date are
/// in `SnapshotSupport.swift`; baselines are in `__Snapshots__/AppSnapshotTests/`. Re-record with
/// `ANYFINANCE_RECORD_SNAPSHOTS=1` (AGENTS.md, "Snapshot tests").
@MainActor
@Suite("App snapshots", .serialized)
struct AppSnapshotTests {
    /// The whole app (`RootView`) on demo data, showing `destination`.
    ///
    /// `present` runs after the destination is showing, to open a sheet through `AppState` exactly as the app does,
    /// so the image is a real sheet over the shell (with the bars iOS gives a sheet on that canvas).
    private func appHost(
        _ destination: Destination, scenario: SnapshotScenario, canvas: SnapshotCanvas, sidebarHidden: Bool = false,
        present: (@MainActor (AppState, FinanceStore) throws -> Void)? = nil
    ) async throws -> SnapshotHost {
        let environment = try await SnapshotFixture.loadedEnvironment()
        // In memory: never reads or writes the test host's saved sidebar choice.
        let appState = AppState(defaults: nil)
        appState.setSidebarHidden(sidebarHidden)
        let now = SnapshotFixture.now
        let root = RootView(
            store: environment.store, splitwise: environment.splitwise, appState: appState,
            now: { now }, calendar: SnapshotFixture.calendar, locale: SnapshotFixture.locale
        )
        .appEnvironment(environment)
        let host = try SnapshotHost(root, canvas: canvas, colorScheme: scenario.colorScheme)
        // Mount first, then navigate, like a launch into a start page.
        await host.settle()
        appState.select(destination)
        #expect(!environment.store.transactions.isEmpty)
        if let present {
            // Let the page settle first, so the sheet is presented over a finished layout.
            await host.settle()
            try present(appState, environment.store)
            await host.settle()
        }
        return host
    }

    /// Captures the whole app on `destination` for one scenario and canvas.
    private func snapshotApp(
        _ destination: Destination, _ scenario: SnapshotScenario, on canvas: SnapshotCanvas,
        sidebarHidden: Bool = false
    ) async throws {
        try await appHost(destination, scenario: scenario, canvas: canvas, sidebarHidden: sidebarHidden)
            .assertSnapshot(named: scenario.snapshotName(on: canvas))
    }

    // MARK: The matrix itself (no rendering)

    /// The standing rule: every scenario on every canvas that applies, each with its own baseline name.
    @Test func matrixCoversEveryScenarioOnEveryCanvas() {
        let names = SnapshotScenario.allSnapshotNames
        #expect(names.count == 52)
        #expect(Set(names).count == names.count)
        for scenario in SnapshotScenario.allCases where scenario != .transactionsSidebarHidden {
            #expect(scenario.canvases == SnapshotCanvas.allCases)
        }
        #expect(SnapshotScenario.transactionsSidebarHidden.canvases == [
            .iPadPortrait, .iPadLandscape, .duoUnfoldedPortrait, .duoUnfoldedLandscape,
        ])
        // Baselines from before the matrix keep their file names.
        #expect(SnapshotScenario.dashboardLight.snapshotName(on: .duoFolded) == "dashboardCompactLight")
        #expect(SnapshotScenario.dashboardDark.snapshotName(on: .duoFolded) == "dashboardCompactDark")
        #expect(SnapshotScenario.dashboardLight.snapshotName(on: .iPhone) == "dashboardCompactHorizontalBarsLight")
        #expect(SnapshotScenario.transactions.snapshotName(on: .duoFolded) == "transactionsCompactLight")
        #expect(SnapshotScenario.transactions.snapshotName(on: .iPhone) == "transactionsCompactHorizontalBarsLight")
        #expect(SnapshotScenario.tags.snapshotName(on: .duoFolded) == "tagsCompactLight")
        #expect(
            SnapshotScenario.splitwiseSheetRecentPeople.snapshotName(on: .duoFolded)
                == "splitwiseSheetRecentPeopleLight"
        )
    }

    // MARK: Dashboard

    @Test(arguments: SnapshotScenario.dashboardLight.canvases)
    func dashboardLight(on canvas: SnapshotCanvas) async throws {
        try await snapshotApp(.dashboard, .dashboardLight, on: canvas)
    }

    @Test(arguments: SnapshotScenario.dashboardDark.canvases)
    func dashboardDark(on canvas: SnapshotCanvas) async throws {
        try await snapshotApp(.dashboard, .dashboardDark, on: canvas)
    }

    // MARK: Transactions

    /// On the normal iPhone, right-aligned amounts keep a 16-point trailing gutter instead of sitting on the edge.
    @Test(arguments: SnapshotScenario.transactions.canvases)
    func transactions(on canvas: SnapshotCanvas) async throws {
        try await snapshotApp(.transactions, .transactions, on: canvas)
    }

    /// Regular width only: compact width has no sidebar to hide.
    @Test(arguments: SnapshotScenario.transactionsSidebarHidden.canvases)
    func transactionsSidebarHidden(on canvas: SnapshotCanvas) async throws {
        try await snapshotApp(.transactions, .transactionsSidebarHidden, on: canvas, sidebarHidden: true)
    }

    // MARK: Tags (the only color on screen is the tags')

    @Test(arguments: SnapshotScenario.tags.canvases)
    func tags(on canvas: SnapshotCanvas) async throws {
        try await snapshotApp(.tags, .tags, on: canvas)
    }

    // MARK: Add to Splitwise

    /// The Friends picker with "Recent" first: Jordan Park (split with yesterday), then Alex Rivera (the demo
    /// dinner, ten days ago), then "Other friends" with Sam Lee.
    @Test(arguments: SnapshotScenario.splitwiseSheetRecentPeople.canvases)
    func splitwiseSheetRecentPeople(on canvas: SnapshotCanvas) async throws {
        let scenario = SnapshotScenario.splitwiseSheetRecentPeople
        let environment = try await SnapshotFixture.loadedEnvironment()
        let store = environment.store
        let dinner = try #require(store.transactions.first {
            $0.merchant == "Din Tai Fung" && store.splitwiseLinks[$0.id] != nil
        })
        let ride = try #require(store.transactions.first { $0.merchant == "Uber" })
        let now = SnapshotFixture.now
        let yesterday = now.addingTimeInterval(-86_400)
        let recent = SplitwiseLink(
            transactionID: ride.id, expenseID: 4_200_002, groupID: nil, friendIDs: [4], myOwedCents: 1170,
            currencyCode: ride.currencyCode, createdAt: yesterday
        )
        let model = SplitwiseSheetModel(
            transactionID: dinner.id, merchant: dinner.merchant, amount: dinner.amount,
            currencyCode: dinner.currencyCode, date: dinner.postedDate, controller: environment.splitwise,
            recentLinks: Array(store.splitwiseLinks.values) + [recent], onCreated: { _ in },
            now: { now }, locale: SnapshotFixture.locale, calendar: SnapshotFixture.calendar
        )
        await model.load()
        try #require(model.loadState == .loaded)
        #expect(model.friendSections.recent.map(\.id) == [4, 2])
        #expect(model.friendSections.others.map(\.id) == [3])

        let host = try SnapshotHost(SplitwiseSheet(model: model), canvas: canvas, colorScheme: scenario.colorScheme)
        await host.assertSnapshot(named: scenario.snapshotName(on: canvas))
    }

    // MARK: Sheets over the shell (horizontal bars on every canvas, including iPhone Duo)

    /// The demo dinner that is also in Splitwise, so the sheet shows every toolbar action it can have: Close,
    /// Delete, Create rule, recurring and Splitwise.
    @Test(arguments: SnapshotScenario.transactionDetailSheet.canvases)
    func transactionDetailSheet(on canvas: SnapshotCanvas) async throws {
        let scenario = SnapshotScenario.transactionDetailSheet
        let host = try await appHost(.transactions, scenario: scenario, canvas: canvas) { appState, store in
            let dinner = try #require(store.transactions.first {
                $0.merchant == "Din Tai Fung" && store.splitwiseLinks[$0.id] != nil
            })
            appState.selectedTransactionID = dinner.id
        }
        await host.assertSnapshot(named: scenario.snapshotName(on: canvas))
    }

    /// Cancel and Apply sit in the sheet's top bar and Reset in its bottom bar, never in a side bar over the form.
    @Test(arguments: SnapshotScenario.filterSheet.canvases)
    func filterSheet(on canvas: SnapshotCanvas) async throws {
        let scenario = SnapshotScenario.filterSheet
        let host = try await appHost(.transactions, scenario: scenario, canvas: canvas) { appState, _ in
            appState.isTransactionFilterPresented = true
        }
        await host.assertSnapshot(named: scenario.snapshotName(on: canvas))
    }

    // MARK: Settings (row icons are neutral ink, never the system blue)

    /// Settings → Plaid before any setup: nothing is connected in the demo environment, so the page is static
    /// (a connected bank shows a relative "Last sync" time, which would not be deterministic). Hosted in a
    /// navigation stack with the app's ink tint, as inside the Settings sheet.
    @Test(arguments: SnapshotScenario.plaidSettings.canvases)
    func plaidSettings(on canvas: SnapshotCanvas) async throws {
        let scenario = SnapshotScenario.plaidSettings
        let environment = try await SnapshotFixture.loadedEnvironment()
        await environment.plaid.load()
        try #require(environment.plaid.items.isEmpty && !environment.plaid.hasCredentials)
        let root = NavigationStack { PlaidSettingsView() }
            .afSheetHorizontalBars()
            .tint(AFColor.inkPrimary)
            .background(AFColor.bgCanvas)
            .appEnvironment(environment)
        let host = try SnapshotHost(root, canvas: canvas, colorScheme: scenario.colorScheme)
        await host.assertSnapshot(named: scenario.snapshotName(on: canvas))
    }
}
