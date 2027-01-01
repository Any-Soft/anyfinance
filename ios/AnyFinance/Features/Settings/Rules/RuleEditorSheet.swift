import SwiftUI

struct RuleEditorSheet: View {
    let target: RuleEditorTarget
    @Environment(FinanceStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var draft: RuleDraft
    @State private var historyChoice: Bool?
    @State private var isSaving = false
    @State private var isChoosingTags = false
    @State private var isDeleting = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    init(target: RuleEditorTarget) {
        self.target = target
        _draft = State(initialValue: target.draft)
    }

    private var isEditing: Bool { target.rule != nil }
    private var isValid: Bool { draft.rule != nil && draft.categoryIDs.allSatisfy { store.category($0) != nil } }
    private var applyToExisting: Bool { historyChoice ?? (draft.kind != nil) }

    var body: some View {
        NavigationStack {
            List {
                SettingsSection {
                    if dynamicTypeSize.isAccessibilitySize {
                        matchByPicker.pickerStyle(.menu).afSettingsRow()
                    } else {
                        matchByPicker.pickerStyle(.segmented).afSettingsRow()
                    }
                    if draft.matchBy.usesAccount {
                        NavigationLink {
                            RuleAccountSelectionView(selection: $draft.accountIDs, accounts: store.accounts)
                        } label: {
                            LabeledContent("Accounts & cards", value: draft.accountSummary(in: store.accounts))
                        }
                        .accessibilityIdentifier("rule-accounts")
                        .afSettingsRow()
                    }
                    if draft.matchBy.usesTitle {
                        Picker("Title match", selection: $draft.match) {
                            ForEach(CategorizationRule.Match.allCases) { Text($0.title).tag($0) }
                        }
                        .accessibilityIdentifier("rule-match")
                        .afSettingsRow()
                        TextField("Title or description", text: $draft.pattern)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("rule-pattern")
                            .afSettingsRow()
                    }
                } header: {
                    SectionHeader("Match by")
                } footer: {
                    Text(draft.matchBy.explanation)
                }
                SettingsSection {
                    Picker("Transaction type", selection: $draft.kind) {
                        Text("Unchanged").tag(nil as TransactionKind?)
                        ForEach(TransactionKind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(Optional(kind))
                        }
                    }
                    .accessibilityIdentifier("rule-type")
                    .afSettingsRow()
                    Button { isChoosingTags = true } label: {
                        HStack(spacing: AFSpace.s8) {
                            if draft.categoryIDs.isEmpty {
                                Text("Tags")
                                Spacer()
                                Text("Unchanged").foregroundStyle(AFColor.inkSecondary)
                            } else {
                                TagFlow(tags: draft.categoryIDs.compactMap { store.category($0) }.map(TagPillModel.init(category:)))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Image(systemName: AFSymbol.expand)
                                .font(AFFont.caption)
                                .foregroundStyle(AFColor.inkSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(store.categories.isEmpty && draft.categoryIDs.isEmpty)
                    .accessibilityIdentifier("rule-tag")
                    .afSettingsRow()
                } header: {
                    SectionHeader("Actions")
                } footer: {
                    if draft.kind == nil && draft.categoryIDs.isEmpty {
                        Text("Choose a transaction type, tags, or both.")
                    }
                }
                previewSection
                if isEditing {
                    SettingsSection {
                        Button("Delete rule", systemImage: AFSymbol.delete, role: .destructive) { confirmingDelete = true }
                            .afSettingsRow()
                    }
                }
            }
            .afSettingsList()
            .accessibilityIdentifier("rule-editor-list")
            .disabled(isSaving || isDeleting)
            .navigationTitle(isEditing ? "Edit rule" : "New rule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: AFSymbol.close) { dismiss() }
                        .disabled(isSaving || isDeleting)
                        .accessibilityIdentifier("cancel-rule")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save rule", systemImage: AFSymbol.confirm) { save() }
                        .disabled(!isValid || isSaving || isDeleting)
                        .accessibilityIdentifier("save-rule")
                }
            }
            .sheet(isPresented: $isChoosingTags) {
                TagSelectionSheet(selection: draft.categoryIDs, categories: store.categories,
                                  emptyChoice: TagPillModel(emoji: "–", name: "Keep existing tags", color: .gray)) {
                    draft.categoryIDs = $0
                }
            }
            .confirmationDialog("Delete rule?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete rule", role: .destructive) { delete() }
            } message: {
                Text("Existing transactions will keep their types and tags.")
            }
            .alert("Couldn’t save changes", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            } message: { Text(errorMessage ?? "Please try again.") }
        }
        .afSheetHorizontalBars()
        .interactiveDismissDisabled(isSaving || isDeleting)
    }

    private var matchByPicker: some View {
        Picker("Match by", selection: $draft.matchBy) {
            ForEach(RuleDraft.MatchBy.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .accessibilityIdentifier("rule-match-by")
    }

    private var previewSection: some View {
        let matches = draft.applicableTransactions(in: store.transactions, rules: store.rules)
        let total = draft.applicableTransactions(in: store.allTransactions, rules: store.rules).count
        let hidden = total - matches.count
        return SettingsSection {
            Toggle("Also apply to existing transactions", isOn: Binding(get: { applyToExisting }, set: { historyChoice = $0 }))
                .tint(AFColor.controlOn)
                .accessibilityIdentifier("rule-apply-existing")
                .afSettingsRow()
            if isValid {
                Text("\(total) matching \(total == 1 ? "transaction" : "transactions") can be updated\(hidden > 0 ? " (\(hidden) hidden)" : "")")
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.inkSecondary)
                    .afSettingsRow()
                ForEach(matches.prefix(3)) { transaction in
                    LabeledContent {
                        AmountText(amount: transaction.amount, kind: AmountKind(transactionKind: transaction.kind), currencyCode: transaction.currencyCode)
                    } label: {
                        VStack(alignment: .leading, spacing: AFSpace.s4) {
                            Text(transaction.merchant)
                            Text(transaction.postedDate, format: .dateTime.month(.abbreviated).day().year())
                                .font(AFFont.footnote)
                                .foregroundStyle(AFColor.inkSecondary)
                            if let account = store.accounts.first(where: { $0.id == transaction.accountID }) {
                                Text(account.name)
                                    .font(AFFont.footnote)
                                    .foregroundStyle(AFColor.inkSecondary)
                            }
                        }
                    }
                    .font(AFFont.callout)
                    .afSettingsRow()
                }
            }
        } header: {
            SectionHeader("Preview")
        } footer: {
            Text("The first matching rule wins. Types and tags you set manually stay unchanged.")
        }
    }

    private func save() {
        guard let rule = draft.rule else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await store.saveRule(rule, applyToExisting: applyToExisting)
                dismiss()
            } catch let error as RuleValidationError {
                errorMessage = error.localizedDescription
            } catch {
                errorMessage = "The rule could not be saved to this device. Please try again."
            }
        }
    }

    private func delete() {
        guard let rule = target.rule else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await store.deleteRule(rule.id)
                dismiss()
            } catch {
                errorMessage = "The rule could not be deleted from this device. Please try again."
            }
        }
    }
}
