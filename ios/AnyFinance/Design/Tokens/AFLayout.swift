import Foundation

/// Adaptive-layout widths. These are *design* choices for column and card layout, not device or safe-area
/// measurements: sizes come from the view (`onGeometryChange`) and the size class, never from a device name.
enum AFLayout {
    /// Rendering fade width for the primary pager, without additional content gutters.
    static let pageEdgeFadeWidth: CGFloat = 16

    /// How far a page has scrolled into its top fade: 0 at rest or in overscroll, the fade's full width once past it.
    static func pageTopFadeDistance(scrolled: CGFloat) -> CGFloat {
        min(pageEdgeFadeWidth, max(0, scrolled))
    }

    /// Sidebar column (regular width).
    static let sidebarMin: CGFloat = 240
    static let sidebarIdeal: CGFloat = 260
    static let sidebarMax: CGFloat = 300

    static func sidebarWidth(availableWidth: CGFloat) -> CGFloat {
        min(sidebarIdeal, availableWidth * 0.27)
    }

    /// Extra space to leave after the last piece of scrolling content so it can rest fully above a horizontal
    /// floating bottom bar (Settings, Search and Filter on a normal iPhone, the inner display in portrait, iPad).
    ///
    /// All three inputs are measured from views, never device constants:
    /// - `bottomBarRegion`: the page's bottom safe-area inset, which covers the floating bar and the home indicator.
    /// - `systemInset`: the bottom content inset the scroll view already applies by itself. Whatever the system
    ///   already reserves is subtracted, so the bar region is never counted twice.
    /// - `hasVerticalBars`: iPhone Duo's side bars carry those actions instead, so nothing floats over the
    ///   bottom of the content and the existing spacing is kept.
    static func bottomBarClearance(bottomBarRegion: CGFloat, systemInset: CGFloat, hasVerticalBars: Bool) -> CGFloat {
        guard !hasVerticalBars else { return 0 }
        return max(0, bottomBarRegion - max(0, systemInset))
    }

    /// Dashboard canvas width at which two independent card columns fit. Narrower canvases put
    /// "Recent transactions" on a full-width row so tag pills are never truncated.
    static let dashboardTwoColumnMinWidth: CGFloat = 1000

    /// Line-chart height on the compact (single-column) Dashboard Monthly spending card.
    static let dashboardChartHeight: CGFloat = 300
    static let dashboardChartHeightToWidth: CGFloat = 0.9
    static let dashboardChartMinHeight: CGFloat = 240
    static let dashboardChartMaxHeight: CGFloat = 360

    /// Monthly spending chart height for its measured content width (the default before the first layout pass).
    static func dashboardChartHeight(contentWidth: CGFloat) -> CGFloat {
        guard contentWidth > 0 else { return dashboardChartHeight }
        return min(dashboardChartMaxHeight, max(dashboardChartMinHeight, contentWidth * dashboardChartHeightToWidth))
    }

    /// Default Net worth chart height (Accounts overview).
    static let netWorthChartHeight: CGFloat = 110
    /// Compact trend that leaves room for the tag breakdown beneath it.
    static let tagChartHeight: CGFloat = 140
    /// Room a tag or group name keeps beside the two month columns (scales with text). Lines stack below this.
    static let tagNameMinWidth: CGFloat = 120
    /// Widest a reading column may get (detail screens), so text lines stay comfortable.
    static let readingMaxWidth: CGFloat = 720
}
