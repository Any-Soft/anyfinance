import SwiftUI

struct RulesView: View {
    @Environment(FinanceStore.self) private var store
    @State private var editor: RuleEditorTarget?
    @State private var pendingDelete: CategorizationRule?
    @State private var isDeleting = false
    @State private var pendingOrder: [CategorizationRule]?
    @State private var errorMessage: String?

    var body: some View {
        List {
            SettingsSection {
                if store.rules.isEmpty {
                    VStack(alignment: .leading, spacing: AFSpace.s4) {
                        Text("No rules").font(AFFont.headline)
                        Text("Set the type, tags, or both for matching transactions.")
                            .font(AFFont.footnote)
                            .foregroundStyle(AFColor.inkSecondary)
                    }
                    .afSettingsRow()
                }
                ForEach(pendingOrder ?? store.rules) { rule in
                    Button { editor = RuleEditorTarget(rule: rule) } label: {
                        RuleRow(rule: rule, tags: rule.tagIDs.compactMap { store.category($0) }, accounts: store.accounts)
                    }
                    .buttonStyle(.plain)
                    .afSettingsRow()
                    .accessibilityIdentifier("rule-\(rule.id)")
                    .swipeActions {
                        Button("Delete", systemImage: AFSymbol.delete, role: .destructive) { pendingDelete = rule }
                            // The list's ink icon style is for rows; on the swipe fill the system keeps its own.
                            .labelStyle(.iconOnly)
                    }
                    .contextMenu {
                        Button("Edit rule", systemImage: AFSymbol.edit) { editor = RuleEditorTarget(rule: rule) }
                        Button("Delete rule", systemImage: AFSymbol.delete, role: .destructive) { pendingDelete = rule }
                    }
                }
                .onMove(perform: moveRules)
            } footer: {
                if !store.rules.isEmpty {
                    Text("The first matching rule wins. Drag to change priority. Types and tags you set manually stay unchanged.")
                }
            }
            RulesAISection()
        }
        .afSettingsList()
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Rules")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New rule", systemImage: AFSymbol.add) { editor = RuleEditorTarget() }
                    .accessibilityIdentifier("new-rule")
            }
        }
        .disabled(isDeleting || pendingOrder != nil)
        .sheet(item: $editor) { RuleEditorSheet(target: $0) }
        .confirmationDialog("Delete rule?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { rule in
            Button("Delete rule", role: .destructive) { delete(rule) }
        } message: { rule in
            Text("Delete “\(rule.title)”? Existing transactions will keep their types and tags.")
        }
        .alert("Couldn’t update rules", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
        } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    private func moveRules(from offsets: IndexSet, to destination: Int) {
        let ordered = RuleEngine.moving(store.rules, from: offsets, to: destination)
        guard ordered.map(\.id) != store.rules.map(\.id) else { return }
        pendingOrder = ordered
        Task {
            defer { pendingOrder = nil }
            do { try await store.reorderRules(ordered.map(\.id)) }
            catch { errorMessage = error.localizedDescription }
        }
    }

    private func delete(_ rule: CategorizationRule) {
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do { try await store.deleteRule(rule.id) }
            catch { errorMessage = "The rule could not be deleted from this device. Please try again." }
        }
    }
}
