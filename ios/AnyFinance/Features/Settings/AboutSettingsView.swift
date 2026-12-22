import SwiftUI

struct AboutSettingsView: View {
    @State private var isHelpPresented = false

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    var body: some View {
        SettingsPage("About") {
            Button("Help", systemImage: AFSymbol.help) { isHelpPresented = true }.afSettingsRow()
            if let url = URL(string: "https://anysoft.ai/anyfinance/privacy") {
                Link(destination: url) { Label("Privacy policy", systemImage: "hand.raised") }.afSettingsRow()
            }
            NavigationLink { StorageSettingsView() } label: {
                Label("Storage & reset", systemImage: "internaldrive")
            }
            .accessibilityIdentifier("settings-storage")
            .afSettingsRow()
        } footer: {
            Text("AnyFinance \(version)")
        }
        .sheet(isPresented: $isHelpPresented) { HelpSheet() }
    }
}
