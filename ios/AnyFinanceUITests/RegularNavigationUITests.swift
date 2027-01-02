import XCTest

/// Run on the unfolded Duo. Its two-column layout stays underneath transaction sheets.
@MainActor
final class RegularNavigationUITests: XCTestCase {
    func testComparisonMonthFollowsDashboardIntoTagCharts() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let sidebar = app.scrollViews["regular-sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        // The app's own frame can keep the portrait size on the unfolded Duo; measure the window that holds the layout.
        let window = app.windows.containing(.scrollView, identifier: "regular-sidebar").firstMatch
        let brand = app.staticTexts["sidebar-brand"]
        let filter = app.buttons["Filter"]
        XCTAssertTrue(filter.isHittable, app.debugDescription)
        XCTAssertLessThan(brand.frame.midY, chart.frame.minY)
        // Only vertical bars put the page title in the content, whatever the orientation. Filter then sits down the
        // side bar, so the brand lines up with that heading; a horizontal bar keeps Filter level with the brand.
        let heading = app.staticTexts["content-page-title"]
        if heading.exists {
            XCTAssertEqual(heading.label, "Dashboard")
            XCTAssertGreaterThanOrEqual(heading.frame.minX, sidebar.frame.maxX)
            XCTAssertLessThanOrEqual(heading.frame.maxY, chart.frame.minY)
            // The heading's frame includes its padding, so its center is a few points above the brand's.
            XCTAssertEqual(brand.frame.midY, heading.frame.midY, accuracy: 10, app.debugDescription)
            XCTAssertLessThanOrEqual(chart.frame.maxX, filter.frame.minX, "The chart runs under the side bar.")
        } else {
            XCTAssertEqual(brand.frame.midY, filter.frame.midY, accuracy: 10, app.debugDescription)
            XCTAssertLessThanOrEqual(filter.frame.maxY, chart.frame.minY)
        }
        XCTAssertGreaterThanOrEqual(chart.frame.minX - sidebar.frame.maxX, 15)
        XCTAssertGreaterThanOrEqual(window.frame.maxX - chart.frame.maxX, 15, app.debugDescription)
        let summary = app.descendants(matching: .any)["spending-summary"]
        let original = summary.value as? String
        let scrubStart = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.55))
        scrubStart.press(forDuration: 0.7, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.55)),
                         withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertEqual(summary.value as? String, original)
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.dateInterval(of: .month, for: now)?.start)
        let earlier = try XCTUnwrap(calendar.date(byAdding: .month, value: -2, to: start))
        let oldestDemoDate = try XCTUnwrap(calendar.date(byAdding: .day, value: -58, to: now))
        let previous = try XCTUnwrap(calendar.date(byAdding: .month, value: -1, to: start))
        try XCTSkipIf(oldestDemoDate >= previous,
                      "Demo history only reaches the previous month today.")
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(calendar.isDate(earlier, equalTo: now, toGranularity: .year) ? "MMMM" : "yMMMM")
        let name = formatter.string(from: earlier)
        let menus = app.buttons.matching(identifier: "spending-comparison-month")
        func menu() throws -> XCUIElement {
            try XCTUnwrap(menus.allElementsBoundByIndex.first(where: \.isHittable), app.debugDescription)
        }
        try menu().tap()
        let option = app.buttons[name].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 3), app.debugDescription)
        option.tap()
        XCTAssertEqual(try menu().value as? String, name)
        XCTAssertNotEqual(summary.value as? String, original)
        app.buttons["sidebar-tags"].tap()
        // The pager reorders its pages once the scroll settles, so a match held by index can go stale mid-scan.
        // Find the menu through the Tags list instead; every poll resolves it again.
        let tagsMenu = app.collectionViews.containing(.any, identifier: "tags-comparison-total")
            .buttons.matching(identifier: "spending-comparison-month").firstMatch
        XCTAssertTrue(waitUntilHittable(tagsMenu), app.debugDescription)
        XCTAssertEqual(tagsMenu.value as? String, name)
        app.buttons["tag-row-CAT-mock-dining"].tap()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 3))
        // The push removes the Tags list, which leaves the detail's menu as the only match.
        XCTAssertTrue(tagsMenu.waitForNonExistence(timeout: 3), app.debugDescription)
        let detailMenu = menus.firstMatch
        XCTAssertTrue(waitUntilHittable(detailMenu), app.debugDescription)
        XCTAssertEqual(detailMenu.value as? String, name)
    }

    /// Checks `exists` first, because reading `isHittable` on a missing element can fail the test.
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let hittable = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND hittable == true"), object: element
        )
        return XCTWaiter().wait(for: [hittable], timeout: timeout) == .completed
    }

    func testExpandedPagesCycleInBothDirections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["sidebar-dashboard"].waitForExistence(timeout: 10))
        for page in ["accounts", "recurring", "tags", "transactions", "dashboard", "accounts"] {
            swipeCanvas(app, from: 0.12, to: 0.78)
            XCTAssertTrue(app.buttons["sidebar-\(page)"].isSelected, app.debugDescription)
        }
        for page in ["dashboard", "transactions", "tags", "recurring", "accounts", "dashboard"] {
            swipeCanvas(app, from: 0.78, to: 0.12)
            XCTAssertTrue(app.buttons["sidebar-\(page)"].isSelected, app.debugDescription)
        }
        XCTAssertTrue(app.buttons["Filter"].isHittable)
    }

    private func swipeCanvas(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let canvas = app.collectionViews.allElementsBoundByIndex.first { $0.isHittable }!
        canvas.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.18)).press(
            forDuration: 0.05,
            thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.18)),
            withVelocity: .slow, thenHoldForDuration: 0
        )
    }

    func testTitleStaysInPlaceWhileScrollingAndOpeningDetails() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["sidebar-transactions"].waitForExistence(timeout: 10))
        let title = app.staticTexts.matching(identifier: "Transactions").allElementsBoundByIndex
            .first { $0.frame.minX > app.scrollViews["regular-sidebar"].frame.maxX }!
        let titleFrame = title.frame
        let list = app.collectionViews.allElementsBoundByIndex.first { $0.isHittable }!
        let listFrame = list.frame
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.8))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)),
                    withVelocity: .slow, thenHoldForDuration: 0)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Unfolded title after scrolling"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        XCTAssertTrue(title.isHittable, app.debugDescription)
        XCTAssertEqual(title.frame.minY, titleFrame.minY, accuracy: 1)
        XCTAssertEqual(list.frame.minY, listFrame.minY, accuracy: 1)

        app.buttons["sidebar-accounts"].tap()
        let account = app.collectionViews["accounts-overview"].staticTexts["Summit Cash Card"].firstMatch
        XCTAssertTrue(account.wait(for: \.isHittable, toEqual: true, timeout: 4))
        account.tap()
        XCTAssertTrue(app.buttons["Account settings"].waitForExistence(timeout: 3))
        let accountTitle = app.staticTexts.matching(identifier: "Summit Cash Card").allElementsBoundByIndex
            .first { $0.frame.minX > app.frame.width * 0.3 && $0.frame.minY < titleFrame.maxY + 2 }!
        XCTAssertEqual(accountTitle.frame.minY, titleFrame.minY, accuracy: 1)
        app.buttons["BackButton"].tap()
        app.buttons["sidebar-transactions"].tap()
        XCTAssertEqual(app.collectionViews.firstMatch.frame.minY, listFrame.minY, accuracy: 1)
    }

    func testExpandedPagesSwipeAndSidebarBrandScrolls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let sidebar = app.scrollViews["regular-sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
        let brand = app.staticTexts["sidebar-brand"]
        XCTAssertLessThanOrEqual(app.buttons["sidebar-dashboard"].frame.minY - brand.frame.maxY, 12)
        let canvas = app.collectionViews.allElementsBoundByIndex.first { $0.isHittable }!
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.15))
        start.press(forDuration: 0.05,
                    thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.15)),
                    withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["sidebar-transactions"].isSelected, app.debugDescription)
        XCTAssertTrue(app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.last!.isHittable)
        XCTAssertTrue(app.buttons["Filter"].isHittable)
        let transactions = app.collectionViews.allElementsBoundByIndex.first { $0.isHittable }!
        let back = transactions.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.3))
        back.press(forDuration: 0.05,
                   thenDragTo: transactions.coordinate(withNormalizedOffset: CGVector(dx: 0.78, dy: 0.3)),
                   withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["sidebar-dashboard"].isSelected, app.debugDescription)
        let cards = sidebar.buttons["Credit cards"]
        let deposits = sidebar.buttons["Depository"]
        XCTAssertEqual(cards.value as? String, "Collapsed")
        XCTAssertEqual(deposits.value as? String, "Collapsed")
        cards.tap()
        XCTAssertEqual(cards.value as? String, "Expanded")
        XCTAssertEqual(deposits.value as? String, "Collapsed")
        deposits.tap()
        sidebar.swipeUp(velocity: .slow)
        XCTAssertFalse(brand.isHittable)
        XCTAssertFalse(sidebar.buttons["Settings"].exists)
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.isHittable)
        XCTAssertGreaterThan(settings.frame.minX, sidebar.frame.maxX)
        settings.tap()
        XCTAssertTrue(app.buttons["close-settings"].waitForExistence(timeout: 3), app.debugDescription)
    }

    func testTransactionsUseTwoColumnsAndPresentDetailSheets() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let sidebar = app.scrollViews["regular-sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10), app.debugDescription)
        let sidebarFrame = sidebar.frame
        let listFrame = app.collectionViews.firstMatch.frame
        XCTAssertGreaterThan(listFrame.width, app.frame.width * 0.55, app.debugDescription)
        XCTAssertFalse(app.staticTexts["Select a transaction"].exists)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["Search"].isHittable)

        app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.last!.tap()
        XCTAssertTrue(app.staticTexts["Original description"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.buttons["transaction-note"].isHittable)
        XCTAssertTrue(app.buttons["close-transaction"].isHittable)
        app.buttons["close-transaction"].tap()
        XCTAssertEqual(sidebar.frame.width, sidebarFrame.width, accuracy: 1)
        XCTAssertFalse(app.staticTexts["Original description"].exists)
        XCTAssertTrue(app.staticTexts.matching(identifier: "Whole Foods Market").allElementsBoundByIndex.last!.isHittable)

        app.buttons["Search"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 3), app.debugDescription)
        app.searchFields.firstMatch.typeText("Coffee")
        let results = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Blue Bottle Coffee"))
        try XCTUnwrap(results.allElementsBoundByIndex.first { $0.isHittable }).tap()
        XCTAssertTrue(app.staticTexts["Original description"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Transaction sheet above the two-column layout"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testAccountsAndTagsPushDetailsInTwoColumns() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["sidebar-accounts"].waitForExistence(timeout: 5))
        let brand = app.staticTexts["sidebar-brand"]
        XCTAssertTrue(brand.exists, app.debugDescription)
        XCTAssertGreaterThan(brand.frame.minX, app.frame.minX + 12)
        XCTAssertGreaterThan(brand.frame.minY, app.frame.minY + 4)
        app.buttons["sidebar-accounts"].tap()
        XCTAssertGreaterThan(app.collectionViews.firstMatch.frame.width, app.frame.width * 0.55)
        let account = app.collectionViews["accounts-overview"].staticTexts["Summit Cash Card"].firstMatch
        XCTAssertTrue(account.wait(for: \.isHittable, toEqual: true, timeout: 4))
        account.tap()
        XCTAssertTrue(app.buttons["Account settings"].waitForExistence(timeout: 3))
        app.buttons["BackButton"].tap()
        app.buttons["sidebar-tags"].tap()
        XCTAssertGreaterThan(app.collectionViews.firstMatch.frame.width, app.frame.width * 0.55)
        app.buttons["tag-row-CAT-mock-dining"].tap()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tag-row-CAT-mock-dining"].exists)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.buttons["tag-row-CAT-mock-dining"].waitForExistence(timeout: 3))
    }

    func testSearchIsFloatingAcrossRegularScreens() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["sidebar-dashboard"].waitForExistence(timeout: 10))
        for destination in ["dashboard", "accounts", "recurring", "tags", "transactions"] {
            app.buttons["sidebar-\(destination)"].tap()
            XCTAssertFalse(app.searchFields.firstMatch.exists)
            XCTAssertEqual(app.buttons.matching(identifier: "Search").count, 1, app.debugDescription)
            XCTAssertTrue(app.buttons["Search"].isHittable)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Unfolded transaction list and floating Search"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testSidebarHidesAndShowsFromRootAndPushedDetail() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let sidebar = app.scrollViews["regular-sidebar"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 10))
        func toggle() throws -> XCUIElement {
            let buttons = app.buttons.matching(identifier: "sidebar-toggle")
            XCTAssertTrue(buttons.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
            return try XCTUnwrap(buttons.allElementsBoundByIndex.first(where: \.isHittable), app.debugDescription)
        }
        app.buttons["sidebar-tags"].tap()
        let row = app.buttons["tag-row-CAT-mock-dining"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let shownLeading = row.frame.minX
        XCTAssertGreaterThan(shownLeading, sidebar.frame.maxX)
        let shownGutter = shownLeading - sidebar.frame.maxX
        XCTAssertEqual(try toggle().label, "Hide Sidebar")

        // The title and chart keep their vertical position through close, reopen and close at the root.
        // These are resting positions; a movement during the 0.25-second animation is not sampled.
        let chart = app.descendants(matching: .any).matching(identifier: "tag-spending-chart").firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 3), app.debugDescription)
        func titleTop() throws -> CGFloat {
            let contentLeading = sidebar.exists ? sidebar.frame.maxX : app.frame.minX
            let titles = app.staticTexts.matching(NSPredicate(format: "label == %@", "Tags")).allElementsBoundByIndex
                .filter { $0.isHittable && $0.frame.minX >= contentLeading }
            return try XCTUnwrap(titles.map(\.frame.minY).min(), app.debugDescription)
        }
        let shownTitleTop = try titleTop()
        let shownChartTop = chart.frame.minY
        for isHidden in [true, false] {
            try toggle().tap()
            if isHidden {
                XCTAssertTrue(sidebar.waitForNonExistence(timeout: 3), app.debugDescription)
            } else {
                XCTAssertTrue(sidebar.waitForExistence(timeout: 3), app.debugDescription)
            }
            XCTAssertEqual(try toggle().label, isHidden ? "Show Sidebar" : "Hide Sidebar")
            XCTAssertEqual(try titleTop(), shownTitleTop, accuracy: 1)
            XCTAssertEqual(chart.frame.minY, shownChartTop, accuracy: 1)
            // The pager rests on the whole page, not between two pages: the row keeps its gutter from the content's
            // leading edge. The tolerance covers the sidebar's divider. (The chart's frame can extend off screen.)
            let contentLeading = isHidden ? app.frame.minX : sidebar.frame.maxX
            XCTAssertEqual(row.frame.minX, contentLeading + shownGutter, accuracy: 2, app.debugDescription)
        }
        XCTAssertEqual(row.frame.minX, shownLeading, accuracy: 1)

        try toggle().tap()
        XCTAssertTrue(sidebar.waitForNonExistence(timeout: 3), app.debugDescription)
        XCTAssertFalse(app.buttons["sidebar-tags"].exists)
        XCTAssertEqual(try toggle().label, "Show Sidebar")
        // Content takes the freed width, and Search stays in the content toolbar.
        XCTAssertLessThan(row.frame.minX, shownLeading)
        XCTAssertEqual(try titleTop(), shownTitleTop, accuracy: 1)
        XCTAssertEqual(chart.frame.minY, shownChartTop, accuracy: 1)
        XCTAssertTrue(app.buttons["Search"].isHittable)
        let hidden = XCTAttachment(screenshot: app.screenshot())
        hidden.name = "Tags with the sidebar hidden"
        hidden.lifetime = .keepAlways
        add(hidden)

        // A pushed detail keeps the choice and offers the same toggle.
        row.tap()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 3))
        XCTAssertFalse(sidebar.exists)
        try toggle().tap()
        XCTAssertTrue(sidebar.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.buttons["sidebar-tags"].isSelected)
        XCTAssertEqual(try toggle().label, "Hide Sidebar")
        XCTAssertTrue(app.buttons["Edit tag"].exists)
        app.buttons["BackButton"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(row.frame.minX, sidebar.frame.maxX)
    }
}
