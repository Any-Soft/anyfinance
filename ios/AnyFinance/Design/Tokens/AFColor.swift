import SwiftUI
import UIKit

// Warm bone-white surfaces and neutral ink. Call sites use semantic tokens, never raw hex.

/// Plain value type so the dynamic-color closure stays `Sendable` under Swift 6.
struct RGBA: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(hex: UInt32, alpha: Double = 1) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
        self.alpha = alpha
    }

    fileprivate var uiColor: UIColor {
        UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension Color {
    /// A color that resolves differently in light and dark appearance.
    init(light: RGBA, dark: RGBA) {
        self.init(uiColor: UIColor { traits in
            (traits.userInterfaceStyle == .dark ? dark : light).uiColor
        })
    }
}

enum AFColor {
    /// System switch accent: an unmistakable on state in either appearance.
    static let controlOn = Color.green
    // MARK: Surfaces
    /// `bg.canvas`: screen background.
    static let bgCanvas = Color(light: RGBA(hex: 0xF9F6EE), dark: RGBA(hex: 0x000000))
    /// `bg.grouped`: grouped background.
    static let bgGrouped = bgCanvas
    /// `bg.elevated`: cards, sidebars on grouped.
    static let bgElevated = Color(light: RGBA(hex: 0xF9F6EE), dark: RGBA(hex: 0x1C1C1E))
    /// `bg.inset`: wells, search field, chip well, selected sidebar row.
    static let bgInset = Color(light: RGBA(hex: 0xEAE6DC), dark: RGBA(hex: 0x2C2C2E))
    /// `bg.inverse`: filled primary buttons, hero marks.
    static let bgInverse = Color(light: RGBA(hex: 0x000000), dark: RGBA(hex: 0xFFFFFF))

    // MARK: Ink
    static let inkPrimary = Color(light: RGBA(hex: 0x000000), dark: RGBA(hex: 0xFFFFFF))
    static let inkSecondary = Color(light: RGBA(hex: 0x3C3C43, alpha: 0.60), dark: RGBA(hex: 0xEBEBF5, alpha: 0.60))
    /// Small labels on the bone-white sheet need stronger contrast than muted list text.
    static let inkDetail = Color(light: RGBA(hex: 0x66645F), dark: RGBA(hex: 0xC4C2BE))
    static let inkTertiary = Color(light: RGBA(hex: 0x3C3C43, alpha: 0.30), dark: RGBA(hex: 0xEBEBF5, alpha: 0.30))
    static let inkInverse = Color(light: RGBA(hex: 0xFFFFFF), dark: RGBA(hex: 0x000000))

    // MARK: Lines
    static let lineSubtle = Color(light: RGBA(hex: 0x3C3C43, alpha: 0.12), dark: RGBA(hex: 0x545458, alpha: 0.65))
    static let lineStrong = Color(light: RGBA(hex: 0x3C3C43, alpha: 0.24), dark: RGBA(hex: 0xEBEBF5, alpha: 0.28))

    // MARK: Sidebar (regular width)
    static let sidebarBg = bgCanvas
    static let sidebarField = bgInset
    static let sidebarSelection = bgInset
    static let sidebarInk = inkPrimary
    static let sidebarInkSecondary = inkSecondary
    static let sidebarLine = lineSubtle

    // MARK: Chart and pace fills
    static let chart = Color(light: RGBA(hex: 0x000000, alpha: 0.88), dark: RGBA(hex: 0xFFFFFF, alpha: 0.92))
    static let chartMuted = Color(light: RGBA(hex: 0x000000, alpha: 0.28), dark: RGBA(hex: 0xFFFFFF, alpha: 0.32))
    static let pace = Color(light: RGBA(hex: 0x000000, alpha: 0.70), dark: RGBA(hex: 0xFFFFFF, alpha: 0.80))
    static let paceTrack = Color(light: RGBA(hex: 0x000000, alpha: 0.10), dark: RGBA(hex: 0xFFFFFF, alpha: 0.14))
    /// Dotted comparison line (last month's pace).
    static let chartComparison = Color(light: RGBA(hex: 0x000000, alpha: 0.38), dark: RGBA(hex: 0xFFFFFF, alpha: 0.42))
    /// Strength of the comparison month's bar relative to the current month's, for tag hues and for neutral group ink.
    static let comparisonBarOpacity = 0.32
    static let neutralComparisonBarOpacity = 0.45
    /// Dashboard difference accent, matching the user's orange reference.
    static let spendingChange = Color(light: RGBA(hex: 0xFF5000), dark: RGBA(hex: 0xFF7F50))
    static let spendingBelow = Color(light: RGBA(hex: 0x00C805), dark: RGBA(hex: 0x00D64F))

}
