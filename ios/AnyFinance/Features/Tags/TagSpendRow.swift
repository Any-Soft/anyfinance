import Charts
import SwiftUI

/// Individual tag amounts on a shared scale, not stacked shares (transactions may have multiple tags).
struct TagSpendRow: View {
    let row: CategorySpendRow
    let maximum: Decimal

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CategorySpendLine(row: row)
            SpendingBar(amount: row.amount, maximum: maximum, color: row.color.ink)
        }
        .contentShape(Rectangle())
    }
}
