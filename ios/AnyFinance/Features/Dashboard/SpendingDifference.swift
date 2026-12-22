import SwiftUI

struct SpendingDifference: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selection: SpendingChartSelection

    var body: some View {
        if let delta = selection.deltaValue {
            HStack(spacing: AFSpace.s8) {
                Image(systemName: selection.directionSymbol)
                    .font(AFFont.footnote)
                    .accessibilityHidden(true)
                Text(selection.differenceText())
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText(value: abs(delta)))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.16, extraBounce: 0), value: delta)
            }
            .foregroundStyle(delta == 0 ? AFColor.inkSecondary : selection.isImprovement ? AFColor.spendingBelow : AFColor.spendingChange)
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}
