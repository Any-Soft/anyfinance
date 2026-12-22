import SwiftUI

/// What a `TagPill` shows. Built from a `Category` (or the picker's No tags choice) by
/// `TagPillModel.init(category:)` in `Features/Shared`, so the pill itself holds no domain logic.
struct TagPillModel: Hashable, Sendable {
    let emoji: String
    let name: String
    let color: TagColor

    static let uncategorized = TagPillModel(
        emoji: Category.uncategorizedEmoji, name: Category.uncategorizedName, color: .gray
    )
}

/// "+N": the tags that did not fit on a dense row. Neutral and monochrome (it is not a tag, so it has no hue), the same
/// height as a `TagPill`, and like it never truncates or wraps.
struct TagOverflowPill: View {
    let hidden: [TagPillModel]

    var body: some View {
        Text(verbatim: "+\(hidden.count)")
            .font(AFFont.tag)
            .foregroundStyle(AFColor.inkSecondary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, AFSpace.tagHorizontalPadding)
            .frame(minHeight: AFSpace.tagHeight)
            .background(AFColor.bgInset, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(hidden.count) more \(hidden.count == 1 ? "tag" : "tags"): \(hidden.map(\.name).formatted())")
    }
}

/// All of one transaction's tags on one line: up to two `TagPill`s then "+N" (see `TagPillLayout`). Draws exactly the
/// layout it is given, so a row can try denser ones in a `ViewThatFits`.
struct TagCluster: View {
    let tags: [TagPillModel]
    var density: TagPillLayout.Density = .full

    var body: some View {
        let layout = TagPillLayout(tags, density: density)
        HStack(spacing: AFSpace.s4) {
            ForEach(Array(layout.visible.enumerated()), id: \.offset) { _, pill in
                TagPill(pill)
            }
            if layout.overflowCount > 0 {
                TagOverflowPill(hidden: layout.hidden)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// Every tag, wrapping onto more lines when needed (the transaction detail, the picker's selection).
struct TagFlow: View {
    let tags: [TagPillModel]

    var body: some View {
        FlowLayout(spacing: AFSpace.s4) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, pill in
                TagPill(pill)
            }
        }
    }
}

/// Lays children left to right and wraps to a new line when the next one would overflow the proposed width.
struct FlowLayout: Layout {
    var spacing: CGFloat = AFSpace.s8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            usedWidth = max(usedWidth, x - spacing)
        }
        return (origins, CGSize(width: usedWidth, height: y + lineHeight))
    }
}

/// Small color dot that identifies a category. Part of the only color allowed in the UI.
struct CategoryDot: View {
    let color: TagColor

    var body: some View {
        Circle()
            .fill(color.ink)
            .frame(width: AFSpace.categoryDot, height: AFSpace.categoryDot)
            .accessibilityHidden(true)
    }
}

/// Tag pill, the single way a category / tag is shown anywhere: rounded, tinted background, emoji, then an
/// UPPERCASE BOLD label in the tag color (design-spec §9.5). A transaction with several tags shows up to two plus "+N" (`TagCluster`). Never truncates or wraps: it always takes its
/// ideal width, so a row must give it room (rows fall back to a stacked layout, see `TransactionRow`).
/// Under Increase Contrast the tint becomes a neutral well with a hairline and the label stays in the hue.
struct TagPill: View {
    let model: TagPillModel

    @Environment(\.colorSchemeContrast) private var contrast

    init(_ model: TagPillModel) {
        self.model = model
    }

    private var increasedContrast: Bool { contrast == .increased }

    var body: some View {
        HStack(spacing: AFSpace.s4) {
            Text(verbatim: model.emoji)
                .font(AFFont.tag)
            Text(model.name)
                .textCase(.uppercase)
                .font(AFFont.tag)
                .foregroundStyle(model.color.ink)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, AFSpace.tagHorizontalPadding)
        .frame(minHeight: AFSpace.tagHeight)
        .background(increasedContrast ? AFColor.bgInset : model.color.tint, in: Capsule())
        .overlay {
            if increasedContrast {
                Capsule().strokeBorder(AFColor.lineStrong, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tag: \(model.name)")
    }
}

#Preview("Tag pills") {
    VStack(alignment: .leading, spacing: AFSpace.s8) {
        ForEach(PreviewData.snapshot.categories) { category in
            TagPill(TagPillModel(category: category))
        }
        TagPill(.uncategorized)
        TagCluster(tags: PreviewData.snapshot.categories.prefix(3).map { TagPillModel(category: $0) })
        TagFlow(tags: PreviewData.snapshot.categories.prefix(5).map { TagPillModel(category: $0) })
    }
    .padding()
}
