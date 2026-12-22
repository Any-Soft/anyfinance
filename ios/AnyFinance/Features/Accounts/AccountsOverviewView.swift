import SwiftUI

/// Accounts grouped by type, with aligned balances and institution details on a flat canvas.
/// Compact: a tap pushes account detail. Regular: a tap pushes detail in the content column. `selection` is
/// `AppState.selectedAccountID` in both. Grouping and totals come from `AccountsViewModel`.
struct AccountsOverviewView: View {
    @Binding var selection: AccountID?

    @Environment(AccountsViewModel.self) private var viewModel
    @Environment(SyncController.self) private var sync

    var body: some View {
        List {
            ForEach(viewModel.groups) { group in
                Section {
                    ForEach(group.rows) { row in
                        Button {
                            selection = row.id
                        } label: {
                            AccountOverviewRow(model: row)
                        }
                        .buttonStyle(.plain)
                        .afPlainRow(selected: selection == row.id)
                        .contextMenu { AccountContextMenu(id: row.id, isHidden: row.isHidden) }
                    }
                } header: {
                    SectionHeader(group.title) {
                        AmountText(amount: group.total, kind: .balance, size: .small, isMuted: true)
                    }
                    .afContentInsets()
                }
            }

            // Hidden accounts stay accessible here so they can be unhidden.
            if !viewModel.hiddenRows.isEmpty {
                Section {
                    ForEach(viewModel.hiddenRows) { row in
                        Button {
                            selection = row.id
                        } label: {
                            AccountOverviewRow(model: row)
                        }
                        .buttonStyle(.plain)
                        .afPlainRow(selected: selection == row.id)
                        .contextMenu { AccountContextMenu(id: row.id, isHidden: row.isHidden) }
                        .swipeActions {
                            Button {
                                viewModel.setHidden(false, for: row.id)
                            } label: {
                                Label("Unhide", systemImage: AFSymbol.unhide)
                            }
                        }
                    }
                } header: {
                    SectionHeader("Hidden")
                        .afContentInsets()
                }
            }
        }
        .afPlainList()
        .accessibilityIdentifier("accounts-overview")
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            } else if viewModel.isEmpty {
                EmptyStateView(
                    title: "No accounts yet",
                    systemImage: Destination.accounts.symbol,
                    message: "Connect SimpleFIN or Plaid in Settings to see your accounts."
                )
            }
        }
        .refreshable { await sync.requestSync() }
    }
}
