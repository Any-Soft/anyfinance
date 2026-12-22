import Foundation

/// A circular ordering with one instance of each page. Re-centering preserves each page's identity
/// (and its vertical scroll state) while leaving a neighbor available in either swipe direction.
enum PageCycle {
    static func destination(at index: Int) -> Destination {
        let count = Destination.pages.count
        return Destination.pages[((index % count) + count) % count]
    }

    static func centered(on destination: Destination) -> [Destination] {
        (-1..<(Destination.pages.count - 1)).map { self.destination(at: destination.pageIndex + $0) }
    }

    static func normalized(_ progress: CGFloat) -> CGFloat {
        let count = CGFloat(Destination.pages.count)
        let remainder = progress.truncatingRemainder(dividingBy: count)
        return remainder < 0 ? remainder + count : remainder
    }
}
