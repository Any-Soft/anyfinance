import CoreGraphics

/// Spacing and sizes, design-spec §9.3. 8 pt grid. Radii live in `AFRadius`, column widths in `AFLayout`.
///
/// Horizontal screen margins are NOT here on purpose: use `.scenePadding(.horizontal)` / system
/// layout margins so side bars and the status cluster are respected per edge (asymmetric insets).
/// Never add safe-area or Duo point-size constants to this file.
enum AFSpace {
    static let s4: CGFloat = 4
    static let s8: CGFloat = 8
    static let s12: CGFloat = 12
    static let s16: CGFloat = 16
    static let s24: CGFloat = 24

    static let cardPadding: CGFloat = 12
    static let cardGap: CGFloat = 8
    static let sectionSpacing: CGFloat = 16

    static let rowMinHeight: CGFloat = 44
    static let transactionChipHeight: CGFloat = 30
    /// Dense transaction rows; accessibility text sizes retain the larger control minimum.
    static let transactionRowHeight: CGFloat = tagHeight + s8
    /// Leading merchant and date columns in the compact payment schedule.
    static let paymentMerchantWidth: CGFloat = 90
    static let paymentDateWidth: CGFloat = 42
    static let tagListRowHeight: CGFloat = 32
    /// Label height above a pair of month bars, which fill the rest of `tagListRowHeight`.
    static let tagListLabelHeight: CGFloat = tagListRowHeight - 2 * comparisonBarHeight - comparisonBarGap
    /// Paired month bars under tags and groups, and their swatches in the month headings.
    static let comparisonBarHeight: CGFloat = 3
    static let comparisonBarGap: CGFloat = 2
    static let comparisonSwatchWidth: CGFloat = 14
    static let tagPickerRowHeight: CGFloat = 28
    /// Tag pill: minimum height and horizontal padding.
    static let tagHeight: CGFloat = 20
    static let tagHorizontalPadding: CGFloat = 6

    static let timeframeChipHeight: CGFloat = 28
    static let categoryDot: CGFloat = 8
    static let accountDot: CGFloat = 8
    static let searchFieldHeight: CGFloat = 40
    /// Floating circular buttons (compact nav and +).
    static let floatingButton: CGFloat = 52
    static let checkbox: CGFloat = 20
}
