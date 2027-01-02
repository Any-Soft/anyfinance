import Foundation
import Observation

/// The pager's fractional position, shared by reference. `PrimaryPager` only writes it; only the title strip and
/// the sidebar highlight read it, so a swipe never re-evaluates a shell, its toolbars or the pages.
@MainActor
@Observable
final class PagerProgress {
    /// `nil` until the pager reports its first position.
    private(set) var value: CGFloat?

    init(_ value: CGFloat? = nil) {
        self.value = value
    }

    /// Repeated samples at rest do not notify the readers.
    func update(_ newValue: CGFloat) {
        guard value != newValue else { return }
        value = newValue
    }

    /// The reported position, or the selected page's own position before the first report.
    func position(fallback destination: Destination) -> CGFloat {
        value ?? CGFloat(destination.pageIndex)
    }
}
