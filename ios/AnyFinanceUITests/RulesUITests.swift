import XCTest

@MainActor
final class RulesUITests: XCTestCase {
    func testTypeOnlyRuleAppliesToHistoryAndKeepsExistingTags() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transaction-detail"]
        app.launch()
        let create = app.buttons["transaction-create-rule"]
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let tags = app.buttons["rule-tag"]
        tags.tap()
        app.buttons["pick-no-tags"].tap()
        app.buttons["apply-tags"].tap()
        let save = app.buttons["save-rule"]
        XCTAssertFalse(save.isEnabled)
        let type = app.buttons["rule-type"]
        type.tap()
        app.buttons["Transfer"].tap()
        XCTAssertTrue(save.isEnabled)
        let existing = app.switches["rule-apply-existing"]
        XCTAssertEqual(existing.value as? String, "1")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Type-only rule with history"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        save.tap()
        let applied = app.buttons["transaction-applied-rule"]
        XCTAssertTrue(applied.waitForExistence(timeout: 4))
        XCTAssertEqual(app.buttons["transaction-type"].value as? String, "Transfer")
        app.buttons["detail-edit-tags"].tap()
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-dining"].isSelected)
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-coffee"].isSelected)
        app.buttons["close-tag-picker"].tap()
        applied.tap()
        XCTAssertTrue(type.waitForExistence(timeout: 3))
        XCTAssertTrue((type.label + " " + (type.value as? String ?? "")).contains("Transfer"))
        XCTAssertTrue(tags.label.contains("Unchanged"))
        type.tap()
        app.buttons["Unchanged"].tap()
        XCTAssertFalse(save.isEnabled)
    }

    func testTransactionTypeCanChangeWithoutChangingTags() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transaction-detail"]
        app.launch()
        let type = app.buttons["transaction-type"]
        XCTAssertTrue(type.waitForExistence(timeout: 10))
        let account = app.buttons["transaction-account"]
        let tags = app.buttons["detail-edit-tags"]
        let sheet = app.scrollViews["transaction-detail"]
        let merchant = sheet.staticTexts["Blue Bottle Coffee"]
        let amount = sheet.descendants(matching: .any)["transaction-detail-amount"]
        XCTAssertFalse(app.navigationBars["Regular transaction"].exists)
        XCTAssertLessThan(merchant.frame.maxY, account.frame.midY)
        XCTAssertEqual(merchant.frame.minX, account.frame.minX, accuracy: 2)
        XCTAssertEqual(amount.frame.maxX, type.frame.maxX, accuracy: 2)
        XCTAssertEqual(sheet.staticTexts["Pending"].frame.maxX, amount.frame.maxX, accuracy: 2)
        XCTAssertEqual(account.frame.midY, type.frame.midY, accuracy: 2)
        XCTAssertLessThan(account.frame.maxX, type.frame.minX)
        XCTAssertGreaterThanOrEqual(tags.frame.minY, account.frame.maxY - 1)
        XCTAssertLessThan(tags.frame.maxY, sheet.staticTexts["Original description"].frame.minY)
        type.tap()
        app.buttons["transaction-type-transfer"].tap()
        XCTAssertEqual(type.value as? String, "Transfer")
        let detailContent = app.scrollViews.containing(.button, identifier: "detail-edit-tags").firstMatch
        let transferAmount = detailContent.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Transferred out")).firstMatch
        XCTAssertTrue(transferAmount.exists, app.debugDescription)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Transfer amount and editable type"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["detail-edit-tags"].tap()
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-dining"].isSelected)
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-coffee"].isSelected)
        app.buttons["close-tag-picker"].tap()
        type.tap()
        app.buttons["transaction-type-income"].tap()
        XCTAssertEqual(type.value as? String, "Income")
        XCTAssertFalse(transferAmount.exists)
        type.tap()
        app.buttons["transaction-type-regular"].tap()
        XCTAssertEqual(type.value as? String, "Regular")
        XCTAssertFalse(transferAmount.exists)
    }

    func testRuleAssignedTagReplacesTransferPlaceholder() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        XCTAssertTrue(app.buttons["Filter"].waitForExistence(timeout: 10))
        app.buttons["Filter"].tap()
        app.textFields["filter-name"].tap()
        app.textFields["filter-name"].typeText("Transfer to Savings")
        app.buttons["apply-filters"].tap()
        XCTAssertTrue(app.collectionViews["filter-list"].waitForNonExistence(timeout: 5))
        let tagButtons = app.buttons.matching(NSPredicate(format: "label == %@", "Edit tags for Transfer to Savings"))
        let rowTags = tagButtons.firstMatch
        XCTAssertFalse(rowTags.exists)
        try XCTUnwrap(app.staticTexts.matching(identifier: "Transfer to Savings").allElementsBoundByIndex.first(where: \.isHittable)).tap()
        XCTAssertEqual(app.buttons["detail-edit-tags"].label, "Add tags")
        app.buttons["transaction-create-rule"].tap()
        app.buttons["rule-tag"].tap()
        app.buttons["pick-tag-CAT-mock-groceries"].tap()
        app.buttons["apply-tags"].tap()
        let applyExisting = app.switches["rule-apply-existing"]
        for _ in 0..<5 where !applyExisting.isHittable { app.collectionViews["rule-editor-list"].swipeUp() }
        XCTAssertTrue(applyExisting.isHittable)
        let toggle = applyExisting.switches.firstMatch
        if toggle.exists { toggle.tap() } else { applyExisting.tap() }
        app.buttons["save-rule"].tap()
        XCTAssertTrue(app.buttons["transaction-applied-rule"].waitForExistence(timeout: 3))
        app.buttons["detail-edit-tags"].tap()
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-groceries"].isSelected)
        XCTAssertFalse(app.buttons["pick-no-tags"].isSelected)
        app.buttons["close-tag-picker"].tap()
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(rowTags.waitForExistence(timeout: 3))
        XCTAssertEqual(rowTags.value as? String, "Groceries")
    }

    func testNewestRuleStartsFirstAndDraggingChangesPriority() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.buttons["settings-rules"].tap()
        for title in ["Coffee", "Groceries"] {
            app.buttons["new-rule"].tap()
            app.segmentedControls["rule-match-by"].buttons["Title"].tap()
            let pattern = app.textFields["rule-pattern"]
            XCTAssertLessThanOrEqual(app.buttons["rule-match"].frame.maxY, pattern.frame.minY)
            pattern.tap()
            pattern.typeText(title)
            app.buttons["rule-tag"].tap()
            app.buttons["pick-tag-CAT-mock-dining"].tap()
            app.buttons["apply-tags"].tap()
            app.buttons["save-rule"].tap()
        }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rule-"))
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("Groceries"))
        let handles = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder"))
        XCTAssertEqual(handles.count, 2, app.debugDescription)
        let start = handles.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = handles.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        start.press(forDuration: 0.5, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("Coffee"), app.debugDescription)
        rows.element(boundBy: 0).tap()
        XCTAssertEqual(app.textFields["rule-pattern"].value as? String, "Coffee")
        app.buttons["save-rule"].tap()
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("Coffee"))
    }

    func testCardOnlyRuleNeedsNoNameOrTitle() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.buttons["settings-rules"].tap()
        app.buttons["new-rule"].tap()
        XCTAssertFalse(app.textFields["rule-name"].exists)
        XCTAssertFalse(app.buttons["save-rule"].isEnabled)
        let mode = app.segmentedControls["rule-match-by"]
        XCTAssertTrue(mode.buttons["Account/card"].isSelected)
        XCTAssertFalse(app.textFields["rule-pattern"].exists)
        app.buttons["rule-accounts"].tap()
        let account = app.switches.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rule-account-")).firstMatch
        XCTAssertTrue(account.waitForExistence(timeout: 3))
        let toggle = account.switches.firstMatch
        if toggle.exists { toggle.tap() } else { account.tap() }
        try XCTUnwrap(app.buttons.matching(identifier: "BackButton").allElementsBoundByIndex.last(where: \.isHittable)).tap()
        app.buttons["rule-tag"].tap()
        app.buttons["pick-tag-CAT-mock-dining"].tap()
        app.buttons["apply-tags"].tap()
        XCTAssertTrue(app.buttons["save-rule"].isEnabled)
        app.buttons["save-rule"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rule-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        XCTAssertTrue(mode.waitForExistence(timeout: 3))
        XCTAssertTrue(mode.buttons["Account/card"].isSelected)
        XCTAssertFalse(app.textFields["rule-pattern"].exists)
        XCTAssertFalse(app.buttons["rule-match"].exists)
        XCTAssertTrue(app.buttons["save-rule"].isEnabled)
        mode.buttons["Both"].tap()
        XCTAssertTrue(app.buttons["rule-accounts"].exists)
        XCTAssertTrue(app.textFields["rule-pattern"].exists)
        XCTAssertFalse(app.buttons["save-rule"].isEnabled)
        mode.buttons["Title"].tap()
        XCTAssertFalse(app.buttons["rule-accounts"].exists)
        XCTAssertFalse(app.buttons["save-rule"].isEnabled)
        mode.buttons["Account/card"].tap()
        XCTAssertTrue(app.buttons["save-rule"].isEnabled)
    }

    func testBulkAIRetagRequiresConfirmationAndCanBeCancelled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.buttons["settings-rules"].tap()
        let retag = app.buttons["retag-all-ai"]
        XCTAssertTrue(retag.waitForExistence(timeout: 3))
        retag.tap()
        XCTAssertTrue(app.buttons["Replace tags with AI"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "There is no automatic undo")).firstMatch.exists)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.buttons["Replace tags with AI"].exists)
        XCTAssertTrue(retag.isEnabled)
        XCTAssertFalse(app.staticTexts["Tagging…"].exists)
    }

    func testTransactionNoteCanBeAddedEditedAndCleared() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transaction-detail"]
        app.launch()
        let note = app.buttons["transaction-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 10), app.debugDescription)
        note.tap()
        let field = app.textFields["transaction-note-field"]
        let editor = field.exists ? field : app.textViews["transaction-note-field"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.typeText("Birthday gift")
        app.buttons["save-transaction-note"].tap()
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertTrue(note.label.contains("Birthday gift"))
        note.tap()
        // Editing focuses the field. Tapping again opens the system selection menu.
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Birthday gift".count))
        XCTAssertTrue(editor.wait(for: \.placeholderValue, toEqual: "Add a note…", timeout: 3))
        app.buttons["save-transaction-note"].tap()
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        XCTAssertEqual(note.label, "Add a note")
    }

    func testCreateRuleFromTransactionPrefillsAndReturnsToDetail() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let merchants = app.staticTexts.matching(identifier: "Blue Bottle Coffee")
        XCTAssertTrue(merchants.firstMatch.waitForExistence(timeout: 10))
        try XCTUnwrap(merchants.allElementsBoundByIndex.last(where: \.isHittable)).tap()
        let create = app.buttons["transaction-create-rule"]
        XCTAssertTrue(create.waitForExistence(timeout: 3))
        create.tap()
        let pattern = app.textFields["rule-pattern"]
        XCTAssertTrue(pattern.waitForExistence(timeout: 3))
        XCTAssertEqual(pattern.value as? String, "Blue Bottle Coffee")
        XCTAssertTrue(app.segmentedControls["rule-match-by"].buttons["Both"].isSelected)
        let match = app.buttons["rule-match"]
        XCTAssertTrue((match.label + " " + (match.value as? String ?? "")).contains("Exactly matches"))
        XCTAssertTrue(app.buttons["save-rule"].isEnabled)
        app.buttons["rule-tag"].tap()
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-dining"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-dining"].isSelected)
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-coffee"].isSelected)
        for button in app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pick-tag-")).allElementsBoundByIndex {
            XCTAssertTrue(button.isHittable, button.label)
        }
        app.buttons["pick-tag-CAT-mock-groceries"].tap()
        app.buttons["apply-tags"].tap()
        app.buttons["cancel-rule"].tap()
        XCTAssertTrue(app.staticTexts["Original description"].waitForExistence(timeout: 3))

        create.tap()
        XCTAssertEqual(pattern.value as? String, "Blue Bottle Coffee")
        XCTAssertFalse(app.textFields["rule-name"].exists)
        app.buttons["rule-tag"].tap()
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-dining"].isSelected)
        XCTAssertTrue(app.buttons["pick-tag-CAT-mock-coffee"].isSelected)
        XCTAssertFalse(app.buttons["pick-tag-CAT-mock-groceries"].isSelected)
        app.buttons["apply-tags"].tap()
        let applyExisting = app.switches["rule-apply-existing"]
        for _ in 0..<5 where !applyExisting.isHittable { app.collectionViews["rule-editor-list"].swipeUp() }
        XCTAssertTrue(applyExisting.isHittable, app.debugDescription)
        let toggle = applyExisting.switches.firstMatch
        if toggle.exists { toggle.tap() } else { applyExisting.tap() }
        XCTAssertEqual(applyExisting.value as? String, "1", app.debugDescription)
        app.buttons["save-rule"].tap()
        XCTAssertTrue(app.buttons["close-transaction"].waitForExistence(timeout: 3))
        XCTAssertFalse(pattern.exists)
        let appliedRule = app.buttons["transaction-applied-rule"]
        XCTAssertTrue(appliedRule.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(appliedRule.label.contains("Blue Bottle Coffee"))
        appliedRule.tap()
        XCTAssertTrue(pattern.waitForExistence(timeout: 3))
        app.buttons["cancel-rule"].tap()
        app.buttons["close-transaction"].tap()
        app.buttons["Settings"].tap()
        let rules = app.buttons["settings-rules"]
        for _ in 0..<8 where !rules.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(rules.isHittable)
        rules.tap()
        let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "rule-", "Blue Bottle Coffee")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "rule-")).count, 1)
        saved.tap()
        XCTAssertTrue(pattern.waitForExistence(timeout: 3))
        XCTAssertEqual(pattern.value as? String, "Blue Bottle Coffee")
        XCTAssertTrue(app.buttons["save-rule"].isEnabled)
    }

    func testCreateEditDeleteRuleInSettings() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "settings"]
        app.launch()
        let rules = app.buttons["settings-rules"]
        for _ in 0..<8 {
            if rules.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(rules.isHittable, app.debugDescription)
        rules.tap()
        XCTAssertTrue(app.buttons["new-rule"].waitForExistence(timeout: 3))
        app.buttons["new-rule"].tap()
        let save = app.buttons["save-rule"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        XCTAssertFalse(save.isEnabled)
        XCTAssertFalse(app.textFields["rule-name"].exists)
        app.segmentedControls["rule-match-by"].buttons["Title"].tap()
        XCTAssertFalse(app.buttons["rule-accounts"].exists)
        app.textFields["rule-pattern"].tap()
        app.textFields["rule-pattern"].typeText("Blue Bottle")
        app.buttons["rule-tag"].tap()
        let dining = app.buttons["pick-tag-CAT-mock-dining"]
        XCTAssertTrue(dining.waitForExistence(timeout: 3), app.debugDescription)
        dining.tap()
        app.buttons["apply-tags"].tap()
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "rule-", "Blue Bottle")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3), app.debugDescription)
        row.tap()
        XCTAssertTrue(app.textFields["rule-pattern"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["rule-pattern"].value as? String, "Blue Bottle")
        app.textFields["rule-pattern"].tap()
        app.textFields["rule-pattern"].typeText(" Coffee")
        save.tap()
        let edited = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "rule-", "Blue Bottle Coffee")).firstMatch
        XCTAssertTrue(edited.waitForExistence(timeout: 3), app.debugDescription)
        edited.tap()
        let delete = app.buttons["Delete rule"]
        for _ in 0..<6 {
            if delete.isHittable { break }
            app.collectionViews.firstMatch.swipeUp()
        }
        delete.tap()
        try XCTUnwrap(app.buttons.matching(identifier: "Delete rule").allElementsBoundByIndex.last).tap()
        XCTAssertTrue(app.staticTexts["No rules"].waitForExistence(timeout: 3), app.debugDescription)
    }
}
