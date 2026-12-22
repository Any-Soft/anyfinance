import SwiftUI

/// The trailing navigation link in a content-section header.
struct CardLink {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
}

/// An unboxed content section. The containing screen owns the system margins; avoid nesting another inset,
/// background or border around charts and rows.
struct Card<Content: View, HeaderAccessory: View>: View {

    let title: String?
    let link: CardLink?
    private let headerAccessory: HeaderAccessory
    private let content: Content

    init(_ title: String? = nil, link: CardLink? = nil,
         @ViewBuilder headerAccessory: () -> HeaderAccessory, @ViewBuilder content: () -> Content) {
        self.title = title
        self.link = link
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AFSpace.s8) {
            if title != nil || link != nil {
                header
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: AFSpace.s8) {
                headerTitle.fixedSize()
                headerAccessory
                Spacer(minLength: AFSpace.s8)
                headerLink
            }
            VStack(alignment: .leading, spacing: AFSpace.s4) {
                headerTitle.fixedSize(horizontal: false, vertical: true)
                headerAccessory
                headerLink
            }
        }
    }

    @ViewBuilder private var headerTitle: some View {
        if let title {
            Text(title)
                .font(AFFont.headline)
                .foregroundStyle(AFColor.inkPrimary)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private var headerLink: some View {
        if let link {
            Button(action: link.action) {
                HStack(spacing: AFSpace.s4) {
                    Text(link.title)
                    Image(systemName: AFSymbol.linkArrow)
                }
                .font(AFFont.footnote)
                .foregroundStyle(AFColor.inkSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minHeight: AFSpace.rowMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(link.title)
            .accessibilityAddTraits(.isLink)
        }
    }
}

extension Card where HeaderAccessory == EmptyView {
    init(_ title: String? = nil, link: CardLink? = nil, @ViewBuilder content: () -> Content) {
        self.init(title, link: link, headerAccessory: { EmptyView() }, content: content)
    }
}

#Preview("Card") {
    Card("Recent transactions", link: CardLink("View all") {}) {
        Text("Content")
    }
    .padding()
    .background(AFColor.bgGrouped)
}
