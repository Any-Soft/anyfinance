import SwiftUI

/// Shared native paging for the compact canvas and the regular content column.
struct PrimaryPager: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Write-only here: reading it in `body` would re-evaluate every page on each frame of a swipe.
    let progress: PagerProgress
    @State private var pages = PageCycle.centered(on: .dashboard)
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var centeringOn: Destination?

    private var selection: Binding<Destination?> {
        Binding(
            get: { appState.destination },
            set: { if centeringOn == nil, let destination = $0 { appState.destinationSelection = destination } }
        )
    }

    var body: some View {
        // The pager itself ignores the bottom safe area (below), so its own GeometryReader reports a zero bottom
        // inset. Measure the region the floating bottom bar and home indicator occupy from this outer reader,
        // which still sees the safe area, and hand it to the pages.
        GeometryReader { safeArea in
            pager(bottomBarRegion: safeArea.safeAreaInsets.bottom)
        }
    }

    private func pager(bottomBarRegion: CGFloat) -> some View {
        GeometryReader { geometry in
            // Extend only the rendering into the native trailing safe area. Page sizes,
            // content gutters and hit regions stay unchanged, and resting amounts stay opaque.
            let fadeWidth = reduceTransparency ? 0 : min(AFLayout.pageEdgeFadeWidth, geometry.safeAreaInsets.trailing)
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(pages) { destination in
                            page(destination)
                                .modifier(PageTopFade())
                                // Pages extend under the floating bottom bar; tell them how tall that region is.
                                .environment(\.pageBottomBarRegion, bottomBarRegion)
                                .frame(width: geometry.size.width, height: geometry.size.height)
                                .background(AFColor.bgCanvas)
                                .id(destination)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: selection, anchor: .leading)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .padding(.trailing, fadeWidth)
                .mask {
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: reduceTransparency ? 0 : AFLayout.pageEdgeFadeWidth)
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: fadeWidth)
                    }
                }
                .padding(.trailing, -fadeWidth)
                .onScrollGeometryChange(for: PageScrollSample.self) { scroll in
                    let offset = scroll.containerSize.width > 0 ? scroll.contentOffset.x / scroll.containerSize.width : 0
                    return PageScrollSample(
                        progress: PageCycle.normalized(CGFloat(pages[0].pageIndex) + offset), leadingPage: pages[0],
                        containerWidth: scroll.containerSize.width, contentWidth: scroll.contentSize.width
                    )
                } action: { old, sample in
                    let value = sample.progress
                    // The scroll view now has its new size, so this anchor cannot use the old page width.
                    let resized = old.containerWidth != sample.containerWidth || old.contentWidth != sample.contentWidth
                    if resized { anchorSelection(reader) }
                    if let destination = centeringOn ?? (resized ? appState.destination : nil) {
                        // Ignore the old offset during the layout change; keep the title and selection still.
                        let delta = abs(value - CGFloat(destination.pageIndex))
                        guard min(delta, CGFloat(Destination.pages.count) - delta) < 0.001 else { return }
                        centeringOn = nil
                    }
                    progress.update(value)
                }
                .onChange(of: pages) { _, _ in anchorSelection(reader) }
                .onScrollPhaseChange { _, phase in
                    scrollPhase = phase
                    if phase == .idle { centerSelection() }
                }
                .task(id: appState.destination) {
                    // An immediate (e.g. Reduce Motion) navigation may have no animated scroll phase.
                    await Task.yield()
                    if scrollPhase == .idle { centerSelection() }
                }
                .task(id: geometry.size.width) {
                    // Folding can create the pager before its final safe-area width is known.
                    // Re-anchor after every width change so the old offset cannot land between pages.
                    centerSelection()
                    anchorSelection(reader)
                }
            }
        }
        .ignoresSafeArea(.container, edges: sizeClass == .compact ? [.top, .bottom] : .bottom)
        .background(AFColor.bgCanvas)
    }

    /// Puts the selected page at the leading edge at once, without a scroll animation.
    private func anchorSelection(_ reader: ScrollViewProxy) {
        var transaction = SwiftUI.Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(appState.destination, anchor: .leading)
        }
    }

    private func centerSelection() {
        let centered = PageCycle.centered(on: appState.destination)
        guard pages != centered else { return }
        var transaction = SwiftUI.Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            // Keep the same view identities, then re-anchor the selected page in onChange.
            centeringOn = appState.destination
            pages = centered
            progress.update(CGFloat(appState.destination.pageIndex))
        }
    }

    @ViewBuilder private func page(_ destination: Destination) -> some View {
        @Bindable var appState = appState
        switch destination {
        case .dashboard: DashboardView()
        case .transactions: TransactionsListView()
        case .accounts: AccountsOverviewView(selection: $appState.selectedAccountID)
        case .tags: TagsListView(selection: $appState.selectedTagID)
        case .recurring: RecurringView()
        case .settings: EmptyView()
        }
    }
}

extension EnvironmentValues {
    /// The pager's measured bottom safe-area inset: the region its pages extend into, under the floating bottom
    /// bar and the home indicator. 0 outside the pager. Pages use it with `AFLayout.bottomBarClearance`.
    @Entry var pageBottomBarRegion: CGFloat = 0
}

/// Include the ordering and widths so the observer runs after a reorder or resize even if the logical progress is
/// unchanged.
private struct PageScrollSample: Equatable {
    let progress: CGFloat
    let leadingPage: Destination
    let containerWidth: CGFloat
    let contentWidth: CGFloat
}

/// A viewport mask, with no overlay or layout inset. Resting headlines remain fully opaque;
/// content softens as it scrolls under the fixed heading. No timed animation follows the gesture.
private struct PageTopFade: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var scrolled: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                // Clamped, so scrolling beyond the fade's range does not update the mask.
                AFLayout.pageTopFadeDistance(scrolled: scroll.contentOffset.y + scroll.contentInsets.top)
            } action: { _, offset in
                scrolled = offset
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.black.opacity(reduceTransparency ? 1 : 1 - scrolled / AFLayout.pageEdgeFadeWidth), .black],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: AFLayout.pageEdgeFadeWidth)
                    Rectangle()
                }
            }
    }
}
