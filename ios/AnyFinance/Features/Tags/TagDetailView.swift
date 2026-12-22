import SwiftUI

/// One tag: its pill, this month's spend, and its recent transactions under caps date headers.
struct TagDetailView: View {
    let id: CategoryID

    @Environment(TagsViewModel.self) private var viewModel
    @Environment(AppState.self) private var appState

    var body: some View {
        if let detail = viewModel.detail(for: id) {
            content(detail)
        } else {
            EmptyStateView(
                title: "Tag not found",
                systemImage: Destination.tags.symbol,
                message: "Choose a tag from the list."
            )
        }
    }

    private func content(_ detail: TagDetailModel) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: AFSpace.s4) {
                    TagPill(detail.pill)
                    if detail.includesInSpending {
                        TagSpendingSummary(model: detail.trend)
                    } else {
                        Text("Excluded from totals")
                            .font(AFFont.callout)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                }
                .padding(.bottom, AFSpace.s4)
                .afTransactionRow()
            }

            if detail.sections.isEmpty {
                Section {
                    Text("No transactions with this tag yet.")
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkSecondary)
                        .afPlainRow()
                }
            }
            ForEach(detail.sections) { section in
                CapsHeader(section.title)
                    .afTransactionDateRow()
                ForEach(section.rows) { row in
                    TransactionItem(row: row)
                        .afTransactionRow()
                }
            }
        }
        .afTransactionList()
        .afPinnedPageTitle(detail.pill.name)
        // Title and symbol both, for the Duo vertical bar.
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    appState.tagEditor = .edit(detail.categoryID)
                } label: {
                    Label("Edit tag", systemImage: AFSymbol.edit)
                }
            }
        }
    }
}
