import SwiftUI

/// A bone-white sidebar with the primary destinations and MY ACCOUNTS grouped by type
/// (collapsible; dot, name, balance).
/// Selection is `AppState.destination`; account groups come from `AccountsViewModel`.
///
/// Shared by every destination in the measured two-column shell. The content navigation stack
/// owns the system bars; this view supplies the sidebar content.
struct RegularSidebar: View {
    @Environment(AppState.self) private var appState
    @Environment(AccountsViewModel.self) private var accounts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let selectionProgress: PagerProgress
    let headerSpace: CGFloat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                Text("AnyFinance")
                    .font(AFFont.title2.weight(.semibold))
                    .foregroundStyle(AFColor.sidebarInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AFSpace.s8)
                    .padding(.top, AFSpace.s8)
                    .frame(minHeight: max(0, headerSpace - AFSpace.s16))
                    .padding(.bottom, AFSpace.s4)
                    .accessibilityIdentifier("sidebar-brand")
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: AFSpace.s4) {
                    ForEach(Destination.pages) { destination in
                        SidebarRow(destination: destination, isSelected: appState.destination == destination) {
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                                appState.select(destination)
                                appState.navigationPath = []
                            }
                        }
                        .anchorPreference(key: SidebarSelectionBounds.self, value: .bounds) { [destination: $0] }
                    }
                }
                .backgroundPreferenceValue(SidebarSelectionBounds.self) { bounds in
                    if appState.destination != .settings {
                        SidebarSelectionHighlight(
                            progress: selectionProgress,
                            destination: appState.destination,
                            followsPager: !reduceMotion && appState.navigationPath.isEmpty,
                            bounds: bounds
                        )
                    }
                }

                CapsHeader("My accounts", onDark: true)
                    .padding(.top, AFSpace.s12)
                    .padding(.bottom, AFSpace.s4)
                    .padding(.horizontal, AFSpace.s8)

                ForEach(accounts.groups) { group in
                    accountGroup(group)
                }
            }
            .padding(.horizontal, AFSpace.s8)
            .padding(.vertical, AFSpace.s8)
        }
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("regular-sidebar")
        .background(AFColor.sidebarBg.ignoresSafeArea())
    }

    // MARK: Accounts

    @ViewBuilder
    private func accountGroup(_ group: AccountGroupModel) -> some View {
        let collapsed = accounts.isCollapsed(group.type)
        Button {
            withAnimation(.snappy) { accounts.toggleGroup(group.type) }
        } label: {
            HStack(spacing: AFSpace.s4) {
                Text(group.title)
                    .font(AFFont.callout.weight(.medium))
                    .foregroundStyle(AFColor.sidebarInkSecondary)
                Image(systemName: AFSymbol.expand)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(AFColor.sidebarInkSecondary)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
                Spacer(minLength: 0)
            }
            .frame(minHeight: 36)
            .padding(.horizontal, AFSpace.s8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(group.title)
        .accessibilityValue(collapsed ? "Collapsed" : "Expanded")
        .accessibilityHint("Double tap to \(collapsed ? "expand" : "collapse")")

        if !collapsed {
            ForEach(group.rows) { row in
                Button {
                    appState.select(.accounts)
                    appState.navigationPath = [.account(row.id)]
                } label: {
                    AccountRow(model: row, style: .sidebar)
                        .padding(.horizontal, AFSpace.s8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { AccountContextMenu(id: row.id, isHidden: row.isHidden) }
            }
        }
    }

}

/// One destination row: icon and title; the selected row sits on `sidebar.selection`.
private struct SidebarRow: View {
    let destination: Destination
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AFSpace.s8) {
                Image(systemName: destination.symbol)
                    .frame(width: 22)
                Text(destination.title)
                    .font(AFFont.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(AFColor.sidebarInk)
            .padding(.horizontal, AFSpace.s8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("sidebar-\(destination.rawValue)")
    }
}
