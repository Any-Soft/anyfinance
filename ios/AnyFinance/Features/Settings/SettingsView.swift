import SwiftUI

/// A short overview; each area has its own focused screen in the same navigation stack.
struct SettingsView: View {
    @Environment(SyncController.self) private var sync
    @Environment(ConnectionController.self) private var connection
    @Environment(PlaidController.self) private var plaid
    @Environment(WalletController.self) private var wallet
    @Environment(SplitwiseController.self) private var splitwise
    @Environment(CategorizationController.self) private var categorization
    @Environment(FinanceStore.self) private var store
    @State private var showConflict = false

    private var plaidNeedsAttention: Bool {
        plaid.message != nil || !plaid.conflicts.isEmpty || plaid.items.contains { $0.needsReconnect || $0.errorCode != nil }
    }

    private var plaidSummary: String {
        if plaid.isBusy { return "Connecting…" }
        if plaidNeedsAttention { return "Needs attention" }
        if !plaid.items.isEmpty { return "\(plaid.items.count) bank \(plaid.items.count == 1 ? "connection" : "connections")" }
        if !plaid.hasCredentials { return "Setup required" }
        return plaid.environment == .sandbox ? "Sandbox · ready to connect" : "Ready to connect"
    }

    private var walletNeedsAttention: Bool {
        wallet.message != nil || wallet.info.lastError != nil || !wallet.conflicts.isEmpty || wallet.authorization == .denied
    }

    private var walletSummary: String {
        if wallet.isBusy { return "Syncing…" }
        if !wallet.conflicts.isEmpty { return "Choose an account source" }
        if walletNeedsAttention { return "Needs attention" }
        if wallet.isConnected {
            return wallet.info.accountCount == 0 ? "Connected · no accounts shared" : "\(wallet.info.accountCount) \(wallet.info.accountCount == 1 ? "account" : "accounts") connected"
        }
        return wallet.statusText
    }

    private var simpleFINNeedsAttention: Bool {
        connection.errorMessage != nil || (connection.isConnected &&
            (connection.simpleFINSyncState.lastError != nil || !connection.simpleFINSyncState.warnings.isEmpty))
    }

    private var simpleFINSummary: String {
        if connection.isDisconnecting { return "Removing connection…" }
        if simpleFINNeedsAttention { return "Needs attention" }
        if connection.isConnected { return "Connected" }
        return connection.hasSimpleFINData ? "Disconnected · imports saved" : "Not connected"
    }

    var body: some View {
        List {
            if let notice = connection.storageNotice {
                Label(notice, systemImage: AFSymbol.attention).font(AFFont.callout).afSettingsRow()
            }
            SettingsSection {
                NavigationLink { PlaidSettingsView() } label: {
                    SettingsRow(title: "Plaid", symbol: AFSymbol.connect, summary: plaidSummary, needsAttention: plaidNeedsAttention)
                }
                .accessibilityIdentifier("settings-plaid")
                .afSettingsRow()
                NavigationLink { WalletSettingsView() } label: {
                    SettingsRow(title: "Apple Wallet", symbol: "wallet.bifold", summary: walletSummary, needsAttention: walletNeedsAttention)
                }
                .accessibilityIdentifier("settings-wallet")
                .afSettingsRow()
                NavigationLink { SimpleFINSettingsView() } label: {
                    SettingsRow(title: "SimpleFIN", symbol: "building.columns", summary: simpleFINSummary, needsAttention: simpleFINNeedsAttention)
                }
                .accessibilityIdentifier("settings-simplefin")
                .afSettingsRow()
            } header: {
                SectionHeader("Connections")
            }
            SettingsSection {
                NavigationLink { RulesView() } label: {
                    SettingsRow(title: "Rules", symbol: AFSymbol.rules,
                                summary: "\(store.rules.count) \(store.rules.count == 1 ? "rule" : "rules") · AI \(categorization.isAIEnabled ? "on" : "off")")
                }
                .accessibilityIdentifier("settings-rules")
                .afSettingsRow()
                NavigationLink { SplitwiseConnectionView() } label: {
                    SettingsRow(title: "Splitwise", symbol: AFSymbol.splitwise,
                                summary: splitwise.addMode == .api ? splitwise.statusText : "Copy & open",
                                needsAttention: splitwise.keyRejected || splitwise.message != nil)
                }
                .accessibilityIdentifier("settings-splitwise")
                .afSettingsRow()
            } header: {
                SectionHeader("Tools")
            }
            SettingsSection {
                NavigationLink { AboutSettingsView() } label: {
                    SettingsRow(title: "About", symbol: "info.circle", summary: "Help, privacy and storage")
                }
                .accessibilityIdentifier("settings-about")
                .afSettingsRow()
            } header: {
                SectionHeader("Other")
            }
        }
        .font(AFFont.body)
        .afSettingsList()
        .accessibilityIdentifier("settings-list")
        .refreshable {
            await sync.requestSync()
            await connection.refreshDataFlags()
            await plaid.load()
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await connection.refreshDataFlags()
            await plaid.load()
            await wallet.load()
            await splitwise.load()
            showConflict = !plaid.conflicts.isEmpty
        }
        .task { await categorization.refreshAvailability() }
        .onChange(of: plaid.conflicts) { _, conflicts in showConflict = !conflicts.isEmpty }
        .sheet(isPresented: $showConflict) {
            if let conflict = plaid.conflicts.first { ProviderConflictSheet(conflict: conflict) }
        }
    }
}
