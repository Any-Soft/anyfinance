import SwiftUI

/// Arrow + percent in a monochrome capsule ("↗ 7.07%"). Direction is the arrow, never a color.
struct ChangePill: View {
    let isIncrease: Bool
    let text: String

    var body: some View {
        HStack(spacing: AFSpace.s4) {
            Image(systemName: isIncrease ? AFSymbol.up : AFSymbol.down)
                .imageScale(.small)
            Text(text)
        }
        .font(AFFont.amountSmall)
        .foregroundStyle(AFColor.inkPrimary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, AFSpace.s12)
        .frame(minHeight: AFSpace.tagHeight)
        .background(AFColor.bgInset, in: Capsule())
    }
}

/// The Net worth card: value, % change pill, line chart, range picker. Used on the Dashboard (with an "ACCOUNTS ↗"
/// link) and on the Accounts overview (no link). The summary is computed by a view model; this only draws it.
struct NetWorthCard: View {
    let summary: NetWorthSummary
    @Binding var timeframe: Timeframe
    var link: CardLink?
    var chartHeight: CGFloat = AFLayout.netWorthChartHeight

    var body: some View {
        LineChartCard(
            "Net worth",
            link: link,
            points: summary.points,
            accessibilityTitle: "Net worth over \(summary.timeframe.spokenTitle)",
            chartHeight: chartHeight,
            emptyMessage: "History builds up as you sync."
        ) {
            VStack(spacing: AFSpace.s8) {
                AmountText(amount: summary.value, kind: .balance, size: .hero)
                ChangePill(isIncrease: summary.isIncrease, text: summary.pillText)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(summary.accessibilitySummary)
        } footer: {
            RangePicker(selection: $timeframe)
        }
    }
}

#Preview("Net worth card") {
    @Previewable @State var timeframe = Timeframe.threeMonths
    NetWorthCard(
        summary: NetWorthSummary(
            value: PreviewData.store().netWorth, history: PreviewData.snapshot.netWorthHistory, timeframe: timeframe
        ),
        timeframe: $timeframe,
        link: CardLink("Accounts") {}
    )
    .padding()
    .background(AFColor.bgGrouped)
}
