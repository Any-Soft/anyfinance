import SwiftUI

struct WalletConflictSheet: View {
    @Environment(WalletController.self) private var wallet
    @Environment(\.dismiss) private var dismiss
    let conflict: WalletConflict

    var body: some View {
        NavigationStack {
            List {
                SettingsSection {
                    LabeledContent("Apple Wallet", value: conflict.walletName).afSettingsRow()
                    LabeledContent(conflict.existingProvider.title, value: conflict.existingName).afSettingsRow()
                    Button("Use Apple Wallet", systemImage: "wallet.bifold") { choose(true) }.afSettingsRow()
                    Button("Keep \(conflict.existingProvider.title)", systemImage: "checkmark") { choose(false) }.afSettingsRow()
                } footer: {
                    Text("These may be the same account. Choose one source so your balances and spending aren't counted twice. The other source stays saved and hidden.")
                }
                if let message = wallet.message { Text(message).afSettingsRow() }
            }
            .font(AFFont.body)
            .afSettingsList()
            .disabled(wallet.isBusy)
            .navigationTitle("Same account?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: AFSymbol.close) { dismiss() }
                }
            }
        }
        .afSheetHorizontalBars()
    }

    private func choose(_ useWallet: Bool) {
        Task {
            await wallet.resolve(conflict, useWallet: useWallet)
            if wallet.message == nil { dismiss() }
        }
    }
}
