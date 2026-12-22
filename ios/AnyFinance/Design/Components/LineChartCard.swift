import SwiftUI

/// A `Card` with a headline block (amount, change pill, caption: whatever the screen passes as `header`), a
/// `MonoAreaChart`, and an optional footer (the range picker for net worth). Used by Accounts.
/// It formats nothing: every string arrives ready from a view model.
struct LineChartCard<Header: View, Footer: View>: View {
    let title: String
    let link: CardLink?
    let points: [BalancePoint]
    let comparison: [BalancePoint]
    let accessibilityTitle: String
    let chartHeight: CGFloat
    let emptyMessage: String?
    private let header: Header
    private let footer: Footer

    init(
        _ title: String,
        link: CardLink? = nil,
        points: [BalancePoint],
        comparison: [BalancePoint] = [],
        accessibilityTitle: String,
        chartHeight: CGFloat = 120,
        emptyMessage: String? = nil,
        @ViewBuilder header: () -> Header,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.link = link
        self.points = points
        self.comparison = comparison
        self.accessibilityTitle = accessibilityTitle
        self.chartHeight = chartHeight
        self.emptyMessage = emptyMessage
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        Card(title, link: link) {
            VStack(alignment: .leading, spacing: AFSpace.s12) {
                header
                MonoAreaChart(points: points, comparison: comparison, accessibilityTitle: accessibilityTitle)
                    .frame(height: chartHeight)
                    .overlay {
                        if let emptyMessage, points.count < 2 {
                            Text(emptyMessage)
                                .font(AFFont.footnote)
                                .foregroundStyle(AFColor.inkSecondary)
                        }
                    }
                footer
            }
        }
    }
}

extension LineChartCard where Footer == EmptyView {
    init(
        _ title: String,
        link: CardLink? = nil,
        points: [BalancePoint],
        comparison: [BalancePoint] = [],
        accessibilityTitle: String,
        chartHeight: CGFloat = 120,
        emptyMessage: String? = nil,
        @ViewBuilder header: () -> Header
    ) {
        self.init(
            title, link: link, points: points, comparison: comparison, accessibilityTitle: accessibilityTitle,
            chartHeight: chartHeight, emptyMessage: emptyMessage, header: header, footer: { EmptyView() }
        )
    }
}

#Preview("Line chart card") {
    LineChartCard(
        "Net worth",
        link: CardLink("Accounts") {},
        points: Timeframe.threeMonths.filter(PreviewData.snapshot.netWorthHistory),
        accessibilityTitle: "Net worth"
    ) {
        Text("$1,234,567").font(AFFont.title2)
    } footer: {
        RangePicker(selection: .constant(.threeMonths))
    }
    .padding()
    .background(AFColor.bgGrouped)
}
