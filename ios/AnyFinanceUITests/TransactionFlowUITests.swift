import XCTest

@MainActor
final class TransactionFlowUITests: XCTestCase {
    func testLongMerchantWrapsBesideTheAmount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let name = "Pacific Gas and Electric Company"
        let row = app.staticTexts.matching(identifier: name).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let sheet = app.scrollViews["transaction-detail"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 3))
        let merchant = sheet.staticTexts[name]
        let amount = sheet.descendants(matching: .any)["transaction-detail-amount"]
        XCTAssertGreaterThan(merchant.frame.height, amount.frame.height * 1.5)
        XCTAssertEqual(merchant.frame.minY, amount.frame.minY, accuracy: 2)
        XCTAssertLessThan(merchant.frame.maxX, amount.frame.minX)
        XCTAssertEqual(amount.frame.maxX, app.buttons["transaction-type"].frame.maxX, accuracy: 2)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Wrapped merchant with fixed amount"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testDashboardTagEditingAndTransactionSheetKeepDashboardAsOrigin() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Recent transactions"].waitForExistence(timeout: 8))
        let tags = app.buttons.matching(identifier: "Edit tags for Blue Bottle Coffee")
        for _ in 0..<4 {
            if tags.allElementsBoundByIndex.contains(where: \.isHittable) { break }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -250)),
                        withVelocity: .slow, thenHoldForDuration: 0)
        }
        try XCTUnwrap(tags.allElementsBoundByIndex.first(where: \.isHittable)).tap()
        XCTAssertTrue(app.buttons["apply-tags"].waitForExistence(timeout: 3))
        for button in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pick-tag-")).allElementsBoundByIndex {
            XCTAssertTrue(button.isHittable, button.label)
        }
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Selected"].exists)
        app.buttons["pick-tag-CAT-mock-groceries"].tap()
        app.buttons["apply-tags"].tap()
        XCTAssertFalse(app.staticTexts["Original description"].exists)
        let merchant = try XCTUnwrap(app.staticTexts.matching(identifier: "Blue Bottle Coffee")
            .allElementsBoundByIndex.first(where: \.isHittable))
        merchant.tap()
        XCTAssertTrue(app.staticTexts["Original description"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Review"].exists)
        XCTAssertFalse(app.buttons["Unreview"].exists)
        XCTAssertFalse(app.buttons["Change"].exists)
        XCTAssertFalse(app.staticTexts["To review"].exists)
        app.buttons["detail-edit-tags"].tap()
        XCTAssertTrue(app.buttons["apply-tags"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-groceries"].isSelected)
        app.buttons["close-tag-picker"].tap()
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(app.staticTexts["Recent transactions"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Original description"].exists)
        let sidebar = app.buttons["sidebar-dashboard"]
        if sidebar.exists { XCTAssertTrue(sidebar.isSelected) }
        else { XCTAssertTrue(app.buttons["page-title-dashboard"].isSelected) }
    }

    func testTransactionPillsEditDirectlyWithoutReviewControls() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let tags = app.buttons.matching(identifier: "Edit tags for Blue Bottle Coffee")
        XCTAssertTrue(tags.firstMatch.waitForExistence(timeout: 5))
        let tagButton = try XCTUnwrap(tags.allElementsBoundByIndex.first(where: \.isHittable))
        // Index-bound elements can resolve to another row once this one loses its button.
        let editedTags = app.buttons.matching(identifier: tagButton.identifier).firstMatch
        XCTAssertTrue(tagButton.identifier.hasPrefix("transaction-tags-"), tagButton.identifier)
        let rowID = tagButton.identifier.replacingOccurrences(of: "transaction-tags-", with: "transaction-row-")
        tagButton.tap()
        XCTAssertTrue(app.buttons["apply-tags"].waitForExistence(timeout: 3))
        for button in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pick-tag-")).allElementsBoundByIndex {
            XCTAssertTrue(button.isHittable, button.label)
        }
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Food & drink"].isHittable)
        app.buttons["pick-no-tags"].tap()
        app.buttons["apply-tags"].tap()
        XCTAssertTrue(app.buttons["apply-tags"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Original description"].exists)
        // Untagged rows show no pill or tag button.
        XCTAssertTrue(editedTags.waitForNonExistence(timeout: 3), app.debugDescription)
        // The same transaction, not another Blue Bottle Coffee row. Other pages can hold a copy of it offscreen.
        let coffee = try XCTUnwrap(app.descendants(matching: .any).matching(identifier: rowID)
            .staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.first(where: \.isHittable), app.debugDescription)
        let groceries = try XCTUnwrap(app.staticTexts.matching(identifier: "Whole Foods Market").allElementsBoundByIndex.first(where: \.isHittable))
        XCTAssertEqual(coffee.frame.height, groceries.frame.height, accuracy: 0.5)
        coffee.tap()
        let detailTags = app.buttons["detail-edit-tags"]
        XCTAssertTrue(detailTags.waitForExistence(timeout: 3))
        XCTAssertEqual(detailTags.label, "Add tags")
        detailTags.tap()
        XCTAssertTrue(app.buttons["pick-no-tags"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["pick-no-tags"].isSelected)
        app.buttons["close-tag-picker"].tap()
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(app.buttons["close-transaction"].waitForNonExistence(timeout: 3))
        app.buttons["Filter"].tap()
        XCTAssertFalse(app.buttons["Unreviewed"].exists)
        app.buttons["filter-status"].tap()
        XCTAssertTrue(app.buttons["Pending"].exists)
    }
}
