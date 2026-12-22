import Charts
import SwiftUI

/// A thin, independently scaled comparison bar for a tag or group.
struct SpendingBar: View {
    let amount: Decimal
    let maximum: Decimal
    let color: Color

    var body: some View {
        if amount != 0 {
            Chart {
                BarMark(x: .value("Amount", Double(truncating: amount.magnitude as NSDecimalNumber)))
                    .foregroundStyle(color)
                    .cornerRadius(AFSpace.s4)
            }
            .chartXScale(domain: 0...Double(truncating: max(maximum, amount.magnitude) as NSDecimalNumber))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(height: AFSpace.s4)
            .accessibilityHidden(true)
        }
    }
}
