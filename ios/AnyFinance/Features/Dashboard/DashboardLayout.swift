import Foundation

/// How the Dashboard arranges recent activity and tags below the full-width Monthly spending card.
/// A pure function of the size class and the MEASURED canvas width
/// (never a device name), so it is unit-tested and the same rule holds on an iPad, a Split View and the Duo.
enum DashboardLayout: Hashable, Sendable {
    /// One column: Monthly spending, Recent transactions, Top tags.
    case single
    /// Full-width Monthly spending, followed by Recent transactions | Top tags on spacious canvases.
    case twoColumns

    static func resolve(isRegular: Bool, canvasWidth: CGFloat) -> DashboardLayout {
        guard isRegular else { return .single }
        return canvasWidth >= AFLayout.dashboardTwoColumnMinWidth ? .twoColumns : .single
    }
}
