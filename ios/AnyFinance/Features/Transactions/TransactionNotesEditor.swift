import SwiftUI

/// A small inline note below the bank description. Nothing is sent to the bank or AI.
struct TransactionNotesEditor: View {
    let id: TransactionID
    let savedNotes: String?
    @Environment(TransactionsViewModel.self) private var viewModel
    @State private var text = ""
    @State private var isEditing = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            if isEditing {
                Text("Notes").font(AFFont.footnote.weight(.medium)).foregroundStyle(AFColor.inkDetail)
                TextField("Add a note…", text: $text, axis: .vertical)
                    .font(AFFont.callout)
                    .lineLimit(1...6)
                    .focused($focused)
                    .accessibilityIdentifier("transaction-note-field")
                HStack(spacing: AFSpace.s16) {
                    Button(action: save) {
                        Text("Save")
                            .frame(minWidth: AFSpace.rowMinHeight, minHeight: AFSpace.rowMinHeight)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("save-transaction-note")
                    Button(role: .cancel) { isEditing = false } label: {
                        Text("Cancel")
                            .frame(minHeight: AFSpace.rowMinHeight)
                            .contentShape(Rectangle())
                    }
                    if isSaving { ProgressView() }
                }
                .font(AFFont.callout)
                .disabled(isSaving)
            } else {
                Button {
                    text = savedNotes ?? ""
                    isEditing = true
                    focused = true
                } label: {
                    VStack(alignment: .leading, spacing: AFSpace.s4) {
                        Text("Notes")
                            .font(AFFont.footnote.weight(.medium))
                            .foregroundStyle(AFColor.inkDetail)
                        Text(savedNotes ?? "Add a note…")
                            .font(AFFont.callout)
                            .foregroundStyle(savedNotes == nil ? AFColor.inkDetail : AFColor.inkPrimary)
                    }
                    .frame(maxWidth: .infinity, minHeight: AFSpace.rowMinHeight, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(savedNotes == nil ? "Add a note" : "Edit note: \(savedNotes ?? "")")
                .accessibilityIdentifier("transaction-note")
            }
        }
        .alert("Couldn’t save note", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await viewModel.setNotes(text, for: id)
                isEditing = false
            } catch { errorMessage = "Your note hasn’t been saved. Please try again." }
        }
    }
}
