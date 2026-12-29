import XCTest
import CoreGraphics
import UIKit

/// The owner's iPhone (TestFlight 124): a man who set HolySteps up on an older build, with a look saved from then, in
/// the evening. Tapping Faith, Fitness, Men or Profile showed a fully dark page there; only Home drew. The smoke tests
/// never caught it: they start as a brand-new install at 9 AM on Home, and they only ask whether a button exists, which
/// the accessibility tree answers even when nothing is drawn.
///
/// Here each tab must draw its page: a known element of that page is on screen and hittable, the tab is selected, and
/// the screen between the clock and the tab bar isn't one flat color (a blank page is only the background gradient).
final class TabsDrawUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    /// An earlier install's state, without "-hs_dayHome": Home runs at the hour given (or the clock), as on a phone.
    private func launchAsOwner(_ extra: [String], gender: String = "male") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestReset", "-hs_lang", "en", "-AppleLanguages", "(en)",
                               // Set up on an older build: onboarded, a name, a man (so the fourth tab is Men).
                               "-onboarded", "YES", "-name", "Daniel", "-gender", gender,
                               // An earlier user is due the one-time "no longer moves with iCloud" sheet over the tabs.
                               "-deviceBackupNotice.v1", "due",
                               "-sermonAskedNotify", "YES", "-recoveryEmailAsked", "YES"]
            + extra + ["-uiTestAcceptLegal"]
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
        }
    }

    /// The system's notification question can cover the screen on a fresh install: answer it if it's there.
    private func answerSystemAlert() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Don\u{2019}t Allow", "Don't Allow", "Allow"] {
            let b = springboard.buttons[label]
            if b.waitForExistence(timeout: 1) { b.tap(); return }
        }
    }

    /// Closes the one-time device backup notice an earlier user sees shortly after launch.
    private func closeBackupNotice(_ app: XCUIApplication) {
        let title = app.staticTexts["HolySteps no longer moves with iCloud"]
        guard title.waitForExistence(timeout: 6) else { print("TABS: backup notice not shown"); return }
        shot(app, "TD-backup-notice")
        let close = app.navigationBars.buttons["Close"]
        if close.waitForExistence(timeout: 3) { close.tap() } else { app.buttons["Close"].firstMatch.tap() }
        XCTAssertTrue(waitGone(title, 5), "The backup notice should close")
    }

    /// The tab bar's button (the visible one, if a page has a button of the same name).
    private func tabButton(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", label))
        _ = all.firstMatch.waitForExistence(timeout: 10)
        return all.allElementsBoundByIndex.last(where: { $0.isHittable }) ?? all.firstMatch
    }

    private func waitHittable(_ e: XCUIElement, _ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat { if e.exists && e.isHittable { return true }; usleep(250_000) } while Date() < end
        return false
    }

    private func waitGone(_ e: XCUIElement, _ seconds: Double) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat { if !e.exists { return true }; usleep(250_000) } while Date() < end
        return false
    }

    /// How much the screen varies between the clock and the tab bar: the spread (standard deviation) of brightness on a
    /// small copy of the screenshot. Every drawn tab measured 0.07 to 0.25 on CI's pictures in all four looks; a page that
    /// draws nothing is the background gradient alone, under 0.01.
    private func pageContrast(_ app: XCUIApplication) -> Double {
        guard let cg = app.screenshot().image.cgImage else { return 0 }
        let w = 60, h = 130
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = px.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return 0 }
        // Rows in memory run top to bottom: from just under the clock to well above the tab bar.
        var lum: [Double] = []
        for y in Int(Double(h) * 0.12)..<Int(Double(h) * 0.78) {
            for x in 0..<w {
                let i = (y * w + x) * 4
                lum.append((0.2126 * Double(px[i]) + 0.7152 * Double(px[i + 1]) + 0.0722 * Double(px[i + 2])) / 255)
            }
        }
        guard !lum.isEmpty else { return 0 }
        let mean = lum.reduce(0, +) / Double(lum.count)
        return (lum.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(lum.count)).squareRoot()
    }

    /// Taps each tab and checks it drew: (tab label, the page's element, what it is).
    private func walkTabs(_ app: XCUIApplication, _ prefix: String, home: @escaping (XCUIApplication) -> XCUIElement) {
        let night = prefix == "TD-night"
        let steps: [(String, (XCUIApplication) -> XCUIElement, String)] = [
            ("Faith", { $0.staticTexts[night ? "Faith" : "Daily Devotion"] }, "the Faith header"),
            ("Fitness", { app in
                if night {
                    XCTAssertTrue(app.staticTexts["Fitness"].firstMatch.waitForExistence(timeout: 8))
                    return app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "My training")).firstMatch
                }
                return app.staticTexts["Move with Purpose"]
            }, "the Fitness heading or training action"),
            ("Men", { $0.staticTexts[night ? "Men’s Wellness" : "your rhythm & strength"] }, "the Men header"),
            ("Profile", { $0.buttons["Plan & account"] }, "Profile's first section tab"),
            // Back again: a tab shown before must draw a second time, and Home after the others.
            ("Faith", { $0.staticTexts[night ? "Faith" : "Daily Devotion"] }, "the Faith header (second visit)"),
            ("Home", home, "Home"),
        ]
        for (n, (label, element, what)) in steps.enumerated() {
            let b = tabButton(app, label)
            guard b.waitForExistence(timeout: 10) else { XCTFail("No \(label) tab"); continue }
            b.tap()
            let e = element(app)
            let found = e.waitForExistence(timeout: 8)
            let hittable = found && waitHittable(e, 5)
            // A page can take a moment to draw its picture: measure up to three times.
            var contrast = pageContrast(app)
            for _ in 0..<2 where contrast <= 0.04 { sleep(1); contrast = pageContrast(app) }
            shot(app, "\(prefix)-\(n)-\(label.lowercased())")
            print("TABS \(prefix) \(label): found=\(found) hittable=\(hittable) selected=\(b.isSelected) contrast=\(String(format: "%.3f", contrast))")
            if !hittable { print("UI TREE:\n" + app.debugDescription) }
            XCTAssertTrue(found, "\(label): \(what) should be there")
            XCTAssertTrue(hittable, "\(label): \(what) should be on screen and hittable")
            XCTAssertTrue(tabButton(app, label).isSelected, "\(label) should be the selected tab")
            XCTAssertGreaterThan(contrast, 0.04, "\(label) drew nothing but the background (contrast \(contrast))")
        }
    }

    /// 6 PM, a retired look ("pearl", which opens as Canvas Light), an earlier user's backup notice closed first.
    func testOwnerEveningEveryTabDraws() {
        let app = launchAsOwner(["-hs_hour", "18", "-themeMode", "pearl"])
        XCTAssertTrue(tabButton(app, "Home").waitForExistence(timeout: 30))
        answerSystemAlert()
        closeBackupNotice(app)
        answerSystemAlert()
        // Every page keeps its own Search button in the tree (all five pages stay alive), and the first match was the
        // Faith page's, hidden behind Home: never hittable. Home's own QR button is on Home only.
        walkTabs(app, "TD-evening") { $0.buttons["Scan a QR code"] }
    }

    /// 10 PM: Home shows its night screen (outside its navigation), and every other tab must still draw.
    func testOwnerNightEveryTabDraws() {
        let app = launchAsOwner(["-hs_hour", "22", "-themeMode", "dark"])
        XCTAssertTrue(tabButton(app, "Home").waitForExistence(timeout: 30))
        answerSystemAlert()
        closeBackupNotice(app)
        answerSystemAlert()
        walkTabs(app, "TD-night") { $0.staticTexts["Good night, Daniel"] }
    }

    func testProfileSwitchRelaunch() {
        let app = launchAsOwner(["-uiTestProfileSwitch"])
        XCTAssertTrue(app.staticTexts["You’re signed out"].waitForExistence(timeout: 35))
        app.terminate()
        app.launchArguments = ["-hs_lang", "en", "-AppleLanguages", "(en)"]
        app.launch()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 35))
        XCTAssertFalse(app.staticTexts["Your profile is locked"].exists)
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Daniel")).firstMatch.exists)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testTabletNavigation() throws {
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .portrait
        let app = launchAsOwner(["-hs_dayHome", "YES"], gender: "female")
        try XCTSkipIf(app.windows.firstMatch.frame.width < 600)
        answerSystemAlert()
        closeBackupNotice(app)
        answerSystemAlert()
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            device.orientation = orientation
            let landscape = orientation == .landscapeLeft
            let window = app.windows.firstMatch
            let rotated = NSPredicate { object, _ in
                guard let frame = (object as? XCUIElement)?.frame else { return false }
                return landscape ? frame.width > frame.height : frame.height > frame.width
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: rotated, object: window)], timeout: 10), .completed)
            let prefix = landscape ? "landscape" : "portrait"
            for index in [1, 2, 3, 4, 0] {
                let button = app.buttons["bottom-\(index)"].firstMatch
                guard waitHittable(button, 25) else { shot(app, "blocked-\(prefix)-\(index)"); XCTFail("Blocked tab \(prefix)-\(index)"); return }
                XCTAssertTrue(window.frame.contains(CGPoint(x: button.frame.midX, y: button.frame.midY)),
                              "Offscreen tab \(prefix)-\(index), frame \(button.frame), window \(window.frame)")
                button.tap()
                XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 20))
                shot(app, "\(prefix)-\(index)")
            }
        }
    }

    /// Current home actions vary by plan and time. Test the five destinations by stable identifier
    /// and verify that switching a sub-tab changes its selected trait.
    func testCurrentScreensAndTraining() {
        let app = launchAsOwner(["-hs_dayHome","YES","-hs_hour","10","-themeMode","dark",
                                 "-usernameAccountExisting","YES"])
        continueAfterFailure = false
        XCTAssertTrue(app.buttons["bottom-0"].firstMatch.waitForExistence(timeout: 35))
        answerSystemAlert()
        func select(_ id: String) {
            let q = id.hasPrefix("bottom-") ? app.buttons.matching(identifier: id)
                : app.buttons.matching(NSPredicate(format:"label == %@", id))
            _ = q.firstMatch.waitForExistence(timeout: 9)
            var buttons = q.allElementsBoundByIndex
            if !buttons.contains(where:{ $0.isHittable }) {
                print("HSUI \(id) before scroll: \(buttons.map { $0.frame }) window: \(app.windows.firstMatch.frame)")
                if !id.hasPrefix("bottom-"), let frame = buttons.first?.frame {
                    if frame.minY < 60 { app.swipeDown() }
                    else if frame.maxY > app.windows.firstMatch.frame.height - 90 { app.swipeUp() }
                }
                buttons = q.allElementsBoundByIndex
            }
            guard let b = buttons.first(where: { $0.isHittable }) else {
                let labels = app.buttons.allElementsBoundByIndex.prefix(12).map { String($0.label.prefix(27)) }
                XCTFail("\(id) unreachable. Frames \(buttons.map { $0.frame }) Visible controls \(labels)")
                return
            }
            b.tap()
            XCTAssertTrue(b.wait(for: \.isSelected, toEqual: true, timeout: 14), "Did not switch: \(id)")
            XCTAssertEqual(app.state, .runningForeground)
        }
        select("bottom-2")
        select("Progress")
        select("Train")
        select("Today")
        select("bottom-1")
        select("Bible")
        select("Pray & Listen")
        select("Together")
        select("Today")
        select("bottom-3")
        select("Insights")
        select("Today")
        select("bottom-4")
        XCTAssertTrue(waitHittable(app.buttons["Plan & account"].firstMatch, 15))
        select("bottom-0")
        XCTAssertTrue(waitHittable(app.buttons["Scan a QR code"].firstMatch, 15))
    }

    func testTrainingSheetOpens() {
        let app = launchAsOwner(["-hs_dayHome","YES","-hs_hour","10","-themeMode","dark","-usernameAccountExisting","YES"])
        continueAfterFailure = false
        let fitness = app.buttons["bottom-2"].firstMatch
        XCTAssertTrue(fitness.waitForExistence(timeout: 35))
        answerSystemAlert()
        fitness.tap()
        let trainer = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "My training")).firstMatch
        XCTAssertTrue(waitHittable(trainer, 15))
        trainer.tap()
        XCTAssertTrue(app.navigationBars["My training"].waitForExistence(timeout: 18))
        // The navigation bar is native. It can appear before WebKit has drawn the bundled studio.
        let opened = Date()
        let panel = app.webViews.firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 20))
        let recovery = panel.buttons["Recovery"].firstMatch
        XCTAssertTrue(recovery.waitForExistence(timeout: 35), "The training interface did not present Recovery")
        if !recovery.isHittable { panel.swipeUp() }
        XCTAssertTrue(waitHittable(recovery, 10))
        let contrast = pageContrast(app)
        print("HSUI Training content ready in \(Date().timeIntervalSince(opened)) seconds, contrast \(contrast)")
        XCTAssertGreaterThan(contrast, 0.04)
        recovery.tap()
        let heading = panel.descendants(matching: .any).matching(NSPredicate(format:"label CONTAINS %@", "How ready do you feel")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 18))
        XCTAssertTrue(panel.buttons["Save for today"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertGreaterThan(pageContrast(app), 0.04)
    }
}
