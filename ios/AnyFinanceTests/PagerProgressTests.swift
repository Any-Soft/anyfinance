import Foundation
import Observation
import os
import Testing
@testable import AnyFinance

@MainActor
struct PagerProgressTests {
    @Test func fallsBackToTheSelectedPageUntilThePagerReports() {
        let progress = PagerProgress()
        for page in Destination.pages {
            #expect(progress.position(fallback: page) == CGFloat(page.pageIndex))
        }
        progress.update(0)
        #expect(progress.position(fallback: .accounts) == 0)
        progress.update(2.5)
        #expect(progress.position(fallback: .accounts) == 2.5)
    }

    @Test func onlyAChangedPositionNotifiesReaders() {
        let progress = PagerProgress(1)
        let notified = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking {
            _ = progress.position(fallback: .dashboard)
        } onChange: {
            notified.withLock { $0 = true }
        }
        progress.update(1)
        #expect(!notified.withLock { $0 })
        progress.update(1.25)
        #expect(notified.withLock { $0 })
    }
}
