import Foundation

/// Adaptive-layout widths. These are *design* choices for column and card layout, not device or safe-area
/// measurements: sizes come from the view (`onGeometryChange`) and the size class, never from a device name.
enum AFLayout {
    /// Rendering fade width for the primary pager, without additional content gutters.
    static let pageEdgeFadeWidth: CGFloat = 16

    /// Sidebar column (regular width).
    static let sidebarMin: CGFloat = 240
    static let sidebarIdeal: CGFloat = 260
    static let sidebarMax: CGFloat = 300

    static func sidebarWidth(availableWidth: CGFloat) -> CGFloat {
        min(sidebarIdeal, availableWidth * 0.27)
    }

    /// Dashboard canvas width at which two independent card columns fit. Narrower canvases put
    /// "Recent transactions" on a full-width row so tag pills are never truncated.
    static let dashboardTwoColumnMinWidth: CGFloat = 1000

    /// Line-chart height on the compact (single-column) Dashboard Monthly spending card.
    static let dashboardChartHeight: CGFloat = 300
    static let dashboardChartHeightToWidth: CGFloat = 0.9
    static let dashboardChartMinHeight: CGFloat = 240
    static let dashboardChartMaxHeight: CGFloat = 360
    /// Default Net worth chart height (Accounts overview).
    static let netWorthChartHeight: CGFloat = 110
    /// Compact trend that leaves room for the tag breakdown beneath it.
    static let tagChartHeight: CGFloat = 140
    /// Widest a reading column may get (detail screens), so text lines stay comfortable.
    static let readingMaxWidth: CGFloat = 720
}
