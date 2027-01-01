import SwiftUI

/// Section header ("Details", "Recent transactions"): `subhead`, primary ink, optional trailing content.
struct SectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(AFFont.subhead)
                .foregroundStyle(AFColor.inkPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: AFSpace.s8)
            trailing
        }
        .textCase(nil)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title) { EmptyView() }
    }
}

/// Small-caps header for date sections (`TODAY`, `YESTERDAY`, `THU`, `FEBRUARY 26`) and sidebar groups
/// (`MY ACCOUNTS`). The text is uppercased here, so callers pass whatever the view model produced.
struct CapsHeader: View {
    let title: String
    var onDark = false
    /// Replaces the default secondary ink where a header needs more contrast.
    var ink: Color?

    init(_ title: String, onDark: Bool = false, ink: Color? = nil) {
        self.title = title
        self.onDark = onDark
        self.ink = ink
    }

    var body: some View {
        Text(title)
            .textCase(.uppercase)
            .font(AFFont.sectionCaps)
            .foregroundStyle(ink ?? (onDark ? AFColor.sidebarInkSecondary : AFColor.inkSecondary))
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}

#Preview("Headers") {
    VStack(alignment: .leading, spacing: AFSpace.s16) {
        SectionHeader("Details") { Text("Trailing").font(AFFont.footnote) }
        CapsHeader("Yesterday")
        CapsHeader("My accounts", onDark: true)
            .padding()
            .background(AFColor.sidebarBg)
    }
    .padding()
}
