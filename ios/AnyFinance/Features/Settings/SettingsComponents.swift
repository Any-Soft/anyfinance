import SwiftUI

/// A compact overview row; the native navigation link supplies its chevron and tap target.
struct SettingsRow: View {
    let title: String
    let symbol: String
    let summary: String
    var needsAttention = false

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(AFFont.headline).foregroundStyle(AFColor.inkPrimary)
                HStack(spacing: AFSpace.s4) {
                    if needsAttention { Image(systemName: AFSymbol.attention).accessibilityHidden(true) }
                    Text(summary)
                }
                .font(AFFont.footnote)
                .foregroundStyle(AFColor.inkSecondary)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(AFColor.inkPrimary)
        }
    }
}

/// One focused settings screen with system navigation and a short, secondary footer.
struct SettingsPage<Content: View, Footer: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        List {
            SettingsSection { content } footer: { footer }
        }
        .afSettingsList()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    func afSettingsList() -> some View {
        self.afPlainList()
            .contentMargins(.horizontal, AFSpace.s16, for: .scrollContent)
            .listSectionSpacing(AFSpace.s8)
            .environment(\.defaultMinListRowHeight, 0)
            // Icons in buttons and links would otherwise take the system's blue list tint.
            .afMonochromeIcons()
    }

    /// Keep controls at 44 points; section labels and footers use their natural text height.
    func afSettingsRow() -> some View {
        self.frame(minHeight: AFSpace.rowMinHeight)
            .afSettingsContentRow()
    }

    func afSettingsContentRow() -> some View {
        self.listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
