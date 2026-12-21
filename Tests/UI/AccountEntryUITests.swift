import XCTest

final class AccountEntryUITests: XCTestCase {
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
}
