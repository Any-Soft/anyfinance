import SwiftUI

/// Everyday bank controls, with technical configuration in a separate setup page.
/// Credentials are never displayed after saving.
struct PlaidSettingsView: View {
    @Environment(PlaidController.self) private var plaid
    var body: some View {
        List {
            if !plaid.items.isEmpty {
                SettingsSection {
                    ForEach(plaid.items) { item in
                        NavigationLink {
                            PlaidBankSettingsView(itemID: item.itemID)
                        } label: {
                            SettingsRow(title: item.institutionName, symbol: AFSymbol.accounts,
                                summary: item.needsReconnect ? "Sign-in required" : lastSyncText(item),
                                needsAttention: item.needsReconnect || item.errorCode != nil)
                        }
                        .afSettingsRow()
                    }
                } header: { SectionHeader("Connections") }
            }
            SettingsSection {
                if plaid.hasCredentials {
                    Button {
                        Task { await plaid.requestLink() }
                    } label: {
                        Label(plaid.items.isEmpty ? "Connect a bank" : "Add another bank", systemImage: AFSymbol.connect)
                    }
                    .disabled(!plaid.canLink)
                    .afSettingsRow()
                }
                NavigationLink { PlaidSetupView() } label: {
                    Label(plaid.hasCredentials ? "Connection setup" : "Set up Plaid", systemImage: "key")
                }
                .disabled(plaid.isBusy)
                .accessibilityIdentifier("plaid-setup")
                .afSettingsRow()
                if case .blocked = plaid.linkGate {
                    Label(PlaidLinkGate.blockedMessage, systemImage: AFSymbol.attention)
                        .font(AFFont.callout).afSettingsRow()
                }
                if let message = plaid.message {
                    Label(message, systemImage: AFSymbol.attention).font(AFFont.callout).afSettingsRow()
                }
            } header: { SectionHeader("Options") } footer: {
                if plaid.environment == .production {
                    Text("\(plaid.trialCounterText) lifetime Trial connections used. Disconnecting doesn't restore a slot.")
                } else {
                    Text("Sandbox uses test accounts. Choose Production in Connection setup to connect real accounts.")
                }
            }
        }
        .afSettingsList()
        .navigationTitle("Plaid")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Link a Production bank?",
            isPresented: Binding(
                get: { plaid.pendingConfirmation != nil },
                set: { if !$0 { plaid.cancelConfirmation() } }
            ),
            titleVisibility: .visible
        ) {
            Button("Use a Trial slot and continue") { Task { await plaid.confirmLink() } }
            Button("Cancel", role: .cancel) { plaid.cancelConfirmation() }
        } message: {
            if case .confirm(let used, let isLast) = plaid.pendingConfirmation {
                Text(PlaidLinkGate.confirmationMessage(used: used, isLastSlot: isLast))
            }
        }
    }

    private func lastSyncText(_ item: PlaidItemInfo) -> String {
        guard let last = item.lastSyncAt else { return "Not synced yet" }
        return "Last sync \(last.formatted(.relative(presentation: .named)))"
    }
}

/// Destructive controls live on the bank's page, away from adding or configuring connections.
private struct PlaidBankSettingsView: View {
    let itemID: String
    @Environment(PlaidController.self) private var plaid
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDisconnect = false
    private var item: PlaidItemInfo? { plaid.items.first { $0.itemID == itemID } }

    var body: some View {
        List {
            if let item {
                SettingsSection {
                    LabeledContent("Status", value: item.needsReconnect ? "Sign-in required" : (item.errorCode == nil ? "Connected" : "Needs attention"))
                        .afSettingsRow()
                    LabeledContent("Environment", value: item.environment.title).afSettingsRow()
                    if let date = item.lastSyncAt {
                        LabeledContent("Last synced", value: date.formatted(.relative(presentation: .named)))
                            .afSettingsRow()
                    }
                    if let warning = item.warning { Text(warning).font(AFFont.footnote).afSettingsRow() }
                    if item.needsReconnect {
                        Button("Reconnect", systemImage: AFSymbol.sync) {
                            Task { await plaid.reconnect(itemID: itemID) }
                        }
                        .disabled(plaid.isBusy)
                        .afSettingsRow()
                    }
                }
                SettingsSection {
                    Button("Disconnect bank", systemImage: AFSymbol.close, role: .destructive) { confirmingDisconnect = true }
                        .disabled(plaid.isBusy)
                        .afSettingsRow()
                }
                if let message = plaid.message { Text(message).font(AFFont.callout).afSettingsRow() }
            }
        }
        .afSettingsList()
        .navigationTitle(item?.institutionName ?? "Bank connection")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Disconnect \(item?.institutionName ?? "bank")?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) {
                Task {
                    await plaid.disconnect(itemID: itemID)
                    if item == nil { dismiss() }
                }
            }
        } message: {
            Text("Revokes access at Plaid and removes the saved connection from this device. Synced data stays until you erase it. Disconnecting does not restore a Trial slot.")
        }
    }
}

/// Where the client ID and secret are entered. Fields are secure and are cleared on save; nothing is ever echoed.
struct PlaidCredentialsView: View {
    @Environment(PlaidController.self) private var plaid
    @Environment(\.dismiss) private var dismiss
    @State private var clientID = ""
    @State private var secret = ""

    var body: some View {
        List {
            SettingsSection {
                SecureField("Client ID", text: $clientID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .afSettingsRow()
                SecureField("\(plaid.environment.title) secret", text: $secret)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .afSettingsRow()
            } header: {
                SectionHeader("\(plaid.environment.title) credentials")
            } footer: {
                Text("Saved only in this device's Keychain. Sandbox and Production use different secrets: switch the environment in Settings to set the other one. Once saved they are never shown again.")
            }

            SettingsSection {
                Button {
                    Task {
                        if await plaid.saveCredentials(clientID: clientID, secret: secret) {
                            clientID = ""
                            secret = ""
                            dismiss()
                        }
                    }
                } label: {
                    Text("Save to Keychain")
                }
                .buttonStyle(AFPrimaryButtonStyle())
                .disabled(clientID.isEmpty || secret.isEmpty)
                .afSettingsContentRow()

                if plaid.hasCredentials {
                    Button(role: .destructive) {
                        Task { await plaid.removeCredentials() }
                    } label: {
                        Label("Remove saved credentials", systemImage: "trash")
                    }
                    .afSettingsRow()
                }
            }

            if let message = plaid.message {
                SettingsSection { Label(message, systemImage: AFSymbol.attention).font(AFFont.callout).afSettingsRow() }
            }
        }
        .font(AFFont.body)
        .afSettingsList()
        .navigationTitle("Plaid credentials")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// "This looks like the same account. Which provider should own it?"
struct ProviderConflictSheet: View {
    @Environment(PlaidController.self) private var plaid
    @Environment(\.dismiss) private var dismiss
    let conflict: ProviderConflict

    var body: some View {
        NavigationStack {
            List {
                SettingsSection {
                    Text("This looks like the same account. Which provider should own it?")
                        .font(AFFont.headline)
                        .afListContentRow()
                    row("SimpleFIN", conflict.simpleFINName, conflict.simpleFINInstitution, nil)
                    row("Plaid", conflict.plaidName, conflict.plaidInstitution, conflict.plaidMask)
                } footer: {
                    Text("Only the owner is shown and counted in net worth. The other stays hidden, and later syncs won't bring it back.")
                }
                SettingsSection {
                    Button("Use Plaid") { choose(.plaid) }.afSettingsRow()
                    Button("Keep SimpleFIN") { choose(.simpleFIN) }.afSettingsRow()
                }
            }
            .font(AFFont.body)
            .afSettingsList()
            .navigationTitle("Same account?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Decide later", systemImage: AFSymbol.close) }
                }
            }
        }
        .afSheetHorizontalBars()
    }

    private func row(_ provider: String, _ name: String, _ institution: String?, _ mask: String?) -> some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            Text(provider).font(AFFont.caption)
            Text(name).font(AFFont.headline)
            Text([institution, mask.map { "•••• \($0)" }].compactMap { $0 }.joined(separator: " · "))
                .font(AFFont.callout)
        }
        .afSettingsRow()
    }

    private func choose(_ owner: AccountProvider) {
        Task {
            await plaid.resolve(conflict, owner: owner)
            dismiss()
        }
    }
}
