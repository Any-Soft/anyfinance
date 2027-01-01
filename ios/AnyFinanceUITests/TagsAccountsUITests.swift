import XCTest

@MainActor
final class TagsAccountsUITests: XCTestCase {
    func testNoTagsOpensLiveUntaggedTransactions() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "tags"]
        app.launch()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 10))
        try XCTUnwrap(app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last(where: \.isHittable)).tap()
        let noTags = app.buttons["tag-row-no-tags"]
        for _ in 0..<8 where !noTags.isHittable {
            try XCTUnwrap(app.collectionViews.allElementsBoundByIndex.first(where: \.isHittable)).swipeUp()
        }
        XCTAssertTrue(noTags.isHittable, app.debugDescription)
        noTags.tap()
        let list = app.collectionViews["untagged-transactions"]
        XCTAssertTrue(list.waitForExistence(timeout: 5))
        XCTAssertTrue(list.staticTexts["Transfer to Savings"].exists)
        XCTAssertTrue(list.staticTexts["Transfer from Checking"].exists)
        XCTAssertTrue(list.staticTexts["Auto Loan Payment"].exists)
        XCTAssertFalse(list.staticTexts["Blue Bottle Coffee"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "No tags transactions"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        list.staticTexts["Transfer to Savings"].tap()
        app.buttons["detail-edit-tags"].tap()
        app.buttons["pick-tag-CAT-mock-groceries"].tap()
        app.buttons["apply-tags"].tap()
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(list.waitForExistence(timeout: 3))
        XCTAssertFalse(list.staticTexts["Transfer to Savings"].exists)
        XCTAssertTrue(list.staticTexts["Transfer from Checking"].exists)
        try XCTUnwrap(app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last(where: \.isHittable)).tap()
        XCTAssertTrue(list.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["page-title-tags"].isSelected || app.buttons["sidebar-tags"].isSelected)
    }

    func testComparisonPickerUpdatesSummaryAndRows() throws {
        continueAfterFailure = false
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.dateInterval(of: .month, for: now)?.start)
        let previous = try XCTUnwrap(calendar.date(byAdding: .month, value: -1, to: start))
        let earlier = try XCTUnwrap(calendar.date(byAdding: .month, value: -2, to: start))
        let oldestDemoDate = try XCTUnwrap(calendar.date(byAdding: .day, value: -58, to: now))
        try XCTSkipIf(oldestDemoDate >= previous, "Demo history only reaches the previous month today.")
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(calendar.isDate(earlier, equalTo: now, toGranularity: .year) ? "MMMM" : "yMMMM")
        let newMonth = formatter.string(from: earlier)

        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "tags"]
        app.launch()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 10))
        try XCTUnwrap(app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last(where: \.isHittable)).tap()
        let summary = app.descendants(matching: .any)["tags-comparison-total"].firstMatch
        let row = app.buttons["tag-row-CAT-mock-dining"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.waitForExistence(timeout: 3), app.debugDescription)

        func menu() throws -> XCUIElement {
            try XCTUnwrap(app.buttons.matching(identifier: "spending-comparison-month").allElementsBoundByIndex
                .first(where: \.isHittable), app.debugDescription)
        }
        /// Splits "January so far, $12 spent. December, $34 spent." around the comparison month's name.
        func parts(_ text: String?, month: String) throws -> (current: String, comparison: String) {
            let text = try XCTUnwrap(text)
            let range = try XCTUnwrap(text.range(of: "\(month), "), "\(month) is missing from: \(text)")
            return (String(text[..<range.lowerBound]), String(text[range.upperBound...]))
        }
        let oldMonth = try XCTUnwrap(try menu().value as? String)
        XCTAssertNotEqual(oldMonth, newMonth)
        let oldSummary = try parts(summary.label, month: oldMonth)
        let oldRow = try parts(row.value as? String, month: oldMonth)

        try menu().tap()
        let option = app.buttons[newMonth].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 3), app.debugDescription)
        option.tap()

        XCTAssertEqual(try menu().value as? String, newMonth)
        let newSummary = try parts(summary.label, month: newMonth)
        let newRow = try parts(row.value as? String, month: newMonth)
        XCTAssertNotEqual(newSummary.comparison, oldSummary.comparison)
        XCTAssertNotEqual(newRow.comparison, oldRow.comparison)
        XCTAssertEqual(newRow.current, oldRow.current, "The current month does not depend on the comparison.")
    }

    func testTagDisclosureChartsAndAccountLayout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let sidebar = app.buttons["sidebar-tags"]
        let pageTitle = app.buttons["page-title-tags"]
        XCTAssertTrue(sidebar.waitForExistence(timeout: 5) || pageTitle.waitForExistence(timeout: 5))
        let regular = sidebar.exists
        navigate("tags", in: app, regular: regular)
        let group = app.buttons["tag-group-GRP-mock-food"]
        let dining = app.buttons["tag-row-CAT-mock-dining"]
        XCTAssertTrue(group.waitForExistence(timeout: 3), app.debugDescription)
        if !group.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertEqual(group.value as? String, "Expanded")
        XCTAssertTrue(dining.exists)
        group.tap()
        XCTAssertEqual(group.value as? String, "Collapsed")
        XCTAssertFalse(dining.exists)

        navigate("accounts", in: app, regular: regular)
        XCTAssertFalse(app.staticTexts["Net worth"].exists)
        XCTAssertFalse(app.buttons["1 week"].exists)
        XCTAssertTrue(app.staticTexts["Summit Cash Card"].firstMatch.isHittable)
        navigate("tags", in: app, regular: regular)
        XCTAssertEqual(group.value as? String, "Collapsed")
        if !group.isHittable { app.collectionViews.firstMatch.swipeUp() }
        group.tap()
        dining.tap()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "tag-spending-chart").firstMatch.exists)
    }

    func testAIToggleShowsItsState() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "settings"]
        app.launch()
        let toggle = app.switches["ai-tagging-toggle"]
        let list = app.collectionViews.firstMatch
        for _ in 0..<8 {
            if toggle.isHittable { break }
            list.swipeUp()
        }
        XCTAssertTrue(toggle.isHittable, app.debugDescription)
        let adjustment = toggle.frame.midY - app.frame.height * 0.45
        if adjustment > 44 {
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            start.press(forDuration: 0.05,
                        thenDragTo: start.withOffset(CGVector(dx: 0, dy: -min(adjustment, app.frame.height * 0.4))),
                        withVelocity: .slow, thenHoldForDuration: 0)
        }
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "0", app.debugDescription)
        XCTAssertTrue(app.staticTexts["Off"].exists)
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertTrue(app.staticTexts["On"].exists)
    }

    func testTagCanBeExcludedAndReincludedInSpending() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "tags"]
        app.launch()
        let edit = app.buttons["Edit tag"]
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        edit.tap()
        let toggle = app.switches["tag-include-in-spending"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.switches.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "0")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Excluded from totals"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Blue Bottle Coffee"].firstMatch.exists)
        edit.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "0")
        toggle.switches.firstMatch.tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Excluded from totals"].exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "tag-spending-chart").firstMatch.exists)
    }

    private func navigate(_ destination: String, in app: XCUIApplication, regular: Bool) {
        if regular { app.buttons["sidebar-\(destination)"].tap() }
        else {
            // A heading can be offscreen; native paging exposes the adjacent destinations.
            let pages = ["dashboard", "transactions", "accounts", "tags"]
            let target = pages.firstIndex(of: destination)!
            let current = pages.firstIndex { app.buttons["page-title-\($0)"].isSelected } ?? 0
            if current < target { for _ in current..<target { app.swipeLeft() } }
            if current > target { for _ in target..<current { app.swipeRight() } }
        }
    }
}
