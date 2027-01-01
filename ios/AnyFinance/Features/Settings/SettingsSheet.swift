import SwiftUI

/// Lives above the adaptive shell, so opening or closing Duo keeps the same settings presentation.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LinkKitPresenter.self) private var linkPresenter

    var body: some View {
        NavigationStack {
            SettingsView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: AFSymbol.close) { dismiss() }
                            .accessibilityIdentifier("close-settings")
                    }
                }
        }
        .afSheetHorizontalBars()
        .modifier(PlaidLinkHost(presenter: linkPresenter))
        .interactiveDismissDisabled(linkPresenter.isPresented)
    }
}
