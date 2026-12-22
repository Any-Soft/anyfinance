import SwiftUI

struct SpendingLegend: View {
    @Environment(AppState.self) private var appState
    let model: MonthlySpendingCardModel

    var body: some View {
        HStack(spacing: AFSpace.s16) {
            label(model.monthName, previous: false)
            Menu {
                Picker("Compare with", selection: Binding(
                    get: { model.comparisonMonth.id },
                    set: { appState.spendingComparisonMonth = $0 == model.comparisonMonths.first?.id ? nil : $0 }
                )) {
                    ForEach(model.comparisonMonths) { month in
                        Text(month.name).tag(month.id)
                    }
                }
            } label: {
                label(model.previousMonthName, previous: true)
                    .frame(minHeight: AFSpace.rowMinHeight)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("Compare with")
            .accessibilityValue(model.previousMonthName)
            .accessibilityIdentifier("spending-comparison-month")
            Spacer(minLength: 0)
            metricMenu
        }
    }

    private var metricMenu: some View {
        Menu {
            Section(model.monthName) {
                ForEach(SpendingMetric.allCases) { metric in
                    Button {
                        appState.spendingMetric = metric
                    } label: {
                        Text(model.menuTitle(for: metric))
                        if model.metric == metric { Image(systemName: AFSymbol.confirm) }
                    }
                }
            }
        } label: {
            Image(systemName: AFSymbol.overflow)
                .font(AFFont.headline)
                .foregroundStyle(AFColor.inkPrimary)
                .frame(minWidth: AFSpace.rowMinHeight, minHeight: AFSpace.rowMinHeight, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("Monthly totals")
        .accessibilityValue(model.metric.title)
        .accessibilityIdentifier("spending-metric-menu")
    }

    private func label(_ name: String, previous: Bool) -> some View {
        HStack(spacing: AFSpace.s8) {
            UnevenRoundedRectangle()
                .stroke(style: StrokeStyle(lineWidth: 2, dash: previous ? [3, 3] : []))
                .frame(width: AFSpace.s16, height: 1)
                .accessibilityHidden(true)
            Text(name)
            if previous {
                Image(systemName: AFSymbol.expand)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .font(AFFont.caption)
        .foregroundStyle(previous ? AFColor.inkSecondary : AFColor.inkPrimary)
    }
}
