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
        // The sidebar and Recurring also display the account name.
        let account = app.collectionViews["accounts-overview"].staticTexts["Summit Cash Card"].firstMatch
        XCTAssertTrue(account.wait(for: \.isHittable, toEqual: true, timeout: 4), app.debugDescription)
        navigate("tags", in: app, regular: regular)
        XCTAssertEqual(group.value as? String, "Collapsed")
        if !group.isHittable { app.collectionViews.firstMatch.swipeUp() }
        group.tap()
        dining.tap()
        XCTAssertTrue(app.buttons["Edit tag"].waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "tag-spending-chart").firstMatch.exists)
    }

    func testAIToggleShowsItsState() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "settings"]
        app.launch()
        let settings = app.collectionViews["settings-list"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        // The Rules row may not exist until the list scrolls to it.
        let rules = app.buttons["settings-rules"]
        for _ in 0..<8 where !rules.isHittable { settings.swipeUp() }
        XCTAssertTrue(rules.isHittable, app.debugDescription)
        rules.tap()
        XCTAssertTrue(app.buttons["new-rule"].waitForExistence(timeout: 3))
        let toggle = app.switches["ai-tagging-toggle"]
        for _ in 0..<8 where !toggle.isHittable { try visibleList(in: app).swipeUp() }
        XCTAssertTrue(toggle.isHittable, app.debugDescription)
        let adjustment = toggle.frame.midY - app.frame.height * 0.45
        if adjustment > 44 {
            let start = try visibleList(in: app).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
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

    /// Settings stays in the hierarchy beneath Rules, so use the list on screen.
    private func visibleList(in app: XCUIApplication) throws -> XCUIElement {
        try XCTUnwrap(app.collectionViews.allElementsBoundByIndex.last(where: \.isHittable), app.debugDescription)
    }

    private func navigate(_ destination: String, in app: XCUIApplication, regular: Bool) {
        if regular { app.buttons["sidebar-\(destination)"].tap() }
        else {
            // A heading can be offscreen; native paging exposes the adjacent destinations.
            let pages = ["dashboard", "transactions", "tags", "recurring", "accounts"]
            let target = pages.firstIndex(of: destination)!
            let current = pages.firstIndex { app.buttons["page-title-\($0)"].isSelected } ?? 0
            if current < target { for _ in current..<target { app.swipeLeft() } }
            if current > target { for _ in target..<current { app.swipeRight() } }
        }
    }
}
