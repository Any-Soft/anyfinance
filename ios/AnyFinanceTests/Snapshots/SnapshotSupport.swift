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
// - Canvas: fixed point sizes, explicit size classes, text size and color scheme, the device's own safe-area insets, 2x pixels.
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

/// Fixed canvases, so layout never depends on the simulator's pose or screen.
enum SnapshotCanvas {
    /// About the iPhone Duo outer display, portrait.
    case compact
    /// About the unfolded iPhone Duo inner display, landscape.
    case regular

    var size: CGSize {
        switch self {
        case .compact: CGSize(width: 466, height: 678)
        case .regular: CGSize(width: 890, height: 626)
        }
    }

    var horizontalSizeClass: UserInterfaceSizeClass { self == .compact ? .compact : .regular }
    var uiHorizontalSizeClass: UIUserInterfaceSizeClass { self == .compact ? .compact : .regular }
}


/// A window that keeps the canvas size even though iOS sizes a scene's windows to the scene, which follows the
/// simulator's fold pose and orientation.
private final class SnapshotWindow: UIWindow {
    private let fixedSize: CGSize

    init(windowScene: UIWindowScene, fixedSize: CGSize) {
        self.fixedSize = fixedSize
        super.init(windowScene: windowScene)
        super.frame = CGRect(origin: .zero, size: fixedSize)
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
            super.frame = CGRect(origin: .zero, size: fixedSize)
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
    private let canvasSize: CGSize

    /// `horizontalBars` forces horizontal top and bottom bars on the compact canvas, framing a normal iPhone
    /// instead of the folded Duo. The regular canvas always uses horizontal bars.
    init(
        _ content: some View, canvas: SnapshotCanvas, colorScheme: ColorScheme, horizontalBars: Bool = false
    ) throws {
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
            // Compact keeps Duo's native vertical side bars, as on the folded outer display, unless the snapshot
            // asks for horizontal bars (the normal-iPhone layout). The regular canvas is wider than the folded
            // screen, so Duo would place vertical bars inside the canvas, over the content; regular snapshots use
            // horizontal bars instead.
            .toolbarVerticalBehavior(canvas == .compact && !horizontalBars ? .automatic : .disabled)

        let window = SnapshotWindow(windowScene: scene, fixedSize: canvas.size)
        window.windowLevel = .alert + 1
        // UIKit containers (navigation bars, toolbars, sheets) read traits, not the SwiftUI environment.
        window.traitOverrides.horizontalSizeClass = canvas.uiHorizontalSizeClass
        window.traitOverrides.verticalSizeClass = .regular
        window.traitOverrides.userInterfaceStyle = colorScheme == .dark ? .dark : .light
        window.traitOverrides.preferredContentSizeCategory = .large
        window.traitOverrides.layoutDirection = .leftToRight
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false
        self.window = window
        self.canvasSize = canvas.size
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


    /// The window's current contents at the fixed scale, in sRGB, framed like the live app: the device's own
    /// safe-area insets and (unless horizontal bars are forced) Duo's vertical side bars are kept.
    func image() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = Self.scale
        format.opaque = true
        format.preferredRange = .standard
        let bounds = CGRect(origin: .zero, size: canvasSize)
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
