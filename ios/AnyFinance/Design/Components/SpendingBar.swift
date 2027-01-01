import SwiftUI

/// Two thin bars for a tag or group: this month, solid, over the comparison month in a lighter tint of the same color.
/// Both start at zero and share `maximum`. A month without an amount leaves its line empty, so the other bar keeps its
/// place; when neither month has one, nothing is drawn.
struct SpendingBars: View {
    let current: Decimal
    let comparison: Decimal
    /// The largest magnitude in either month among the bars being compared.
    let maximum: Decimal
    let color: Color
    var comparisonOpacity = AFColor.comparisonBarOpacity

    var body: some View {
        if Self.isVisible(current: current, comparison: comparison) {
            VStack(spacing: AFSpace.comparisonBarGap) {
                SpendingBarMark(fraction: Self.fraction(of: current, maximum: maximum), color: color)
                SpendingBarMark(fraction: Self.fraction(of: comparison, maximum: maximum), color: color,
                                comparisonOpacity: comparisonOpacity)
            }
            .accessibilityHidden(true)
        }
    }

    static func isVisible(current: Decimal, comparison: Decimal) -> Bool { current != 0 || comparison != 0 }

    /// The share of the full width an amount takes, by magnitude.
    static func fraction(of amount: Decimal, maximum: Decimal) -> Double {
        let scale = max(maximum.magnitude, amount.magnitude)
        guard scale > 0 else { return 0 }
        return Double(truncating: (amount.magnitude / scale) as NSDecimalNumber)
    }
}

/// One bar, also used as the swatch beside a month heading. With Differentiate Without Color the comparison month is
/// dashed at full strength, like its line in the chart, instead of lighter.
struct SpendingBarMark: View {
    var fraction = 1.0
    let color: Color
    /// nil for the current month.
    var comparisonOpacity: Double?

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        Group {
            if comparisonOpacity != nil, differentiateWithoutColor {
                SpendingBarLine(fraction: fraction)
                    .stroke(color, style: StrokeStyle(lineWidth: AFSpace.comparisonBarHeight,
                                                      dash: [AFSpace.s4, AFSpace.comparisonBarGap]))
            } else {
                SpendingBarShape(fraction: fraction)
                    .fill(color.opacity(comparisonOpacity ?? 1))
            }
        }
        .frame(height: AFSpace.comparisonBarHeight)
    }
}

private struct SpendingBarShape: Shape {
    let fraction: Double

    func path(in rect: CGRect) -> Path {
        guard fraction > 0 else { return Path() }
        let bar = CGRect(x: rect.minX, y: rect.minY, width: rect.width * fraction, height: rect.height)
        return Path(roundedRect: bar, cornerRadius: min(bar.width, bar.height) / 2)
    }
}

private struct SpendingBarLine: Shape {
    let fraction: Double

    func path(in rect: CGRect) -> Path {
        guard fraction > 0 else { return Path() }
        return Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * fraction, y: rect.midY))
        }
    }
}
