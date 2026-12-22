import SwiftUI

/// Range picker `1W 1M 3M YTD 1Y ALL`. Text-only; the selected range sits in a subtle inset capsule
/// (monochrome). Each target stays 44 pt tall.
struct RangePicker: View {
    @Binding var selection: Timeframe

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AFSpace.s4) { rangeButtons }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: AFSpace.s4), count: 3), spacing: 0) {
                rangeButtons
            }
        }
        .gesture(HorizontalControlGesture())
    }

    private var rangeButtons: some View {
        ForEach(Timeframe.allCases) { timeframe in
            let isSelected = timeframe == selection
            Button {
                selection = timeframe
            } label: {
                Text(timeframe.title)
                    .font(isSelected ? AFFont.caption.bold() : AFFont.caption)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 44)
                    .frame(maxWidth: .infinity, minHeight: AFSpace.timeframeChipHeight)
                    .foregroundStyle(isSelected ? AFColor.inkPrimary : AFColor.inkSecondary)
                    .background(isSelected ? AFColor.bgInset : Color.clear, in: Capsule())
                    // Keep a 44 pt touch target around the 28 pt chip.
                    .padding(.vertical, AFSpace.s8)
                    .contentShape(Rectangle())
            }
            // A custom style (not .automatic) so several buttons can live in one List row.
            .buttonStyle(RangeButtonStyle())
            .accessibilityLabel(timeframe.spokenTitle)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

private struct RangeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

#Preview("Range picker") {
    @Previewable @State var selection = Timeframe.month
    RangePicker(selection: $selection).padding()
}
