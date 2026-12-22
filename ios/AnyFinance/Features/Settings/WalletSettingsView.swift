import SwiftUI

struct WalletSettingsView: View {
    @Environment(WalletController.self) private var wallet
    @Environment(\.openURL) private var openURL
    @State private var confirmingDisconnect = false
    @State private var selectedConflict: WalletConflict?

    var body: some View {
        SettingsPage("Apple Wallet") {
            if wallet.isConnected {
                if let date = wallet.info.lastSuccess {
                    LabeledContent("Last synced") { Text(date, format: .relative(presentation: .named)) }
                        .afSettingsRow()
                }
                Button("Sync Apple Wallet", systemImage: AFSymbol.sync) {
                    Task { await wallet.refresh() }
                }
                .disabled(wallet.isBusy)
                .afSettingsRow()
                Button("Manage shared accounts", systemImage: "wallet.bifold") {
                    openSettings()
                }
                .disabled(wallet.isBusy)
                .afSettingsRow()
                ForEach(wallet.conflicts) { conflict in
                    Button("Choose source for \(conflict.walletName)", systemImage: "arrow.triangle.branch") {
                        selectedConflict = conflict
                    }
                    .afSettingsRow()
                }
                Button("Disconnect and remove Wallet data", systemImage: "trash", role: .destructive) {
                    confirmingDisconnect = true
                }
                .disabled(wallet.isBusy)
                .afSettingsRow()
            } else {
                LabeledContent("Status", value: wallet.statusText).afSettingsRow()
                Button("Connect Apple Wallet", systemImage: "wallet.bifold") {
                    Task { await wallet.connect() }
                }
                .disabled(!wallet.canConnect)
                .accessibilityIdentifier("connect-apple-wallet")
                .afSettingsRow()
            }
            if wallet.authorization == .denied {
                Button("Open Settings", systemImage: "gearshape") {
                    openSettings()
                }
                .afSettingsRow()
            }
            if let message = wallet.message ?? wallet.info.lastError {
                Label(message, systemImage: AFSymbol.attention)
                    .font(AFFont.callout)
                    .afSettingsRow()
            }
        } footer: {
            Text("Apple Card, Apple Cash and Savings. Choose which accounts and history to share; imports stay on this device.")
        }
        .task { await wallet.load() }
        .confirmationDialog("Remove Wallet data?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect and remove", role: .destructive) { Task { await wallet.disconnect() } }
        } message: {
            Text("Stops Wallet syncing and removes its imported accounts, transactions and balance history from AnyFinance. Your other connections, tags and rules are kept. You can also revoke AnyFinance's Wallet access in iOS Settings.")
        }
        .sheet(item: $selectedConflict) { conflict in WalletConflictSheet(conflict: conflict) }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }
}
