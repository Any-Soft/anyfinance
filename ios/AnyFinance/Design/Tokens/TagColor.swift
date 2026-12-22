import SwiftUI

/// The 8-hue category / tag palette, design-spec §9.5. This is the ONLY chromatic color in the UI.
/// Used on tag pills (`TagPill`) and the 8 pt dot that identifies a category. Never for
/// net-worth change, utilization, or buttons. Do not add a ninth hue in v1.
enum TagColor: String, CaseIterable, Identifiable, Hashable, Sendable {
    case blue
    case teal
    case green
    case gold
    case orange
    case pink
    case purple
    case gray

    var id: String { rawValue }

    var displayName: String { rawValue.capitalized }

    /// Dot, pill label and (tinted) pill background color.
    var ink: Color {
        switch self {
        case .blue: Color(light: RGBA(hex: 0x0B57D0), dark: RGBA(hex: 0x7CABF7))
        case .teal: Color(light: RGBA(hex: 0x0F7B7B), dark: RGBA(hex: 0x5EEAD4))
        case .green: Color(light: RGBA(hex: 0x1B7F3B), dark: RGBA(hex: 0x5FCF7A))
        case .gold: Color(light: RGBA(hex: 0x8A5A00), dark: RGBA(hex: 0xF5C84C))
        case .orange: Color(light: RGBA(hex: 0xC93400), dark: RGBA(hex: 0xFF8A4C))
        case .pink: Color(light: RGBA(hex: 0xC0176A), dark: RGBA(hex: 0xFF7AB6))
        case .purple: Color(light: RGBA(hex: 0x6B3FA0), dark: RGBA(hex: 0xC9A4FF))
        case .gray: Color(light: RGBA(hex: 0x5C5C5C), dark: RGBA(hex: 0xC7C7CC))
        }
    }

    /// Pill background: ~22% tint of the ink color, so screens stay mostly black and white.
    var tint: Color { ink.opacity(0.22) }
}
