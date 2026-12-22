import SwiftUI

/// Typography, design-spec §9.2. All SF Pro.
///
/// Each style is built from a system text style so Dynamic Type works (required, AX1–AX3), and each
/// matches the spec's size at the default content size: largeTitle 34, title 28, title2 22,
/// headline/body 17, callout 16, subheadline 15, footnote 13, caption 12.
/// SF Pro Display vs Text is chosen by the system's optical sizing.
/// Money uses `.monospacedDigit()` (tabular lining figures).
enum AFFont {
    /// 34 pt regular. Free-to-spend, net worth, cash-flow totals.
    static let heroAmount = Font.largeTitle.monospacedDigit()
    /// 28 pt semibold. Rare screen titles if not in the nav bar.
    static let title1 = Font.title.weight(.semibold)
    /// 22 pt semibold. Numeric highlights ("$1,006 left").
    static let title2 = Font.title2.weight(.semibold)
    /// 17 pt semibold. Row primary (merchant, account name).
    static let headline = Font.headline
    /// 17 pt regular. Notes, settings, explanations.
    static let body = Font.body
    /// 16 pt regular. Secondary labels.
    static let callout = Font.callout
    /// 15 pt semibold. Section headers.
    static let subhead = Font.subheadline.weight(.semibold)
    /// 13 pt regular. Dates, sync time, captions.
    static let footnote = Font.footnote
    /// 12 pt medium. Timeframe chips, chart labels.
    static let caption = Font.caption.weight(.medium)
    /// 12 pt bold. Tag pill label (rendered uppercase).
    static let tag = Font.caption2.weight(.semibold)
    /// Former compact merchant minimum, now consistent across every transaction row.
    static let transactionTextSize: CGFloat = 14.5
    /// 12 pt semibold. Caps date-section headers (`TODAY`, `THU`, `FEBRUARY 26`) and `MY ACCOUNTS`.
    static let sectionCaps = Font.caption.weight(.semibold)
    /// 13 pt medium. Card link ("TRANSACTIONS ↗").
    static let link = Font.footnote.weight(.medium)
    /// 34 pt bold. Compact page titles (left aligned).
    static let screenTitle = Font.largeTitle.weight(.bold)
    /// 17 pt medium, tabular. List amounts.
    static let amount = Font.body.weight(.medium).monospacedDigit()
    /// 13 pt medium, tabular. Sidebar balances, movers.
    static let amountSmall = Font.footnote.weight(.medium).monospacedDigit()
}
