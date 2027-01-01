import SwiftUI

/// The same comparison and hold-to-inspect behavior as Dashboard, in a compact tag-sized plot. The Tags list shows both
/// months' totals; a tag's detail shows one.
struct TagSpendingSummary: View {
    let model: MonthlySpendingCardModel
    var showsBothMonths = false
    @State private var selectedDay: Double?

    var body: some View {
        let selected = selectedDay.flatMap { model.selection(at: $0) }
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if showsBothMonths {
                    TagMonthTotals(model: model, selection: selected)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        MonthlyAmount(amount: selected?.displayTotal ?? model.total, metric: model.metric, size: .title)
                        Spacer(minLength: AFSpace.s8)
                        Text(selected?.displayDateLabel ?? "This month")
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                }
            }
            .padding(.bottom, AFSpace.s8)
            MonthlySpendingChart(days: model.days, selected: selected, selectedDay: $selectedDay, metric: model.metric,
                                 accessibilityID: "tag-spending-chart")
                .frame(height: AFLayout.tagChartHeight)
            SpendingLegend(model: model)
            if showsBothMonths { Divider() }
        }
        .onChange(of: model.comparisonMonth) { selectedDay = nil }
        .onChange(of: model.metric) { selectedDay = nil }
    }
}
