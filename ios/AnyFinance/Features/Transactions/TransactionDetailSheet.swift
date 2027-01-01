import SwiftUI

/// Transaction inspection stays above the originating page and survives folding with the adaptive shell.
struct TransactionDetailSheet: View {
    let id: TransactionID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(TransactionsViewModel.self) private var viewModel
    @State private var confirmingDelete = false
    @State private var isDeleting = false
    @State private var deletionFailed = false

    var body: some View {
        NavigationStack {
            TransactionDetailView(id: id)
                .disabled(isDeleting)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: AFSymbol.close) { dismiss() }
                            .accessibilityIdentifier("close-transaction")
                            .disabled(isDeleting)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button("Delete transaction", systemImage: AFSymbol.delete, role: .destructive) {
                            confirmingDelete = true
                        }
                        .accessibilityIdentifier("delete-transaction")
                        .disabled(isDeleting)
                    }
                }
        }
        .afSheetHorizontalBars()
        .confirmationDialog("Delete transaction?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete transaction", role: .destructive) { delete() }
                .accessibilityIdentifier("confirm-delete-transaction")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes this transaction from AnyFinance and keeps it from returning on sync. Your bank account and any Splitwise expense stay unchanged.")
        }
        .alert("Couldn’t delete transaction", isPresented: $deletionFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The transaction hasn’t been deleted. Please try again.")
        }
        .interactiveDismissDisabled(isDeleting)
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(AFColor.bgCanvas)
    }

    private func delete() {
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await viewModel.deleteTransaction(id)
            } catch {
                deletionFailed = true
            }
        }
    }
}
