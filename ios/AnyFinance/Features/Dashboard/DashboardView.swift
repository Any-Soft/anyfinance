import SwiftUI

/// Dashboard: Monthly spending, Recent transactions, Top tags. No logic lives here: every
/// number, string and grouping comes from `DashboardViewModel`. The same view is used in compact and regular; only
/// the arrangement of the sections (`DashboardLayout`) differs. The shell owns titles and toolbars.
struct DashboardView: View {
    @Environment(DashboardViewModel.self) private var viewModel
    @Environment(SyncController.self) private var sync
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.pageBottomBarRegion) private var bottomBarRegion

    /// The arrangement the measured canvas has room for at regular width. Storing the mode rather than the width
    /// keeps a fold or rotation from updating the whole list on every intermediate size.
    @State private var regularLayout: DashboardLayout = .single
    /// The bottom content inset the list already applies by itself (measured; 0 until the first layout pass).
    @State private var systemBottomInset: CGFloat = 0

    /// Space after the last section, so it can scroll fully above the floating bottom bar without overscroll.
    /// 0 next to Duo's vertical side bars and wherever the system already reserves the region.
    private var bottomClearance: CGFloat {
        AFLayout.bottomBarClearance(
            bottomBarRegion: bottomBarRegion, systemInset: systemBottomInset, hasVerticalBars: verticalEdge != nil
        )
    }

    private var layout: DashboardLayout {
        horizontalSizeClass == .regular ? regularLayout : .single
    }

    var body: some View {
        List {
            sections
                // Content gutters sit inside the system's per-edge safe areas.
                .afContentInsets()
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .buttonStyle(.plain)
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        // The bottom margin stays explicit (0) so the only space after the content is `bottomClearance`, which is
        // derived from measured insets and therefore cannot double count what the system reserves.
        .contentMargins(.bottom, 0, for: .scrollContent)
        .scrollContentBackground(.hidden)
        .onGeometryChange(for: DashboardLayout.self) {
            DashboardLayout.resolve(isRegular: true, canvasWidth: $0.size.width)
        } action: { regularLayout = $0 }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentInsets.bottom } action: { _, inset in
            systemBottomInset = inset
        }
        .background(AFColor.bgCanvas)
        .refreshable { await sync.requestSync() }
    }

    private var sections: some View {
        VStack(spacing: AFSpace.sectionSpacing) {
            VStack(spacing: 0) {
                MonthlySpendingCard()
                Divider()
            }
            if layout == .twoColumns {
                HStack(alignment: .top, spacing: AFSpace.s24) {
                    RecentTransactionsSection()
                    TopTagsCard()
                }
            } else {
                RecentTransactionsSection()
                Divider()
                TopTagsCard()
            }
        }
        // Inside the content, not a scroll inset: the measured `systemBottomInset` stays independent of it.
        .padding(.bottom, bottomClearance)
    }
}

// MARK: - Sections

private struct RecentTransactionsSection: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(DashboardViewModel.self) private var viewModel

    var body: some View {
        let sections = viewModel.recentSections
        Card("Recent transactions", link: CardLink("View all") { viewModel.showTransactions() }) {
            if sections.isEmpty {
                Text("Your latest transactions will appear here.")
                    .font(AFFont.callout)
                    .foregroundStyle(AFColor.inkSecondary)
            } else {
                VStack(alignment: .leading, spacing: AFSpace.s8) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 0) {
                            CapsHeader(section.title)
                                .padding(.bottom, AFSpace.s4)
                            ForEach(section.rows) { row in
                                TransactionItem(row: row)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct TopTagsCard: View {
    @Environment(DashboardViewModel.self) private var viewModel
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var viewModel = viewModel
        Card("Top tags", link: CardLink("View all") { viewModel.showTags() }, headerAccessory: {
            if viewModel.canShowGroups {
                TopModeToggle(selection: $viewModel.topMode)
            }
        }) {
            // Keep the ranking area's measured height stable so switching at the bottom
            // of the dashboard doesn't make List clamp its offset and move the controls.
            ZStack(alignment: .topLeading) {
                tagRows
                    .opacity(viewModel.topMode == .tags ? 1 : 0)
                    .allowsHitTesting(viewModel.topMode == .tags)
                    .accessibilityHidden(viewModel.topMode != .tags)
                groupRows
                    .opacity(viewModel.topMode == .groups ? 1 : 0)
                    .allowsHitTesting(viewModel.topMode == .groups)
                    .accessibilityHidden(viewModel.topMode != .groups)
            }
        }
    }

    @ViewBuilder private var tagRows: some View {
        let rows = viewModel.topTags
        if rows.isEmpty {
            emptyText
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    Button {
                        viewModel.openTag(row.categoryID)
                    } label: {
                        CategorySpendLine(row: row)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var groupRows: some View {
        let rows = viewModel.topGroups
        if rows.isEmpty {
            emptyText
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    Button {
                        viewModel.showTags()
                    } label: {
                        GroupSpendLine(row: row)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyText: some View {
        Text("No \(appState.spendingMetric.title.lowercased()) totals this month.")
            .font(AFFont.callout)
            .foregroundStyle(AFColor.inkSecondary)
    }
}

/// Tags | Groups: a small monochrome capsule pair, the selected one on the inset fill (like `RangePicker`).
private struct TopModeToggle: View {
    @Binding var selection: TopSpendMode

    var body: some View {
        HStack(spacing: AFSpace.s4) {
            ForEach(TopSpendMode.allCases) { mode in
                let isSelected = mode == selection
                Button {
                    selection = mode
                } label: {
                    Text(mode.title)
                        .font(AFFont.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, AFSpace.s8)
                        .frame(minHeight: AFSpace.timeframeChipHeight)
                        .foregroundStyle(isSelected ? AFColor.inkPrimary : AFColor.inkSecondary)
                        .background(isSelected ? AFColor.bgInset : Color.clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("top-spend-mode-\(mode.rawValue)")
            }
        }
    }
}

/// dot, emoji, name ... amount, for Top tags. The Tags list compares two months in `TagComparisonLine`.
struct CategorySpendLine: View {
    let row: CategorySpendRow
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AFSpace.s8) {
            CategoryDot(color: row.color)
            Text(verbatim: row.emoji)
            Text(row.name)
                .font(AFFont.body)
                .foregroundStyle(AFColor.inkPrimary)
                .lineLimit(1)
            Spacer(minLength: AFSpace.s8)
            if row.includesInSpending {
                AmountText(amount: appState.spendingMetric.signedAmount(row.amount), size: .regular,
                           isMuted: row.amount == 0, fractionDigits: 0)
            } else {
                Text("Excluded")
                    .font(AFFont.caption)
                    .foregroundStyle(AFColor.inkSecondary)
            }
        }
        .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.tagListRowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// folder, name ... amount. A group has no emoji or color (color is for tags only).
struct GroupSpendLine: View {
    let row: GroupSpendRow
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AFSpace.s8) {
            Image(systemName: AFSymbol.group)
                .foregroundStyle(AFColor.inkSecondary)
                .accessibilityHidden(true)
            Text(row.name)
                .font(AFFont.body)
                .foregroundStyle(AFColor.inkPrimary)
                .lineLimit(1)
            Spacer(minLength: AFSpace.s8)
            AmountText(amount: appState.spendingMetric.signedAmount(row.amount), size: .regular, fractionDigits: 0)
        }
        .frame(minHeight: dynamicTypeSize.isAccessibilitySize ? AFSpace.rowMinHeight : AFSpace.tagListRowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

#Preview("Dashboard, regular") {
    DashboardPreviewHost()
        .environment(\.horizontalSizeClass, .regular)
        .frame(width: 960, height: 900)
}

#Preview("Dashboard, compact") {
    DashboardPreviewHost()
        .environment(\.horizontalSizeClass, .compact)
}

private struct DashboardPreviewHost: View {
    @State private var appState = AppState()
    @State private var store = PreviewData.store()

    var body: some View {
        let models = FeatureModels(store: store, appState: appState)
        DashboardView()
            .featureModels(models)
            .environment(appState)
            .environment(PreviewData.sync())
    }
}
