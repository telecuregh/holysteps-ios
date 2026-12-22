import XCTest
import UIKit

final class AccountEntryUITests: XCTestCase {
    func testTabletLoginRotation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        app.launch()
        let password = app.secureTextFields.firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 30))
        guard app.frame.width >= 600 else { throw XCTSkip("Requires a full iPad window") }
        let panel = app.descendants(matching: .any)["account-welcome-panel"]
        XCTAssertTrue(panel.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(password.frame.minY, panel.frame.maxY)
        for landscape in [false, true] {
            if landscape {
                XCUIDevice.shared.orientation = .landscapeLeft
                let rotated = NSPredicate { _, _ in app.frame.width >= 1050 }
                expectation(for: rotated, evaluatedWith: app)
                waitForExpectations(timeout: 10)
                XCTAssertGreaterThanOrEqual(password.frame.minX, panel.frame.maxX)
            }
            XCTAssertTrue(app.buttons["Sign in"].isHittable)
            XCTAssertTrue(app.buttons["Sign up"].isHittable)
            let capture = app.screenshot()
            let name = landscape ? "iPad-landscape" : "iPad-portrait"
            let image = XCTAttachment(screenshot: capture)
            image.name = name
            image.lifetime = .keepAlways
            add(image)
            if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] {
                try capture.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
            }
        }
    }

    func testNewInstallStartsAtSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Sign in"].exists)
        XCTAssertTrue(app.buttons["Sign up"].exists)
        XCTAssertFalse(app.buttons["Get Started"].exists)
    }

    func testSignupAfterRequiredChecks() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset", "-uiTestAcceptLegal", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let signup = app.buttons["Sign up"]
        XCTAssertTrue(signup.waitForExistence(timeout: 20))
        signup.tap()
        XCTAssertTrue(app.secureTextFields.element(boundBy: 1).waitForExistence(timeout: 5))
    }

    func testReturningProfileOpensHomeWithoutSetupOrInvitations() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset", "-uiTestAcceptLegal", "-onboarded", "YES",
                               "-usernameAccountExisting", "YES", "-deviceBackupNotice.v1", "due",
                               "-hs_lang", "en", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["Home"].firstMatch.waitForExistence(timeout: 25))
        let interruptions = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["HolySteps no longer moves with iCloud", "Get Started",
                                   "Did a friend send you a Scripture Duel challenge?", "Use your faith choices in HolySteps?"]))
        XCTAssertFalse(interruptions.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Home"].firstMatch.isHittable)
    }
}
