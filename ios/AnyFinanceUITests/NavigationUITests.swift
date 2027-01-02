import XCTest

/// Run on the closed iPhone Duo simulator. These cover native paging and nested gesture arbitration.
@MainActor
final class NavigationUITests: XCTestCase {
    func testMonthlyTotalsMenuSwitchesTheChartAndKeepsTheComparison() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let summary = app.descendants(matching: .any)["spending-summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let menu = try XCTUnwrap(app.buttons.matching(identifier: "spending-metric-menu").allElementsBoundByIndex.first(where: \.isHittable))
        let month = try XCTUnwrap(app.buttons.matching(identifier: "spending-comparison-month").allElementsBoundByIndex.first(where: \.isHittable))
        let comparison = month.value as? String
        XCTAssertEqual(menu.value as? String, "Net")
        XCTAssertEqual(menu.frame.midY, month.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(menu.frame.minX, month.frame.maxX)
        for metric in ["Income", "Spending", "Net"] {
            menu.tap()
            let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", metric + " ", "$")).firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 3), app.debugDescription)
            XCTAssertTrue(choice.label.contains("$"))
            if metric == "Income" {
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "Monthly totals"
                shot.lifetime = .keepAlways
                add(shot)
            }
            choice.tap()
            XCTAssertEqual(menu.value as? String, metric)
            XCTAssertEqual(month.value as? String, comparison)
            if metric != "Net" { XCTAssertEqual(summary.label, metric) }
        }
    }

    func testDeleteTransactionRequiresConfirmationAndReturnsToItsPage() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let row = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "transaction-row-", "|TRN-mock-001"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        try XCTUnwrap(app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.first(where: \.isHittable)).tap()
        let delete = app.buttons["delete-transaction"]
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Add to Splitwise"].isHittable)
        XCTAssertTrue(app.buttons["transaction-create-rule"].isHittable)
        delete.tap()
        let confirm = app.buttons.matching(identifier: "confirm-delete-transaction").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Delete transaction confirmation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        if app.buttons["Cancel"].isHittable {
            app.buttons["Cancel"].tap()
        } else {
            // Duo uses a native confirmation popover: tapping outside is Cancel.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
        }
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 3))
        XCTAssertTrue(delete.isHittable)
        delete.tap()
        confirm.tap()
        XCTAssertTrue(app.buttons["close-transaction"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["page-title-transactions"].isSelected || app.buttons["sidebar-transactions"].isSelected)
    }

    func testTransactionSheetCanBeSwipedDownAndReopened() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let merchant = app.staticTexts.matching(identifier: "Blue Bottle Coffee")
        XCTAssertTrue(merchant.firstMatch.waitForExistence(timeout: 10))
        for _ in 0..<2 {
            try XCTUnwrap(merchant.allElementsBoundByIndex.first(where: \.isHittable)).tap()
            let close = app.buttons["close-transaction"]
            XCTAssertTrue(close.waitForExistence(timeout: 3))
            let sheet = app.scrollViews["transaction-detail"]
            XCTAssertTrue(app.buttons["transaction-note"].isHittable)
            XCTAssertTrue(app.buttons["transaction-account"].isHittable)
            let start = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.05))
            start.press(forDuration: 0.05,
                        thenDragTo: start.withOffset(CGVector(dx: 0, dy: app.frame.height * 0.5)),
                        withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(close.waitForNonExistence(timeout: 3))
            XCTAssertTrue(app.buttons["page-title-transactions"].isSelected || app.buttons["sidebar-transactions"].isSelected)
        }
    }

    func testSpendingScrubKeepsSummaryAndPageStable() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let summary = app.descendants(matching: .any)["spending-summary"]
        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let summaryFrame = summary.frame
        let chartFrame = chart.frame
        let today = summary.value as? String
        XCTAssertGreaterThanOrEqual(summaryFrame.minY, app.buttons["page-title-dashboard"].frame.maxY,
                                    app.debugDescription)
        XCTAssertEqual(app.collectionViews.firstMatch.frame.maxY, app.frame.maxY, accuracy: 1,
                       app.debugDescription)
        XCTAssertGreaterThanOrEqual(summary.staticTexts.firstMatch.frame.minY,
                                    app.collectionViews.firstMatch.frame.minY, app.debugDescription)

        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.39, dy: 0.5))
        let end = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5))
        start.press(forDuration: 0.8, thenDragTo: end,
                    withVelocity: XCUIGestureVelocity(rawValue: 30), thenHoldForDuration: 1)

        XCTAssertTrue(pageIsSelected(app, .dashboard), app.debugDescription)
        XCTAssertEqual(summary.value as? String, today)
        XCTAssertEqual(summary.frame.minY, summaryFrame.minY, accuracy: 1)
        XCTAssertEqual(chart.frame.minY, chartFrame.minY, accuracy: 1)
        XCTAssertFalse(app.buttons["Today"].exists)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Spending headline after scrubbing"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testPagingSearchAndChartInteraction() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Recent transactions"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(app.buttons["square.grid.2x2"].exists)
        XCTAssertFalse(app.searchFields.firstMatch.isHittable)
        XCTAssertFalse(app.staticTexts["Transactions to review"].exists)

        // Swipe above the chart. The native pager follows the drag instead of switching on release.
        summarySwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .transactions), app.debugDescription)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let merchants = app.staticTexts.matching(NSPredicate(format: "label == %@", "Blue Bottle Coffee"))
        let visibleMerchant = try XCTUnwrap(merchants.allElementsBoundByIndex.first { $0.isHittable })
        XCTAssertEqual(visibleMerchant.frame.minX, app.buttons["page-title-transactions"].frame.minX, accuracy: 1)
        // Native section-header accessibility bounds span the whole row; inspect the rendered inset.
        let transactionsScreenshot = XCTAttachment(screenshot: app.screenshot())
        transactionsScreenshot.name = "Transactions after paging"
        transactionsScreenshot.lifetime = .keepAlways
        add(transactionsScreenshot)
        XCTAssertGreaterThan(app.buttons["Settings"].frame.midY, app.frame.height * 0.70)
        XCTAssertGreaterThan(app.buttons["Search"].frame.minX, app.frame.width * 0.80)
        XCTAssertGreaterThan(app.buttons["Filter"].frame.minX, app.frame.width * 0.80)

        app.buttons["Search"].tap()
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 3), app.debugDescription)
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("Coffee")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Blue Bottle Coffee")).allElementsBoundByIndex.contains { $0.isHittable })
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Whole Foods Market")).allElementsBoundByIndex.contains { $0.isHittable })
        app.buttons["close-search"].tap()
        XCTAssertTrue(pageIsSelected(app, .transactions))

        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .tags), app.debugDescription)
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .recurring))
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .accounts), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Net worth"].exists)
        // Recurring also displays the account name on the neighboring page.
        let accountLabel = app.collectionViews["accounts-overview"].staticTexts["Summit Cash Card"].firstMatch
        XCTAssertTrue(accountLabel.isHittable, app.debugDescription)
        let accountTitle = accountLabel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        accountTitle.press(
            forDuration: 0.05,
            thenDragTo: accountTitle.withOffset(CGVector(dx: app.frame.width * 0.5, dy: 0)),
            withVelocity: .slow, thenHoldForDuration: 0
        )
        XCTAssertTrue(pageIsSelected(app, .recurring), app.debugDescription)
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(pageIsSelected(app, .tags), app.debugDescription)
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(pageIsSelected(app, .transactions), app.debugDescription)
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(app.descendants(matching: .any)["spending-summary"].waitForExistence(timeout: 3), app.debugDescription)

        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        let chartPosition = chart.frame.minY
        chart.press(forDuration: 0.5)
        XCTAssertFalse(app.buttons["Today"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["spending-summary"].exists)
        XCTAssertEqual(chart.frame.minY, chartPosition, accuracy: 1)
        chart.swipeLeft(velocity: .slow)
        XCTAssertTrue(pageIsSelected(app, .transactions), app.debugDescription)
    }

    func testChartQuickDragsScrollAndPage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        let summary = app.descendants(matching: .any)["spending-summary"]
        XCTAssertTrue(chart.waitForExistence(timeout: 10))
        let today = summary.value as? String
        let initialY = chart.frame.minY
        let start = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.75))
        let end = start.withOffset(CGVector(dx: 0, dy: -130))
        start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertLessThan(chart.frame.minY, initialY - 60, app.debugDescription)
        XCTAssertTrue(pageIsSelected(app, .dashboard))
        XCTAssertEqual(summary.value as? String, today)

        let down = chart.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.8))
        down.press(forDuration: 0.1, thenDragTo: down.withOffset(CGVector(dx: 0, dy: 150)),
                   withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertGreaterThan(chart.frame.minY, initialY - 30, app.debugDescription)
        chart.tap()
        XCTAssertEqual(summary.value as? String, today)
        chart.swipeLeft(velocity: .slow)
        XCTAssertTrue(pageIsSelected(app, .transactions), app.debugDescription)
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(pageIsSelected(app, .dashboard), app.debugDescription)
    }

    func testPlaidSeparatesBanksFromOptionsAndDisconnectLivesInBankDetail() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        app.buttons["settings-plaid"].tap()
        XCTAssertTrue(app.staticTexts["Connections"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Options"].exists)
        XCTAssertFalse(app.buttons["Disconnect bank"].exists)
        let bank = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Summit Bank")).firstMatch
        XCTAssertTrue(bank.exists)
        bank.tap()
        XCTAssertTrue(app.navigationBars["Summit Bank"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Disconnect bank"].exists)
        XCTAssertFalse(app.buttons["plaid-setup"].isHittable)
    }

    func testSettingsPagesAreOrderedAndStorageLivesUnderAbout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settings-rules"].isHittable)
        XCTAssertLessThan(app.buttons["settings-plaid"].frame.minY, app.buttons["settings-wallet"].frame.minY)
        XCTAssertLessThan(app.buttons["settings-wallet"].frame.minY, app.buttons["settings-simplefin"].frame.minY)
        XCTAssertTrue(app.staticTexts["Other"].exists)
        XCTAssertFalse(app.staticTexts["Pull down to refresh your connected accounts."].exists)
        for (identifier, title) in [("settings-plaid", "Plaid"), ("settings-wallet", "Apple Wallet"),
                                    ("settings-simplefin", "SimpleFIN"), ("settings-rules", "Rules"),
                                    ("settings-splitwise", "Splitwise")] {
            app.buttons[identifier].tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 3), app.debugDescription)
            app.buttons["BackButton"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        }
        XCTAssertFalse(app.buttons["plaid-setup"].isHittable)
        XCTAssertFalse(app.buttons["settings-storage"].isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["settings-section-Data"].exists)
        let about = app.buttons["settings-about"]
        for _ in 0..<4 where !about.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(about.isHittable, app.debugDescription)
        about.tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 3))
        let storage = app.buttons["settings-storage"]
        for _ in 0..<4 where !storage.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(storage.isHittable)
        storage.tap()
        XCTAssertTrue(app.navigationBars["Storage & reset"].waitForExistence(timeout: 3))
        let clear = app.buttons["clear-imported-data"]
        for _ in 0..<4 where !clear.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(clear.exists)
        XCTAssertFalse(clear.isEnabled) // Demo data is never erased as if it were imported data.
    }

    func testHelpIsAvailableFromSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 10), app.debugDescription)
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Add"].exists)

        let about = app.buttons["settings-about"]
        for _ in 0..<4 where !about.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(about.isHittable, app.debugDescription)
        about.tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 3))
        let help = app.buttons["Help"]
        for _ in 0..<4 where !help.isHittable {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(help.isHittable)
        help.tap()
        XCTAssertTrue(app.navigationBars["Help"].waitForExistence(timeout: 3))
        app.buttons["close-help"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 3))
        app.buttons["BackButton"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        app.buttons["close-settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["spending-summary"].waitForExistence(timeout: 3))
    }

    func testPagingCancellationAndDetailDismissal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let heading = app.descendants(matching: .any)["spending-summary"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        let start = heading.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -18, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(pageIsSelected(app, .dashboard))

        let recent = app.staticTexts["Blue Bottle Coffee"].firstMatch
        if !recent.isHittable { scrollDashboard(app) }
        recent.tap()
        XCTAssertTrue(app.staticTexts["Original description"].waitForExistence(timeout: 3), app.debugDescription)
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(pageIsSelected(app, .dashboard), app.debugDescription)
        XCTAssertFalse(app.staticTexts["Original description"].exists)

        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .transactions))
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .tags))
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        app.buttons["close-settings"].tap()
        XCTAssertTrue(pageIsSelected(app, .tags))
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .recurring))
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .accounts))
        // Recurring also displays the account name on the neighboring page.
        let accountLabel = app.collectionViews["accounts-overview"].staticTexts["Summit Cash Card"].firstMatch
        XCTAssertTrue(accountLabel.isHittable, app.debugDescription)
        let accountTitle = accountLabel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        accountTitle.withOffset(CGVector(dx: app.frame.width * 0.5, dy: 0)).press(
            forDuration: 0.05, thenDragTo: accountTitle, withVelocity: .slow, thenHoldForDuration: 0
        )
        XCTAssertTrue(pageIsSelected(app, .dashboard), app.debugDescription)
    }

    func testAccountsKeepsAdjacentDashboardOutsideThePage() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .dashboard))
        let chart = app.descendants(matching: .any)["monthly-spending-chart"].frame
        let summary = app.descendants(matching: .any)["spending-summary"].frame
        XCTAssertEqual(chart.minX, summary.minX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(chart.minX - app.frame.minX, 15)
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(pageIsSelected(app, .accounts))
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Accounts after wrapping from Dashboard"
        attachment.lifetime = .keepAlways
        add(attachment)
        // The folded Duo has a blank strip between the list and the system controls.
        // Check the lower half of the plot, where day one and its axis label leaked through.
        let edge = app.collectionViews["accounts-overview"].frame.maxX
        let strip = CGRect(x: edge + 2, y: chart.midY, width: 8, height: chart.height / 2)
        let image = try XCTUnwrap(screenshot.image.cgImage)
        let scale = CGFloat(image.width) / app.frame.width
        let crop = try XCTUnwrap(image.cropping(to: strip.applying(.init(scaleX: scale, y: scale))))
        var pixels = [UInt8](repeating: 0, count: crop.width * crop.height)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: crop.width, height: crop.height,
                                                   bitsPerComponent: 8, bytesPerRow: crop.width,
                                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
        }
        let contrast = try XCTUnwrap(pixels.max()) - XCTUnwrap(pixels.min())
        XCTAssertLessThan(contrast, 12, "Adjacent content is visible past the Accounts edge")
    }

    func testUpcomingPaymentShowsHistoryAndOpensScheduleEditor() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "recurring"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .recurring))
        let upcoming = app.buttons.matching(identifier: "upcoming-payment").firstMatch
        if !upcoming.waitForExistence(timeout: 3) {
            // Near month-end the demo may have paid everything already.
            app.buttons["recurring-month"].tap()
            let now = Date.now
            let next = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 1, to: now))
            let label = Calendar.current.isDate(next, equalTo: now, toGranularity: .year)
                ? next.formatted(.dateTime.month(.wide)) : next.formatted(.dateTime.month(.wide).year())
            app.buttons[label].firstMatch.tap()
        }
        XCTAssertTrue(upcoming.waitForExistence(timeout: 3))
        upcoming.tap()
        XCTAssertTrue(app.staticTexts["Recent payments"].waitForExistence(timeout: 3))
        let edit = app.buttons["edit-recurring-schedule"]
        XCTAssertTrue(edit.isHittable, app.debugDescription)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "Recurring payment on folded Duo"
        attachment.lifetime = .keepAlways
        add(attachment)
        edit.tap()
        let save = app.buttons["save-recurring-schedule"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(edit.waitForNonExistence(timeout: 3))
        XCTAssertTrue(pageIsSelected(app, .recurring))
    }

    func testMarkAnExpenseRecurringAndExpandCalendar() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .transactions))
        let rows = app.staticTexts.matching(identifier: "Chipotle")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        let markers = app.images.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", "recurring-marker-", "|TRN-mock-004"
        ))
        XCTAssertFalse(markers.firstMatch.exists)
        try XCTUnwrap(rows.allElementsBoundByIndex.first(where: \.isHittable)).tap()
        let mark = app.buttons["transaction-recurring"]
        XCTAssertTrue(mark.waitForExistence(timeout: 3))
        XCTAssertEqual(mark.label, "Mark as recurring")
        mark.tap()
        let save = app.buttons["save-recurring-schedule"]
        XCTAssertTrue(save.waitForExistence(timeout: 3))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 3))
        XCTAssertEqual(mark.label, "Edit recurring schedule")
        app.buttons["close-transaction"].tap()
        XCTAssertTrue(pageIsSelected(app, .transactions))
        // Dashboard also renders this recent charge on the adjacent page.
        XCTAssertTrue(markers.firstMatch.waitForExistence(timeout: 3))
        let marker = try XCTUnwrap(markers.allElementsBoundByIndex.first(where: \.isHittable))
        let merchant = try XCTUnwrap(rows.allElementsBoundByIndex.first(where: \.isHittable))
        XCTAssertEqual(marker.label, "Recurring payment")
        XCTAssertEqual(marker.frame.midY, merchant.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(marker.frame.minX, merchant.frame.maxX)
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .tags))
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .recurring))
        let show = app.buttons["show-recurring-calendar"]
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        show.tap()
        let hide = app.buttons["hide-recurring-calendar"]
        XCTAssertTrue(hide.waitForExistence(timeout: 3))
        hide.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        let chipotle = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Chipotle"))
        try XCTUnwrap(chipotle.allElementsBoundByIndex.first(where: \.isHittable)).tap()
        // Yesterday is a posted charge except at a month boundary, when the forecast is next.
        let paid = app.buttons["close-transaction"]
        let upcoming = app.buttons["edit-recurring-schedule"]
        XCTAssertTrue(paid.waitForExistence(timeout: 3) || upcoming.waitForExistence(timeout: 3))
    }

    func testPagesCycleInBothDirections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .dashboard))
        for page: Page in [.accounts, .recurring, .tags, .transactions, .dashboard, .accounts] {
            pageSwipe(app, from: 0.15, to: 0.70)
            XCTAssertTrue(pageIsSelected(app, page), app.debugDescription)
        }
        for page: Page in [.dashboard, .transactions, .tags, .recurring, .accounts, .dashboard] {
            pageSwipe(app, from: 0.70, to: 0.15)
            XCTAssertTrue(pageIsSelected(app, page), app.debugDescription)
        }
        XCTAssertEqual(app.buttons.matching(identifier: "page-title-dashboard").count, 1)
        XCTAssertEqual(app.buttons.matching(identifier: "page-title-transactions").count, 1)
        XCTAssertTrue(app.buttons["Filter"].isHittable)
    }

    func testClosedDisplayStaysPortraitAfterRotation() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .transactions))
        let portraitSize = app.frame.size
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(pageIsSelected(app, .transactions))
        XCTAssertEqual(app.frame.width, portraitSize.width, accuracy: 1, app.debugDescription)
        XCTAssertEqual(app.frame.height, portraitSize.height, accuracy: 1, app.debugDescription)
        XCUIDevice.shared.orientation = .landscapeRight
        XCTAssertTrue(pageIsSelected(app, .transactions))
        XCTAssertEqual(app.frame.width, portraitSize.width, accuracy: 1, app.debugDescription)
        XCTAssertEqual(app.frame.height, portraitSize.height, accuracy: 1, app.debugDescription)
    }

    func testPageScrollPositionSurvivesWrapping() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(pageIsSelected(app, .dashboard))
        scrollDashboard(app)
        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        let scrolledY = chart.frame.minY
        pageSwipe(app, from: 0.15, to: 0.70)
        XCTAssertTrue(pageIsSelected(app, .accounts), app.debugDescription)
        pageSwipe(app, from: 0.70, to: 0.15)
        XCTAssertTrue(pageIsSelected(app, .dashboard), app.debugDescription)
        XCTAssertEqual(chart.frame.minY, scrolledY, accuracy: 1, app.debugDescription)
    }


    func testTitleStaysFixedWhileContentScrolls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        let title = app.buttons["page-title-dashboard"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        let titleFrame = title.frame
        let chart = app.descendants(matching: .any)["monthly-spending-chart"]
        XCTAssertGreaterThan(chart.frame.height, 240)
        XCTAssertGreaterThan(chart.frame.width, app.frame.width * 0.75)
        scrollDashboard(app)
        XCTAssertEqual(title.frame.minY, titleFrame.minY, accuracy: 1)
        XCTAssertEqual(title.frame.height, titleFrame.height, accuracy: 1)
        XCTAssertEqual(app.buttons.matching(identifier: "page-title-dashboard").count, 1)
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        app.buttons["page-title-transactions"].tap()
        XCTAssertTrue(pageIsSelected(app, .transactions), app.debugDescription)
    }

    func testTopTagsSwitchKeepsControlsInPlace() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["page-title-dashboard"].waitForExistence(timeout: 10))
        scrollDashboard(app)
        scrollDashboard(app)
        let tags = app.buttons["top-spend-mode-tags"]
        let groups = app.buttons["top-spend-mode-groups"]
        XCTAssertTrue(groups.isHittable)
        let tagsFrame = tags.frame
        let groupsFrame = groups.frame
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "Top tags before switching"
        before.lifetime = .keepAlways
        add(before)
        groups.tap()
        XCTAssertTrue(groups.isSelected)
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "Top groups after switching"
        after.lifetime = .keepAlways
        add(after)
        XCTAssertEqual(groups.frame.midX, groupsFrame.midX, accuracy: 1)
        XCTAssertEqual(tags.frame.midX, tagsFrame.midX, accuracy: 1)
        XCTAssertEqual(groups.frame.midY, groupsFrame.midY, accuracy: 1)
        tags.tap()
        XCTAssertTrue(tags.isSelected)
        XCTAssertEqual(groups.frame.midX, groupsFrame.midX, accuracy: 1)
        XCTAssertEqual(groups.frame.midY, groupsFrame.midY, accuracy: 1)
    }

    private func summarySwipe(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let y = app.descendants(matching: .any)["spending-summary"].frame.midY / app.frame.height
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
    }

    private func scrollDashboard(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.88))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.30))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
    }

    private enum Page: String { case dashboard, transactions, tags, recurring, accounts }

    /// Every title always exists; only the selected trait follows the pager, which can settle after the gesture returns.
    /// Checks `exists` first, because reading `isSelected` on a missing element can fail the test.
    private func pageIsSelected(_ app: XCUIApplication, _ page: Page, timeout: TimeInterval = 5) -> Bool {
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == true AND selected == true"),
            object: app.buttons["page-title-\(page.rawValue)"]
        )
        return XCTWaiter().wait(for: [selected], timeout: timeout) == .completed
    }

    private func pageSwipe(_ app: XCUIApplication, from: CGFloat, to: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.50))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.50))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
    }

    func testCompactHasNoSidebarOrSidebarToggle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode"]
        app.launch()
        XCTAssertTrue(app.buttons["Search"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["sidebar-toggle"].exists)
        XCTAssertFalse(app.scrollViews["regular-sidebar"].exists)
    }
}
