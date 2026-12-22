import SwiftUI

/// A persisted type choice, separate from the transaction's tags.
struct TransactionTypePicker: View {
    let id: TransactionID
    let kind: TransactionKind
    @Environment(TransactionsViewModel.self) private var viewModel
    @State private var isSaving = false
    @State private var showsSaveError = false

    var body: some View {
        Menu {
            ForEach(TransactionKind.allCases, id: \.self) { choice in
                Button {
                    save(choice)
                } label: {
                    if choice == kind { Label(choice.title, systemImage: AFSymbol.confirm) }
                    else { Text(choice.title) }
                }
                .accessibilityIdentifier("transaction-type-\(choice.rawValue)")
            }
        } label: {
            HStack(spacing: AFSpace.s4) {
                Text(kind.title)
                Image(systemName: AFSymbol.expand)
                    .font(AFFont.caption)
            }
            .transactionChip()
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .accessibilityLabel("Transaction type")
        .accessibilityValue(kind.title)
        .accessibilityIdentifier("transaction-type")
        .alert("Couldn’t change type", isPresented: $showsSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The transaction type hasn’t changed. Please try again.")
        }
    }

    private func save(_ choice: TransactionKind) {
        guard choice != kind, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do { try await viewModel.setTransactionKind(choice, for: id) }
            catch { showsSaveError = true }
        }
    }
}
