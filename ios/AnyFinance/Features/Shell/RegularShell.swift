import SwiftUI

/// One stable two-column shell for every destination. Details push in the content column.
/// The sidebar can be hidden (`AppState.isSidebarHidden`); content then takes the full width.
struct RegularShell: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @State private var toolbarDestination: Destination?
    @State private var pageProgress = PagerProgress()

    private var actionPage: Destination { toolbarDestination ?? appState.destination }

    /// With trailing vertical bars the stack stays full width and its pages make room for the sidebar: resizing the
    /// stack made the system swap the bars to horizontal and back during a toggle. Horizontal bars, and vertical bars
    /// on the sidebar's own edge, need the stack itself beside the sidebar. So does the demo-only Settings root,
    /// whose own links push pages this shell does not inset.
    private var insetsPages: Bool { verticalEdge == .trailing && appState.destination != .settings }

    var body: some View {
        @Bindable var appState = appState
        GeometryReader { geometry in
            // A tall horizontal bar reserves the entire top band, even over the sidebar.
            // Let its scrolling brand use that space, with controls below the bar.
            let headerSpace = geometry.safeAreaInsets.top > AFSpace.rowMinHeight ? geometry.safeAreaInsets.top : 0
            let sidebarWidth = AFLayout.sidebarWidth(availableWidth: geometry.size.width)
            ZStack(alignment: .leading) {
                if !appState.isSidebarHidden {
                    // One group, so the sidebar and its divider slide by the same distance.
                    HStack(spacing: 0) {
                        RegularSidebar(selectionProgress: pageProgress, headerSpace: headerSpace)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                    }
                    .frame(width: sidebarWidth)
                    .ignoresSafeArea(.container, edges: headerSpace > 0 ? .top : [])
                    .transition(.move(edge: .leading))
                    // Above the full-width stack, so the sidebar draws over it and receives its own touches.
                    .zIndex(1)
                }
                NavigationStack(path: $appState.navigationPath) {
                    root
                        .afPinnedPageTitle(appState.destination.title)
                        .modifier(SidebarInset(width: sidebarWidth, isActive: insetsPages))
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
                                .modifier(SidebarInset(width: sidebarWidth, isActive: insetsPages))
                                .toolbarMinimizationBehavior(.never, for: .navigationBar)
                                .scrollEdgeEffectStyle(.soft, for: .top)
                                .toolbar {
                                    SidebarToggleToolbar()
                                    RegularSearchToolbar()
                                }
                        }
                }
                .modifier(SidebarInset(width: sidebarWidth, isActive: !insetsPages))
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

/// Keeps content clear of the sidebar while it is shown. `RegularShell` activates it on either the navigation stack or
/// its pages, never both; it stays applied in both places so a rotation keeps the stack's identity.
private struct SidebarInset: ViewModifier {
    @Environment(AppState.self) private var appState
    let width: CGFloat
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // On a toggle only the frame animates, resolved by the geometry group; titles, lists and charts follow it
            // without animating their own layout. Other animations are unaffected.
            .transaction(value: appState.isSidebarHidden) { if isActive { $0.animation = nil } }
            .geometryGroup()
            .padding(.leading, isActive && !appState.isSidebarHidden ? width : 0)
            // A pushed page slides in with its inset; keep that strip on the canvas color.
            .background(AFColor.bgCanvas)
    }
}
