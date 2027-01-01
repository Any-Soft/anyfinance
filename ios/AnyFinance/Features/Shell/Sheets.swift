import SwiftUI

/// Help, opened from Settings. Honest and local: it says what the app does and where to find the controls, and points
/// to the open-source issue tracker.
struct HelpSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    helpRow(
                        "Where the data comes from", systemImage: AFSymbol.connect,
                        "AnyFinance shows the accounts and transactions you connect through Apple Wallet, SimpleFIN Bridge and Plaid. Everything is stored on this device; there is no AnyFinance server."
                    )
                    helpRow(
                        "Refreshing", systemImage: AFSymbol.sync,
                        "Pull down on a dashboard or list to refresh. SimpleFIN allows about 24 requests a day, so a sync can be deferred; Settings says when and why."
                    )
                    helpRow(
                        "Connecting", systemImage: AFSymbol.settings,
                        "Open a connection in Settings to manage Apple Wallet, connect SimpleFIN with a setup token, or set up Plaid."
                    )
                    helpRow(
                        "Tags and rules", systemImage: AFSymbol.tag,
                        "A transaction can have several tags, and tags can be sorted into groups on the Tags screen. Tap a transaction’s tag to change its tags. Use Settings → Rules to automate tags for selected merchants and accounts."
                    )
                } footer: {
                    Text("AnyFinance is open source. Report bugs or suggest features at github.com/Any-Soft/anyfinance/issues.")
                }
            }
            .afGroupedList()
            .navigationTitle("Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { closeButton(dismiss) }
        }
        .afSheetHorizontalBars()
    }

    private func helpRow(_ title: String, systemImage: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: AFSpace.s4) {
            Label(title, systemImage: systemImage)
                .font(AFFont.headline)
            Text(text)
                .font(AFFont.callout)
                .foregroundStyle(AFColor.inkSecondary)
        }
        .padding(.vertical, AFSpace.s4)
        .afListRow()
    }
}

@ToolbarContentBuilder
private func closeButton(_ dismiss: DismissAction) -> some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
        Button {
            dismiss()
        } label: {
            Label("Close", systemImage: AFSymbol.close)
        }
        .accessibilityIdentifier("close-help")
    }
}
