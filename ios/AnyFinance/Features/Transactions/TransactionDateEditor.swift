import SwiftUI

/// Moves a transaction to another day in AnyFinance. The bank's own date is kept and can be restored.
struct TransactionDateEditor: View {
    @Environment(TransactionsViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Seeded once when the sheet opens, so a sync never replaces an unsaved choice.
    @State private var draft: TransactionDateDraft
    @State private var isSaving = false
    @State private var saveFailed = false

    init(draft: TransactionDateDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: AFSpace.s16) {
                    DatePicker("Transaction date", selection: $draft.selection, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        // The selected day stays readable in both appearances, unlike the near-white dark-mode tint.
                        .tint(AFColor.controlOn)
                        .environment(\.calendar, draft.calendar)
                        .environment(\.timeZone, draft.calendar.timeZone)
                        .environment(\.locale, draft.locale)
                        .accessibilityIdentifier("transaction-date-picker")
                    if let originalDateText = draft.originalDateText {
                        original(originalDateText)
                    }
                }
                .frame(maxWidth: AFLayout.readingMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .scenePadding(.horizontal)
                .padding(.vertical, AFSpace.s8)
                .disabled(isSaving)
            }
            .background(AFColor.bgCanvas)
            .navigationTitle("Edit date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: AFSymbol.close) { dismiss() }
                        .disabled(isSaving)
                        .accessibilityIdentifier("cancel-transaction-date")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: AFSymbol.confirm, action: save)
                        .disabled(!draft.hasChanges || isSaving)
                        .accessibilityIdentifier("save-transaction-date")
                }
            }
        }
        .afSheetHorizontalBars()
        .alert("Couldn’t save date", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The transaction date hasn’t changed. Please try again.")
        }
        .interactiveDismissDisabled(isSaving)
        // A full month needs more than the medium detent.
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.fraction(0.75), .large])
        .presentationBackground(AFColor.bgCanvas)
    }

    /// The bank's date beside its reset action, or above it when they don't fit on one line.
    private func original(_ text: String) -> some View {
        let date = VStack(alignment: .leading, spacing: AFSpace.s4) {
            Text("Original date")
                .font(AFFont.footnote.weight(.medium))
                .foregroundStyle(AFColor.inkDetail)
            Text(text)
                .font(AFFont.callout)
                .foregroundStyle(AFColor.inkPrimary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("transaction-original-date")
        let reset = Button {
            draft.resetToOriginal()
            AccessibilityNotification.Announcement("\(text) selected").post()
        } label: {
            Text("Reset to Original")
                .font(AFFont.callout)
                .frame(minHeight: AFSpace.rowMinHeight)
                .contentShape(Rectangle())
        }
        .disabled(!draft.canReset)
        .accessibilityHint("Selects the original date. Save to apply it.")
        .accessibilityIdentifier("reset-transaction-date")

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AFSpace.s16) {
                date
                Spacer(minLength: 0)
                reset
            }
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                date
                reset
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await viewModel.saveDate(draft)
                dismiss()
            } catch { saveFailed = true }
        }
    }
}
