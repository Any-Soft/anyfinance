import Foundation
import Testing
@testable import AnyFinance

// Hardware-keyboard shortcuts and iPad menu-bar commands. The decisions are pure (`Keyboard/KeyboardCommand.swift`):
// a command plus a snapshot of the focused scene gives an effect, or nil when the command is disabled. The effects
// are then applied to a real in-memory `AppState`, the same state both shells bind to.

private typealias State = KeyboardCommandState
private typealias Resolver = KeyboardCommandResolver

@Suite("Keyboard commands: shortcut mapping")
struct KeyboardShortcutMappingTests {
    @Test func commandOneThroughFiveOpenThePagesInPagerOrder() {
        let expected: [(Destination, Character)] = [
            (.dashboard, "1"), (.transactions, "2"), (.tags, "3"), (.recurring, "4"), (.accounts, "5")
        ]
        #expect(KeyboardCommand.pageCommands == expected.map { .open($0.0) })
        for (destination, key) in expected {
            #expect(KeyboardCommand.open(destination).shortcut == KeyboardShortcutSpec(.character(key), [.command]))
        }
        // The same order as the pager and the sidebar.
        #expect(expected.map(\.0) == Destination.pages)
    }

    @Test func theDocumentedMapping() {
        let mapping = Dictionary(uniqueKeysWithValues: KeyboardCommand.allCases.map { ($0, $0.shortcut.displayName) })
        #expect(mapping == [
            .open(.dashboard): "⌘1", .open(.transactions): "⌘2", .open(.tags): "⌘3", .open(.recurring): "⌘4",
            .open(.accounts): "⌘5",
            .nextPage: "⌥⌘→", .previousPage: "⌥⌘←", .back: "⌘[",
            .search: "⇧⌘F", .filterTransactions: "⌘L", .settings: "⌥⌘,",
            .syncNow: "⌘R"
        ])
        #expect(KeyboardShortcutSpec.sidebarToggle.displayName == "⌃⌘S")
    }

    @Test func noTwoCommandsShareAShortcut() {
        let shortcuts = KeyboardCommand.allCases.map(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
    }

    @Test func theSidebarShortcutIsRegisteredOnlyByItsToolbarButton() {
        // Control-Command-S belongs to the regular-width toolbar button. A menu command with the same keys would
        // be a second registration, and one press could toggle twice.
        #expect(!KeyboardCommand.allCases.map(\.shortcut).contains(.sidebarToggle))
        #expect(KeyboardShortcutSpec.systemReserved.contains(.sidebarToggle))
    }

    @Test func noCommandTakesAShortcutTheSystemMenusUse() {
        for command in KeyboardCommand.allCases {
            #expect(!KeyboardShortcutSpec.systemReserved.contains(command.shortcut), "\(command.id)")
        }
        // The ones a finance app would reach for first, and why they are not used.
        let taken: [KeyboardShortcutSpec] = [
            KeyboardShortcutSpec(.character("f"), [.command]),             // Find
            KeyboardShortcutSpec(.character(","), [.command]),             // Settings (the Settings app)
            KeyboardShortcutSpec(.character("f"), [.option, .command]),    // Find and Replace
            KeyboardShortcutSpec(.character("w"), [.command]),             // Close
            KeyboardShortcutSpec(.character("n"), [.command])              // New Window
        ]
        for shortcut in taken { #expect(KeyboardShortcutSpec.systemReserved.contains(shortcut), "\(shortcut.displayName)") }
    }

    @Test func everyShortcutUsesCommandAndAnUnshiftedKey() {
        for command in KeyboardCommand.allCases {
            let shortcut = command.shortcut
            #expect(shortcut.modifiers.contains(.command), "\(command.id)")
            guard case .character(let key) = shortcut.key else { continue }
            // Shift is a modifier; the key is what is printed on the key cap. A shifted symbol would also collide
            // with the system's text-alignment keys (Command-{ and Command-}).
            #expect(String(key) == String(key).lowercased(), "\(command.id)")
            #expect(!"{}<>?:\"|~!@#$%^&*()_+".contains(key), "\(command.id)")
        }
    }

    @Test func pagingUsesTheArrowKeysInTheirOwnDirection() {
        #expect(KeyboardCommand.nextPage.shortcut == KeyboardShortcutSpec(.rightArrow, [.option, .command]))
        #expect(KeyboardCommand.previousPage.shortcut == KeyboardShortcutSpec(.leftArrow, [.option, .command]))
    }

    @Test func everyCommandHasAUniqueIDATitleAndASymbol() {
        let commands = KeyboardCommand.allCases
        #expect(commands.count == 12)
        #expect(Set(commands.map(\.id)).count == commands.count)
        #expect(Set(commands).count == commands.count)
        #expect(Set(commands.map(\.title)).count == commands.count)
        for command in commands {
            #expect(!command.title.isEmpty)
            #expect(!command.symbol.isEmpty)
        }
        #expect(KeyboardCommand.pageCommands.map(\.title) == ["Dashboard", "Transactions", "Tags", "Recurring", "Accounts"])
        #expect(KeyboardCommand.pageCommands.map(\.symbol) == Destination.pages.map(\.symbol))
        // Not the system's "Settings…", which opens the Settings app.
        #expect(KeyboardCommand.settings.title == "AnyFinance Settings…")
    }
}

@Suite("Keyboard commands: what each one does")
struct KeyboardCommandResolverTests {
    @Test func everyCommandIsDisabledWhenNoSceneIsFocused() {
        for command in KeyboardCommand.allCases {
            #expect(Resolver.effect(for: command, in: nil) == nil, "\(command.id)")
        }
    }

    @Test func goCommandsSelectTheirPageFromAnywhere() {
        for start in Destination.allCases {
            for depth in [0, 1, 2] {
                for target in Destination.pages {
                    let state = State(destination: start, detailDepth: depth)
                    #expect(Resolver.effect(for: .open(target), in: state) == .select(target))
                }
            }
        }
    }

    @Test func settingsIsNotAGoPage() {
        #expect(Resolver.effect(for: .open(.settings), in: State()) == nil)
        #expect(!KeyboardCommand.allCases.contains(.open(.settings)))
    }

    @Test func nextPageLoopsForward() {
        let expected: [Destination: Destination] = [
            .dashboard: .transactions, .transactions: .tags, .tags: .recurring, .recurring: .accounts,
            .accounts: .dashboard
        ]
        for (start, next) in expected {
            #expect(Resolver.effect(for: .nextPage, in: State(destination: start)) == .select(next))
        }
    }

    @Test func previousPageLoopsBackward() {
        let expected: [Destination: Destination] = [
            .dashboard: .accounts, .transactions: .dashboard, .tags: .transactions, .recurring: .tags,
            .accounts: .recurring
        ]
        for (start, previous) in expected {
            #expect(Resolver.effect(for: .previousPage, in: State(destination: start)) == .select(previous))
        }
    }

    @Test func pagingFromAPushedDetailGoesToTheNeighboringPage() {
        let detail = State(destination: .accounts, detailDepth: 2)
        #expect(Resolver.effect(for: .nextPage, in: detail) == .select(.dashboard))
        #expect(Resolver.effect(for: .previousPage, in: detail) == .select(.recurring))
    }

    @Test func pagingFromSettingsShownAsAPageEntersTheLoopAtItsEnds() {
        let settings = State(destination: .settings)
        #expect(Resolver.effect(for: .nextPage, in: settings) == .select(.dashboard))
        #expect(Resolver.effect(for: .previousPage, in: settings) == .select(.accounts))
    }

    @Test func aFullLapInEitherDirectionReturnsToTheStart() {
        for start in Destination.pages {
            var forward = start
            var backward = start
            var seen: Set<Destination> = []
            for _ in Destination.pages {
                forward = Resolver.neighbor(of: forward, offset: 1)
                backward = Resolver.neighbor(of: backward, offset: -1)
                seen.insert(forward)
            }
            #expect(forward == start)
            #expect(backward == start)
            #expect(seen == Set(Destination.pages))
        }
    }

    @Test func backPopsOnlyWhenADetailIsShowing() {
        for destination in Destination.pages {
            #expect(Resolver.effect(for: .back, in: State(destination: destination)) == nil)
            #expect(Resolver.effect(for: .back, in: State(destination: destination, detailDepth: 1)) == .popDetail)
            #expect(Resolver.effect(for: .back, in: State(destination: destination, detailDepth: 3)) == .popDetail)
        }
    }

    @Test func searchOpensFromEveryPageAndDetail() {
        for destination in Destination.allCases {
            #expect(Resolver.effect(for: .search, in: State(destination: destination)) == .presentSearch)
            #expect(Resolver.effect(for: .search, in: State(destination: destination, detailDepth: 1)) == .presentSearch)
        }
    }

    @Test func settingsOpensUnlessSettingsIsAlreadyThePage() {
        for destination in Destination.pages {
            #expect(Resolver.effect(for: .settings, in: State(destination: destination)) == .presentSettings)
            #expect(Resolver.effect(for: .settings, in: State(destination: destination, detailDepth: 1)) == .presentSettings)
        }
        #expect(Resolver.effect(for: .settings, in: State(destination: .settings)) == nil)
    }

    @Test func filterIsEnabledOnlyWhereTheFilterButtonIs() {
        // Dashboard and Transactions, at the root: the pages whose toolbar carries Filter.
        #expect(Resolver.filterablePages == [.dashboard, .transactions])
        for destination in Destination.allCases {
            let expected: KeyboardCommandEffect? = [.dashboard, .transactions].contains(destination) ? .presentFilter : nil
            #expect(Resolver.effect(for: .filterTransactions, in: State(destination: destination)) == expected)
            // A pushed detail has no Filter button, on any page.
            #expect(Resolver.effect(for: .filterTransactions, in: State(destination: destination, detailDepth: 1)) == nil)
        }
    }

    @Test func syncIsAvailableWheneverASceneIsFocused() {
        for destination in Destination.allCases {
            for modal in [false, true] {
                let state = State(destination: destination, detailDepth: modal ? 1 : 0, isModalPresented: modal)
                #expect(Resolver.effect(for: .syncNow, in: state) == .sync)
            }
        }
    }

    @Test func aSheetDisablesEveryCommandExceptSync() {
        for destination in Destination.allCases {
            for depth in [0, 1] {
                let state = State(destination: destination, detailDepth: depth, isModalPresented: true)
                for command in KeyboardCommand.allCases where command != .syncNow {
                    #expect(Resolver.effect(for: command, in: state) == nil, "\(command.id)")
                }
            }
        }
    }

    @Test func onlyPageChangesAnimate() {
        #expect(KeyboardCommandEffect.select(.tags).animates)
        let still: [KeyboardCommandEffect] = [.popDetail, .presentSearch, .presentFilter, .presentSettings, .sync]
        for effect in still { #expect(!effect.animates) }
    }
}

@MainActor
@Suite("Keyboard commands: applied to AppState")
struct KeyboardCommandAppStateTests {
    typealias F = VMFixture

    private func recurring() -> RecurringViewModel {
        RecurringViewModel(store: F.store(), calendar: F.calendar, now: { F.now })
    }

    private func snapshot(_ appState: AppState, recurring: RecurringViewModel? = nil) -> KeyboardCommandState {
        KeyboardCommandState(appState: appState, recurring: recurring)
    }

    /// What the scene does for a key press: resolve against the live state, then apply.
    @discardableResult
    private func press(_ command: KeyboardCommand, _ appState: AppState,
                       recurring: RecurringViewModel? = nil) -> KeyboardCommandEffect? {
        let effect = Resolver.effect(for: command, in: snapshot(appState, recurring: recurring))
        effect?.apply(to: appState)
        return effect
    }

    @Test func theSnapshotReadsTheSceneState() {
        let appState = AppState()
        #expect(snapshot(appState) == KeyboardCommandState())
        appState.select(.tags)
        appState.openTag("TAG-1")
        appState.openAccount("ACT-1")
        #expect(snapshot(appState) == KeyboardCommandState(destination: .tags, detailDepth: 2, isModalPresented: false))
    }

    @Test func everyAppStatePresentationCountsAsModal() {
        let presentations: [(String, (AppState) -> Void)] = [
            ("filter", { $0.isTransactionFilterPresented = true }),
            ("settings", { $0.isSettingsPresented = true }),
            ("search", { $0.isSearchPresented = true }),
            ("help", { $0.isHelpPresented = true }),
            ("groups", { $0.isManagingGroups = true }),
            ("transaction", { $0.openTransaction("TRN-1") }),
            ("account settings", { $0.openAccountSettings("ACT-1") }),
            ("tag picker", { $0.transactionTagEditorID = "TRN-1" }),
            ("tag editor", { $0.tagEditor = .new(groupID: nil) }),
            ("group alert", { $0.groupEditor = .new })
        ]
        for (name, present) in presentations {
            let appState = AppState()
            #expect(!appState.isPresenting)
            present(appState)
            #expect(appState.isPresenting, "\(name)")
            #expect(snapshot(appState).isModalPresented, "\(name)")
            // The same set of presentations the App Intents route closes.
            #expect(appState.dismissPresentations(), "\(name)")
            #expect(!appState.isPresenting, "\(name)")
            #expect(!snapshot(appState).isModalPresented, "\(name)")
        }
    }

    @Test func searchHandingOverToATransactionStaysModalThroughout() {
        let appState = AppState()
        appState.isSearchPresented = true
        appState.openTransaction("TRN-1")
        // Search is closing and the transaction sheet has not opened yet: still nothing may be presented.
        #expect(!appState.isSearchPresented)
        #expect(appState.selectedTransactionID == nil)
        #expect(appState.isPresenting)
        #expect(press(.settings, appState) == nil)
        #expect(!appState.isSettingsPresented)
        appState.completeSearchDismissal()
        #expect(appState.selectedTransactionID == "TRN-1")
        #expect(appState.isPresenting)
    }

    @Test func recurringSheetsCountAsModal() {
        let appState = AppState()
        let model = recurring()
        #expect(!model.isPresenting)
        #expect(!snapshot(appState, recurring: model).isModalPresented)
        model.showSuggestions = true
        #expect(model.isPresenting)
        #expect(snapshot(appState, recurring: model).isModalPresented)
        #expect(press(.search, appState, recurring: model) == nil)
        #expect(!appState.isSearchPresented)
        #expect(model.dismissPresentations())
        #expect(!model.isPresenting)
        #expect(press(.search, appState, recurring: model) == .presentSearch)
    }

    @Test func eachGoCommandShowsItsPageRootAndClearsPushedDetails() {
        for target in Destination.pages {
            let appState = AppState()
            appState.select(.accounts)
            appState.openAccount("ACT-1")
            appState.openTag("TAG-1")
            #expect(press(.open(target), appState) == .select(target))
            #expect(appState.destination == target)
            // Like a sidebar tap: the root, even when the page was already selected.
            #expect(appState.navigationPath.isEmpty)
            #expect(appState.selectedTransactionID == nil)
            #expect(!appState.isPresenting)
        }
    }

    @Test func goCommandsKeepTheSharedFilterAndTheSidebarChoice() {
        let appState = AppState()
        appState.transactionFilter = .pending
        appState.setSidebarHidden(true)
        press(.open(.transactions), appState)
        press(.open(.tags), appState)
        #expect(appState.transactionFilter == .pending)
        #expect(appState.isSidebarHidden)
    }

    @Test func nextPageWalksTheLoopAndWrapsAround() {
        let appState = AppState()
        var visited: [Destination] = []
        for _ in 0..<6 {
            press(.nextPage, appState)
            visited.append(appState.destination)
        }
        #expect(visited == [.transactions, .tags, .recurring, .accounts, .dashboard, .transactions])
    }

    @Test func previousPageWalksTheLoopBackwardAndWrapsAround() {
        let appState = AppState()
        var visited: [Destination] = []
        for _ in 0..<6 {
            press(.previousPage, appState)
            visited.append(appState.destination)
        }
        #expect(visited == [.accounts, .recurring, .tags, .transactions, .dashboard, .accounts])
    }

    @Test func pagingFromAPushedDetailLandsOnTheNeighborsRoot() {
        let appState = AppState()
        appState.select(.tags)
        appState.openTag("TAG-1")
        press(.nextPage, appState)
        #expect(appState.destination == .recurring)
        #expect(appState.navigationPath.isEmpty)

        appState.select(.dashboard)
        appState.openUntaggedTransactions()
        press(.previousPage, appState)
        #expect(appState.destination == .accounts)
        #expect(appState.navigationPath.isEmpty)
    }

    @Test func backPopsOneDetailAtATimeAndStopsAtTheRoot() {
        let appState = AppState()
        appState.select(.accounts)
        appState.openAccount("ACT-1")
        appState.openTag("TAG-1")
        #expect(press(.back, appState) == .popDetail)
        #expect(appState.navigationPath == [.account("ACT-1")])
        #expect(appState.destination == .accounts)
        #expect(press(.back, appState) == .popDetail)
        #expect(appState.navigationPath.isEmpty)
        // Disabled at the root: nothing changes.
        #expect(press(.back, appState) == nil)
        #expect(appState.destination == .accounts)
        #expect(appState.navigationPath.isEmpty)
    }

    @Test func applyingBackAtTheRootIsHarmless() {
        let appState = AppState()
        KeyboardCommandEffect.popDetail.apply(to: appState)
        #expect(appState.navigationPath.isEmpty)
        #expect(appState.destination == .dashboard)
    }

    @Test func searchSettingsAndFilterEachPresentTheirOwnSheet() {
        let search = AppState()
        #expect(press(.search, search) == .presentSearch)
        #expect(search.isSearchPresented && !search.isSettingsPresented && !search.isTransactionFilterPresented)

        let settings = AppState()
        #expect(press(.settings, settings) == .presentSettings)
        #expect(settings.isSettingsPresented && !settings.isSearchPresented && !settings.isTransactionFilterPresented)
        // A sheet, not the page: the destination stays.
        #expect(settings.destination == .dashboard)

        let filter = AppState()
        filter.select(.transactions)
        #expect(press(.filterTransactions, filter) == .presentFilter)
        #expect(filter.isTransactionFilterPresented && !filter.isSearchPresented && !filter.isSettingsPresented)
        #expect(filter.destination == .transactions)
    }

    @Test func searchOpensAboveADetailWithoutLeavingIt() {
        let appState = AppState()
        appState.select(.accounts)
        appState.openAccount("ACT-1")
        press(.search, appState)
        #expect(appState.isSearchPresented)
        #expect(appState.destination == .accounts)
        #expect(appState.navigationPath == [.account("ACT-1")])
    }

    @Test func neverTwoRootSheetsAtOnce() {
        let openers: [KeyboardCommand] = [.search, .settings, .filterTransactions]
        for first in openers {
            for second in openers {
                let appState = AppState()
                press(first, appState)
                let before = [appState.isSearchPresented, appState.isSettingsPresented, appState.isTransactionFilterPresented]
                #expect(before.filter { $0 }.count == 1)
                // While the first sheet is up the second command is disabled, and the sheet stays as it was.
                #expect(press(second, appState) == nil)
                #expect([appState.isSearchPresented, appState.isSettingsPresented, appState.isTransactionFilterPresented] == before)
            }
        }
    }

    @Test func aTransactionSheetKeepsItsPageUntilItIsClosed() {
        let appState = AppState()
        appState.select(.tags)
        appState.openTag("TAG-1")
        appState.openTransaction("TRN-1")
        for command in KeyboardCommand.allCases where command != .syncNow {
            #expect(press(command, appState) == nil, "\(command.id)")
        }
        #expect(appState.selectedTransactionID == "TRN-1")
        #expect(appState.destination == .tags)
        #expect(appState.navigationPath == [.tag("TAG-1")])
        // Closed (Escape, Close or a swipe): commands work again.
        appState.selectedTransactionID = nil
        #expect(press(.open(.dashboard), appState) == .select(.dashboard))
        #expect(appState.destination == .dashboard)
    }

    @Test func filterFollowsThePageAndTheNavigationDepth() {
        let appState = AppState()
        #expect(press(.filterTransactions, appState) == .presentFilter)
        appState.isTransactionFilterPresented = false

        appState.openUntaggedTransactions()
        #expect(press(.filterTransactions, appState) == nil)
        press(.back, appState)

        for page in [Destination.tags, .recurring, .accounts] {
            press(.open(page), appState)
            #expect(press(.filterTransactions, appState) == nil)
            #expect(!appState.isTransactionFilterPresented)
        }
        press(.open(.transactions), appState)
        #expect(press(.filterTransactions, appState) == .presentFilter)
        #expect(appState.isTransactionFilterPresented)
    }

    @Test func commandsNeverTouchTheSidebarChoiceAtEitherWidth() {
        // The sidebar toggle is the regular-width toolbar button's alone; no command hides or shows it.
        for hidden in [false, true] {
            let appState = AppState()
            appState.setSidebarHidden(hidden)
            for command in KeyboardCommand.allCases {
                press(command, appState)
                appState.dismissPresentations()
            }
            #expect(appState.isSidebarHidden == hidden)
        }
    }

    @Test func syncLeavesNavigationAndSheetsAlone() {
        let appState = AppState()
        appState.select(.recurring)
        appState.isSettingsPresented = true
        #expect(press(.syncNow, appState) == .sync)
        #expect(appState.destination == .recurring)
        #expect(appState.isSettingsPresented)
        #expect(appState.navigationPath.isEmpty)
    }

    @Test func syncNowIsTheManualRequestPullToRefreshMakes() async {
        let service = RecordingSyncService()
        let controller = SyncController(service: service)
        #expect(Resolver.effect(for: .syncNow, in: KeyboardCommandState()) == .sync)
        // What the scene runs for `.sync`, and what `.refreshable` runs on every page.
        await controller.requestSync()
        #expect(await service.triggers == [.manual])
        // Not connected is reported through the usual sync state, never as an error.
        #expect(controller.phase == .notConnected)
    }
}

private actor RecordingSyncService: SyncService {
    private(set) var triggers: [SyncTrigger] = []

    func sync(trigger: SyncTrigger) async throws -> SyncResult {
        triggers.append(trigger)
        return .notConnected
    }

    func status() async -> SyncStatusSnapshot { SyncStatusSnapshot() }
}
