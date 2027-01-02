import XCTest

final class ShieldLarkScreens: XCTestCase {
    @MainActor
    func testReviewFlow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func element(_ name:String) -> XCUIElement { app.descendants(matching:.any).matching(identifier:name).firstMatch }
        func displayed(_ item:XCUIElement,_ label:String) {
            XCTAssertTrue(item.waitForExistence(timeout:12), "Missing \(label)")
            XCTAssertEqual(app.state,.runningForeground)
        }
        func tap(_ name:String) {
            let item = element(name)
            displayed(item,name)
            if !item.isHittable { app.swipeUp() }
            item.tap()
        }
        func home() {
            tap("tab.Home")
            displayed(element("home.traffic"),"traffic card")
        }
        func capture(_ name:String,_ item:XCUIElement) {
            displayed(item,name)
            let image = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
            image.name = name
            image.lifetime = .keepAlways
            add(image)
        }
        capture("01-home",element("home.traffic"))
        XCTAssertFalse(app.textViews.firstMatch.exists,"Message editor should not launch on Home")
        tap("home.traffic")
        capture("02-traffic",app.buttons["Reset"].firstMatch)
        tap("Reset")
        home()
        tap("quick.Calls & voice")
        displayed(app.staticTexts["Who is calling?"],"caller lookup")
        home()
        tap("quick.Before paying")
        displayed(app.secureTextFields.firstMatch,"payment check")
        home()
        tap("quick.SMS & links")
        let editor = app.textViews.firstMatch
        displayed(editor,"message editor")
        editor.tap()
        editor.typeText("https://consumer.ftc.gov/scams")
        let done = app.buttons["Done"].firstMatch
        if done.waitForExistence(timeout:2) && done.isHittable { done.tap() }
        tap("View findings")
        capture("03-findings",app.staticTexts["Domains in this message"].firstMatch)
        tap("tab.Scan")
        capture("04-scan",element("row.ShieldLark Detective"))
        tap("row.Messages and payments")
        displayed(element("row.Email scanner"),"email entry")
        tap("row.Email scanner")
        displayed(app.textViews.firstMatch,"email input")
        tap("tab.Ask AI")
        capture("05-assistant",app.staticTexts["How can I help?"].firstMatch)
        tap("I clicked a suspicious link")
        displayed(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "Close the page")).firstMatch,"recovery answer")
        tap("tab.Cases")
        capture("06-cases",app.staticTexts["Last 24 hours"].firstMatch)
        displayed(app.staticTexts.matching(NSPredicate(format:"label CONTAINS %@", "Events · 1")).firstMatch,"recorded finding")
        tap("tab.Protect")
        capture("07-protect",element("row.Calls & texts"))
        tap("row.Calls & texts")
        displayed(app.staticTexts["Screen SMS on arrival"],"filter setup")
        home()
        tap("Settings")
        displayed(element("row.Feature setup"),"feature setup")
        tap("row.Feature setup")
        displayed(app.staticTexts["Email"].firstMatch,"email setup")
        home()
        tap("Edit shortcuts")
        displayed(app.buttons["Restore defaults"],"shortcut controls")
        home()
        tap("Emergency SOS")
        displayed(app.staticTexts["Immediate danger?"],"SOS instructions")
        tap("row.Next steps")
        capture("08-next-steps",app.staticTexts["What happened?"].firstMatch)
        home()
    }
}
