import Foundation
import Observation

/// Where an App Intent wants the app to go. A plain value, applied to `AppState` by `RootView`, so Siri and Shortcuts
/// use the same navigation as taps and both shells follow it.
struct AppIntentRoute: Equatable, Sendable {
    let destination: Destination
    /// Non-nil presents global search starting with this text (empty: the empty Search sheet).
    let searchQuery: String?

    static func page(_ destination: Destination) -> AppIntentRoute {
        AppIntentRoute(destination: destination, searchQuery: nil)
    }

    /// Search opens above Transactions.
    static func search(_ query: String) -> AppIntentRoute {
        AppIntentRoute(destination: .transactions, searchQuery: TransactionSearchSummary.normalized(query))
    }

    /// How long a sheet that was showing gets to finish dismissing before Search is presented. The app never
    /// presents two root sheets at once (see `AppState.openTransaction`).
    static let sheetHandoff: Duration = .milliseconds(600)

    var presentsSearch: Bool { searchQuery != nil }

    /// Step 1: close whatever is covering the page and show the destination's root.
    /// Returns whether a sheet was showing, in which case `present` must wait for `sheetHandoff`.
    @MainActor
    func prepare(_ appState: AppState) -> Bool {
        let wasPresenting = appState.dismissPresentations()
        appState.select(destination)
        appState.navigationPath = []
        return wasPresenting
    }

    /// Step 2: hand the query to global search. The sheet takes the text when it appears.
    @MainActor
    func present(_ appState: AppState) {
        guard let searchQuery else { return }
        appState.searchText = searchQuery
        appState.isSearchPresented = true
    }
}

/// Holds the newest route until a scene can apply it. An intent may run before the first scene has finished its
/// launch routing (a cold start, demo mode's `-DemoScreen`, the debug start page), so the route waits and then wins.
@MainActor
@Observable
final class AppIntentRouter {
    private(set) var pending: AppIntentRoute?
    /// Changes on every request, so asking for the same page twice is still noticed.
    private(set) var requestCount = 0

    func open(_ route: AppIntentRoute) {
        pending = route
        requestCount += 1
    }

    /// Hands the route to the first scene that has finished its own launch routing; nil until then, and nil once taken.
    func take(afterLaunchRouting finished: Bool) -> AppIntentRoute? {
        guard finished, let route = pending else { return nil }
        pending = nil
        return route
    }
}
