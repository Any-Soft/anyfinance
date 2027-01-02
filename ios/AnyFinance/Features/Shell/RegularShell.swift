import SwiftUI

/// One stable two-column shell for every destination. Details push in the content column.
/// The sidebar can be hidden (`AppState.isSidebarHidden`); content then takes the full width.
struct RegularShell: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.pixelLength) private var pixelLength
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
            // The sidebar plus its one-pixel divider, on a whole pixel like the stack's edge when it sits beside them.
            let pageInset = ((sidebarWidth + pixelLength) / pixelLength).rounded() * pixelLength
            // One `AnyLayout`, so a rotation between the two arrangements keeps the stack's identity.
            let columns = insetsPages
                ? AnyLayout(ZStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout(spacing: 0))
            columns {
                if !appState.isSidebarHidden {
                    // One group, so the sidebar and its divider slide by the same distance.
                    HStack(spacing: 0) {
                        RegularSidebar(selectionProgress: pageProgress, headerSpace: headerSpace)
                            .frame(width: sidebarWidth)
                            .frame(maxHeight: .infinity)
                        Divider()
                    }
                    .ignoresSafeArea(.container, edges: headerSpace > 0 ? .top : [])
                    .transition(.move(edge: .leading))
                    // Above a full-width stack, so the sidebar draws over it and receives its own touches.
                    .zIndex(1)
                }
                NavigationStack(path: $appState.navigationPath) {
                    root
                        .afPinnedPageTitle(appState.destination.title)
                        .modifier(SidebarInset(width: pageInset, isActive: insetsPages))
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
                                .modifier(SidebarInset(width: pageInset, isActive: insetsPages))
                                .toolbarMinimizationBehavior(.never, for: .navigationBar)
                                .scrollEdgeEffectStyle(.soft, for: .top)
                                .toolbar {
                                    SidebarToggleToolbar()
                                    RegularSearchToolbar()
                                }
                        }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // Beside the sidebar the whole stack resizes; it takes its new frame at once, like an inset page.
                .withoutSidebarAnimation(value: appState.isSidebarHidden)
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

/// Keeps a page clear of the sidebar while it is shown over a full-width navigation stack. It stays applied, inactive,
/// when the whole stack sits beside the sidebar, so a rotation keeps the page's identity.
private struct SidebarInset: ViewModifier {
    @Environment(AppState.self) private var appState
    let width: CGFloat
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.leading, isActive && !appState.isSidebarHidden ? width : 0)
            // A pushed page slides in with its inset; keep that strip on the canvas color.
            .background(AFColor.bgCanvas)
            // Outside the padding, so the inset itself changes in one step.
            .withoutSidebarAnimation(value: appState.isSidebarHidden)
    }
}

private extension View {
    /// On a sidebar toggle only the sidebar slides; this content takes its final width in a single layout. The pager's
    /// page offsets are multiples of its width, so an animated width (or a geometry group, which passes every
    /// intermediate width down) can leave it between two pages. Other animations are unaffected.
    func withoutSidebarAnimation(value isSidebarHidden: Bool) -> some View {
        transaction(value: isSidebarHidden) {
            $0.animation = nil
            $0.disablesAnimations = true
        }
    }
}
