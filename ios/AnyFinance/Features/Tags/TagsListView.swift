import Accessibility
import SwiftUI

/// Tags list: both months' TRUE totals (counted from transactions, once each), then the tags under group headers
/// (dot, emoji, name, this month, comparison month), ungrouped tags last. Compact: a tap pushes the tag detail.
/// Regular: a tap selects into a pushed detail. `selection` is `AppState.selectedTagID` in both. Long-press a tag to
/// edit or delete it; long-press a group header for its actions. Per-tag and per-group amounts overlap (a transaction
/// counts under each of its tags), so they are never added up on this screen.
struct TagsListView: View {
    @Binding var selection: CategoryID?

    @Environment(TagsViewModel.self) private var viewModel
    @Environment(SyncController.self) private var sync
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pendingTagDelete: CategoryID?
    @State private var pendingGroupDelete: TagGroupID?

    var body: some View {
        // Read once: every access totals the transactions again.
        let overview = viewModel.overview
        let largestTag = overview.largestTagSpend
        let largestGroup = overview.largestGroupSpend
        List {
            TagSpendingSummary(model: overview.trend, showsBothMonths: true)
                .padding(.bottom, AFSpace.s4)
                .afTransactionRow()

            if !viewModel.isEmpty {
                TagMonthHeadings(columns: overview.columns)
                    .afTransactionRow()
            }

            ForEach(overview.sections) { section in
                Section {
                    header(section, columns: overview.columns, maximum: largestGroup)
                        .padding(.top, AFSpace.s8)
                        .afTransactionRow()
                    if !viewModel.isCollapsed(section) {
                        ForEach(section.rows) { row in
                            tagRow(row, columns: overview.columns, maximum: largestTag)
                        }
                        if section.rows.isEmpty {
                            Text("No tags in this group yet.")
                                .font(AFFont.callout)
                                .foregroundStyle(AFColor.inkSecondary)
                                .afTransactionRow()
                        }
                    }
                }
            }

            if let untagged = overview.untagged {
                Section {
                    Button {
                        viewModel.openUntaggedTransactions()
                    } label: {
                        TagComparisonLine(row: untagged, columns: overview.columns)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(untagged.name)
                    .accessibilityValue(spoken(untagged, columns: overview.columns))
                    .accessibilityIdentifier("tag-row-no-tags")
                    .afTransactionRow()
                } header: {
                    CapsHeader(Category.uncategorizedName)
                        .afContentInsets()
                }
            }
        }
        .afTransactionList()
        .refreshable { await sync.requestSync() }
        .overlay {
            if viewModel.isEmpty {
                EmptyStateView(
                    title: "No tags",
                    systemImage: Destination.tags.symbol,
                    message: "Add a tag with the + button, or tags appear here once transactions are tagged."
                )
            }
        }
        .confirmationDialog(
            "Delete tag?", isPresented: Binding(get: { pendingTagDelete != nil }, set: { if !$0 { pendingTagDelete = nil } }),
            titleVisibility: .visible, presenting: pendingTagDelete
        ) { id in
            Button("Delete tag", role: .destructive) { viewModel.deleteTag(id) }
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text(viewModel.deleteConfirmation(for: id))
        }
        .confirmationDialog(
            "Delete group?", isPresented: Binding(get: { pendingGroupDelete != nil }, set: { if !$0 { pendingGroupDelete = nil } }),
            titleVisibility: .visible, presenting: pendingGroupDelete
        ) { id in
            Button("Delete group", role: .destructive) { viewModel.deleteGroup(id) }
            Button("Cancel", role: .cancel) {}
        } message: { id in
            Text("Delete \(viewModel.groupName(id))? Its tags are kept and become ungrouped.")
        }
    }

    // MARK: Pieces

    private func spoken(_ row: CategorySpendRow, columns: TagMonthColumns) -> String {
        guard row.includesInSpending else { return "Excluded" }
        return columns.spokenComparison(current: row.amount, comparison: row.comparisonAmount)
    }

    private func tagRow(_ row: CategorySpendRow, columns: TagMonthColumns, maximum: Decimal) -> some View {
        Button {
            if let id = row.categoryID { selection = id }
        } label: {
            TagSpendRow(row: row, columns: columns, maximum: maximum)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(row.name)
        .accessibilityValue(spoken(row, columns: columns))
        .accessibilityIdentifier("tag-row-\(row.id)")
        .afTransactionRow(selected: row.categoryID != nil && selection == row.categoryID)
        .contextMenu {
            if let id = row.categoryID {
                Button {
                    appState.tagEditor = .edit(id)
                } label: {
                    Label("Edit tag", systemImage: AFSymbol.edit)
                }
                Button(role: .destructive) {
                    pendingTagDelete = id
                } label: {
                    Label("Delete tag", systemImage: AFSymbol.delete)
                }
            }
        }
    }

    private func header(_ section: TagSectionModel, columns: TagMonthColumns, maximum: Decimal) -> some View {
        HStack(spacing: AFSpace.s8) {
            Button {
                withAnimation(reduceMotion ? nil : .snappy) { viewModel.toggleGroup(section) }
            } label: {
                // The bars belong to the label, so the whole row, not just its text line, takes taps and long presses.
                VStack(alignment: .leading, spacing: 0) {
                    TagMonthLine(columns: columns, current: section.spent, comparison: section.comparisonSpent,
                                 size: .small, mutesZero: false, showsBars: true) {
                        HStack(spacing: AFSpace.s8) {
                            Text(section.title)
                                .font(AFFont.subhead)
                                .foregroundStyle(AFColor.inkPrimary)
                            Image(systemName: AFSymbol.expand)
                                .font(AFFont.caption)
                                .foregroundStyle(AFColor.inkSecondary)
                                .rotationEffect(.degrees(viewModel.isCollapsed(section) ? -90 : 0))
                                .accessibilityHidden(true)
                        }
                    }
                    SpendingBars(current: section.spent, comparison: section.comparisonSpent, maximum: maximum,
                                 color: AFColor.inkDetail, comparisonOpacity: AFColor.neutralComparisonBarOpacity)
                }
                .frame(minHeight: AFSpace.tagListRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(section.title)
            .accessibilityValue(viewModel.isCollapsed(section) ? "Collapsed" : "Expanded")
            // The value announces the disclosure state, so the amounts are high-importance content read after it.
            .accessibilityCustomContent(Text(verbatim: columns.currentPeriod), Text(verbatim: columns.spoken(section.spent)), importance: .high)
            .accessibilityCustomContent(Text(verbatim: columns.comparisonPeriod), Text(verbatim: columns.spoken(section.comparisonSpent)), importance: .high)
            .accessibilityHint("Double tap to \(viewModel.isCollapsed(section) ? "expand" : "collapse")")
            .accessibilityIdentifier("tag-group-\(section.id)")
            .contextMenu {
                Button {
                    appState.tagEditor = .new(groupID: section.groupID)
                } label: {
                    Label("New tag", systemImage: AFSymbol.add)
                }
                if let groupID = section.groupID {
                    Button {
                        appState.groupEditor = .rename(groupID)
                    } label: {
                        Label("Rename group", systemImage: AFSymbol.edit)
                    }
                    Button(role: .destructive) {
                        pendingGroupDelete = groupID
                    } label: {
                        Label("Delete group", systemImage: AFSymbol.delete)
                    }
                }
            }
        }
        .textCase(nil)
    }
}

/// Shared actions; the compact shell orders these before Search and Settings in the native side bar.
struct TagManagementToolbar: ToolbarContent {
    var placement: ToolbarItemPlacement
    @Environment(AppState.self) private var appState
    @Environment(TagsViewModel.self) private var viewModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: placement) {
            Button {
                appState.tagEditor = .new(groupID: nil)
            } label: {
                Label("New tag", systemImage: AFSymbol.add)
            }
            Menu {
                Button {
                    appState.groupEditor = .new
                } label: {
                    Label("New group", systemImage: AFSymbol.newGroup)
                }
                if viewModel.hasGroups {
                    Button {
                        appState.isManagingGroups = true
                    } label: {
                        Label("Edit groups", systemImage: AFSymbol.reorder)
                    }
                }
            } label: {
                Label("Groups", systemImage: AFSymbol.group)
            }
        }
    }
}
