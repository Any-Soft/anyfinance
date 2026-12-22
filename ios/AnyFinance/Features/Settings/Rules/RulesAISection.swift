import SwiftUI

struct RulesAISection: View {
    @Environment(CategorizationController.self) private var categorization

    @State private var confirmingRetag = false

    var body: some View {
        SettingsSection {
            Toggle(isOn: Binding(get: { categorization.isAIEnabled }, set: { categorization.setAIEnabled($0) })) {
                HStack {
                    Label("Auto-tag new transactions", systemImage: AFSymbol.suggested)
                    Spacer(minLength: AFSpace.s8)
                    Text(categorization.isAIEnabled ? "On" : "Off")
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkSecondary)
                }
            }
            .tint(AFColor.controlOn)
            .accessibilityIdentifier("ai-tagging-toggle")
            .afSettingsRow()

            Button {
                confirmingRetag = true
            } label: {
                Label("Retag all with AI", systemImage: AFSymbol.tag)
            }
            .accessibilityIdentifier("retag-all-ai")
            .disabled(categorization.isBusy)
            .afSettingsRow()

            if let status = categorization.statusText {
                HStack(spacing: AFSpace.s8) {
                    if categorization.isBusy { ProgressView() }
                    Text(status)
                }
                .font(AFFont.callout)
                .foregroundStyle(AFColor.inkSecondary)
                .afSettingsRow()
            }

            if let note = categorization.modelNote {
                Label(note, systemImage: AFSymbol.attention)
                    .font(AFFont.callout)
                    .afSettingsRow()
            }
        } header: {
            SectionHeader("Apple Intelligence")
        } footer: {
            Text("Automatic AI uses your existing tags for new imports only. Transactions that match a rule are always skipped. Manual edits affect only the transaction you edit.")
        }
        .alert("Retag existing transactions with AI?", isPresented: $confirmingRetag) {
            Button("Replace tags with AI", role: .destructive) {
                Task { await categorization.retagAllWithAI() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can replace tags you assigned yourself, including No tags, across all transactions that don’t match a rule. AI uses only your existing tags, but can get them wrong and change your totals. There is no automatic undo. Transactions matching rules are left unchanged.")
        }
    }
}
