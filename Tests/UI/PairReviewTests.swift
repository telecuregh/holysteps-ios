import XCTest
import StoreKitTest

final class PairReviewTests: XCTestCase {
    @MainActor func testCapture() throws {
        continueAfterFailure = false
        let session = try SKTestSession(configurationFileNamed: "Pair")
        session.clearTransactions()
        defer { session.clearTransactions() }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset","-uiTestAcceptLegal","-pairReview","-AppleLanguages","(en)","-AppleLocale","en_US"]
        app.launch()
        let two = app.buttons["Choose 2"]
        XCTAssertTrue(two.waitForExistence(timeout: 35))
        two.tap()
        for area in ["Faith","Fitness"] {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@",area)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
        }
        for (term,price) in [("Yearly","39.99"),("Monthly","6.00")] {
            app.buttons[term].tap()
            let buy = app.buttons.matching(NSPredicate(format:"label CONTAINS 'Subscribe' AND label CONTAINS %@",price)).firstMatch
            XCTAssertTrue(buy.waitForExistence(timeout: 8))
            XCTAssertTrue(buy.isEnabled && buy.isHittable)
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "ChooseTwo" + term
            shot.lifetime = .keepAlways
            add(shot)
        }
    }
}
