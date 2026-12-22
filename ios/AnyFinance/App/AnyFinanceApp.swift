import SwiftUI

@main
struct AnyFinanceApp: App {
    // App-wide services: SwiftData container, Keychain-backed credentials, sync, connection. They live above
    // every scene and every size-class swap, so a fold never reloads data or resets sync state.
    // Per-scene UI state is owned by `RootView`.
    @State private var environment = DemoMode.isEnabled ? AppEnvironment.demo() : AppEnvironment.live()

    var body: some Scene {
        let syncService = environment.syncService
        let backgroundCategorization = environment.backgroundCategorization
        let env = environment
        WindowGroup {
            RootView(store: env.store, splitwise: env.splitwise, prepare: DemoMode.isEnabled ? { await env.seedDemoPlaidState() } : nil)
                .appEnvironment(environment)
        }
        // Registers the BGAppRefreshTask handler. Scheduling happens in RootView and after each run.
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run(syncService, categorize: backgroundCategorization)
        }
    }
}
