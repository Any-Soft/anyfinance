import SwiftUI

/// Connect SimpleFIN. Reads the injected claim service from the environment (`\.simpleFINClaimer`;
/// production: `SimpleFINConnectionService`) and, after a successful claim, tells the
/// `ConnectionController` to switch to synced data and sync immediately.
struct ConnectSimpleFINView: View {
    @Environment(\.simpleFINClaimer) private var claimer
    @Environment(ConnectionController.self) private var connection

    var body: some View {
        ConnectSimpleFINForm(claimer: claimer) { [connection] in
            await connection.handleConnected()
        }
    }
}

private struct ConnectSimpleFINForm: View {
    @State private var model: ConnectSimpleFINViewModel
    @Environment(\.dismiss) private var dismiss

    init(claimer: any SimpleFINClaiming, onConnected: @escaping @MainActor () async -> Void) {
        _model = State(initialValue: ConnectSimpleFINViewModel(claimer: claimer, onConnected: onConnected))
    }

    var body: some View {
        List {
            SettingsSection {
                TextField("Paste setup token", text: $model.token, axis: .vertical)
                    .lineLimit(3...6)
                    .font(.system(.footnote, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .afSettingsRow()
            } header: {
                SectionHeader("Setup token")
            } footer: {
                Text("Create a setup token in your SimpleFIN Bridge account and paste it here. It is single-use: the app exchanges it for a private access URL, keeps that only in this device's Keychain, and never saves the token.")
            }

            SettingsSection {
                Button {
                    Task { await model.connect() }
                } label: {
                    HStack(spacing: AFSpace.s8) {
                        if model.phase == .working {
                            ProgressView()
                        }
                        Text("Connect")
                    }
                }
                .buttonStyle(AFPrimaryButtonStyle())
                .disabled(!model.canSubmit)
                .afSettingsContentRow()
            }

            if let status = statusMessage {
                SettingsSection {
                    Label(status.text, systemImage: status.symbol)
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkPrimary)
                        .afSettingsRow()
                }
            }
        }
        .font(AFFont.body)
        .afSettingsList()
        .navigationTitle("Connect SimpleFIN")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.phase) { _, phase in
            guard phase == .connected else { return }
            // Let "Connected" register, then return to Settings.
            Task {
                try? await Task.sleep(for: .milliseconds(900))
                dismiss()
            }
        }
    }

    private var statusMessage: (text: String, symbol: String)? {
        switch model.phase {
        case .idle, .working:
            nil
        case .connected:
            ("Connected to SimpleFIN. Syncing your accounts now.", AFSymbol.success)
        case .notYetAvailable:
            ("Preview mode: connecting is unavailable here. Nothing was sent anywhere.", "info.circle")
        case .failed(let message):
            (message, AFSymbol.attention)
        }
    }
}
