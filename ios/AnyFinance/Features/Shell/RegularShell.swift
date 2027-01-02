import SwiftUI

/// One stable two-column shell for every destination. Details push in the content column.
/// The sidebar can be hidden (`AppState.isSidebarHidden`); content then takes the full width.
struct RegularShell: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var toolbarDestination: Destination?
    @State private var pageProgress = PagerProgress()

    private var actionPage: Destination { toolbarDestination ?? appState.destination }

    var body: some View {
        @Bindable var appState = appState
        GeometryReader { geometry in
            // A tall horizontal bar reserves the entire top band, even over the sidebar.
            // Let its scrolling brand use that space, with controls below the bar.
            let headerSpace = geometry.safeAreaInsets.top > AFSpace.rowMinHeight ? geometry.safeAreaInsets.top : 0
            HStack(spacing: 0) {
                if !appState.isSidebarHidden {
                    // One group, so the sidebar and its divider slide by the same distance.
                    HStack(spacing: 0) {
                        RegularSidebar(selectionProgress: pageProgress, headerSpace: headerSpace)
                            .frame(width: AFLayout.sidebarWidth(availableWidth: geometry.size.width))
                            .frame(maxHeight: .infinity)
                        Divider()
                    }
                    .ignoresSafeArea(.container, edges: headerSpace > 0 ? .top : [])
                    .transition(.move(edge: .leading))
                }
                NavigationStack(path: $appState.navigationPath) {
                    root
                        .afPinnedPageTitle(appState.destination.title)
                        .toolbarTitleAlignment(.leading)
                        .toolbarMinimizationBehavior(.never, for: .navigationBar)
                        .scrollEdgeEffectStyle(.soft, for: .top)
                        .toolbar {
                            SidebarToggleToolbar(hasKeyboardShortcut: true)
                            RegularSearchToolbar()
                            if actionPage == .dashboard || actionPage == .transactions {
                                ToolbarItemGroup(placement: .topBarTrailing) {
                                    TransactionFilterButton()
                                    SavedFilterShortcutButtons()
                                    if appState.transactionFilter.isActive { ClearTransactionFiltersButton() }
                                }
                            }
                            if actionPage == .recurring {
                                ToolbarItem(placement: .topBarTrailing) { RecurringFilterMenu() }
                            }
                            if actionPage == .tags { TagManagementToolbar(placement: .primaryAction) }
                        }
                        .navigationDestination(for: DetailRoute.self) { route in
                            DetailDestinationView(route: route)
                                .toolbarMinimizationBehavior(.never, for: .navigationBar)
                                .scrollEdgeEffectStyle(.soft, for: .top)
                                .toolbar {
                                    SidebarToggleToolbar()
                                    RegularSearchToolbar()
                                }
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // On a toggle only the column's frame animates, resolved by the geometry group; its title, lists and
                // charts follow that frame without animating their own layout. Other animations are unaffected.
                .transaction(value: appState.isSidebarHidden) { $0.animation = nil }
                .geometryGroup()
            }
        }
        .background(AFColor.bgCanvas)
        .onChange(of: appState.destination, initial: true) { _, destination in
            withAnimation(toolbarDestination == nil || reduceMotion ? nil : .smooth(duration: 0.25)) {
                toolbarDestination = destination
            }
        }
    }

    @ViewBuilder private var root: some View {
        if appState.destination == .settings {
            SettingsView()
        } else {
            PrimaryPager(progress: pageProgress)
        }
    }
}
