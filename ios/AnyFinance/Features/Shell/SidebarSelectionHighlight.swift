import SwiftUI

struct SidebarSelectionBounds: PreferenceKey {
    static var defaultValue: [Destination: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [Destination: Anchor<CGRect>], nextValue: () -> [Destination: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Interpolate measured row bounds directly from the native pager's fractional position.
/// No second animation lags behind a drag or snaps when the selected page changes.
struct SidebarSelectionHighlight: View {
    let progress: PagerProgress
    let destination: Destination
    /// False rests on `destination` instead of following the pager (Reduce Motion, or a pushed detail).
    let followsPager: Bool
    let bounds: [Destination: Anchor<CGRect>]

    var body: some View {
        let position = PageCycle.normalized(
            followsPager ? progress.position(fallback: destination) : CGFloat(destination.pageIndex)
        )
        GeometryReader { geometry in
            let lower = Int(position)
            let upper = (lower + 1) % Destination.pages.count
            if let from = bounds[Destination.pages[lower]], let to = bounds[Destination.pages[upper]] {
                let start = geometry[from]
                let end = geometry[to]
                let fraction = position - CGFloat(lower)
                if upper == 0 {
                    // Crossing the loop fades between the endpoints instead of sweeping over unrelated rows.
                    highlight(in: start).opacity(1 - fraction)
                    highlight(in: end).opacity(fraction)
                } else {
                    highlight(in: CGRect(
                        x: start.minX + (end.minX - start.minX) * fraction,
                        y: start.minY + (end.minY - start.minY) * fraction,
                        width: start.width + (end.width - start.width) * fraction,
                        height: start.height + (end.height - start.height) * fraction
                    ))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func highlight(in frame: CGRect) -> some View {
        RoundedRectangle(cornerRadius: AFRadius.row, style: .continuous)
            .fill(AFColor.sidebarSelection)
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}
