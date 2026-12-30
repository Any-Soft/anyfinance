import SwiftUI

/// The menu-bar commands and hardware-keyboard shortcuts (iPad menu bar, the Command-key shortcut list, and a
/// keyboard attached to iPhone or iPhone Duo). Nothing here is visible until a keyboard or the menu bar is used.
///
/// The commands act on the focused scene: `KeyboardCommandScene` publishes that scene's state and handler, and
/// `KeyboardCommandResolver` decides what each command does. With no focused scene every item is disabled.
struct KeyboardCommands: Commands {
    @FocusedValue(\.keyboardCommands) private var context

    var body: some Commands {
        // App menu, below the system's own Settings item (which opens the Settings app and keeps Command-comma).
        CommandGroup(after: .appSettings) {
            KeyboardCommandButton(command: .settings, context: context)
        }
        // View menu.
        CommandGroup(after: .sidebar) {
            KeyboardCommandButton(command: .syncNow, context: context)
        }
        CommandMenu("Go") {
            ForEach(KeyboardCommand.pageCommands) { command in
                KeyboardCommandButton(command: command, context: context)
            }
            Divider()
            KeyboardCommandButton(command: .nextPage, context: context)
            KeyboardCommandButton(command: .previousPage, context: context)
            KeyboardCommandButton(command: .back, context: context)
            Divider()
            KeyboardCommandButton(command: .search, context: context)
            KeyboardCommandButton(command: .filterTransactions, context: context)
        }
    }
}

/// One menu item: title, symbol, shortcut and enabled state all come from the pure command model.
private struct KeyboardCommandButton: View {
    let command: KeyboardCommand
    let context: KeyboardCommandContext?

    var body: some View {
        Button(command.title, systemImage: command.symbol) {
            context?.perform(command)
        }
        .keyboardShortcut(command.shortcut.keyboardShortcut)
        .disabled(KeyboardCommandResolver.effect(for: command, in: context?.state) == nil)
    }
}

extension KeyboardShortcutSpec {
    var keyboardShortcut: KeyboardShortcut {
        KeyboardShortcut(keyEquivalent, modifiers: eventModifiers)
    }

    var keyEquivalent: KeyEquivalent {
        switch key {
        case .character(let character): KeyEquivalent(character)
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        }
    }

    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if modifiers.contains(.command) { result.insert(.command) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.control) { result.insert(.control) }
        return result
    }
}

/// What a scene hands to the commands while it is focused.
struct KeyboardCommandContext: Sendable {
    /// For titles and enabled states.
    let state: KeyboardCommandState
    /// Resolves the command again against the scene's live state, then applies it.
    let perform: @MainActor (KeyboardCommand) -> Void
}

extension FocusedValues {
    @Entry var keyboardCommands: KeyboardCommandContext?
}

/// Publishes the scene's command state and applies what the resolver decides. Attached by `RootView`, above the
/// compact/regular switch, so the commands survive a fold and each window answers for itself.
private struct KeyboardCommandScene: ViewModifier {
    let appState: AppState
    let recurring: RecurringViewModel
    let sync: SyncController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Reads observable state, so the published value follows navigation and sheets.
    private var state: KeyboardCommandState { KeyboardCommandState(appState: appState, recurring: recurring) }

    func body(content: Content) -> some View {
        content.focusedSceneValue(\.keyboardCommands, KeyboardCommandContext(state: state) { perform($0) })
    }

    private func perform(_ command: KeyboardCommand) {
        guard let effect = KeyboardCommandResolver.effect(for: command, in: state) else { return }
        if effect == .sync {
            // Exactly what pull-to-refresh does: a manual request through the rate-limited sync path.
            Task { await sync.requestSync() }
        } else if effect.animates, !reduceMotion {
            // The sidebar's own tap animation, so the pager and the selection highlight move the same way.
            withAnimation(.smooth(duration: 0.25)) { effect.apply(to: appState) }
        } else {
            effect.apply(to: appState)
        }
    }
}

extension View {
    func keyboardCommandScene(appState: AppState, recurring: RecurringViewModel, sync: SyncController) -> some View {
        modifier(KeyboardCommandScene(appState: appState, recurring: recurring, sync: sync))
    }
}
