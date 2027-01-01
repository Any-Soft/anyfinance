import SwiftUI

/// Account settings sheet: name, type and hide. Presented from the account detail, the sidebar and the Accounts list.
/// Type and Hide apply at once; the name commits on Return, on Done, or when the sheet closes. Every value shown and
/// every rule (blank name, reset, type choices) comes from `AccountsViewModel`.
struct AccountSettingsView: View {
    let id: AccountID

    @Environment(AccountsViewModel.self) private var viewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draftName = ""
    @State private var didLoad = false

    var body: some View {
        NavigationStack {
            Group {
                if let model = viewModel.settings(for: id) {
                    form(model)
                } else {
                    EmptyStateView(
                        title: "Account not found",
                        systemImage: Destination.accounts.symbol,
                        message: "It may have been removed by a sync."
                    )
                }
            }
            .navigationTitle("Account settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        commitName()
                        dismiss()
                    } label: {
                        Label("Done", systemImage: AFSymbol.confirm)
                    }
                }
            }
        }
        .afSheetHorizontalBars()
        .onAppear {
            guard !didLoad, let model = viewModel.settings(for: id) else { return }
            draftName = model.name
            didLoad = true
        }
        .onDisappear(perform: commitName)
    }

    private func form(_ model: AccountSettingsModel) -> some View {
        List {
            Section {
                TextField("Account name", text: $draftName)
                    .font(AFFont.body)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .onSubmit(commitName)
                    .afListRow()
                if let original = model.originalName {
                    Text("Original name: \(original)")
                        .font(AFFont.footnote)
                        .foregroundStyle(AFColor.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .afListRow()
                }
                if model.canResetName {
                    Button {
                        viewModel.resetName(for: id)
                        draftName = viewModel.settings(for: id)?.name ?? draftName
                    } label: {
                        Label("Reset to original", systemImage: "arrow.uturn.backward")
                    }
                    .afListRow()
                }
            } header: {
                SectionHeader("Name")
            } footer: {
                Text(model.subtitle)
            }

            Section {
                ForEach(model.typeChoices) { choice in
                    Button {
                        viewModel.setType(choice.type, for: id)
                    } label: {
                        HStack {
                            Text(choice.title)
                                .font(AFFont.body)
                                .foregroundStyle(AFColor.inkPrimary)
                            Spacer(minLength: AFSpace.s8)
                            if choice.isSelected {
                                Image(systemName: AFSymbol.confirm)
                                    .font(AFFont.callout)
                                    .foregroundStyle(AFColor.inkPrimary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(choice.isSelected ? .isSelected : [])
                    .afListRow()
                }
            } header: {
                SectionHeader("Type")
            } footer: {
                Text(model.typeFootnote)
            }

            Section {
                Toggle(isOn: Binding(
                    get: { viewModel.settings(for: id)?.isHidden ?? false },
                    set: { viewModel.setHidden($0, for: id) }
                )) {
                    Label("Hide account", systemImage: AFSymbol.hide)
                        .font(AFFont.body)
                }
                .afListRow()
            } footer: {
                Text("Hides this account and its transactions from lists, search and totals. It keeps syncing. Unhide it from the Hidden section on the Accounts screen to restore them.")
            }
        }
        .afGroupedList()
    }

    /// A blank name is rejected (the field snaps back); anything else is saved. Matching the provider's name is a reset.
    private func commitName() {
        guard didLoad, let model = viewModel.settings(for: id) else { return }
        let trimmed = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            draftName = model.name
        } else if trimmed != model.name {
            viewModel.rename(trimmed, for: id)
        }
    }
}

/// The long-press menu on an account row (Accounts list, Hidden section, sidebar). Opening the account itself stays
/// the row's tap.
struct AccountContextMenu: View {
    let id: AccountID
    let isHidden: Bool

    @Environment(AccountsViewModel.self) private var viewModel

    var body: some View {
        Button {
            viewModel.openSettings(id)
        } label: {
            Label("Account settings", systemImage: AFSymbol.accountSettings)
        }
        Button {
            viewModel.setHidden(!isHidden, for: id)
        } label: {
            if isHidden {
                Label("Unhide", systemImage: AFSymbol.unhide)
            } else {
                Label("Hide", systemImage: AFSymbol.hide)
            }
        }
    }
}

#Preview("Account settings") {
    let store = PreviewData.store()
    let appState = AppState()
    AccountSettingsView(id: store.allAccounts[0].id)
        .featureModels(FeatureModels(store: store, appState: appState))
}
