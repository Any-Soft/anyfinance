import SwiftUI

/// One fixed title strip outside the pager. Natural title widths produce slower, continuous motion.
struct PageTitleStrip: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var titleWidths: [Destination: CGFloat] = [:]
    let progress: PagerProgress

    private var position: CGFloat {
        CGFloat(Destination.pages.count) + PageCycle.normalized(reduceMotion ? CGFloat(appState.destination.pageIndex) : progress.position(fallback: appState.destination))
    }

    private func titleOffset(at position: CGFloat) -> CGFloat {
        let index = Int(position)
        let prefix = (0..<index).reduce(CGFloat.zero) { $0 + (titleWidths[PageCycle.destination(at: $1)] ?? 0) + AFSpace.s24 }
        let distance = (titleWidths[PageCycle.destination(at: index)] ?? 0) + AFSpace.s24
        return prefix + (position - CGFloat(index)) * distance
    }

    var body: some View {
        // Read once per update; the titles and the offset share it.
        let position = self.position
        HStack(spacing: AFSpace.s24) {
            // Neighboring cycles keep the title motion seamless when Accounts meets Dashboard.
            // Only one copy of each destination is exposed to accessibility.
            ForEach(0..<(Destination.pages.count * 3), id: \.self) { index in
                let page = PageCycle.destination(at: index)
                Group {
                    if index >= Int(position), index < Int(position) + Destination.pages.count {
                        Button {
                            withAnimation(reduceMotion ? nil : .smooth) { appState.select(page) }
                        } label: {
                            title(page, at: index, position: position)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("page-title-\(page.rawValue)")
                        .accessibilityAddTraits(page == appState.destination ? [.isHeader, .isSelected] : [])
                    } else {
                        title(page, at: index, position: position).accessibilityHidden(true)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    // Three copies report each title, and again whenever a copy becomes a button.
                    if titleWidths[page] != width { titleWidths[page] = width }
                }
            }
        }
        // Inset the resting labels, not the clipping viewport: outgoing titles reach the screen edge.
        .padding(.horizontal, AFSpace.s16)
        .offset(x: -titleOffset(at: position))
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: reduceTransparency ? 0 : AFLayout.pageEdgeFadeWidth)
                LinearGradient(
                    stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.78),
                            .init(color: reduceTransparency ? .black : .clear, location: 1)],
                    startPoint: .leading, endPoint: .trailing
                )
            }
        }
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-title-strip")
    }

    private func title(_ page: Destination, at index: Int, position: CGFloat) -> some View {
        Text(page.title)
            .font(AFFont.headline)
            .fixedSize()
            .frame(minHeight: AFSpace.rowMinHeight)
            .foregroundStyle(AFColor.inkPrimary.opacity(0.28 + 0.72 * max(0, 1 - abs(position - CGFloat(index)))))
    }
}
