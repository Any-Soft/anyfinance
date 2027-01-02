import SwiftUI

/// A transaction summary, editable details, and the bank record.
/// Presented in a bottom sheet above the current screen at either width. Everything shown comes from `TransactionDetailModel`.
struct TransactionDetailView: View {
    let id: TransactionID

    @Environment(TransactionsViewModel.self) private var viewModel
    @Environment(\.openURL) private var openURL
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(RecurringViewModel.self) private var recurring
    @State private var scheduleEditor: RecurringSeries?
    @State private var isEditingTags = false
    @State private var dateDraft: TransactionDateDraft?
    @State private var ruleEditor: RuleEditorTarget?
    @State private var splitwiseSheet: SplitwiseAddSheet?
    @State private var confirmingAddAgain = false
    @State private var confirmingRemove = false

    var body: some View {
        if let detail = viewModel.detail(for: id) {
            content(detail)
        } else {
            EmptyStateView(
                title: "Transaction not found",
                systemImage: Destination.transactions.symbol,
                message: "It may have been removed by a sync."
            )
        }
    }

    private func content(_ detail: TransactionDetailModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                summary(detail)
                accountAndType(detail)
                    .padding(.top, AFSpace.s4)
                tagsButton(detail)
                    .padding(.top, AFSpace.s8)
                appliedRule(detail)
                splitwiseBlock(detail)
                if let description = detail.originalDescription {
                    VStack(alignment: .leading, spacing: AFSpace.s4) {
                        Text("Original description")
                            .font(AFFont.footnote.weight(.medium))
                            .foregroundStyle(AFColor.inkDetail)
                        Text(description)
                            .font(AFFont.subhead.weight(.regular))
                            .foregroundStyle(AFColor.inkDetail)
                            .textSelection(.enabled)
                    }
                    .padding(.top, AFSpace.s16)
                }
                TransactionNotesEditor(id: detail.id, savedNotes: detail.notes)
                    .padding(.top, AFSpace.s12)
            }
            .frame(maxWidth: AFLayout.readingMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .scenePadding(.horizontal)
            .padding(.top, verticalEdge == nil ? AFSpace.s8 : AFSpace.s24)
            .padding(.bottom, AFSpace.s12)
        }
        .accessibilityIdentifier("transaction-detail")
        .accessibilityLabel(detail.heading)
        .ignoresSafeArea(.container, edges: verticalEdge == nil ? [] : .top)
        .background(AFColor.bgGrouped)
        .sheet(isPresented: $isEditingTags) {
            TagPickerSheet(id: id, picker: viewModel.tagPicker(for: id))
        }
        .sheet(item: $dateDraft) { TransactionDateEditor(draft: $0) }
        .sheet(item: $scheduleEditor) { PaymentScheduleEditor(series: $0) }
        .sheet(item: $ruleEditor) { RuleEditorSheet(target: $0) }
        .sheet(item: $splitwiseSheet) { sheet in
            switch sheet {
            case .api(let model):
                SplitwiseSheet(model: model) { reason in
                    splitwiseSheet = .manual(viewModel.manualSheet(carrying: model, reason: reason))
                }
            case .manual(let model):
                SplitwiseManualSheet(model: model)
            }
        }
        .confirmationDialog("Add to Splitwise again?", isPresented: $confirmingAddAgain, titleVisibility: .visible) {
            Button("Add again") {
                splitwiseSheet = viewModel.beginSplitwiseAddSheet(detail.id, confirmedAddAgain: true)
            }
        } message: {
            Text("This is already in Splitwise. Adding it again creates a second expense. The first stays in Splitwise until you remove it, and only the new one is tracked here.")
        }
        .confirmationDialog("Remove from Splitwise?", isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button("Remove from Splitwise", role: .destructive) {
                Task { await viewModel.removeFromSplitwise(detail.id) }
            }
        } message: {
            Text("Deletes the expense in Splitwise for everyone in it.")
        }
        .alert(
            "Splitwise",
            isPresented: Binding(get: { viewModel.splitwiseMessage != nil }, set: { if !$0 { viewModel.splitwiseMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.splitwiseMessage ?? "")
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create rule", systemImage: AFSymbol.createRule) {
                    if let draft = viewModel.ruleDraft(for: id) {
                        ruleEditor = RuleEditorTarget(draft: draft)
                    }
                }
                .accessibilityIdentifier("transaction-create-rule")
            }
            if recurring.canTrack(id) {
                ToolbarItem(placement: .primaryAction) {
                    let tracked = recurring.isRecurring(id)
                    Button(tracked ? "Edit recurring schedule" : "Mark as recurring",
                           systemImage: tracked ? AFSymbol.recurringActive : AFSymbol.recurring) {
                        scheduleEditor = recurring.editor(for: id)
                    }
                    .accessibilityIdentifier("transaction-recurring")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if detail.splitwise.isLinked {
                    Menu {
                        splitwiseActions(detail)
                    } label: {
                        Label("In Splitwise", systemImage: AFSymbol.splitwise)
                    }
                } else {
                    Button {
                        splitwiseSheet = viewModel.beginSplitwiseAddSheet(detail.id)
                    } label: {
                        Label("Add to Splitwise", systemImage: AFSymbol.splitwiseAdd)
                    }
                    .disabled(!detail.splitwise.canAdd)
                }
            }
        }
    }

    private func summary(_ detail: TransactionDetailModel) -> some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                dateButton(detail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if detail.isPending {
                    Label("Pending", systemImage: AFSymbol.pending)
                        .font(AFFont.footnote.weight(.medium))
                        .layoutPriority(1)
                }
            }
            .foregroundStyle(AFColor.inkDetail)

            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                Text(detail.merchant)
                    .font(AFFont.title2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                AmountText(amount: detail.amount, kind: detail.amountKind, size: .title,
                           currencyCode: detail.currencyCode, isMuted: detail.isPending)
                    .layoutPriority(1)
                    .accessibilityIdentifier("transaction-detail-amount")
            }
        }
    }

    /// Reads as plain text. The tap area extends past the line of text without moving anything around it.
    private func dateButton(_ detail: TransactionDetailModel) -> some View {
        Button {
            dateDraft = viewModel.dateDraft(for: id)
        } label: {
            Label(detail.dateText, systemImage: AFSymbol.calendar)
                .font(AFFont.subhead.weight(.regular))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, AFSpace.s12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -AFSpace.s12)
        .accessibilityLabel("Transaction date")
        .accessibilityValue(detail.dateText)
        .accessibilityHint("Changes the date")
        .accessibilityIdentifier("transaction-date")
    }

    /// Keep both controls intact when a long account name or larger text needs a second row.
    private func accountAndType(_ detail: TransactionDetailModel) -> some View {
        let account = Button {
            viewModel.openAccount(detail.accountID)
        } label: {
            AccountChip(name: detail.accountName, mask: detail.accountMask)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens account details")
        .accessibilityIdentifier("transaction-account")
        let type = TransactionTypePicker(id: id, kind: detail.kind)

        return ViewThatFits(in: .horizontal) {
            HStack(spacing: AFSpace.s8) {
                account
                Spacer(minLength: 0)
                type
            }
            VStack(alignment: .leading, spacing: AFSpace.s8) {
                account
                type
            }
        }
    }

    private func tagsButton(_ detail: TransactionDetailModel) -> some View {
        Button {
            isEditingTags = true
        } label: {
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                if detail.tags.isEmpty {
                    Label("Add tags", systemImage: AFSymbol.tag)
                        .font(AFFont.callout)
                } else {
                    Text("Tags")
                        .font(AFFont.footnote.weight(.medium))
                        .foregroundStyle(AFColor.inkDetail)
                    TagFlow(tags: detail.tags)
                }
            }
            .frame(maxWidth: .infinity, minHeight: AFSpace.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(detail.tags.isEmpty ? "Add tags" : "Edit tags")
        .accessibilityValue(detail.tags.map(\.name).joined(separator: ", "))
        .accessibilityIdentifier("detail-edit-tags")
    }

    @ViewBuilder private func appliedRule(_ detail: TransactionDetailModel) -> some View {
        ForEach(detail.appliedRules, id: \.label) { applied in
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                Text(applied.label)
                    .font(AFFont.footnote.weight(.medium))
                    .foregroundStyle(AFColor.inkDetail)
                if let rule = applied.rule {
                    Button(viewModel.ruleTitle(rule), systemImage: AFSymbol.rules) {
                        ruleEditor = RuleEditorTarget(rule: rule)
                    }
                    .accessibilityIdentifier("transaction-applied-rule")
                } else {
                    Text(applied.title)
                        .foregroundStyle(AFColor.inkDetail)
                        .accessibilityIdentifier("transaction-applied-rule")
                }
            }
            .font(AFFont.callout)
            .padding(.top, AFSpace.s12)
        }
    }

    // MARK: Splitwise

    /// Keep status in the body; the native toolbar owns Splitwise actions.
    @ViewBuilder private func splitwiseBlock(_ detail: TransactionDetailModel) -> some View {
        if detail.splitwise.summary != nil || detail.splitwise.note != nil {
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                if let summary = detail.splitwise.summary {
                    Label(summary, systemImage: AFSymbol.splitwise)
                        .foregroundStyle(AFColor.inkPrimary)
                }
                if let note = detail.splitwise.note {
                    Text(note)
                        .foregroundStyle(AFColor.inkSecondary)
                }
            }
            .font(AFFont.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, AFSpace.s12)
        }
    }

    /// Menu items for the toolbar (linked state).
    @ViewBuilder private func splitwiseActions(_ detail: TransactionDetailModel) -> some View {
        if detail.splitwise.isManual {
            Button { viewModel.openSplitwiseApp() } label: { Label("Open Splitwise", systemImage: AFSymbol.openExternal) }
            Button { addAgain(detail) } label: { Label("Add again", systemImage: AFSymbol.splitwiseAdd) }
            Button { viewModel.unmarkSplitwise(detail.id) } label: { Label("Unmark", systemImage: AFSymbol.remove) }
        } else {
            if let url = detail.splitwise.expenseURL {
                Button { openURL(url) } label: { Label("Open in Splitwise", systemImage: AFSymbol.openExternal) }
            }
            Button { addAgain(detail) } label: { Label("Add again", systemImage: AFSymbol.splitwiseAdd) }
                .disabled(!detail.splitwise.canAddAgain)
            Button(role: .destructive) { confirmingRemove = true } label: {
                Label("Remove from Splitwise", systemImage: AFSymbol.remove)
            }
            .disabled(!detail.splitwise.canRemove || viewModel.isRemovingFromSplitwise)
        }
    }

    /// An API link asks first (it makes a second expense); a manual link just reopens the by-hand sheet.
    private func addAgain(_ detail: TransactionDetailModel) {
        if detail.splitwise.isManual {
            splitwiseSheet = viewModel.beginSplitwiseAddSheet(detail.id, confirmedAddAgain: true)
        } else {
            confirmingAddAgain = true
        }
    }
}

#Preview("Transaction detail") {
    TransactionDetailPreviewHost()
}

private struct TransactionDetailPreviewHost: View {
    @State private var appState = AppState()
    @State private var store = PreviewData.store()
    @State private var splitwise = PreviewSplitwise.connected()

    var body: some View {
        let models = FeatureModels(store: store, appState: appState, splitwise: splitwise)
        NavigationStack {
            TransactionDetailView(id: store.transactions[0].id)
        }
        .featureModels(models)
        .environment(appState)
        .environment(store)
    }
}
