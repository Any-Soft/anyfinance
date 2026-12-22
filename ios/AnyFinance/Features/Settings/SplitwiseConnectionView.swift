import SwiftUI

struct SplitwiseConnectionView: View {
    @Environment(SplitwiseController.self) private var splitwise
    @Environment(\.openURL) private var openURL
    @State private var keyDraft = ""
    @State private var confirmingDisconnect = false

    /// Ask for a key when there is none, or when the saved one was refused.
    private var showsKeyField: Bool { !splitwise.isConnected || splitwise.keyRejected }

    var body: some View {
        List {
            SettingsSection {
                Text("Copy transaction details to Splitwise, or connect an API key to add expenses directly.")
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.inkSecondary)
                    .afSettingsRow()
            }
            section
        }
            .afSettingsList()
            .navigationTitle("Splitwise")
            .navigationBarTitleDisplayMode(.inline)
            .task { await splitwise.load() }
            .confirmationDialog("Disconnect Splitwise?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) { splitwise.disconnect() }
            } message: {
                Text("Removes the saved key from this device's Keychain. Expenses already added stay in Splitwise and keep their marker here, but you can't add or remove them from AnyFinance until you reconnect. It does not revoke the key: generate a new one on Splitwise to do that.")
            }
    }

    private var section: some View {
        SettingsSection {
            Label(splitwise.statusText, systemImage: AFSymbol.splitwise)
                .afSettingsRow()

            if showsKeyField {
                SecureField("Personal API key", text: $keyDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(connect)
                    .afSettingsRow()

                Button(action: connect) {
                    Label(splitwise.isBusy ? "Checking…" : "Connect Splitwise", systemImage: AFSymbol.connect)
                }
                .disabled(keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || splitwise.isBusy)
                .afSettingsRow()

                Button {
                    openURL(SplitwiseWeb.appsURL)
                } label: {
                    Label("Where to get a key", systemImage: AFSymbol.openExternal)
                }
                .afSettingsRow()
            }

            if splitwise.isConnected {
                Button(role: .destructive) {
                    confirmingDisconnect = true
                } label: {
                    Label("Disconnect", systemImage: AFSymbol.close)
                }
                .afSettingsRow()
            }

            if let message = splitwise.message {
                Label(message, systemImage: AFSymbol.attention)
                    .font(AFFont.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .afSettingsRow()
            }
        } footer: {
            Text("Optional: API access requires Splitwise Pro. Create a personal API key at secure.splitwise.com/apps. It is saved only in this device's Keychain.")
        }
    }

    private func connect() {
        let draft = keyDraft
        Task {
            // The field is cleared only on success, so a typo can be fixed without pasting again.
            if await splitwise.connect(key: draft) { keyDraft = "" }
        }
    }
}
