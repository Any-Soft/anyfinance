import SwiftUI

/// Technical configuration stays out of the everyday bank connection controls.
struct PlaidSetupView: View {
    @Environment(PlaidController.self) private var plaid
    var body: some View {
        List {
            SettingsSection {
                Picker("Environment", selection: Binding(get: { plaid.environment }, set: { value in
                    Task { await plaid.setEnvironment(value) }
                })) {
                    ForEach(PlaidEnvironment.allCases) { Text($0.title).tag($0) }
                }
                .afSettingsRow()
                NavigationLink {
                    PlaidCredentialsView()
                } label: {
                    LabeledContent("API credentials", value: plaid.hasCredentials ? "Saved" : "Not set")
                }
                .afSettingsRow()
            } header: {
                SectionHeader("Connection")
            } footer: {
                Text("Production connects your real accounts. Sandbox is for testing. Each environment uses its own secret, stored in this device's Keychain.")
            }
            SettingsSection {
                LabeledContent("Connections used", value: plaid.trialCounterText).afSettingsRow()
                if let url = URL(string: "https://dashboard.plaid.com/overview") {
                    Link("Open Plaid Dashboard", destination: url).afSettingsRow()
                }
            } header: {
                SectionHeader("Production trial")
            } footer: {
                Text("The count records connections created on this device. Check your Plaid Dashboard for the authoritative total. Disconnecting doesn't restore a lifetime slot.")
            }
            SettingsSection {
                NavigationLink("OAuth redirect") { PlaidRedirectView() }
                    .afSettingsRow()
            } header: {
                SectionHeader("Advanced")
            }
        }
        .afSettingsList()
        .navigationTitle("Plaid setup")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(plaid.isBusy)
    }
}

private struct PlaidRedirectView: View {
    @Environment(PlaidController.self) private var plaid
    @State private var redirectDraft = ""

    private var validRedirect: Bool {
        let value = redirectDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return true }
        guard let url = URLComponents(string: value) else { return false }
        return url.scheme == "https" && !(url.host ?? "").isEmpty && url.query == nil && url.fragment == nil
            && url.user == nil && url.password == nil
    }

    var body: some View {
        SettingsPage("OAuth redirect") {
            TextField(UserDefaultsPlaidSettings.defaultRedirectURI, text: $redirectDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .font(AFFont.footnote)
                .accessibilityLabel("OAuth redirect URL")
                .afSettingsRow()
            Button("Save redirect") {
                plaid.setRedirectURI(redirectDraft)
                redirectDraft = plaid.redirectURI
            }
            .disabled(!validRedirect || redirectDraft == plaid.redirectURI)
            .afSettingsRow()
            if !validRedirect {
                Text("Use an HTTPS address without credentials, a query, or a fragment.")
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
                    .afSettingsRow()
            }
        } footer: {
            Text("Already configured for AnyFinance. Change only when using a different registered callback.")
        }
        .onAppear { redirectDraft = plaid.redirectURI }
        .disabled(plaid.isBusy)
    }
}
