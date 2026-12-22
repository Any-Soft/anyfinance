import Foundation
import Testing
@testable import AnyFinance

struct PageCycleTests {
    @Test func everyPageHasItsPreviousAndNextNeighborWithoutDuplicatingViews() {
        for page in Destination.pages {
            let order = PageCycle.centered(on: page)
            #expect(order.count == Destination.pages.count)
            #expect(Set(order) == Set(Destination.pages))
            #expect(order[1] == page)
            #expect(order[0] == PageCycle.destination(at: page.pageIndex - 1))
            #expect(order[2] == PageCycle.destination(at: page.pageIndex + 1))
        }
    }

    @Test func bothEndsOfTheCycleWrapAndFractionalProgressIsContinuous() {
        #expect(PageCycle.destination(at: -1) == .accounts)
        #expect(PageCycle.destination(at: 4) == .accounts)
        #expect(PageCycle.destination(at: 5) == .dashboard)
        #expect(PageCycle.destination(at: -6) == .accounts)
        #expect(PageCycle.normalized(-0.25) == 4.75)
        #expect(PageCycle.normalized(5.25) == 0.25)
        for page in Destination.pages {
            let first = PageCycle.centered(on: page)[0]
            #expect(PageCycle.normalized(CGFloat(first.pageIndex + 1)) == CGFloat(page.pageIndex))
        }
    }
}
