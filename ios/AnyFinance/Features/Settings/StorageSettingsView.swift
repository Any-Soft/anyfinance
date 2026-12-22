import SwiftUI

struct StorageSettingsView: View {
    @Environment(ConnectionController.self) private var connection
    @Environment(FinanceStore.self) private var store
    @State private var confirmingReset = false
    @State private var didClear = false

    var body: some View {
        List {
            SettingsSection {
                LabeledContent("Source", value: connection.sourceDescription).afSettingsRow()
                if store.dataSource == .synced {
                    LabeledContent("Accounts", value: "\(store.allAccounts.count)").afSettingsRow()
                    LabeledContent("Transactions", value: "\(store.allTransactions.count)").afSettingsRow()
                }
            } header: {
                SectionHeader("On this device")
            } footer: {
                Text("Imported financial data is stored on this device. Saved connection credentials are protected by Keychain.")
            }
            SettingsSection {
                Button(role: .destructive) { confirmingReset = true } label: {
                    Label(connection.isErasingData ? "Clearing imports…" : "Clear imported data", systemImage: "trash")
                }
                .disabled(!connection.hasSyncedData || connection.isErasingData)
                .accessibilityIdentifier("clear-imported-data")
                .afSettingsRow()
                .confirmationDialog("Clear imports from every connection?", isPresented: $confirmingReset, titleVisibility: .visible) {
                    Button("Clear imported data", role: .destructive) {
                        Task {
                            await connection.eraseSyncedData()
                            didClear = connection.dataRemovalError == nil
                        }
                    }
                } message: {
                    Text("Deletes imported accounts, transactions, their edits and balance history from every provider on this device. Connections, tags, groups and rules are kept. Connected providers can download data again on the next refresh.")
                }
                if let error = connection.dataRemovalError {
                    Label(error, systemImage: AFSymbol.attention).font(AFFont.callout).afSettingsRow()
                } else if didClear {
                    Text("Imports cleared. Pull down on a main page to download data from your remaining connections.")
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkSecondary)
                        .afSettingsRow()
                }
            } header: {
                SectionHeader("Reset imports")
            } footer: {
                Text("Use this only to start a fresh import. To remove one connection, use its controls in Settings instead.")
            }
        }
        .afSettingsList()
        .navigationTitle("Storage & reset")
        .navigationBarTitleDisplayMode(.inline)
    }
}
