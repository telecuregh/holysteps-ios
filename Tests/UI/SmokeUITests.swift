import XCTest

/// Runs the app on the simulator, walks through the main screens in English and Spanish, and saves screenshots so
/// each build can be checked by eye against Android (CI uploads them).
final class SmokeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        print("QA screen reached " + name)
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            do {
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try s.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name).png"))
            } catch {
                XCTFail("Could not export screenshot \(name)")
            }
        }
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        var defaults = ["-uiTestReset", "-sermonAskedNotify", "YES", "-recoveryEmailAsked", "YES"]
        if !args.contains("-hs_nightHome") { defaults += ["-hs_dayHome", "YES"] }
        if !args.contains("-onboarded") { defaults += ["-onboarded", "YES"] }
        if !args.contains("-themeMode") { defaults += ["-themeMode", "canvasDark"] }
        app.launchArguments = args + defaults + ["-uiTestAcceptLegal"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 40))
        return app
    }

    // All five pages stay mounted. Re-query after transitions and scrolling, never tap a hidden first match.
    @discardableResult
    private func visible(_ app: XCUIApplication, _ query: XCUIElementQuery, _ name: String,
                         timeout: TimeInterval = 10, scroll: Bool = false,
                         file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        // On a busy simulator even a single hierarchy snapshot can take several seconds.
        // A missing lazy row must be sought in both directions, including after expansion.
        let end = Date().addingTimeInterval(scroll ? max(timeout, 310) : max(timeout, 55))
        var attempts = 0
        var positions: [String] = []
        repeat {
            // Most controls are unique. Avoid resolving every mounted page for every lookup.
            let first = query.firstMatch
            let exists = first.waitForExistence(timeout: attempts == 0 ? 2 : 0.5)
            if exists && first.isHittable { return first }
            let frame = exists ? first.frame : .zero
            if exists && app.frame.intersects(frame) {
                // Duplicated labels can have an inaccessible copy in another tab.
                if let hit = query.allElementsBoundByIndex.first(where: { $0.isHittable }) { return hit }
            }
            if scroll && attempts < 12 {
                let height = app.frame.height
                let up = frame.isEmpty ? attempts < 6 : frame.midY > height * 0.45
                positions.append(String(describing: frame))
                let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: up ? 0.80 : 0.23))
                let destination = app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: up ? 0.23 : 0.80))
                origin.press(forDuration: 0.08, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.15)
                attempts += 1
            }
            usleep(250_000)
        } while Date() < end
        shot(app, "missing-" + name)
        XCTFail("No hittable \(name) · \(attempts) drags · \(positions.suffix(3))", file: file, line: line)
        // XCTest stops at the failure above (continueAfterFailure is false).
        return query.firstMatch
    }

    @discardableResult
    private func control(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        visible(app, app.buttons.matching(NSPredicate(format: "label == %@", label)), label, scroll: true)
    }

    @discardableResult
    private func button(_ app: XCUIApplication, containing label: String) -> XCUIElement {
        visible(app, app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)), label, scroll: true)
    }

    @discardableResult
    private func heading(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        visible(app, app.staticTexts.matching(NSPredicate(format: "label == %@", label)), label, scroll: true)
    }

    private func selected(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isSelected, toEqual: true, timeout: 10))
        XCTAssertTrue(element.isHittable)
    }

    private func bottom(_ app: XCUIApplication, _ index: Int, _ label: String, tap: Bool = true) {
        let query = app.buttons.matching(identifier: "bottom-\(index)")
        let item = visible(app, query, label, timeout: 30)
        XCTAssertEqual(item.label, label)
        if tap { item.tap() }
        selected(visible(app, query, label))
        XCTAssertEqual(app.state, .runningForeground)
    }

    private func section(_ app: XCUIApplication, _ label: String) {
        control(app, label).tap()
        selected(control(app, label))
    }

    private func home(_ app: XCUIApplication) {
        bottom(app, 0, "Home", tap: false)
        control(app, "Scan a QR code")
    }

    private func faith(_ app: XCUIApplication, dark: Bool = false) {
        bottom(app, 1, "Faith")
        heading(app, dark ? "Faith" : "Daily Devotion")
        selected(control(app, "Today"))
    }

    private func profile(_ app: XCUIApplication) {
        bottom(app, 4, "Profile")
        selected(control(app, "Plan & account"))
    }

    private func back(_ app: XCUIApplication) {
        let back = NSPredicate(format: "identifier == 'Back' OR label == 'Back' OR label == 'Search'")
        visible(app, app.navigationBars.buttons.matching(back), "navigation Back").tap()
    }

    private func close(_ app: XCUIApplication) {
        let b = visible(app, app.navigationBars.buttons.matching(identifier: "Close"), "Close")
        b.tap()
        XCTAssertTrue(b.wait(for: \.exists, toEqual: false, timeout: 8))
    }

    private func closeSearch(_ app: XCUIApplication) {
        XCTAssertTrue(app.textFields.matching(identifier: "feature-query").firstMatch.waitForExistence(timeout: 10))
        let closeSearch = visible(app, app.buttons.matching(identifier: "close-feature-search"), "Close search")
        XCTAssertEqual(closeSearch.label, "Close")
        closeSearch.tap()
        XCTAssertTrue(closeSearch.waitForNonExistence(timeout: 25), "The search sheet must close on one tap")
        home(app)
        XCTAssertFalse(app.textFields.matching(identifier: "feature-query").firstMatch.exists && app.textFields.matching(identifier: "feature-query").firstMatch.isHittable)
    }

    private func enter(_ app: XCUIApplication, _ field: XCUIElement, _ value: String) {
        let placeholder = field.value as? String
        for attempt in 0...1 {
            field.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
            if field.value as? String == value { return }
            // Retry only if no keys arrived. Never append to a partial entry.
            guard field.value as? String == placeholder else { break }
            field.typeText(value)
            let end = Date().addingTimeInterval(15)
            repeat {
                if field.value as? String == value { return }
                usleep(350_000)
            } while Date() < end
            if attempt == 0 { shot(app, "input-retry") }
        }
        XCTAssertEqual(field.value as? String, value)
    }

    private func search(_ app: XCUIApplication, _ term: String) -> XCUIElement {
        control(app, "Search").tap()
        // visible already waits for an existing, hittable field. Avoid a second full snapshot.
        let field = visible(app, app.textFields.matching(identifier: "feature-query"), "feature search")
        enter(app, field, term)
        return field
    }

    private func openResult(_ app: XCUIApplication, _ title: String) {
        XCTAssertTrue(app.textFields.matching(identifier: "feature-query").firstMatch.isHittable)
        // Search rows are NavigationLinks in a SwiftUI List. Exclude Home cards behind the sheet.
        let rows = app.collectionViews.firstMatch.exists ? app.collectionViews.buttons : app.tables.buttons
        visible(app, rows.matching(NSPredicate(format: "label ENDSWITH %@", title)), title).tap()
    }

    /// Account entry now precedes setup. The current app uses the device language on first launch.
    func testFitnessOnlySetup() {
        let app = launch(["-onboarded", "NO", "-AppleLanguages", "(en)"])
        control(app, "Continue without an account").tap()
        control(app, "Get Started").tap()
        button(app, containing: "Fitness & steps").tap()
        control(app, "Continue").tap()
        button(app, containing: "a Woman").tap()
        control(app, "Continue").tap()
        control(app, "Skip").tap()
        button(app, containing: "Lightly active")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'I have periods'")).firstMatch.exists)
        shot(app, "fitness-after-name")
    }

    func testOnboarding() {
        let app = launch(["-onboarded", "NO", "-AppleLanguages", "(en)"])
        XCTAssertTrue(app.buttons["Sign up"].waitForExistence(timeout: 30))
        let guest = control(app, "Continue without an account")
        shot(app, "onb-00-entry")
        guest.tap()
        XCTAssertTrue(app.buttons["Get Started"].waitForExistence(timeout: 10))
        shot(app, "onb-01-welcome")
        control(app, "Get Started").tap()

        func advance() { control(app, "Continue").tap() }
        func choose(_ option: String) {
            button(app, containing: option).tap()
            advance()
        }
        // The first interest determines the landing tab. This case expects Faith
        // and also checks the cycle questions for users who explicitly want both.
        button(app, containing: "Faith & prayer").tap()
        choose("Cycle & women's wellness")
        choose("a Woman")
        let name = visible(app, app.textFields, "setup name")
        name.tap()
        name.typeText("Test\n")
        advance()
        button(app, containing: "I have periods").tap()
        shot(app, "onb-02-season")
        advance()
        choose("Today")
        heading(app, "How regular is it?")
        advance()
        for option in ["Track my period", "Growing", "Scripture-first", "Lightly active"] { choose(option) }
        let workouts = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "workouts?"))
        XCTAssertTrue(workouts.firstMatch.waitForExistence(timeout: 5))
        visible(app, workouts, "Faith in your workouts")
        shot(app, "onb-02b-fitness-faith")
        choose("Prayer walks, scripture cues")
        choose("prayer life")
        choose("No reminders")
        // The library adds motivation. The adult attribution screen always appears but needs no answer.
        let motivation = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Daily motivation on"))
        if motivation.firstMatch.waitForExistence(timeout: 3) { advance() }
        heading(app, "How did you hear about HolySteps?")
        advance()
        let notNow = visible(app, app.buttons.matching(identifier: "backup-not-now"), "backup deferral", scroll: true)
        XCTAssertTrue(notNow.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["recoveryEmailField"].exists)
        shot(app, "onb-03-backup")
        notNow.tap()
        let ready = app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@", "your plan", "is ready"))
        XCTAssertTrue(ready.firstMatch.waitForExistence(timeout: 5))
        visible(app, ready, "ready plan")
        shot(app, "onb-04-ready")
        button(app, containing: "Start My Journey").tap()
        heading(app, "Choose your plan")
        let free = control(app, "Continue for free")
        XCTAssertTrue(free.isEnabled)
        shot(app, "onb-05-free-choice")
        free.tap()
        bottom(app, 1, "Faith", tap: false)
        heading(app, "Daily Devotion")
    }

    // The unconfigured Debug app exposes these trackers. A free configured build shows a named lock.
    // A lock screenshot must never be reported as a successfully saved log.
    private func trackerLocked(_ app: XCUIApplication, _ title: String, _ name: String) -> Bool {
        guard app.staticTexts[title].firstMatch.waitForExistence(timeout: 3) else { return false }
        heading(app, title)
        control(app, "See plans")
        shot(app, name + "-locked")
        return true
    }

    func testNewScreens() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        faith(app)
        section(app, "Pray & Listen")
        button(app, containing: "Your prayer garden").tap()
        heading(app, "Fresh soil, ready for your first prayer")
        shot(app, "60-garden-empty")
        let add = visible(app, app.buttons.matching(identifier: "garden-add-prayer"), "Plant a prayer", scroll: true)
        XCTAssertEqual(add.label, "Plant a prayer")
        add.tap()
        // Wait for automatic focus before querying the editor as the sheet animates in.
        // Only resolve a descendant if the system hasn't already focused the text field.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 15) {
            let field = visible(app, app.descendants(matching: .any).matching(identifier: "garden-prayer"), "prayer editor")
            field.tap()
        }
        app.typeText("Test prayer")
        XCTAssertTrue(app.buttons["Plant"].firstMatch.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        control(app, "Plant").tap()
        let planted = "A new seed is planted in your garden."
        XCTAssertTrue(app.staticTexts[planted].waitForExistence(timeout: 5))
        heading(app, planted)
        shot(app, "61-garden-planted")
        back(app)
    }

    func testCalmAndBreathing() {
        let app = launch(["-hs_lang", "en"])
        home(app)
        faith(app)
        section(app, "Pray & Listen")
        for (tool, title, name) in [("Calm Check", "How calm are you?", "62-calm-check"),
                                    ("Breathing Pace", "How fast are you breathing?", "63-breath-pace")] {
            // Use the real navigation link, not a same-named card. XCTest scrolls it into view.
            let link = app.buttons.matching(identifier: "tool-" + tool)
            // A unique link with a real off-screen frame is already in the scroll view.
            // XCTest brings it into view on tap. A missing or blocked link must still fail.
            let target = link.firstMatch
            if target.waitForExistence(timeout: 10) && !target.frame.isEmpty {
                target.tap()
            } else {
                visible(app, link, tool, scroll: true).tap()
            }
            heading(app, title)
            shot(app, name)
            back(app)
        }
    }

    func testEditHomeLivesInSettingsAndPersistsChoices() {
        let app = launch(["-hs_lang", "en", "-gender", "male"])
        home(app)
        XCTAssertFalse(app.buttons.matching(identifier: "edit-home").allElementsBoundByIndex.contains { $0.isHittable })
        profile(app)
        section(app, "Settings")
        let edit = app.buttons.matching(identifier: "edit-home")
        let save = app.buttons.matching(identifier: "edit-home-save")
        let restore = app.buttons.matching(identifier: "edit-home-restore")
        let any = app.descendants(matching: .any)
        func openEditor() {
            let entry = visible(app, edit, "Edit Home", scroll: true)
            entry.tap()
            if !save.firstMatch.waitForExistence(timeout: 10) && entry.isHittable {
                // A tap can stop the settings list's deceleration.
                entry.tap()
            }
            let back = app.buttons.matching(identifier: "edit-home-back").firstMatch
            print("QA editor back " + String(back.exists) + " save " + String(save.firstMatch.exists))
            XCTAssertEqual(visible(app, save, "Save changes").label, "Save changes")
            shot(app, "settings-edit-home")
        }
        func option(_ id: String, _ title: String, _ expected: String) -> XCUIElement {
            // SwiftUI can place a Toggle's identifier on its enclosing element
            // while reporting the state or hit target on its native switch.
            let candidates = any.matching(NSPredicate(format:"identifier == %@ OR label == %@", id, title))
            var last: [String] = []
            for drag in 0...4 {
                var frame = CGRect.zero
                let controls = candidates.allElementsBoundByIndex
                for element in controls {
                    let targets = [element] + element.descendants(matching: .switch).allElementsBoundByIndex
                    for target in targets where target.elementType == .switch || target.identifier == id {
                        frame = target.frame
                        let raw = (target.value as? String) ?? (target.value as? NSNumber)?.stringValue
                        let value = ["On":"1", "Off":"0"][raw ?? ""] ?? raw
                        let tapTarget = target.isHittable ? target : element
                        last.append(String(target.elementType.rawValue) + "/" + (value ?? "nil") + "/" + String(tapTarget.isHittable))
                        if let value, ["0","1"].contains(value), tapTarget.isHittable {
                            XCTAssertEqual(value, expected, title)
                            return tapTarget
                        }
                    }
                }
                if drag==0 {
                    print("QA editor " + id + " candidates " + String(controls.count) + " switches " + String(app.switches.count) + " values " + last.joined(separator: ","))
                }
                if drag<4 {
                    let up = frame.isEmpty ? drag<2 : frame.midY > app.frame.midY
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: up ? 0.7 : 0.3))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.46, dy: up ? 0.3 : 0.7))
                    start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.15)
                }
            }
            XCTFail("Missing editor switch " + id + " " + last.suffix(4).joined(separator: ","))
            return candidates.firstMatch
        }
        let vision = "home-section-vision"
        let fitness = "home-metric-fitness"
        openEditor()
        XCTAssertFalse(any.matching(identifier: "home-metric-cycle").firstMatch.exists)
        option(vision, "Vision Board", "1").tap()
        _ = option(vision, "Vision Board", "0")
        option(fitness, "Fitness", "1").tap()
        _ = option(fitness, "Fitness", "0")
        visible(app, save, "Save changes").tap()
        openEditor()
        _ = option(vision, "Vision Board", "0")
        _ = option(fitness, "Fitness", "0")
        visible(app, restore, "Restore defaults", scroll: true).tap()
        _ = option(vision, "Vision Board", "1")
        _ = option(fitness, "Fitness", "1")
        visible(app, save, "Save changes").tap()
    }

    func testWellnessPreferences() {
        let app = launch(["-hs_lang", "en", "-gender", "male", "-contentMode", "WELLNESS"])
        home(app)
        profile(app)
        let family = app.buttons.matching(NSPredicate(format: "label CONTAINS 'My Faith Family'")).count
        section(app, "Settings")
        let off = app.switches.matching(NSPredicate(format: "label CONTAINS 'Faith content'"))
        let toggle = visible(app, off, "Faith content", scroll: true)
        XCTAssertEqual(toggle.value as? String, "0", "Expected Wellness mode")
        button(app, containing: "Narrator")
        shot(app, "wellness-settings")
        let labels = app.buttons.allElementsBoundByIndex.map { $0.label }
        let unexpected = ["Bible language", "Faith Walk", "Faith Tradition", "Weekly sermon"].filter { name in
            labels.contains { $0.contains(name) }
        }
        XCTAssertTrue(unexpected.isEmpty && family == 0, "Wellness settings showed \(unexpected), family rows \(family)")
    }

    func testBodyEnergy() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        _ = search(app, "Body & energy")
        openResult(app, "Body & energy")
        if trackerLocked(app, "Body & energy", "64-body-energy") {
            // The locked screen uses hsBackButton and hides the navigation bar.
            control(app, "Back").tap()
        } else {
            heading(app, "How your body is today")
            shot(app, "64-body-energy")
            button(app, containing: "Arthritis").tap()
            // The first selection immediately replaces the picker with today's tracker.
            control(app, "Change conditions").tap()
            selected(button(app, containing: "Arthritis"))
            control(app, "Save").tap()
            heading(app, "Anything else today?")
            shot(app, "65-body-energy-log")
            back(app)
        }
        closeSearch(app)
    }

    func testNewParents() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        _ = search(app, "New parents")
        openResult(app, "New parents")
        heading(app, "After the baby arrives")
        selected(control(app, "Check in"))
        shot(app, "69-new-parents")
        section(app, "Learn")
        shot(app, "70-new-parents-learn")
        section(app, "Support")
        button(app, containing: "Baby log").tap()
        if trackerLocked(app, "Baby tracker", "71-baby-log") {
            // PlanLock hides the navigation bar and supplies an accessible custom Back button.
            control(app, "Back").tap()
        } else {
            control(app, "Add your baby").tap()
            let name = visible(app, app.textFields, "baby name")
            name.tap()
            name.typeText("Test")
            control(app, "Save").tap()
            button(app, containing: "Diaper").tap()
            control(app, "Save").tap()
            visible(app, app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Diapers 1 wet'")),
                    "saved diaper", scroll: true)
            shot(app, "71-baby-log")
            back(app)
        }
        // The detail view can pop back to a scrolled parent. Reveal the tab row first.
        if !app.buttons["Support"].firstMatch.exists || !app.buttons["Support"].firstMatch.isHittable { app.swipeDown() }
        selected(control(app, "Support"))
        button(app, containing: "Temperature").tap()
        heading(app, "Fever check")
        button(app, containing: "Log a temperature").tap()
        let temperature = visible(app, app.textFields, "temperature")
        enter(app, temperature, "101.2")
        let save = control(app, "Save")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(temperature.waitForNonExistence(timeout: 25), "Temperature form stayed open")
        let saved = app.staticTexts["101.2°F"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 20), "Saved temperature missing. Empty state: \(app.staticTexts["Check for a fever"].exists)")
        heading(app, "101.2°F")
        heading(app, "Fever")
        shot(app, "72-temperature")
        back(app)
        // The detail view can pop back to a scrolled parent. Reveal the tab row first.
        if !app.buttons["Support"].firstMatch.exists || !app.buttons["Support"].firstMatch.isHittable { app.swipeDown() }
        selected(control(app, "Support"))
        back(app)
        closeSearch(app)
    }

    func testHeadache() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        bottom(app, 3, "Cycle")
        section(app, "More")
        button(app, containing: "Headaches").tap()
        button(app, containing: "Log a headache today").tap()
        control(app, "Pain 4 of 10").tap()
        control(app, "Save").tap()
        button(app, containing: "Edit today's headache (4/10)")
        shot(app, "73-headache")
        back(app)
    }

    func testPlansFromProfile() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        profile(app)
        button(app, containing: "Your plan").tap()
        XCTAssertTrue(app.navigationBars["Plan and account"].waitForExistence(timeout: 10))
        let plans = control(app, "See plans")
        shot(app, "66-account")
        plans.tap()
        heading(app, "Choose what you need")
        control(app, "Close")
        shot(app, "67-plans")
        control(app, "More options").tap()
        heading(app, "HolySteps Complete")
        shot(app, "68-plans-more")
        close(app)
        control(app, "See plans")
    }

    private func john(_ app: XCUIApplication) -> XCUIElement {
        let verse = visible(app, app.buttons.matching(identifier: "verse-1"), "John 1:1", timeout: 90)
        XCTAssertTrue(verse.waitForExistence(timeout: 5), "KJV should open John 1")
        XCTAssertTrue(verse.label.contains("In the beginning was the Word"))
        selected(control(app, "KJV"))
        return verse
    }

    func testZEnglishBible() {
        let app = launch(["-hs_lang", "en", "-bibleTranslation", "KJV", "-bibleLastBook", "John", "-bibleLastCh", "1"])
        home(app)
        shot(app, "01-home")
        faith(app)
        shot(app, "02-faith")
        section(app, "Bible")
        let read = button(app, containing: "Read the Bible")
        shot(app, "02c-faith-bible-tab")
        read.tap()
        let verse = john(app)
        shot(app, "03-reader-john1")
        verse.tap()
        XCTAssertTrue(app.buttons["Gold highlight"].waitForExistence(timeout: 5))
        control(app, "Gold highlight").tap()
        selected(control(app, "Gold highlight"))
        shot(app, "04-verse-actions")
        let refs = app.buttons.matching(NSPredicate(format: "label CONTAINS 'References'"))
        if !refs.firstMatch.exists || !refs.firstMatch.isHittable { button(app, containing: "Listen from here").swipeLeft() }
        visible(app, refs, "References").tap()
        XCTAssertTrue(app.navigationBars["References for John 1:1"].waitForExistence(timeout: 10))
        shot(app, "05-cross-references")
        close(app)
        control(app, "Search the Bible").tap()
        let field = visible(app, app.textFields, "Bible search")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("love one another")
        visible(app, app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'love one another'")), "verse result")
        shot(app, "06-search")
        close(app)
        control(app, "Places on this chapter's map").tap()
        XCTAssertTrue(app.navigationBars["John 1"].waitForExistence(timeout: 10))
        shot(app, "08-map")
        close(app)
        control(app, "Listen to this chapter").tap()
        control(app, "Stop listening")
        control(app, "Pause")
        shot(app, "09-listening")
    }

    func testTodayGracePrayer() {
        let app = launch(["-hs_lang", "en"])
        home(app)
        bottom(app, 1, "Faith")
        control(app, "Today").tap()
        let link = app.buttons["today.grace"]
        XCTAssertTrue(link.waitForExistence(timeout: 15))
        link.tap()
        let play = app.buttons["grace.play"]
        XCTAssertTrue(play.waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["My Grace Is Enough"].exists)
        XCTAssertFalse(app.staticTexts["Guided Prayer"].exists)
        XCTAssertEqual(play.label, "Play")
        shot(app, "today-grace-ready")
        play.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "grace.play", "Pause")).firstMatch.waitForExistence(timeout: 6))
    }

    func testFaithTabs() {
        let app = launch(["-hs_lang", "en"])
        home(app)
        faith(app)
        let sermon = app.staticTexts.matching(NSPredicate(format: "label == %@ OR label == %@",
                                                          "New sermon today", "This week's sermon"))
        XCTAssertTrue(sermon.firstMatch.waitForExistence(timeout: 10), "Faith Today should show this week's sermon")
        visible(app, sermon, "weekly sermon", scroll: true)
        shot(app, "20b-faith-today-scrolled")
        section(app, "Bible")
        let devotional = button(app, containing: "Devotional Plans")
        let planRequired = devotional.label.contains("Faith plan")
        devotional.tap()
        if planRequired {
            heading(app, "Continue your guided devotional")
            heading(app, "Devotional plans are part of the Faith plan.")
            shot(app, "19-devotional-plans")
            close(app)
        } else {
            button(app, containing: "Other devotionals")
            shot(app, "19-devotional")
            back(app)
        }
        section(app, "Pray & Listen")
        button(app, containing: "Your prayer garden")
        shot(app, "25-faith-listen")
        visible(app, app.buttons.matching(identifier: "tool-Gospel songs"), "Gospel songs", scroll: true).tap()
        let song = button(app, containing: "Midnight Praise")
        XCTAssertTrue(song.waitForExistence(timeout: 10))
        let locked = song.label.contains("Faith plan")
        song.tap()
        if locked {
            visible(app, app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Every hymn and worship song'")),
                    "Faith music plan")
            shot(app, "24-music-plans")
            close(app)
            button(app, containing: "The Battle Is Not Mine").tap()
        }
        control(app, "Pause")
        heading(app, locked ? "The Battle Is Not Mine" : "Midnight Praise")
        shot(app, "24-music-playing")
        control(app, "Stop").tap()
        back(app)
        // Mind tools share Pray & Listen. Returning from music preserves the scroll position.
        let stories = button(app, containing: "True stories")
        shot(app, "26-faith-mind")
        stories.tap()
        let title = "Someone came through this"
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), "True stories should open from Pray & Listen")
        heading(app, title)
        shot(app, "21-true-stories")
        back(app)
    }

    func testSpanishBible() {
        let app = launch(["-hs_lang", "es-419", "-bibleTranslation", "RVES", "-bibleLastBook", "Psalms", "-bibleLastCh", "23"])
        bottom(app, 0, "Inicio", tap: false)
        shot(app, "10-es-home")
        bottom(app, 1, "Fe")
        control(app, "Biblia")
        shot(app, "11-es-faith")
        section(app, "Biblia")
        button(app, containing: "Leer la Biblia").tap()
        let verse = visible(app, app.buttons.matching(identifier: "verse-1"), "Salmos 23:1", timeout: 90)
        XCTAssertTrue(verse.label.lowercased().contains("pastor"), "RVES should open Salmos 23")
        selected(control(app, "RVES"))
        shot(app, "12-es-reader-psalm23")
    }

    private func theme(_ app: XCUIApplication, _ mode: String) -> XCUIElement {
        visible(app, app.buttons.matching(identifier: "theme-\(mode)"), mode, scroll: true)
    }

    func testThemes() {
        for mode in ["canvasLight", "canvasDark"] {
            let app = launch(["-hs_lang", "en", "-themeMode", mode])
            home(app)
            shot(app, "30-\(mode)-home")
            faith(app)
            shot(app, "31-\(mode)-faith")
            profile(app)
            shot(app, "32-\(mode)-profile")
            section(app, "Settings")
            selected(theme(app, mode))
            app.terminate()
        }
        let app = launch(["-hs_lang", "en", "-themeMode", "canvasDark"])
        profile(app)
        section(app, "Settings")
        selected(theme(app, "canvasDark"))
        let dark = theme(app, "dark")
        XCTAssertTrue(dark.waitForExistence(timeout: 10))
        XCTAssertFalse(dark.isSelected)
        dark.tap()
        XCTAssertTrue(app.buttons["theme-dark"].waitForExistence(timeout: 5))
        selected(theme(app, "dark"))
        XCTAssertTrue(app.buttons["theme-dark"].isSelected)
        shot(app, "33-back-to-dark")
    }

    private func fitness(_ app: XCUIApplication) {
        bottom(app, 2, "Fitness")
        selected(control(app, "Today"))
        button(app, containing: "My training")
    }

    private func duels(_ app: XCUIApplication) {
        section(app, "Together")
        button(app, containing: "Scripture Duels").tap()
        heading(app, "Choose a duel")
    }

    /// Every requested picture must have a destination. Never start a walk or match.
    private func capture(_ name: String, _ route: (XCUIApplication) -> Void) {
        let app = launch(["-hs_lang", "en", "-themeMode", "dark"])
        defer {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 20))
        }
        home(app)
        route(app)
        shot(app, name)
    }
    private func adBible(_ app: XCUIApplication) {
        faith(app, dark: true)
        section(app, "Bible")
    }
    private func adPray(_ app: XCUIApplication) {
        faith(app, dark: true)
        section(app, "Pray & Listen")
    }

    func testAdShots() {
        capture("A01-home") { heading($0, "Today’s progress") }
    }

    func testCaptureBethlehem() {
        capture("A02-bethlehem") { app in
            // The Advent Home card is seasonal. Journeys has this route all year.
            _ = search(app, "Journeys")
            openResult(app, "Journeys")
            heading(app, "Choose a journey")
            // This is a non-lazy ScrollView. A direct tap on its unique row lets XCTest
            // scroll to that element. Require the actual journey heading afterwards.
            let route = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Nazareth to Bethlehem")).firstMatch
            XCTAssertTrue(route.waitForExistence(timeout: 15), "Missing Bethlehem route")
            route.tap()
            heading(app, "Nazareth to Bethlehem")
            heading(app, "Now walking")
        }
    }

    func testCaptureFaithToday() {
        capture("A03-faith-today") { faith($0, dark: true) }
    }

    func testCaptureFaithPrayer() {
        capture("A04-faith-pray") { app in
            adPray(app)
            button(app, containing: "Your prayer garden")
        }
    }

    func testCapturePrayerWalk() {
        capture("A05-prayer-walk") { app in
            adPray(app)
            button(app, containing: "Pray as you walk").tap()
            heading(app, "Prayer Walk")
            control(app, "Start")
        }
    }

    func testCaptureBibleEntry() {
        capture("A06-bible") { app in
            adBible(app)
            button(app, containing: "Read the Bible").tap()
            _ = john(app)
        }
    }

    func testCaptureBibleWalk() {
        capture("A07-walk-bible") { app in
            adBible(app)
            button(app, containing: "Walk through the Bible").tap()
            control(app, "Start at Genesis 1 today")
        }
    }

    func testCaptureBibleStudy() {
        capture("A08-bible-studies") { app in
            adBible(app)
            button(app, containing: "Bible studies").tap()
            heading(app, "START HERE · FREE")
        }
    }

    func testCaptureAudioSection() {
        capture("A09-listen") { app in
            adPray(app)
            heading(app, "Audio")
        }
    }

    func testCaptureTogether() {
        capture("A10-together") { app in
            faith(app, dark: true)
            section(app, "Together")
            heading(app, "Community")
        }
    }

    func testCaptureDuelEntry() {
        capture("A11-duels") { app in
            faith(app, dark: true)
            duels(app)
        }
    }

    func testCaptureDuelMix() {
        capture("A12-duels-mix") { app in
            faith(app, dark: true)
            duels(app)
            let gap = visible(app, app.buttons.matching(identifier: "duel-mode-blanks"), "Fill the Gap", scroll: true)
            gap.tap()
            selected(gap)
            let mix = visible(app, app.buttons.matching(identifier: "duel-mode-mix"), "Surprise Mix", scroll: true)
            mix.tap()
            selected(mix)
        }
    }

    func testCaptureWorkoutEntry() {
        capture("A13-workouts") { app in
            fitness(app)
            section(app, "Train")
            button(app, containing: "Workouts").tap()
            heading(app, "Workouts")
        }
    }

    func testCaptureFitnessEntry() {
        capture("A15-fitness") { fitness($0) }
    }

    func testCaptureMap() {
        // Capture the map only after its own content is ready, or explicitly identify the free-plan notice.
        let app = launch(["-hs_lang", "en", "-themeMode", "dark"])
        defer { app.terminate() }
        home(app)
        fitness(app)
        section(app, "Train")
        let map = button(app, containing: "Prayer Walk Map")
        let mapLocked = map.label.contains("Faith plan")
        map.tap()
        if !mapLocked {
            XCTAssertTrue(app.navigationBars["Prayer Walk Map"].waitForExistence(timeout: 10))
            heading(app, "Start a Walk to begin")
            control(app, "Start walking")
            shot(app, "A14-prayer-walk-map")
        } else {
            visible(app, app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The Prayer walk map is part of the Faith plan'")),
                    "map plan notice")
            control(app, "Close")
            shot(app, "A14-prayer-walk-map-locked")
        }
    }

    func testThemeTour() {
        for mode in ["sea", "canvasDark", "canvasLight", "dark"] {
            let app = launch(["-hs_lang", "en", "-themeMode", mode, "-gender", "female"])
            home(app)
            shot(app, "T-\(mode)-01-home")
            expandToday(app)
            shot(app, "T-\(mode)-02-home-more")
            faith(app, dark: mode == "dark")
            shot(app, "T-\(mode)-03-faith")
            fitness(app)
            shot(app, "T-\(mode)-04-fitness")
            section(app, "Train")
            visible(app, app.buttons.matching(identifier: "tool-Log a Walk"), "Log a Walk", scroll: true)
            shot(app, "T-\(mode)-05-fitness-train")
            section(app, "Progress")
            visible(app, app.buttons.matching(identifier: "tool-Statistics"), "Fitness statistics", scroll: true)
            visible(app, app.buttons.matching(identifier: "tool-Wearables"), "Fitness wearables", scroll: true)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", "Your data")).allElementsBoundByIndex.contains { $0.isHittable }, "Check the heading in the visible tab, not the hidden Profile copy")
            shot(app, "T-\(mode)-06-fitness-progress")
            bottom(app, 3, "Cycle")
            button(app, containing: "Log my last period")
            shot(app, "T-\(mode)-07-women")
            section(app, "Plan")
            shot(app, "T-\(mode)-08-women-plan")
            section(app, "Insights")
            heading(app, "Your cycle history")
            shot(app, "T-\(mode)-09-women-insights")
            profile(app)
            shot(app, "T-\(mode)-10-profile")
            button(app, containing: "Bring your data")
            shot(app, "T-\(mode)-11-profile-more")
            section(app, "Settings")
            selected(theme(app, mode))
            bottom(app, 1, "Faith")
            duels(app)
            shot(app, "T-\(mode)-12-duels")
            app.terminate()
        }
    }

    func testNightShowEverything() {
        let app = launch(["-hs_lang", "en", "-hs_nightHome", "YES", "-hs_hour", "22", "-themeMode", "dark"])
        bottom(app, 0, "Home", tap: false)
        let night = heading(app, "Tonight")
        let show = visible(app, app.buttons.matching(identifier: "night-show-everything"), "Show everything", scroll: true)
        shot(app, "90-night-before")
        show.tap()
        XCTAssertTrue(night.wait(for: \.exists, toEqual: false, timeout: 10), "Night Home still showing after Show everything")
        XCTAssertFalse(app.buttons["night-show-everything"].exists)
        home(app)
        heading(app, "Today’s progress")
        shot(app, "90-night-base")
    }

    private func expandToday(_ app: XCUIApplication) {
        let disclosure = app.buttons.matching(identifier: "home-more-today")
        let toggle = visible(app, disclosure, "More for today", scroll: true)
        XCTAssertEqual(toggle.label, "More for today")
        toggle.tap()
        XCTAssertTrue(disclosure.firstMatch.wait(for: \.label, toEqual: "Show less", timeout: 12))
    }

    func testHomePlan() {
        // Fresh installs have no learned row. Supply today's cached shortcuts, leaving learning settings alone.
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let app = launch(["-hs_lang", "en", "-learnShortcutsDay", day.string(from: Date()),
                          "-learnShortcuts", "(\"open:Read the Bible\", \"open:Prayer List\")"])
        home(app)
        shot(app, "40-home-top")
        expandToday(app)
        shot(app, "41-home-middle")
        control(app, "Safety help")
        shot(app, "42-home-bottom")
        button(app, containing: "Start with a short prayer").tap()
        bottom(app, 1, "Faith", tap: false)
        let faithShown = heading(app, "Daily Devotion")
        XCTAssertTrue(faithShown.isHittable, "Pray in today's plan should open Faith")
        shot(app, "42b-faith-from-home")
        bottom(app, 0, "Home")
        // HomeOrder excludes the former verse card. Open the reader directly from Home's shortcut row.
        heading(app, "Your usual")
        button(app, containing: "Read the Bible").tap()
        let reader = john(app)
        XCTAssertTrue(reader.isHittable, "The Home shortcut should open the Bible at a readable verse")
        shot(app, "42c-verse-open")
        control(app, "Back").tap()
        heading(app, "Your usual")
        shot(app, "43-shortcuts")
        button(app, containing: "Prayer List").tap()
        heading(app, "Watch God answer")
        shot(app, "43b-shortcut-opened")
        control(app, "Back").tap()
        let field = search(app, "sleep")
        button(app, containing: "Bedtime stories")
        shot(app, "44-search")
        // Recap is indexed by "week", not "sleep". Require the result inside Search.
        // The named clear button sits beside the TextField in the pinned search bar.
        let clear = control(app, "Clear")
        clear.tap()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 8), "Clear must remove the search text")
        enter(app, field, "weekly recap")
        let replacement = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "weekly recap"), object: field)
        wait(for: [replacement], timeout: 10)
        openResult(app, "Your week")
        heading(app, "Your week")
        button(app, containing: "The whole you")
        shot(app, "45-recap")
    }

    func testTabs() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        fitness(app)
        shot(app, "50-fitness-today")
        section(app, "Train")
        let walk = visible(app, app.buttons.matching(identifier: "tool-Log a Walk"), "Log a Walk", scroll: true)
        shot(app, "51-fitness-train")
        walk.tap()
        let log = control(app, "Add walk")
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap()
        XCTAssertTrue(log.wait(for: \.exists, toEqual: false, timeout: 5))
        visible(app, app.buttons.matching(identifier: "tool-Log a Walk"), "Log a Walk", scroll: true).tap()
        button(app, containing: "Remove the last walk you added")
        control(app, "Cancel").tap()
        section(app, "Progress")
        // Profile has an identical heading. Check the actual Fitness controls.
        visible(app, app.buttons.matching(identifier: "tool-Statistics"), "Fitness statistics", scroll: true)
        visible(app, app.buttons.matching(identifier: "tool-Wearables"), "Fitness wearables", scroll: true)
        shot(app, "52-fitness-progress")
    }

    func testPeriodAndInsights() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        bottom(app, 3, "Cycle")
        let period = button(app, containing: "Log my last period")
        shot(app, "53-cycle-empty")
        period.tap()
        XCTAssertTrue(app.navigationBars["Period days"].waitForExistence(timeout: 10))
        let save = control(app, "Save")
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        shot(app, "53b-period-days")
        save.tap()
        let day = visible(app, app.staticTexts.matching(identifier: "cycle-ring-day"), "cycle day after saving", timeout: 20)
        XCTAssertEqual(day.label, "Day 1")
        shot(app, "54-cycle-today")
        section(app, "Plan")
        shot(app, "55-cycle-plan")
        section(app, "Insights")
        heading(app, "Your cycle history")
        shot(app, "56-cycle-insights")
    }

    func testBringData() {
        let app = launch(["-hs_lang", "en", "-gender", "female"])
        home(app)
        profile(app)
        shot(app, "57-profile")
        button(app, containing: "Bring your data")
        shot(app, "58-profile-more")
        app.terminate()
    }

    func testNewPhoneWellnessProfile() {
        // Fresh local state immediately after existing-account sign-in, before any phone transfer.
        // No gender argument: a launch override would conceal the real saved choice on relaunch.
        let app = launch(["-hs_lang", "en"])
        home(app)
        let wellness = visible(app, app.buttons.matching(identifier: "bottom-3"), "wellness tab")
        let initial = wellness.label
        wellness.tap()
        let stranded = app.staticTexts["Choose your profile in Profile to see your wellness tools."].firstMatch
        let deadEnd = stranded.waitForExistence(timeout: 4)
        shot(app, "new-phone-wellness")
        XCTAssertTrue(initial == "Wellness" && !deadEnd, "New phone fourth tab: \(initial), instructions without chooser: \(deadEnd)")
        let save = app.buttons["wellness-save-choice"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        XCTAssertFalse(save.isEnabled)
        control(app, "A man").tap()
        XCTAssertTrue(save.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        visible(app, app.buttons.matching(identifier: "wellness-save-choice"), "Continue", scroll: true).tap()
        bottom(app, 3, "Men", tap: false)
        heading(app, "Energy today")
        app.terminate()
        app.launchArguments = app.launchArguments.filter { $0 != "-uiTestReset" }
        app.launch()
        bottom(app, 3, "Men")
        heading(app, "Energy today")
    }

    func testMensCheckIn() {
        let man = launch(["-hs_lang", "en", "-gender", "male"])
        home(man)
        bottom(man, 3, "Men")
        heading(man, "Energy today")
        shot(man, "59-mens-wellness")
        button(man, containing: "Good").tap()
        button(man, containing: "Save today's check-in").tap()
        button(man, containing: "Checked in today")
        section(man, "Plan")
        button(man, containing: "Nourish")
        shot(man, "59b-mens-plan")
    }
}
