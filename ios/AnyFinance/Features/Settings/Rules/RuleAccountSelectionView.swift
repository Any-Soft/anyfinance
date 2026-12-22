import SwiftUI

struct RuleAccountSelectionView: View {
    @Binding var selection: Set<AccountID>
    let accounts: [Account]

    private var unavailable: [AccountID] {
        selection.subtracting(Set(accounts.map(\.id))).sorted { $0.rawValue < $1.rawValue }
    }

    var body: some View {
        List {
            SettingsSection {
                if accounts.isEmpty && unavailable.isEmpty {
                    Text("Connect an account in Settings to match by account or card.")
                        .foregroundStyle(AFColor.inkSecondary)
                        .afSettingsRow()
                }
                ForEach(accounts) { account in
                    Toggle(isOn: binding(for: account.id)) {
                        VStack(alignment: .leading, spacing: AFSpace.s4) {
                            Text(account.name)
                            Text([account.institution?.name, account.mask.map { "••\($0)" }, account.provider.title]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(AFFont.footnote)
                                .foregroundStyle(AFColor.inkSecondary)
                        }
                    }
                    .tint(AFColor.controlOn)
                    .accessibilityIdentifier("rule-account-\(account.id.rawValue)")
                    .afSettingsRow()
                }
                ForEach(unavailable, id: \.self) { id in
                    Toggle("Unavailable account", isOn: binding(for: id))
                        .tint(AFColor.controlOn)
                        .afSettingsRow()
                }
            } footer: {
                Text("Choose at least one account or card. A transaction can come from any of your selections.")
            }
        }
        .afSettingsList()
        .navigationTitle("Accounts & cards")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func binding(for id: AccountID) -> Binding<Bool> {
        Binding(get: { selection.contains(id) }, set: { selected in
            if selected { selection.insert(id) } else { selection.remove(id) }
        })
    }
}
