import SwiftUI

/// Transactions list shared by both shells. Rows open a bottom sheet, retaining the page and its scroll position.
/// Sheet selection lives in AppState; this list doesn't observe it or rebuild when the sheet opens/closes.
struct TransactionsListView: View {
    @Environment(TransactionsViewModel.self) private var viewModel
    @Environment(SyncController.self) private var sync

    var body: some View {
        let sections = viewModel.sections
        List {
            ForEach(sections) { section in
                CapsHeader(section.title)
                    .afTransactionDateRow()
                ForEach(section.rows) { row in
                    TransactionItem(row: row)
                        .afTransactionRow()
                }
            }
        }
        .afTransactionList()
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            } else if sections.isEmpty {
                EmptyStateView(
                    title: "No transactions",
                    systemImage: Destination.transactions.symbol,
                    message: viewModel.emptyMessage
                )
            }
        }
        .refreshable { await sync.requestSync() }
    }

}
