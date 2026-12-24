import SwiftUI
import Testing
@testable import AnyFinance

/// Whole-screen images of the app on demo data. Every scenario (`SnapshotScenario`) is captured on every canvas
/// that applies (`SnapshotCanvas`): normal iPhone, iPad portrait and landscape, and iPhone Duo folded, unfolded
/// portrait and unfolded landscape. 5 scenarios on 6 canvases plus the hidden sidebar on the 4 regular-width
/// canvases: 34 images.
///
/// Names are `<scenario><Canvas><Appearance>` (`SnapshotScenario.snapshotName(on:)`). Setup and the pinned date are
/// in `SnapshotSupport.swift`; baselines are in `__Snapshots__/AppSnapshotTests/`. Re-record with
/// `ANYFINANCE_RECORD_SNAPSHOTS=1` (AGENTS.md, "Snapshot tests").
@MainActor
@Suite("App snapshots", .serialized)
struct AppSnapshotTests {
    /// The whole app (`RootView`) on demo data, showing `destination`.
    private func appHost(
        _ destination: Destination, scenario: SnapshotScenario, canvas: SnapshotCanvas, sidebarHidden: Bool = false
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
        #expect(names.count == 34)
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
}
