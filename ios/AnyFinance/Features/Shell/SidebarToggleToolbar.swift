import SwiftUI

/// Hides and shows the regular-width sidebar from the content navigation bar's leading edge. The system places it
/// (on Duo's vertical bars too). Only `RegularShell` uses it, so compact width never shows a toggle.
struct SidebarToggleToolbar: ToolbarContent {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Only the root registers Control-Command-S; a pushed detail sits above the root, and two live copies of one
    /// shortcut could toggle twice. For the same reason it is not a menu command (`Keyboard/KeyboardCommand.swift`).
    var hasKeyboardShortcut = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(appState.sidebarToggleTitle, systemImage: AFSymbol.sidebar) {
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) { appState.toggleSidebar() }
            }
            .keyboardShortcut(hasKeyboardShortcut ? KeyboardShortcutSpec.sidebarToggle.keyboardShortcut : nil)
            .accessibilityIdentifier("sidebar-toggle")
        }
    }
}
