import SwiftUI

struct SimpleFINSettingsView: View {
    @Environment(ConnectionController.self) private var connection
    @Environment(SyncController.self) private var sync
    @State private var confirmingDisconnect = false

    var body: some View {
        SettingsPage("SimpleFIN") {
            if connection.isConnected {
                if let date = connection.simpleFINSyncState.lastSuccess {
                    LabeledContent("Last synced") { Text(date, format: .relative(presentation: .named)) }
                        .afSettingsRow()
                } else {
                    Text("Your first sync hasn't completed yet.")
                        .font(AFFont.callout)
                        .foregroundStyle(AFColor.inkSecondary)
                        .afSettingsRow()
                }
                LabeledContent("Daily requests", value: sync.requestBudgetDescription)
                    .afSettingsRow()
                Button("Refresh accounts", systemImage: AFSymbol.sync) {
                    Task {
                        await sync.requestSync()
                        await connection.refreshDataFlags()
                    }
                }
                .disabled(sync.phase == .syncing)
                .afSettingsRow()
            }
            NavigationLink {
                ConnectSimpleFINView()
            } label: {
                Label(connection.isConnected ? "Replace connection" : "Connect SimpleFIN", systemImage: AFSymbol.connect)
            }
            .disabled(connection.isDisconnecting)
            .afSettingsRow()

            if connection.isConnected || connection.hasSimpleFINData {
                Button(role: .destructive) { confirmingDisconnect = true } label: {
                    Label(connection.isConnected ? "Disconnect & remove imports" : "Remove SimpleFIN imports", systemImage: AFSymbol.delete)
                }
                .disabled(connection.isDisconnecting)
                .afSettingsRow()
                .confirmationDialog("Remove SimpleFIN connection?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
                    Button("Disconnect and remove imports", role: .destructive) { Task { await connection.disconnect() } }
                } message: {
                    Text("Removes SimpleFIN access, accounts, transactions and balance history from this device. Other connections, tags, groups and rules stay. Revoke the token itself in your SimpleFIN Bridge account.")
                }
            }
            if let error = connection.errorMessage ?? connection.simpleFINSyncState.lastError {
                Label(error, systemImage: AFSymbol.attention)
                    .font(AFFont.callout)
                    .afSettingsRow()
            }
            ForEach(connection.simpleFINSyncState.warnings, id: \.self) { warning in
                Label(warning, systemImage: AFSymbol.attention)
                    .font(AFFont.callout)
                    .afSettingsRow()
            }
        } footer: {
            Text("Uses a SimpleFIN Bridge setup token. Limited to about \(SyncController.dailyRequestLimit) refreshes per day.")
        }
    }
}
