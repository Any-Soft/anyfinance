import Foundation

// Hardware-keyboard shortcuts and iPad menu-bar commands. Everything here is pure: what the commands are, which
// keys they use, and what each one does in a given state. `KeyboardCommands` (the menus) and
// `KeyboardCommandScene` (the focused scene) only render and apply these answers.

/// Every command the app adds to the menu bar and the Command-key shortcut list.
enum KeyboardCommand: Hashable, Sendable, CaseIterable, Identifiable {
    /// Go to one of the five primary pages, like tapping it in the sidebar or the title strip.
    case open(Destination)
    case nextPage
    case previousPage
    /// Pops one pushed account / tag / No tags detail.
    case back
    case search
    case filterTransactions
    case settings
    case syncNow

    static let pageCommands: [KeyboardCommand] = Destination.pages.map(KeyboardCommand.open)

    static let allCases: [KeyboardCommand] = pageCommands
        + [.nextPage, .previousPage, .back, .search, .filterTransactions, .settings, .syncNow]

    var id: String {
        switch self {
        case .open(let destination): "open-\(destination.rawValue)"
        case .nextPage: "next-page"
        case .previousPage: "previous-page"
        case .back: "back"
        case .search: "search"
        case .filterTransactions: "filter-transactions"
        case .settings: "settings"
        case .syncNow: "sync-now"
        }
    }

    /// The menu title, also shown in the Command-key shortcut list.
    var title: String {
        switch self {
        case .open(let destination): destination.title
        case .nextPage: "Next Page"
        case .previousPage: "Previous Page"
        case .back: "Back"
        case .search: "Search"
        case .filterTransactions: "Filter Transactions…"
        // The system's own "Settings…" item (Command-comma) opens the Settings app; this one opens the app's sheet.
        case .settings: "AnyFinance Settings…"
        case .syncNow: "Sync Now"
        }
    }

    var symbol: String {
        switch self {
        case .open(let destination): destination.symbol
        case .nextPage: AFSymbol.nextPage
        case .previousPage: AFSymbol.previousPage
        case .back: AFSymbol.back
        case .search: AFSymbol.search
        case .filterTransactions: AFSymbol.filter
        case .settings: AFSymbol.settings
        case .syncNow: AFSymbol.sync
        }
    }

    /// The one place the key mapping lives (README, "Keyboard shortcuts"). No two commands share a shortcut, and
    /// none takes a key the system menus already use (`KeyboardShortcutSpec.systemReserved`): iPadOS keeps its own
    /// item and disables an app command that duplicates one. That is why Search is not Command-F (the Edit menu's
    /// Find), Settings is not Command-comma (the system item that opens the Settings app) and paging does not use
    /// Shift-Command-brackets (text alignment).
    var shortcut: KeyboardShortcutSpec {
        switch self {
        case .open(let destination):
            // Command-1 … Command-5, in page order. Settings is not a page; it has its own command.
            KeyboardShortcutSpec(.character(Character("\(destination.pageIndex + 1)")), [.command])
        case .nextPage: KeyboardShortcutSpec(.rightArrow, [.option, .command])
        case .previousPage: KeyboardShortcutSpec(.leftArrow, [.option, .command])
        case .back: KeyboardShortcutSpec(.character("["), [.command])
        case .search: KeyboardShortcutSpec(.character("f"), [.shift, .command])
        case .filterTransactions: KeyboardShortcutSpec(.character("l"), [.command])
        case .settings: KeyboardShortcutSpec(.character(","), [.option, .command])
        case .syncNow: KeyboardShortcutSpec(.character("r"), [.command])
        }
    }
}

/// A key plus modifiers, free of SwiftUI so the mapping can be unit-tested. `KeyboardCommands` converts it.
struct KeyboardShortcutSpec: Hashable, Sendable {
    enum Key: Hashable, Sendable {
        /// Lowercase, as on the key cap; Shift is a modifier, never an uppercase letter or a shifted symbol.
        case character(Character)
        case leftArrow
        case rightArrow

        var glyph: String {
            switch self {
            case .character(let character): String(character).uppercased()
            case .leftArrow: "←"
            case .rightArrow: "→"
            }
        }
    }

    enum Modifier: String, Hashable, Sendable, CaseIterable {
        case control, option, shift, command

        var glyph: String {
            switch self {
            case .control: "⌃"
            case .option: "⌥"
            case .shift: "⇧"
            case .command: "⌘"
            }
        }
    }

    let key: Key
    let modifiers: Set<Modifier>

    init(_ key: Key, _ modifiers: Set<Modifier>) {
        self.key = key
        self.modifiers = modifiers
    }

    /// "⇧⌘F", in the system's modifier order.
    var displayName: String {
        Modifier.allCases.filter(modifiers.contains).map(\.glyph).joined() + key.glyph
    }

    /// Hide / Show Sidebar. It stays on the regular-width toolbar button (`SidebarToggleToolbar`), which exists only
    /// where the sidebar does, and is deliberately not a menu command: the shortcut must be registered exactly once.
    static let sidebarToggle = KeyboardShortcutSpec(.character("s"), [.control, .command])

    /// Shortcuts the system's standard menus and the app's own toolbar already use. No command may take one.
    static let systemReserved: Set<KeyboardShortcutSpec> = {
        func command(_ keys: String, _ extra: Set<Modifier> = []) -> [KeyboardShortcutSpec] {
            keys.map { KeyboardShortcutSpec(.character($0), extra.union([.command])) }
        }
        // App, File and Window: Settings, hide, quit, new, open, close, print, minimize.
        // Edit: undo, cut / copy / paste, select all, Find, Find Next, Use Selection for Find.
        // Format: bold, italic, underline, bigger / smaller.
        return Set(
            command(",hqnowpm" + "zxcvafge" + "biu+-")
                // Redo, Find Previous.
                + command("zg", [.shift])
                // Find and Replace, Show Toolbar.
                + command("ft", [.option])
                // Full screen.
                + command("f", [.control])
                + [sidebarToggle]
        )
    }()
}

/// What the commands need to know about the focused scene. Built from `AppState` and the feature models by
/// `KeyboardCommandScene`; no scene focused means no state, and every command is disabled.
struct KeyboardCommandState: Equatable, Sendable {
    var destination: Destination = .dashboard
    /// Pushed account / tag / No tags details (`AppState.navigationPath`).
    var detailDepth = 0
    /// A sheet or alert owned by `AppState` or the Recurring view model covers the page.
    var isModalPresented = false
}

extension KeyboardCommandState {
    @MainActor
    init(appState: AppState, recurring: RecurringViewModel?) {
        self.init(
            destination: appState.destination,
            detailDepth: appState.navigationPath.count,
            isModalPresented: appState.isPresenting || recurring?.isPresenting == true
        )
    }
}

/// What a command does. Applied to `AppState`, so both shells, a fold and the hidden sidebar follow it exactly as
/// they follow taps.
enum KeyboardCommandEffect: Equatable, Sendable {
    /// Show a page's root, like a sidebar tap: pushed details close.
    case select(Destination)
    case popDetail
    case presentSearch
    case presentFilter
    case presentSettings
    /// The same manual sync as pull-to-refresh. The scene runs it; `AppState` has no part in it.
    case sync

    /// A page change animates like a sidebar tap (not with Reduce Motion). Sheets and the navigation stack bring
    /// their own transitions.
    var animates: Bool {
        if case .select = self { true } else { false }
    }

    @MainActor
    func apply(to appState: AppState) {
        switch self {
        case .select(let destination):
            appState.select(destination)
            appState.navigationPath = []
        case .popDetail:
            if !appState.navigationPath.isEmpty { appState.navigationPath.removeLast() }
        case .presentSearch:
            appState.isSearchPresented = true
        case .presentFilter:
            appState.isTransactionFilterPresented = true
        case .presentSettings:
            appState.isSettingsPresented = true
        case .sync:
            break
        }
    }
}

/// Decides what a command does right now. Nil means disabled: the menu item is dimmed and its key does nothing.
enum KeyboardCommandResolver {
    /// The pages that carry the Filter toolbar button (`CompactShell` / `RegularShell`).
    static let filterablePages: Set<Destination> = [.dashboard, .transactions]

    static func effect(for command: KeyboardCommand, in state: KeyboardCommandState?) -> KeyboardCommandEffect? {
        // No focused scene (no window, or another app's window is key): nothing to act on.
        guard let state else { return nil }
        // Sync never navigates and pull-to-refresh works inside Settings too, so it stays available under a sheet.
        if command == .syncNow { return .sync }
        // A sheet or alert is modal. It may hold a draft (a rule, a filter, a note, a Splitwise split) or a
        // bank-link session, and closing it from a shortcut would discard that without asking. So every other
        // command waits until the sheet is closed, and two root sheets can never be presented at once.
        guard !state.isModalPresented else { return nil }

        switch command {
        case .open(let destination):
            return Destination.pages.contains(destination) ? .select(destination) : nil
        case .nextPage:
            return .select(neighbor(of: state.destination, offset: 1))
        case .previousPage:
            return .select(neighbor(of: state.destination, offset: -1))
        case .back:
            return state.detailDepth > 0 ? .popDetail : nil
        case .search:
            return .presentSearch
        case .filterTransactions:
            return filterablePages.contains(state.destination) && state.detailDepth == 0 ? .presentFilter : nil
        case .settings:
            // Demo screenshots can show Settings as the page itself; a sheet of it on top would be a duplicate.
            return state.destination == .settings ? nil : .presentSettings
        case .syncNow:
            return .sync
        }
    }

    /// Loops like the pager. From Settings shown as a page (not one of the five), forward lands on the first page
    /// and backward on the last.
    static func neighbor(of destination: Destination, offset: Int) -> Destination {
        guard Destination.pages.contains(destination) else {
            return PageCycle.destination(at: offset > 0 ? 0 : -1)
        }
        return PageCycle.destination(at: destination.pageIndex + offset)
    }
}
