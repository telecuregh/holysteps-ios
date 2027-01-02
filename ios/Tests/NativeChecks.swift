import XCTest

/// Synthetic inputs only. Never opens a link, initiates a call or sends a message.
final class NativeChecks: XCTestCase {
    @MainActor private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                               "-homeMeter", "NO", "-shortcuts", "Calls & voice|SMS & links|Before paying"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 12))
        return app
    }

    @MainActor private func item(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: name).firstMatch
    }

    @MainActor private func tap(_ name: String, in app: XCUIApplication) {
        let control = item(name, in: app)
        XCTAssertTrue(control.waitForExistence(timeout: 10), "Missing control: \(name)")
        for _ in 0..<3 where !control.isHittable {
            if control.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(control.isHittable, "Cannot activate: \(name)")
        control.tap()
    }

    @MainActor private func inspect(_ text: String, in app: XCUIApplication) {
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        editor.tap()
        editor.typeText(text)
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1) && done.isHittable { done.tap() }
        tap("View findings", in: app)
    }

    @MainActor func testReceiptChecksDoNotConfirmMoney() {
        let app = launch()
        tap("quick.Before paying", in: app)
        tap("row.Check receipt text", in: app)
        inspect("MoMo: You received GHS 250. Please send it back.", in: app)
        XCTAssertTrue(app.staticTexts["Verify the payment in your own account"].waitForExistence(timeout: 8))
        tap("Clear", in: app)
        XCTAssertFalse(app.buttons["View findings"].exists)
        inspect("Payment received. Thank you for your order.", in: app)
        XCTAssertTrue(item("Payment unconfirmed", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Verify the payment in your own account"].exists)
    }

    @MainActor func testWarningsAndSessionPrivacy() {
        let app = launch()
        tap("quick.SMS & links", in: app)
        inspect("Send me your OTP and keep this secret. SyntheticMarker97", in: app)
        XCTAssertTrue(app.staticTexts["Private information"].waitForExistence(timeout: 8))
        tap("tab.Cases", in: app)
        let label = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Events · 1")).firstMatch
        XCTAssertTrue(label.waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "SyntheticMarker97")).firstMatch.exists)
        app.terminate()
        app.launch()
        tap("tab.Cases", in: app)
        XCTAssertTrue(item("No events this session", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(label.exists)
    }

    @MainActor func testAccountComparisonRequiresFreshConfirmation() {
        let app = launch()
        tap("quick.Before paying", in: app)
        let saved = app.secureTextFields["payment.original"].firstMatch
        let proposed = app.secureTextFields["payment.proposed"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        saved.tap()
        saved.typeText("0001")
        let callback = app.switches["payment.confirm"].firstMatch
        XCTAssertTrue(callback.waitForExistence(timeout: 5))
        XCTAssertFalse(callback.isEnabled)
        proposed.tap()
        proposed.typeText("0002")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: 1) && done.isHittable { done.tap() }
        let changed = app.staticTexts["Account details changed. Pause payment."]
        XCTAssertTrue(changed.waitForExistence(timeout: 5))
        let record = app.buttons["payment.record"].firstMatch
        XCTAssertFalse(record.isEnabled)
        tap("payment.confirm", in: app)
        XCTAssertTrue(record.isEnabled)
        tap("Clear both fields", in: app)
        XCTAssertFalse(changed.exists)
        XCTAssertFalse(record.isEnabled)
        XCTAssertFalse(app.buttons["Clear both fields"].exists)

        // The optional comparison may be skipped, but a callback is always required.
        tap("payment.confirm", in: app)
        XCTAssertTrue(record.isEnabled)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(record.waitForExistence(timeout: 8))
        XCTAssertFalse(record.isEnabled)
    }

    @MainActor func testEmailDisplaysOnlyHostWithoutOpeningLink() {
        let app = launch()
        tap("tab.Scan", in: app)
        tap("row.Messages and payments", in: app)
        tap("row.Email scanner", in: app)
        inspect("Please review http://example.org/private?ref=sample", in: app)
        XCTAssertTrue(app.staticTexts["Unencrypted link"].waitForExistence(timeout: 8))
        let domain = item("findings.host", in: app)
        XCTAssertTrue(domain.waitForExistence(timeout: 5))
        XCTAssertEqual(domain.label, "example.org")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
