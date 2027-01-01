import XCTest

@MainActor
final class TransactionFilterUITests: XCTestCase {
    func testDuoPlacesFilterAboveSettingsAndSearchLast() {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        let filter = app.buttons["Filter"]
        let settings = app.buttons["Settings"]
        let search = app.buttons["Search"]
        XCTAssertTrue(filter.isHittable && settings.isHittable && search.isHittable)
        XCTAssertLessThan(filter.frame.midY, settings.frame.midY)
        XCTAssertLessThan(settings.frame.midY, search.frame.midY)
        XCTAssertGreaterThan(filter.frame.midX, app.frame.midX)
        XCTAssertLessThan(filter.frame.midY, app.frame.midY)
    }

    func testSaveLoadUpdateAndDeleteAFilter() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        app.buttons["Filter"].tap()
        XCTAssertFalse(app.buttons["save-filter"].isEnabled)
        let name = app.textFields["filter-name"]
        name.tap()
        name.typeText("Blue Bottle")
        app.buttons["save-filter"].tap()
        app.alerts.textFields.firstMatch.tap()
        app.alerts.textFields.firstMatch.typeText("Coffee")
        app.buttons.matching(identifier: "confirm-save-filter").firstMatch.tap()
        XCTAssertTrue(app.collectionViews["filter-list"].waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["clear-filters"].waitForExistence(timeout: 3))
        app.buttons["clear-filters"].tap()
        app.buttons["Filter"].tap()
        app.buttons["saved-filters"].tap()
        let savedRows = app.collectionViews["saved-filter-list"].buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "saved-filter-"))
        let saved = savedRows.firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        XCTAssertTrue(saved.label.contains("Coffee"))
        saved.tap()
        XCTAssertEqual(name.value as? String, "Blue Bottle")
        app.buttons["apply-filters"].tap()
        XCTAssertTrue(app.collectionViews["filter-list"].waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Whole Foods Market"].exists)
        let shortcut = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "saved-filter-shortcut-")).firstMatch
        XCTAssertTrue(shortcut.isHittable)
        app.buttons["clear-filters"].tap()
        shortcut.tap()
        XCTAssertEqual(shortcut.label, "Coffee, active")
        app.buttons["Filter"].tap()
        name.tap()
        name.typeText(" Coffee")
        app.buttons["save-filter"].tap()
        app.buttons.matching(identifier: "confirm-save-filter").firstMatch.tap()
        app.buttons["Filter"].tap()
        XCTAssertEqual(name.value as? String, "Blue Bottle Coffee")
        app.buttons["saved-filters"].tap()
        XCTAssertEqual(savedRows.count, 1)
        saved.press(forDuration: 1)
        app.buttons["Delete saved filter"].tap()
        XCTAssertFalse(saved.exists)
        XCTAssertTrue(app.staticTexts["Save a filter to add its shortcut beside Filter."].exists)
    }

    func testSavedFiltersHaveIndividualToolbarButtons() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        for (name, merchant) in [("Coffee", "Blue Bottle"), ("Groceries", "Whole Foods")] {
            if app.buttons["clear-filters"].exists { app.buttons["clear-filters"].tap() }
            app.buttons["Filter"].tap()
            app.textFields["filter-name"].tap()
            app.textFields["filter-name"].typeText(merchant)
            app.buttons["save-filter"].tap()
            app.alerts.textFields.firstMatch.tap()
            app.alerts.textFields.firstMatch.typeText(name)
            app.buttons.matching(identifier: "confirm-save-filter").firstMatch.tap()
            XCTAssertTrue(app.collectionViews["filter-list"].waitForNonExistence(timeout: 5), app.debugDescription)
        }
        let shortcuts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "saved-filter-shortcut-"))
        XCTAssertEqual(shortcuts.count, 2)
        XCTAssertFalse(app.buttons["saved-filters"].exists)
        let coffee = shortcuts.matching(NSPredicate(format: "label BEGINSWITH %@", "Coffee")).firstMatch
        let groceries = shortcuts.matching(NSPredicate(format: "label BEGINSWITH %@", "Groceries")).firstMatch
        XCTAssertTrue(coffee.isHittable && groceries.isHittable)
        XCTAssertLessThan(app.buttons["Filter"].frame.midY, coffee.frame.midY)
        XCTAssertLessThan(coffee.frame.midY, groceries.frame.midY)
        XCTAssertLessThan(groceries.frame.midY, app.buttons["Settings"].frame.midY)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Individual saved filter shortcuts"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        coffee.tap()
        XCTAssertEqual(coffee.label, "Coffee, active")
        XCTAssertEqual(groceries.label, "Groceries")
        XCTAssertTrue(app.staticTexts["Blue Bottle Coffee"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Whole Foods Market"].exists)
        groceries.tap()
        XCTAssertEqual(groceries.label, "Groceries, active")
        XCTAssertTrue(app.staticTexts["Whole Foods Market"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Blue Bottle Coffee"].exists)
        if app.buttons["sidebar-transactions"].exists {
            XCTAssertTrue(app.buttons["sidebar-dashboard"].isSelected)
            app.buttons["sidebar-transactions"].tap()
        } else {
            XCTAssertTrue(app.buttons["page-title-dashboard"].isSelected)
            app.buttons["page-title-transactions"].tap()
        }
        XCTAssertEqual(shortcuts.count, 2)
        XCTAssertEqual(groceries.label, "Groceries, active")
        coffee.press(forDuration: 1)
        app.buttons["Edit filter"].tap()
        XCTAssertEqual(app.textFields["filter-name"].value as? String, "Blue Bottle")
        app.buttons["cancel-filters"].tap()
        XCTAssertEqual(groceries.label, "Groceries, active")
    }

    func testFiltersApplyCancelAndClearAcrossDashboardAndTransactions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        app.buttons["Filter"].tap()
        let name = app.textFields["filter-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Blue Bottle")
        app.textFields["filter-minimum"].tap()
        app.textFields["filter-minimum"].typeText("6")
        app.textFields["filter-maximum"].tap()
        app.textFields["filter-maximum"].typeText("7")
        app.buttons["apply-filters"].tap()
        XCTAssertTrue(app.buttons["clear-filters"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["active-filters"].exists)
        XCTAssertTrue(app.buttons["Filter"].isHittable)
        XCTAssertTrue(app.buttons["clear-filters"].isHittable)
        XCTAssertTrue(app.staticTexts["Blue Bottle Coffee"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Whole Foods Market"].exists)

        if app.buttons["sidebar-transactions"].exists {
            app.buttons["sidebar-transactions"].tap()
        } else {
            app.buttons["page-title-transactions"].tap()
        }
        XCTAssertTrue(app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.last!.isHittable)
        XCTAssertFalse(app.staticTexts["Whole Foods Market"].exists)
        app.buttons["Filter"].tap()
        XCTAssertEqual(name.value as? String, "Blue Bottle")
        name.tap()
        name.typeText(" nonexistent")
        app.buttons["cancel-filters"].tap()
        XCTAssertTrue(app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.last!.isHittable)

        app.buttons["clear-filters"].tap()
        XCTAssertTrue(app.staticTexts["Whole Foods Market"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["clear-filters"].exists)
    }

    func testTagAndGroupSelectionsAreAvailableAndPersist() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        app.buttons["Filter"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Groups,")).firstMatch.tap()
        let group = app.buttons["filter-group-GRP-mock-food"]
        center(group, in: app.collectionViews["filter-list"])
        XCTAssertTrue(group.isHittable, app.debugDescription)
        group.tap()
        XCTAssertTrue(group.isSelected, app.debugDescription)
        app.buttons["apply-filters"].tap()
        app.buttons["Filter"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Groups,")).firstMatch.waitForExistence(timeout: 10))
        let groups = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Groups,")).firstMatch
        XCTAssertEqual(groups.label, "Groups, 1 selected")
        groups.tap()
        center(group, in: app.collectionViews["filter-list"])
        XCTAssertTrue(group.isSelected)
        app.buttons["cancel-filters"].tap()
    }

    private func center(_ element: XCUIElement, in list: XCUIElement) {
        for _ in 0..<3 where !element.exists { list.swipeUp(velocity: .slow) }
        let distance = element.frame.midY - list.frame.midY
        if distance > 40 {
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            start.press(forDuration: 0.05,
                        thenDragTo: start.withOffset(CGVector(dx: 0, dy: -min(distance, list.frame.height * 0.6))),
                        withVelocity: .slow, thenHoldForDuration: 0)
        }
    }
}
