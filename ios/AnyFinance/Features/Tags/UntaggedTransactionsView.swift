import SwiftUI

/// The No tags bucket is a live transaction list, not an editable tag.
struct UntaggedTransactionsView: View {
    @Environment(TagsViewModel.self) private var viewModel
    @Environment(SyncController.self) private var sync

    var body: some View {
        let sections = viewModel.untaggedSections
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
        .accessibilityIdentifier("untagged-transactions")
        .afPinnedPageTitle(Category.uncategorizedName)
        .refreshable { await sync.requestSync() }
        .overlay {
            if sections.isEmpty {
                EmptyStateView(
                    title: "No untagged transactions",
                    systemImage: Destination.tags.symbol,
                    message: "Transactions without tags will appear here."
                )
            }
        }
    }
}
