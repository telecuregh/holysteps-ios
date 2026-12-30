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
        XCTAssertTrue(app.staticTexts["HolySteps"].exists)
        XCTAssertTrue(app.buttons["Sign in"].isHittable)
        XCTAssertTrue(app.buttons["Forgot your password?"].exists)
        let show = app.buttons["Show password"]
        XCTAssertTrue(show.isHittable)
        show.tap()
        XCTAssertTrue(app.buttons["Hide password"].waitForExistence(timeout: 4))
        app.buttons["Hide password"].tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 4))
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
        guard app.wait(for: .runningForeground, timeout: 25) else {
            return XCTFail("The returning profile never reached the foreground (state \(app.state.rawValue))")
        }
        XCTAssertTrue(app.buttons["Home"].firstMatch.waitForExistence(timeout: 25))
        let interruptions = app.descendants(matching: .any).matching(NSPredicate(
            format: "label IN %@", ["HolySteps no longer moves with iCloud", "Get Started",
                                   "Did a friend send you a Scripture Duel challenge?", "Use your faith choices in HolySteps?"]))
        XCTAssertFalse(interruptions.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Home"].firstMatch.isHittable)
    }
}

final class AccountWaitingUITests: XCTestCase {
    private func launch(_ flags: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset","-AppleLanguages","(en)","-AppleLocale","en_US"] + flags
        app.launch()
        XCTAssertTrue(app.buttons["Sign up"].waitForExistence(timeout: 30))
        return app
    }

    private func enter(_ app: XCUIApplication) {
        let name = app.textFields.firstMatch
        let password = app.secureTextFields.firstMatch
        name.tap()
        name.typeText("offlineprobe")
        password.tap()
        password.typeText("NeverSentExample")
        let button = app.buttons["Sign in"]
        if !button.isHittable { app.swipeUp() }
        button.tap()
    }

    func testStalledAgeOnSignIn() {
        let app = launch(["-uiTestDelayedAge"])
        enter(app)
        XCTAssertTrue(app.staticTexts["Welcome to HolySteps"].waitForExistence(timeout: 15))
        for id in ["under13", "13-17", "18+"] {
            XCTAssertTrue(app.buttons["age-group-" + id].exists)
        }
        XCTAssertFalse(app.buttons["Month"].exists)
        XCTAssertFalse(app.buttons["Year"].exists)
        XCTAssertFalse(app.buttons["Continue"].isEnabled)
    }

    func testStalledAgeOnSignUp() {
        let app = launch(["-uiTestDelayedAge"])
        app.buttons["Sign up"].tap()
        XCTAssertTrue(app.buttons["Create account"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Welcome to HolySteps"].exists)
        XCTAssertEqual(app.secureTextFields.count, 2)
    }

    func testCreateAccountValidation() {
        let app = launch(["-uiTestAcceptLegal"])
        app.buttons["Sign up"].tap()
        let create = app.buttons["Create account"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        if !create.isHittable { app.swipeUp() }
        create.tap()
        XCTAssertTrue(app.staticTexts["Choose a username."].waitForExistence(timeout: 5))
    }

    func testStalledLoginReturnsForm() {
        let app = launch(["-uiTestAcceptLegal","-uiTestDelayedLogin"])
        enter(app)
        XCTAssertTrue(app.buttons["Cancel sign-in"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.secureTextFields.firstMatch.exists)
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 28))
        XCTAssertTrue(app.buttons["Sign in"].isEnabled)
        XCTAssertFalse(app.buttons["Home"].exists)
    }
}
