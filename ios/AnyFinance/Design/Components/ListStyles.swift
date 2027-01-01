import SwiftUI

// List row and list container styles. System `List` stays in charge of insets and layout margins
// (so vertical side bars and asymmetric safe areas are respected). Content gutters are explicit and shared
// across transaction lists and Dashboard, inside those system safe areas: equal on both sides with
// horizontal bars (16 pt compact, 20 pt regular), and leading-only next to a vertical side bar.

extension View {
    /// Shared content gutters. With horizontal bars the trailing gutter matches the leading one
    /// (16 pt compact, 20 pt regular). A vertical side bar (iPhone Duo) already supplies the trailing
    /// gutter through its control region, so only then is the trailing inset 0.
    func afContentInsets(top: CGFloat = 0, bottom: CGFloat = 0) -> some View {
        modifier(AFContentInsets(top: top, bottom: bottom))
    }

    /// Standard AnyFinance row: min height 44 pt, elevated surface, hairline separators.
    func afListRow() -> some View {
        self
            .frame(minHeight: AFSpace.rowMinHeight)
            .listRowInsets(.vertical, AFSpace.s4)
            .listRowBackground(AFColor.bgElevated)
            .listRowSeparatorTint(AFColor.lineSubtle)
    }

    /// Plain list on the grouped background (Transactions, Tags), so it sits seamlessly under the compact header and
    /// next to the dashboard canvas. Pair with `afPlainRow`.
    func afPlainList() -> some View {
        self
            .listStyle(.plain)
            .listSectionSpacing(AFSpace.s8)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(AFColor.bgGrouped)
    }

    /// Row on a plain list: no fill (or the inset fill when selected), hairline separators.
    func afPlainRow(selected: Bool = false) -> some View {
        self
            .frame(minHeight: AFSpace.rowMinHeight)
            .afContentInsets(top: AFSpace.s4, bottom: AFSpace.s4)
            .listRowBackground(selected ? AFColor.bgInset : Color.clear)
            .listRowSeparatorTint(AFColor.lineSubtle)
    }

    /// TransactionRow owns its minimum height. This container adds no row or section spacing.
    func afTransactionList() -> some View {
        self
            .afPlainList()
            .environment(\.defaultMinListRowHeight, 0)
            .listRowSpacing(0)
            .listSectionSpacing(0)
    }

    func afTransactionRow(selected: Bool = false) -> some View {
        self
            .afContentInsets()
            .listRowBackground(selected ? AFColor.bgInset : Color.clear)
            .listRowSeparator(.hidden)
    }

    /// A date label is a compact, noninteractive row, avoiding native section-header minimum heights.
    func afTransactionDateRow() -> some View {
        self
            .afContentInsets(top: AFSpace.s8, bottom: AFSpace.s4)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    /// Grouped list on the grouped background (Accounts, Settings).
    func afGroupedList() -> some View {
        self
            .listStyle(.insetGrouped)
            .listSectionSpacing(AFSpace.s16)
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(AFColor.bgGrouped)
            .afMonochromeIcons()
    }

    /// Row icons stay neutral ink instead of the system's blue list tint (`AFMonochromeIconLabelStyle`).
    /// Built into `afGroupedList` and `afSettingsList`; apply it directly to any other form-like container.
    func afMonochromeIcons() -> some View {
        labelStyle(AFMonochromeIconLabelStyle())
    }

    /// For rows that are really free-form content (hero blocks), not tappable rows.
    func afListContentRow() -> some View {
        self
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Filled primary button: `bg.inverse` with `ink.inverse` text. Not a system prominent button, since
/// that would pair a white tint with white text in dark mode.
struct AFPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AFFont.headline)
            .foregroundStyle(AFColor.inkInverse)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(AFColor.bgInverse, in: RoundedRectangle(cornerRadius: AFRadius.control, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.3)
    }
}

/// Every `Label` icon in a form-like list (Settings and its pushed pages, Help, editors) is neutral ink.
///
/// A list tints `Label` icons with the accent color, which is the system blue inside buttons and navigation links.
/// Color in AnyFinance is reserved for tags and the spending difference, so the icon is drawn in `ink.primary`
/// (`ink.tertiary` while its control is disabled). Only the icon is restyled: the title keeps what its control
/// gives it (primary text, the destructive role's red, the disabled dimming), and the enclosing `Button`,
/// `NavigationLink` or `Toggle` keeps its behavior, pressed state and chevron.
struct AFMonochromeIconLabelStyle: LabelStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .foregroundStyle(isEnabled ? AFColor.inkPrimary : AFColor.inkTertiary)
        }
    }
}

/// A small monochrome capsule, e.g. an active filter under the toolbar.
struct AFCapsuleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: AFSpace.s4) {
            configuration.icon
            configuration.title
        }
        .font(AFFont.caption)
        .foregroundStyle(AFColor.inkPrimary)
        .padding(.horizontal, AFSpace.s12)
        .frame(minHeight: AFSpace.timeframeChipHeight)
        .background(AFColor.bgInset, in: Capsule())
    }
}

private struct AFContentInsets: ViewModifier {
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.horizontalSizeClass) private var sizeClass
    let top: CGFloat
    let bottom: CGFloat

    func body(content: Content) -> some View {
        let hasVerticalBar = verticalEdge != nil
        let leading = sizeClass == .regular && !hasVerticalBar ? AFSpace.s16 + AFSpace.s4 : AFSpace.s16
        content.listRowInsets(EdgeInsets(top: top, leading: leading, bottom: bottom, trailing: hasVerticalBar ? 0 : leading))
    }
}
