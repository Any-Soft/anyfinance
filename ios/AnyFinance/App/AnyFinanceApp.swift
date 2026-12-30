import SwiftUI

@main
struct AnyFinanceApp: App {
    // App-wide services: SwiftData container, Keychain-backed credentials, sync, connection. They live above
    // every scene and every size-class swap, so a fold never reloads data or resets sync state.
    // Per-scene UI state is owned by `RootView`.
    @State private var environment: AppEnvironment
    /// What Siri, Spotlight and Shortcuts read: the same store, plus the route they ask the scene to follow.
    @State private var intents: AppIntentServices

    init() {
        let environment = DemoMode.isEnabled ? AppEnvironment.demo() : AppEnvironment.live()
        let intents = AppIntentServices(store: environment.store, connection: environment.connection)
        // Registered here, not in a view: the system can launch the app in the background to run an intent, with
        // no scene at all.
        intents.register()
        _environment = State(initialValue: environment)
        _intents = State(initialValue: intents)
    }

    var body: some Scene {
        let syncService = environment.syncService
        let backgroundCategorization = environment.backgroundCategorization
        let env = environment
        WindowGroup {
            RootView(store: env.store, splitwise: env.splitwise, prepare: DemoMode.isEnabled ? { await env.seedDemoPlaidState() } : nil)
                .appEnvironment(environment)
                .environment(intents)
        }
        // iPad menu bar and hardware-keyboard shortcuts; they act on the focused scene (`Keyboard/`).
        .commands { KeyboardCommands() }
        // Registers the BGAppRefreshTask handler. Scheduling happens in RootView and after each run.
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run(syncService, categorize: backgroundCategorization)
        }
    }
}
