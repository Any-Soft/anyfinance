import SwiftUI

struct RecurringPaymentRow: View {
    @Environment(RecurringViewModel.self) private var model
    let payment: RecurringPayment

    var body: some View {
        if payment.transaction != nil {
            TransactionItem(row: payment.row, dateLabel: payment.dateLabel, showsRecurringMarker: false)
                .accessibilityIdentifier("paid-payment")
        } else {
            Button {
                model.selectedPayment = payment
            } label: {
                TransactionRow(model: payment.row, dateLabel: payment.dateLabel, isEstimate: payment.isEstimated)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("upcoming-payment")
        }
    }
}
