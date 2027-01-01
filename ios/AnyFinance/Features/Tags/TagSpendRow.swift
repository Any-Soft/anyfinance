import SwiftUI

/// Individual tag amounts in two months, over a bar for each. Bars share a scale; they are not stacked
/// shares (transactions may have multiple tags).
struct TagSpendRow: View {
    let row: CategorySpendRow
    let columns: TagMonthColumns
    let maximum: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TagComparisonLine(row: row, columns: columns, showsBars: true)
            if row.includesInSpending {
                SpendingBars(current: row.amount, comparison: row.comparisonAmount, maximum: maximum, color: row.color.ink)
            }
        }
        .contentShape(Rectangle())
    }
}

/// dot, emoji, name ... this month, comparison month. Also draws the No tags bucket.
struct TagComparisonLine: View {
    let row: CategorySpendRow
    let columns: TagMonthColumns
    var showsBars = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if row.includesInSpending {
            TagMonthLine(columns: columns, current: row.amount, comparison: row.comparisonAmount,
                         showsBars: showsBars) { name }
        } else {
            HStack(spacing: AFSpace.s8) {
                name
                Spacer(minLength: AFSpace.s8)
                Text("Excluded")
                    .font(AFFont.caption)
                    .foregroundStyle(AFColor.inkSecondary)
            }
            .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.tagListRowHeight)
            .contentShape(Rectangle())
        }
    }

    private var name: some View {
        HStack(spacing: AFSpace.s8) {
            CategoryDot(color: row.color)
            Text(verbatim: row.emoji)
            Text(row.name)
                .font(AFFont.body)
                .foregroundStyle(AFColor.inkPrimary)
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
        }
    }
}
