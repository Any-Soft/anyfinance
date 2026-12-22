import SwiftUI

/// Shared interaction on Dashboard, Transactions, and account/tag details.
struct TransactionItem: View {
    let row: TransactionRowModel
    var dateLabel: String?
    var showsRecurringMarker = true
    @Environment(AppState.self) private var appState
    @Environment(RecurringViewModel.self) private var recurring

    var body: some View {
        TransactionRow(model: row, dateLabel: dateLabel,
                       isRecurring: showsRecurringMarker && recurring.isRecurring(row.id),
                       onEditTags: { appState.transactionTagEditorID = row.id })
            .contentShape(Rectangle())
            .onTapGesture { appState.openTransaction(row.id) }
            .accessibilityAction(named: "Open transaction") { appState.openTransaction(row.id) }
            .accessibilityIdentifier("transaction-row-\(row.id.rawValue)")
    }
}
