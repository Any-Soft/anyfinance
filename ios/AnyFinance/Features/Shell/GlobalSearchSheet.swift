import SwiftUI

/// Global search: opened from the native floating Search action at either width.
/// Matching and grouping are `SearchViewModel`'s job; tapping a result opens it and closes the sheet.
struct GlobalSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(RecurringViewModel.self) private var recurring
    @Environment(SearchViewModel.self) private var viewModel
    @State private var query = ""
    @State private var searchIsActive = false

    var body: some View {
        let accounts = viewModel.accountRows(matching: query)
        let sections = viewModel.transactionSections(matching: query)
        let isEmptyQuery = viewModel.trimmed(query).isEmpty
        NavigationStack {
            List {
                if !accounts.isEmpty {
                    Section {
                        ForEach(accounts) { row in
                            Button {
                                viewModel.openAccount(row.id)
                                dismiss()
                            } label: {
                                AccountRow(model: row)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .afListRow()
                        }
                    } header: {
                        SectionHeader("Accounts")
                    }
                }
                ForEach(sections) { section in
                    Section {
                        ForEach(section.rows) { row in
                            Button {
                                viewModel.openTransaction(row.id)
                                dismiss()
                            } label: {
                                TransactionRow(model: row, isRecurring: recurring.isRecurring(row.id))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .afListRow()
                        }
                    } header: {
                        CapsHeader(section.title)
                    }
                }
            }
            .afGroupedList()
            .overlay {
                if isEmptyQuery {
                    EmptyStateView(
                        title: "Search",
                        systemImage: AFSymbol.search,
                        message: "Find transactions, tags and accounts."
                    )
                } else if accounts.isEmpty && sections.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, isPresented: $searchIsActive, prompt: "Transactions, tags and accounts")
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: AFSymbol.close)
                    }
                    .accessibilityIdentifier("close-search")
                }
            }
        }
        .afSheetHorizontalBars()
        .onAppear {
            query = appState.consumeSearchText()
            searchIsActive = true
        }
    }
}
