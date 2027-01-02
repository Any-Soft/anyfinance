import SwiftUI

/// One navigation container owns Duo's native side toolbar; only page contents swipe underneath the heading.
struct CompactShell: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @State private var progress = PagerProgress(0)
    @State private var titleHeight: CGFloat = AFSpace.rowMinHeight
    @State private var toolbarDestination: Destination?

    private var actionPage: Destination { toolbarDestination ?? appState.destination }

    var body: some View {
        @Bindable var appState = appState
        NavigationStack(path: $appState.navigationPath) {
            if appState.destination == .settings {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: AFSymbol.close) { appState.select(.dashboard) }
                        }
                    }
            } else {
                PrimaryPager(progress: progress)
                    .navigationTitle("")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbarVisibility(verticalEdge == nil ? .hidden : .visible, for: .navigationBar)
                    .toolbarMinimizationBehavior(.never, for: .navigationBar)
                    .ignoresSafeArea(.container, edges: verticalEdge == nil ? [] : .top)
                    .toolbar {
                        if actionPage == .recurring {
                            ToolbarItem(placement: verticalEdge == nil ? .bottomBar : .topBarTrailing) { RecurringFilterMenu() }
                        }
                        if actionPage == .tags {
                            TagManagementToolbar(placement: .bottomBar)
                        }
                        if actionPage == .transactions || actionPage == .dashboard {
                            ToolbarItemGroup(placement: verticalEdge == nil ? .bottomBar : .topBarTrailing) {
                                TransactionFilterButton()
                                SavedFilterShortcutButtons()
                                if appState.transactionFilter.isActive { ClearTransactionFiltersButton() }
                            }
                        }
                        ToolbarItemGroup(placement: .bottomBar) {
                            Button("Settings", systemImage: Destination.settings.symbol) { appState.isSettingsPresented = true }
                            Button("Search", systemImage: AFSymbol.search) { appState.isSearchPresented = true }
                        }
                    }
                    .navigationDestination(for: DetailRoute.self) { route in
                        DetailDestinationView(route: route)
                        .toolbarVisibility(.visible, for: .navigationBar)
                        .toolbarMinimizationBehavior(.never, for: .navigationBar)
                        .scrollEdgeEffectStyle(.soft, for: .top)
                    }
            }
        }
        .padding(.top, appState.destination != .settings && appState.navigationPath.isEmpty ? titleHeight : 0)
        .overlay(alignment: .top) {
            if appState.destination != .settings, appState.navigationPath.isEmpty {
                PageTitleStrip(progress: progress)
                    .background(AFColor.bgCanvas)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(AFColor.bgCanvas.ignoresSafeArea())
        .onChange(of: appState.destination, initial: true) { _, destination in
            // Animate only the controls' state. The interactive pager keeps its native drag transaction.
            withAnimation(toolbarDestination == nil || reduceMotion ? nil : .smooth(duration: 0.25)) {
                toolbarDestination = destination
            }
        }
    }
}
