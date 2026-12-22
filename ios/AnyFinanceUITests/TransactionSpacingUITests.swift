import XCTest

@MainActor
final class TransactionSpacingUITests: XCTestCase {
    func testRowsAndDateHeadersStayCompact() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-DemoMode", "-DemoScreen", "transactions"]
        app.launch()
        let initial = app.staticTexts["Blue Bottle Coffee"].firstMatch
        XCTAssertTrue(initial.waitForExistence(timeout: 5))
        guard let merchant = app.staticTexts.matching(identifier: "Blue Bottle Coffee").allElementsBoundByIndex.first(where: \.isHittable),
              let second = app.staticTexts.matching(identifier: "Whole Foods Market").allElementsBoundByIndex.first(where: \.isHittable) else {
            XCTFail(app.debugDescription)
            return
        }
        XCTAssertEqual(second.frame.midY - merchant.frame.midY, 28, accuracy: 1)
        let date = try XCTUnwrap(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Today")).allElementsBoundByIndex.first(where: \.isHittable))
        XCTAssertTrue(date.exists)
        XCTAssertLessThanOrEqual(merchant.frame.minY - date.frame.maxY, 20)
    }
}
