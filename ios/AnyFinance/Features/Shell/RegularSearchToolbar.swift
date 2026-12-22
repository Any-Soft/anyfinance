import SwiftUI

/// Let the system place global search in the floating toolbar on Duo.
struct RegularSearchToolbar: ToolbarContent {
    @Environment(AppState.self) private var appState

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Settings", systemImage: AFSymbol.settings) {
                appState.isSettingsPresented = true
            }
            Button("Search", systemImage: AFSymbol.search) {
                appState.isSearchPresented = true
            }
        }
    }
}
