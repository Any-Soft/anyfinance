import SwiftUI
import Testing
@testable import AnyFinance

/// A small set of whole-screen images of the app on demo data, at the two widths the adaptive shell switches on.
/// Setup and the pinned date are in `SnapshotSupport.swift`; baselines are in `__Snapshots__/AppSnapshotTests/`.
/// Re-record with `ANYFINANCE_RECORD_SNAPSHOTS=1` (AGENTS.md, "Snapshot tests").
@MainActor
@Suite("App snapshots", .serialized)
struct AppSnapshotTests {
    /// The whole app (`RootView`) on demo data, showing `destination`.
    private func appHost(
        _ destination: Destination, canvas: SnapshotCanvas, colorScheme: ColorScheme = .light,
        sidebarHidden: Bool = false, horizontalBars: Bool = false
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
        let host = try SnapshotHost(root, canvas: canvas, colorScheme: colorScheme, horizontalBars: horizontalBars)
        // Mount first, then navigate, like a launch into a start page.
        await host.settle()
        appState.select(destination)
        #expect(!environment.store.transactions.isEmpty)
        return host
    }

    // MARK: Dashboard

    @Test func dashboardCompactLight() async throws {
        try await appHost(.dashboard, canvas: .compact).assertSnapshot(named: "dashboardCompactLight")
    }

    @Test func dashboardCompactDark() async throws {
        try await appHost(.dashboard, canvas: .compact, colorScheme: .dark).assertSnapshot(named: "dashboardCompactDark")
    }

    /// Normal-iPhone layout: compact width with horizontal top and bottom bars, so content keeps a trailing gutter.
    @Test func dashboardCompactHorizontalBarsLight() async throws {
        try await appHost(.dashboard, canvas: .compact, horizontalBars: true)
            .assertSnapshot(named: "dashboardCompactHorizontalBarsLight")
    }

    @Test func dashboardRegularLight() async throws {
        try await appHost(.dashboard, canvas: .regular).assertSnapshot(named: "dashboardRegularLight")
    }

    // MARK: Transactions

    @Test func transactionsCompactLight() async throws {
        try await appHost(.transactions, canvas: .compact).assertSnapshot(named: "transactionsCompactLight")
    }

    /// Normal-iPhone layout: right-aligned amounts keep a 16-point trailing gutter instead of sitting on the edge.
    @Test func transactionsCompactHorizontalBarsLight() async throws {
        try await appHost(.transactions, canvas: .compact, horizontalBars: true)
            .assertSnapshot(named: "transactionsCompactHorizontalBarsLight")
    }

    @Test func transactionsRegularLightSidebarShown() async throws {
        try await appHost(.transactions, canvas: .regular)
            .assertSnapshot(named: "transactionsRegularLightSidebarShown")
    }

    @Test func transactionsRegularLightSidebarHidden() async throws {
        try await appHost(.transactions, canvas: .regular, sidebarHidden: true)
            .assertSnapshot(named: "transactionsRegularLightSidebarHidden")
    }

    // MARK: Tags (the only color on screen is the tags')

    @Test func tagsCompactLight() async throws {
        try await appHost(.tags, canvas: .compact).assertSnapshot(named: "tagsCompactLight")
    }

    // MARK: Add to Splitwise

    /// The Friends picker with "Recent" first: Jordan Park (split with yesterday), then Alex Rivera (the demo
    /// dinner, ten days ago), then "Other friends" with Sam Lee.
    @Test func splitwiseSheetRecentPeopleLight() async throws {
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

        let host = try SnapshotHost(SplitwiseSheet(model: model), canvas: .compact, colorScheme: .light)
        await host.assertSnapshot(named: "splitwiseSheetRecentPeopleLight")
    }
}
