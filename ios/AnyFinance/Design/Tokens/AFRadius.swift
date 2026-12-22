import Foundation

/// Corner radii, design-spec §9.3. One place, so cards, fields, chips and buttons stay consistent.
enum AFRadius {
    /// Tag pills, search fields, range chips, floating buttons: fully rounded. Use with `Capsule()`.
    static let pill: CGFloat = 999
    /// Cards. Spec says 12 pt, or `ConcentricRectangle` to stay concentric with device corners.
    /// [UNVERIFIED] ConcentricRectangle call shape on 27.1; revisit once checked on the Duo simulator.
    static let card: CGFloat = 12
    /// Filled buttons, text wells (notes box), account chips.
    static let control: CGFloat = 10
    /// Selected sidebar row.
    static let row: CGFloat = 8
}
