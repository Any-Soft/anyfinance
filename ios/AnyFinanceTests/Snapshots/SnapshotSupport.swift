import SnapshotTesting
import SwiftUI
import Testing
import UIKit
@testable import AnyFinance

// Shared setup for the snapshot suite (`AppSnapshotTests`). Everything is pinned so an image changes only when
// the UI does:
//
// - Data: the built-in demo data (`MockData`), in memory. No Keychain, no network, no saved preferences.
// - Clock: one fixed "now", calendar, time zone and locale, passed to the demo data and to every view model.
// - Canvas: one of `SnapshotCanvas` (normal iPhone, iPad in both orientations, iPhone Duo folded and unfolded in
//   both orientations): fixed point sizes, explicit size classes, text size and color scheme, each device's bar
//   style and safe-area insets, 2x pixels.
//
// Baselines live in `__Snapshots__/AppSnapshotTests/` next to this file and are tied to the simulator and OS they
// were recorded on (AGENTS.md, "Snapshot tests").

@MainActor
enum SnapshotFixture {
    static let timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
    static let locale = Locale(identifier: "en_US")

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = locale
        return calendar
    }()

    /// Tuesday, December 15, 2026, 10:00 in Los Angeles (18:00 UTC). Mid-month, so "this month so far" and the
    /// previous month both have demo activity.
    static let now = Date(timeIntervalSince1970: 1_797_357_600)

    /// "1" re-records every baseline; anything else only compares, so a missing baseline fails clearly.
    /// With xcodebuild, pass it as `TEST_RUNNER_ANYFINANCE_RECORD_SNAPSHOTS=1`: xcodebuild strips the prefix and
    /// forwards the rest to the test runner on the simulator.
    static var record: SnapshotTestingConfiguration.Record {
        ProcessInfo.processInfo.environment["ANYFINANCE_RECORD_SNAPSHOTS"] == "1" ? .all : .never
    }

    /// Demo environment with the demo data loaded. `bootstrap()` picks the demo repository because nothing is
    /// connected and the in-memory SwiftData store is empty.
    static func loadedEnvironment() async throws -> AppEnvironment {
        // Amounts and percentages are formatted in the simulator's own region in many views.
        try #require(
            Locale.current.language.languageCode == "en" && Locale.current.region == "US",
            "Snapshot baselines need the simulator's language and region set to English (United States)."
        )
        let environment = AppEnvironment.demo(now: now, calendar: calendar)
        await environment.connection.bootstrap()
        try #require(environment.store.dataSource == .demo)
        try #require(!environment.store.transactions.isEmpty, "Demo data did not load.")
        return environment
    }
}

/// The canvases every snapshot scenario is captured on (AGENTS.md, "Snapshot tests"). All of them are rendered
/// inside the folded iPhone Duo simulator's test host, in a window of a fixed size, so layout never depends on the
/// simulator's pose or screen. Sizes, bar styles and safe areas were measured on the devices they stand for.
///
/// Adding a canvas is one `case` here; every scenario picks it up.
enum SnapshotCanvas: String, CaseIterable, Sendable, CustomTestStringConvertible {
    /// A normal iPhone, portrait: compact width, horizontal top and bottom bars.
    case iPhone
    /// iPad, portrait and landscape: regular width, horizontal bars.
    case iPadPortrait
    case iPadLandscape
    /// iPhone Duo folded: the outer display, compact width, native vertical side bars. The outer display is
    /// portrait-only, so this is the one folded canvas.
    case duoFolded
    /// iPhone Duo unfolded, the inner display in portrait: regular width, horizontal bars.
    case duoUnfoldedPortrait
    /// iPhone Duo unfolded, the inner display in landscape: regular width, native vertical side bars.
    case duoUnfoldedLandscape

    enum BarStyle: Sendable {
        /// iOS decides, so Duo uses its vertical side bars.
        case nativeVertical
        /// Horizontal top and bottom bars are forced.
        case horizontal
    }

    /// Canvases where the adaptive shell shows the sidebar.
    static let regularWidth = allCases.filter { !$0.isCompactWidth }

    /// The canvas part of a snapshot name (`SnapshotScenario.snapshotName(on:)`).
    var nameToken: String {
        switch self {
        case .iPhone: "IPhone"
        case .iPadPortrait: "IPadPortrait"
        case .iPadLandscape: "IPadLandscape"
        case .duoFolded: "DuoFolded"
        case .duoUnfoldedPortrait: "DuoUnfoldedPortrait"
        case .duoUnfoldedLandscape: "DuoUnfoldedLandscape"
        }
    }

    var testDescription: String { nameToken }

    /// Points.
    var size: CGSize {
        switch self {
        case .iPhone, .duoFolded: CGSize(width: 466, height: 678)
        case .iPadPortrait: CGSize(width: 1032, height: 1376)
        case .iPadLandscape: CGSize(width: 1376, height: 1032)
        case .duoUnfoldedPortrait: CGSize(width: 669, height: 951)
        case .duoUnfoldedLandscape: CGSize(width: 951, height: 669)
        }
    }

    var isCompactWidth: Bool { self == .iPhone || self == .duoFolded }

    var barStyle: BarStyle {
        switch self {
        case .duoFolded, .duoUnfoldedLandscape: .nativeVertical
        case .iPhone, .iPadPortrait, .iPadLandscape, .duoUnfoldedPortrait: .horizontal
        }
    }

    /// Added to the root view controller's `additionalSafeAreaInsets`, to turn the folded Duo host's insets with
    /// horizontal bars (top 82, bottom 34) into the device's own, where that is possible.
    ///
    /// - iPad: top -50, so the top inset is 32 as on a real iPad. The bottom is not adjusted and stays at the
    ///   folded Duo host's 34 instead of the iPad's 20: a negative bottom adjustment has no effect there (measured;
    ///   the inset stays 34, probably a minimum from the home-indicator area).
    /// - Duo unfolded portrait (top 82, bottom 34): already equal.
    /// - iPhone: a real iPhone has top 62, which would need top -20. It is left at the host's 82 so the baselines
    ///   recorded before the matrix (`...CompactHorizontalBars...`) stay pixel-identical; change it here, and
    ///   re-record every iPhone image, to frame the real top inset.
    /// - Vertical-bar canvases are never adjusted: moving their safe area breaks the content layout.
    var safeAreaAdjustment: UIEdgeInsets {
        switch self {
        case .iPadPortrait, .iPadLandscape: UIEdgeInsets(top: -50, left: 0, bottom: 0, right: 0)
        case .iPhone, .duoFolded, .duoUnfoldedPortrait, .duoUnfoldedLandscape: .zero
        }
    }

    /// The top and bottom safe-area insets an adjusted canvas must end up with (checked before every capture);
    /// `nil` where nothing is adjusted. iPad: top 32 as on a real iPad, bottom 34 from the folded Duo host (a real
    /// iPad has 20).
    var adjustedSafeArea: (top: CGFloat, bottom: CGFloat)? {
        switch self {
        case .iPadPortrait, .iPadLandscape: (top: 32, bottom: 34)
        case .iPhone, .duoFolded, .duoUnfoldedPortrait, .duoUnfoldedLandscape: nil
        }
    }

    /// Duo anchors its vertical side bars to the screen's trailing edge, not the window's. On a canvas wider than
    /// the folded screen (466 points) they would land in the middle of the image, so the window is moved left until
    /// its trailing edge meets the screen's. The bars then sit at the canvas's trailing edge, as on the real inner
    /// display; only the upper side-bar buttons stay about 50 points lower than there, because they follow the
    /// folded outer display's status cluster.
    var alignsTrailingEdgeToScreen: Bool { self == .duoUnfoldedLandscape }

    /// Where the snapshot window sits in a scene whose screen is `screenSize` points. iOS anchors floating bars to
    /// the **screen's** edges, not the window's, so a canvas larger than the folded Duo screen (466×678) is moved
    /// until the edge that carries its bars meets the screen's:
    ///
    /// - x: `alignsTrailingEdgeToScreen` (Duo unfolded landscape) moves left, to `screen width - canvas width`, for
    ///   the vertical side bars.
    /// - y: every canvas taller than the screen (iPad portrait and landscape, Duo unfolded portrait) moves up, to
    ///   `screen height - canvas height`, so its bottom edge meets the screen's. Otherwise the floating bottom
    ///   toolbar (Settings and Search) is drawn at the screen's bottom edge, y = 678, partway up the image. The
    ///   safe-area insets are unchanged by the move (measured: iPad still top 32, bottom 34).
    ///
    /// A canvas that fits the screen stays at (0, 0), so the iPhone and Duo folded images are unaffected.
    func windowOrigin(screenSize: CGSize) -> CGPoint {
        CGPoint(
            x: alignsTrailingEdgeToScreen ? screenSize.width - size.width : 0,
            y: min(0, screenSize.height - size.height)
        )
    }

    var horizontalSizeClass: UserInterfaceSizeClass { isCompactWidth ? .compact : .regular }
    var uiHorizontalSizeClass: UIUserInterfaceSizeClass { isCompactWidth ? .compact : .regular }
}

/// What a snapshot shows. Every scenario is captured on every canvas in `canvases`.
///
/// Adding a scenario is one `case` here plus one parameterized test in `AppSnapshotTests`.
enum SnapshotScenario: String, CaseIterable, Sendable {
    case dashboardLight
    case dashboardDark
    /// Transactions, with the sidebar shown where there is one.
    case transactions
    /// Transactions with the sidebar hidden: only exists at regular width.
    case transactionsSidebarHidden
    case tags
    case splitwiseSheetRecentPeople
    /// The transaction sheet over Transactions, presented as a real sheet, with every toolbar action (Close,
    /// Delete, Create rule, recurring, Splitwise). On the Duo canvases its bars must be horizontal.
    case transactionDetailSheet
    /// The Filters sheet over Transactions: Cancel and Apply in the top bar, Reset in the bottom bar.
    case filterSheet
    /// Settings, Plaid before it is set up: a pushed Settings page whose row icons must be neutral ink.
    case plaidSettings

    var colorScheme: ColorScheme { self == .dashboardDark ? .dark : .light }

    var canvases: [SnapshotCanvas] {
        self == .transactionsSidebarHidden ? SnapshotCanvas.regularWidth : SnapshotCanvas.allCases
    }

    private var namePrefix: String {
        switch self {
        case .dashboardLight, .dashboardDark: "dashboard"
        case .transactions: "transactions"
        case .transactionsSidebarHidden: "transactionsSidebarHidden"
        case .tags: "tags"
        case .splitwiseSheetRecentPeople: "splitwiseSheetRecentPeople"
        case .transactionDetailSheet: "transactionDetailSheet"
        case .filterSheet: "filterSheet"
        case .plaidSettings: "plaidSettings"
        }
    }

    /// Baselines recorded before the matrix keep their file names, so they stay byte-for-byte the same files:
    /// there "Compact" meant the folded Duo and "CompactHorizontalBars" the normal iPhone.
    private static let legacyNames: [String: String] = [
        "dashboardDuoFoldedLight": "dashboardCompactLight",
        "dashboardDuoFoldedDark": "dashboardCompactDark",
        "dashboardIPhoneLight": "dashboardCompactHorizontalBarsLight",
        "transactionsDuoFoldedLight": "transactionsCompactLight",
        "transactionsIPhoneLight": "transactionsCompactHorizontalBarsLight",
        "tagsDuoFoldedLight": "tagsCompactLight",
        "splitwiseSheetRecentPeopleDuoFoldedLight": "splitwiseSheetRecentPeopleLight",
    ]

    /// `<scenario><Canvas><Appearance>`, for example `transactionsSidebarHiddenIPadLandscapeLight`; the baseline
    /// is `__Snapshots__/AppSnapshotTests/snapshot.<name>.png`. Seven older baselines keep their names
    /// (`legacyNames`).
    func snapshotName(on canvas: SnapshotCanvas) -> String {
        let name = namePrefix + canvas.nameToken + (colorScheme == .dark ? "Dark" : "Light")
        return Self.legacyNames[name] ?? name
    }

    /// Every snapshot in the suite, in scenario then canvas order.
    static var allSnapshotNames: [String] {
        allCases.flatMap { scenario in scenario.canvases.map { scenario.snapshotName(on: $0) } }
    }
}

/// A window that keeps the canvas size and origin even though iOS sizes a scene's windows to the scene, which
/// follows the simulator's fold pose and orientation.
private final class SnapshotWindow: UIWindow {
    private let fixedSize: CGSize
    private let fixedOrigin: CGPoint

    init(windowScene: UIWindowScene, fixedSize: CGSize, fixedOrigin: CGPoint = .zero) {
        self.fixedSize = fixedSize
        self.fixedOrigin = fixedOrigin
        super.init(windowScene: windowScene)
        super.frame = CGRect(origin: fixedOrigin, size: fixedSize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private var isAdjustingFrame = false

    override var frame: CGRect {
        get { super.frame }
        set {
            // UIKit's setter can call itself again while resizing to the scene; let that inner call through.
            guard !isAdjustingFrame else { super.frame = newValue; return }
            isAdjustingFrame = true
            super.frame = CGRect(origin: fixedOrigin, size: fixedSize)
            isAdjustingFrame = false
        }
    }

}

/// Hosts one SwiftUI view in a window of the test host's scene, at a fixed size and with fixed traits.
@MainActor
final class SnapshotHost {
    /// Pixels per point in every baseline, whatever the simulator's screen uses.
    static let scale: CGFloat = 2

    private let window: UIWindow
    private let animationsWereEnabled: Bool
    private let canvas: SnapshotCanvas

    /// The canvas decides the size, width class, bar style, safe-area adjustment and window position.
    init(_ content: some View, canvas: SnapshotCanvas, colorScheme: ColorScheme) throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "Snapshot tests need the app test host's window scene."
        )
        animationsWereEnabled = UIView.areAnimationsEnabled
        UIView.setAnimationsEnabled(false)

        let root = content
            .environment(\.horizontalSizeClass, canvas.horizontalSizeClass)
            .environment(\.verticalSizeClass, .regular)
            .environment(\.locale, SnapshotFixture.locale)
            .environment(\.calendar, SnapshotFixture.calendar)
            .environment(\.timeZone, SnapshotFixture.timeZone)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, colorScheme)
            .transaction { $0.disablesAnimations = true }
            // Horizontal-bar canvases force them; the others keep Duo's native vertical side bars.
            .toolbarVerticalBehavior(canvas.barStyle == .nativeVertical ? .automatic : .disabled)

        let window = SnapshotWindow(
            windowScene: scene, fixedSize: canvas.size,
            fixedOrigin: canvas.windowOrigin(screenSize: scene.screen.bounds.size)
        )
        window.windowLevel = .alert + 1
        // UIKit containers (navigation bars, toolbars, sheets) read traits, not the SwiftUI environment.
        window.traitOverrides.horizontalSizeClass = canvas.uiHorizontalSizeClass
        window.traitOverrides.verticalSizeClass = .regular
        window.traitOverrides.userInterfaceStyle = colorScheme == .dark ? .dark : .light
        window.traitOverrides.preferredContentSizeCategory = .large
        window.traitOverrides.layoutDirection = .leftToRight
        let controller = UIHostingController(rootView: root)
        controller.additionalSafeAreaInsets = canvas.safeAreaAdjustment
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
        self.canvas = canvas
    }

    /// Fails when an adjusted canvas does not end up with its expected safe-area insets, so a wrongly framed image
    /// is never recorded or compared without a clear reason.
    private func checkSafeArea(sourceLocation: SourceLocation) {
        guard let expected = canvas.adjustedSafeArea, let view = window.rootViewController?.view else { return }
        let actual = view.safeAreaInsets
        #expect(
            actual.top == expected.top && actual.bottom == expected.bottom,
            """
            \(canvas.nameToken): expected safe-area top \(expected.top), bottom \(expected.bottom); \
            got top \(actual.top), bottom \(actual.bottom). Is the simulator a folded iPhone Duo?
            """,
            sourceLocation: sourceLocation
        )
    }

    /// Lays out and lets the run loop turn, so `.task` work, scroll anchoring and toolbar updates finish.
    func settle(passes: Int = 8) async {
        for _ in 0..<passes {
            window.rootViewController?.view.setNeedsLayout()
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(75))
        }
        window.layoutIfNeeded()
        CATransaction.flush()
    }


    /// The window's current contents at the fixed scale, in sRGB, framed like the live app on the canvas's device:
    /// its safe-area insets and, on the Duo canvases that have them, the native vertical side bars.
    func image() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        format.preferredRange = .standard
        let bounds = CGRect(origin: .zero, size: canvas.size)
        return UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            window.drawHierarchy(in: bounds, afterScreenUpdates: true)
        }
    }

    /// Removes the window and restores the animation setting.
    func tearDown() {
        window.isHidden = true
        window.rootViewController = nil
        UIView.setAnimationsEnabled(animationsWereEnabled)
    }

    /// Settles, compares against (or records) `__Snapshots__/AppSnapshotTests/snapshot.<name>.png`, then tears down.
    func assertSnapshot(
        named name: String,
        fileID: StaticString = #fileID, file: StaticString = #filePath, line: UInt = #line, column: UInt = #column
    ) async {
        await settle()
        checkSafeArea(
            sourceLocation: SourceLocation(
                fileID: "\(fileID)", filePath: "\(file)", line: Int(line), column: Int(column)
            )
        )
        SnapshotTesting.assertSnapshot(
            of: image(),
            as: .image(precision: 0.99, perceptualPrecision: 0.98, scale: Self.scale),
            named: name,
            record: SnapshotFixture.record,
            fileID: fileID, file: file, testName: "snapshot", line: line, column: column
        )
        tearDown()
    }
}
