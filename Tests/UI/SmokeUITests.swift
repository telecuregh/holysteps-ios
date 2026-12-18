import XCTest

/// Runs the app on the simulator, walks through the main screens in English and Spanish, and saves screenshots so
/// each build can be checked by eye against Android (CI uploads them).
final class SmokeUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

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

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        // -uiTestAcceptLegal: the app accepts its current Terms version (Legal.version) at launch, so the consent screen
        // doesn't stand in front of every test each time the Terms are updated.
        // It goes last, so it never sits between a setting and its value.
        app.launchArguments = args + ["-uiTestReset", "-sermonAskedNotify", "YES", "-hs_dayHome", "YES", "-recoveryEmailAsked", "YES"] + (args.contains("-onboarded") ? [] : ["-onboarded", "YES"])
            + ["-uiTestAcceptLegal"]
        app.launch()
        return app
    }

    private func button(_ app: XCUIApplication, containing s: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", s))
        _ = all.firstMatch.waitForExistence(timeout: 5)
        return all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
    }

    /// The visible button with this label (hidden tabs keep their own buttons with the same names).
    private func tab(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label == %@", label))
        _ = all.firstMatch.waitForExistence(timeout: 10)
        return all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
    }

    private func dump(_ app: XCUIApplication, _ ok: Bool) { if !ok { print("UI TREE:\n" + app.debugDescription) } }

    /// First launch: setup for a woman, from welcome to the ready plan, then into the app.
    func testOnboarding() {
        let app = launch(["-onboarded", "NO", "-AppleLanguages", "(en)"])
        // Language comes first on a fresh install (FirstRunLanguageView).
        XCTAssertTrue(app.buttons["language-en"].waitForExistence(timeout: 10))
        shot(app, "onb-00-language")
        app.buttons["language-en"].tap()
        app.buttons["confirmLanguage"].tap()
        XCTAssertTrue(button(app, containing: "Get Started").waitForExistence(timeout: 10))
        shot(app, "onb-01-welcome")
        button(app, containing: "Get Started").tap()
        button(app, containing: "Faith & prayer").tap()                 // "What brings you here?"
        button(app, containing: "Continue").tap()
        button(app, containing: "a Woman").tap()
        button(app, containing: "Continue").tap()
        app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("Ama\n")
        button(app, containing: "Continue").tap()
        button(app, containing: "I have periods").tap()
        shot(app, "onb-02-season")
        button(app, containing: "Continue").tap()
        button(app, containing: "Today").tap()
        button(app, containing: "Continue").tap()
        button(app, containing: "Continue").tap()                        // cycle details: keep the defaults
        button(app, containing: "Track my period").tap(); button(app, containing: "Continue").tap()
        button(app, containing: "Growing").tap(); button(app, containing: "Continue").tap()
        button(app, containing: "Scripture-first").tap(); button(app, containing: "Continue").tap()
        button(app, containing: "Lightly active").tap(); button(app, containing: "Continue").tap()
        // Faith in your workouts? (Full, Light or Fitness only): keep Full.
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "workouts?")).firstMatch.waitForExistence(timeout: 5))
        shot(app, "onb-02b-fitness-faith")
        button(app, containing: "Prayer walks, scripture cues").tap(); button(app, containing: "Continue").tap()
        button(app, containing: "prayer life").tap(); button(app, containing: "Continue").tap()
        button(app, containing: "No reminders").tap(); button(app, containing: "Continue").tap()
        // Two steps sit between the reminder and the backup step: "Daily motivation on your Home Screen" (off by default,
        // so Continue is enabled; only shown when the motivation library is bundled) and "How did you hear about HolySteps?"
        // (optional, not asked in Teen Mode). Pass both without choosing anything.
        for title in ["Daily motivation on", "How did you hear about"] {
            let t = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
            if t.waitForExistence(timeout: 3) { button(app, containing: "Continue").tap() }
        }
        // Recovery email has ended (subpoena-free): the backup step takes its place. "Not now" reminds in 7 days.
        XCTAssertFalse(app.textFields["recoveryEmailField"].exists)
        let notNow = app.buttons["backup-not-now"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 5))
        shot(app, "onb-03-backup")
        notNow.tap()
        let ready = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "your plan")).firstMatch.waitForExistence(timeout: 5)
        shot(app, "onb-04-ready")
        dump(app, ready)
        XCTAssertTrue(ready)
        button(app, containing: "Start My Journey").tap()
        XCTAssertTrue(tab(app, "Faith").waitForExistence(timeout: 10))
    }

    /// Phase 2 and 3 screens: the prayer garden, calm check, breathing pace, body & energy, men's plan and the plans.
    func testNewScreens() {
        let app = launch(["-hs_lang", "en"])
        XCTAssertTrue(tab(app, "Faith").waitForExistence(timeout: 20))
        tab(app, "Faith").tap()
        tab(app, "Pray & Listen").tap(); sleep(1)
        button(app, containing: "Your prayer garden").tap(); sleep(1)
        shot(app, "60-garden-empty")
        button(app, containing: "Plant a prayer").tap()
        let want = NSPredicate(format: "placeholderValue CONTAINS %@", "praying for")
        let tf = app.textFields.matching(want).firstMatch, tv = app.textViews.matching(want).firstMatch
        var field = tf.waitForExistence(timeout: 5) ? tf : tv
        if !field.exists {
            // The sheet sometimes misses the first tap while the garden is still settling: tap once more.
            button(app, containing: "Plant a prayer").tap()
            field = tf.waitForExistence(timeout: 8) ? tf : tv
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5)); sleep(1)
        if field.isHittable { field.tap() } else { field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        field.typeText("Healing for Mum")
        button(app, containing: "Plant").tap(); sleep(1)
        shot(app, "61-garden-planted")
        XCTAssertTrue(app.staticTexts["A new seed is planted in your garden."].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tab(app, "Pray & Listen").tap(); app.swipeUp()
        button(app, containing: "Calm Check").tap(); sleep(1)
        shot(app, "62-calm-check")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        button(app, containing: "Breathing Pace").tap(); sleep(1)
        shot(app, "63-breath-pace")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1)
        tab(app, "Cycle").tap(); sleep(1)
        tab(app, "More").tap(); sleep(1)
        // Body & energy moved out of Women › More (as on Android): only walk it when its card is on this screen.
        let bodyEnergy = button(app, containing: "menopause, arthritis")
        if bodyEnergy.waitForExistence(timeout: 3), bodyEnergy.isHittable {
            bodyEnergy.tap(); sleep(1)
            shot(app, "64-body-energy")
            button(app, containing: "Arthritis").tap()
            button(app, containing: "Save").tap(); sleep(1)
            shot(app, "65-body-energy-log")
            button(app, containing: "Close").tap(); sleep(1)
        }
        // The new-parents screens, Temperature and Headaches, when Women › More still lists them.
        let newBaby = button(app, containing: "A new baby in your life")
        if newBaby.waitForExistence(timeout: 3), newBaby.isHittable {
            button(app, containing: "A new baby in your life").tap(); sleep(1)
            shot(app, "69-new-parents")
            tab(app, "Learn").tap(); sleep(1)
            shot(app, "70-new-parents-learn")
            tab(app, "Support").tap(); sleep(1)
            button(app, containing: "Baby log").tap(); sleep(1)
            button(app, containing: "Add your baby").tap(); sleep(1)
            app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("Kofi")
            button(app, containing: "Save").tap(); sleep(1)
            button(app, containing: "Diaper").tap(); sleep(1)
            button(app, containing: "Save").tap(); sleep(1)
            shot(app, "71-baby-log")
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
            button(app, containing: "Temperature").tap(); sleep(1)
            app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("101.2")
            button(app, containing: "Check").tap(); sleep(1)
            shot(app, "72-temperature")
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
            button(app, containing: "Close").tap(); sleep(1)
            app.swipeUp()
            button(app, containing: "Headaches").tap(); sleep(1)
            button(app, containing: "Log a headache").tap(); sleep(1)
            button(app, containing: "Stress").tap()
            button(app, containing: "Save").tap(); sleep(1)
            shot(app, "73-headache")
            app.navigationBars.buttons.element(boundBy: 0).tap(); sleep(1)
        }
        tab(app, "Profile").tap(); sleep(1)
        button(app, containing: "Your plan").tap(); sleep(1)
        shot(app, "66-account")
        button(app, containing: "See plans").tap(); sleep(2)
        shot(app, "67-plans")
        app.swipeUp(); shot(app, "68-plans-more")
    }

    // Renamed testZEnglishBible so it runs last — it downloads KJV (up to 90s network wait) and
    // leaves the simulator exhausted; nothing should follow it alphabetically.
    func testZEnglishBible() {
        let app = launch(["-hs_lang", "en", "-bibleTranslation", "KJV", "-bibleLastBook", "John", "-bibleLastCh", "1"])
        XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
        shot(app, "01-home")
        tab(app, "Faith").tap()
        shot(app, "02-faith")
        tab(app, "Bible").tap()
        shot(app, "02c-faith-bible-tab")
        button(app, containing: "Read the Bible").tap()
        let verse = app.buttons["verse-1"]
        let found = verse.waitForExistence(timeout: 90)
        shot(app, "03-reader-john1")
        dump(app, found)
        XCTAssertTrue(found, "KJV should download and open John 1")
        verse.tap()
        XCTAssertTrue(app.buttons["Gold highlight"].waitForExistence(timeout: 5))
        app.buttons["Gold highlight"].tap()
        shot(app, "04-verse-actions")
        button(app, containing: "References").tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10))
        sleep(1)
        shot(app, "05-cross-references")
        app.navigationBars.buttons["Close"].tap()
        app.buttons["Search the Bible"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        sleep(1)   // the field is focused when the search opens
        app.typeText("love one another")
        sleep(3)
        shot(app, "06-search")
        app.navigationBars.buttons["Close"].tap()
        app.buttons["Places on this chapter's map"].tap()
        sleep(3)
        shot(app, "08-map")
        app.navigationBars.buttons["Close"].tap()
        app.buttons["Listen to this chapter"].tap()
        sleep(3)
        shot(app, "09-listening")
    }

    /// Taps the button whose label contains `label`, swiping up (at most 6 times) until it is hittable.
    private func tapScrolling(_ app: XCUIApplication, _ label: String) {
        // BEGINSWITH, not CONTAINS: "Gospel songs to walk with" on the Fitness tab's worship card must not match.
        let find = { () -> XCUIElement in
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label))
            return all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch
        }
        var b = find()
        var tries = 0
        while !(b.exists && b.isHittable) && tries < 6 { app.swipeUp(); sleep(1); b = find(); tries += 1 }
        b.tap()
    }

    /// Brings an element of a long page on screen, the way tapScrolling does: swipes up (at most 6 times) until it is
    /// hittable, then back down (at most 8) when it is higher up. `downFirst` when it is known to be near the top.
    /// An element that isn't there at all comes back at once. Home's Today card moved Home's other cards down, so the
    /// ones a test taps may start below the first screen.
    private func scrollTo(_ app: XCUIApplication, downFirst: Bool = false, _ find: () -> XCUIElement) -> XCUIElement {
        var e = find()
        guard e.exists else { return e }
        var tries = 0
        if !downFirst {
            while !(e.exists && e.isHittable) && tries < 6 { app.swipeUp(); sleep(1); e = find(); tries += 1 }
        }
        tries = 0
        while !(e.exists && e.isHittable) && tries < 8 { app.swipeDown(); sleep(1); e = find(); tries += 1 }
        return e
    }

    func testFaithTabs() {
        let app = launch(["-hs_lang", "en"])
        XCTAssertTrue(tab(app, "Faith").waitForExistence(timeout: 20))
        tab(app, "Faith").tap()
        // Sermons are weekly-only now: this week's sermon card lives on Today, not a Mind-tab topic picker.
        // Its header reads "New sermon today" on the sermon's own day, "This week's sermon" the rest of the week.
        let weeklySermon = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "sermon today", "week's sermon")).firstMatch.waitForExistence(timeout: 5)
        dump(app, weeklySermon)
        XCTAssertTrue(weeklySermon, "Faith Today should show this week's sermon")
        app.swipeUp()
        shot(app, "20b-faith-today-scrolled")
        app.swipeDown(); app.swipeDown()
        tab(app, "Bible").tap()
        button(app, containing: "Devotional Plans").tap()
        sleep(1)
        shot(app, "19-devotional")
        app.navigationBars.buttons.firstMatch.tap()
        tab(app, "Pray & Listen").tap()
        shot(app, "25-faith-listen")
        // The Pray & Listen tab is long: scroll until Gospel songs is on screen and tappable.
        tapScrolling(app, "Gospel songs")
        let song = button(app, containing: "Midnight Praise")
        let found = song.waitForExistence(timeout: 10)
        dump(app, found)
        XCTAssertTrue(found)
        song.tap()
        sleep(3)
        shot(app, "24-music-playing")
        app.navigationBars.buttons.firstMatch.tap()
        tab(app, "Pray & Listen").tap()
        shot(app, "26-faith-mind")
        // The old topic-by-topic sermon picker ("Sermons for what you're facing") was removed when sermons
        // became weekly-only; Mind keeps its own support tools instead, e.g. True stories.
        tapScrolling(app, "True stories")
        let storiesShown = app.staticTexts["Someone came through this"].waitForExistence(timeout: 5)
        dump(app, storiesShown)
        shot(app, "21-true-stories")
        XCTAssertTrue(storiesShown, "True stories should open from Mind")
        app.navigationBars.buttons.firstMatch.tap()
    }

    func testSpanishBible() {
        let app = launch(["-hs_lang", "es", "-bibleTranslation", "RVES", "-bibleLastBook", "Psalms", "-bibleLastCh", "23"])
        XCTAssertTrue(tab(app, "Inicio").waitForExistence(timeout: 30))
        shot(app, "10-es-home")
        tab(app, "Fe").tap()
        shot(app, "11-es-faith")
        tab(app, "Biblia").tap()
        button(app, containing: "Leer la Biblia").tap()
        let verse = app.buttons.matching(NSPredicate(format: "label CONTAINS 'pastor'")).firstMatch
        let found = verse.waitForExistence(timeout: 90)
        shot(app, "12-es-reader-psalm23")
        dump(app, found)
        XCTAssertTrue(found, "RVES should download and open Salmos 23")
    }

    /// Canvas Light and Canvas Dark (Profile › Appearance), with a switch back to Dark from the toggle.
    func testThemes() {
        for mode in ["canvasLight", "canvasDark"] {
            let app = launch(["-hs_lang", "en", "-themeMode", mode])
            XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
            shot(app, "30-\(mode)-home")
            tab(app, "Faith").tap()
            shot(app, "31-\(mode)-faith")
            tab(app, "Profile").tap()
            shot(app, "32-\(mode)-profile")
            app.terminate()
        }
        let app = launch(["-hs_lang", "en", "-themeMode", "canvasDark"])
        tab(app, "Profile").tap()
        // Appearance is on Profile's "App" sub-tab now (Plan & account, You, App, Help).
        let appTab = app.buttons["App"]
        if appTab.waitForExistence(timeout: 5) { appTab.tap() }
        let dark = app.buttons["theme-dark"]
        let found = dark.waitForExistence(timeout: 10)
        dump(app, found)
        XCTAssertTrue(found)
        if !dark.isHittable { app.swipeUp() }
        dark.tap()
        XCTAssertTrue(app.buttons["theme-dark"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["theme-dark"].isSelected)
        shot(app, "33-back-to-dark")
    }

    /// Pictures for the ad (walk, pray, duel): each from a fresh launch in Dark, following tabs and buttons by name.
    /// Soft steps: a missing button skips that picture only.
    func testAdShots() {
        let plan: [(String, [String])] = [
            ("A01-home", []), ("A02-bethlehem", ["Walk to Bethlehem"]), ("A03-faith-today", ["Faith"]),
            ("A04-faith-pray", ["Faith", "Pray & Listen"]), ("A05-prayer-walk", ["Faith", "Pray & Listen", "Prayer Walk"]),
            ("A06-bible", ["Faith", "Bible", "Read the Bible"]), ("A07-walk-bible", ["Faith", "Bible", "Walk through the Bible"]),
            ("A08-bible-studies", ["Faith", "Bible", "Bible studies"]), ("A09-listen", ["Faith", "Pray & Listen"]),
            ("A10-together", ["Faith", "Together"]), ("A11-duels", ["Faith", "Together", "Scripture Duels"]),
            ("A12-duels-mix", ["Faith", "Together", "Scripture Duels", "Surprise Mix"]),
            ("A13-workouts", ["Fitness", "Train", "Workouts"]), ("A14-prayer-walk-map", ["Fitness", "Train", "Prayer Walk Map"]),
            ("A15-fitness", ["Fitness"]),
        ]
        for (name, path) in plan {
            let app = launch(["-hs_lang", "en", "-themeMode", "dark"])
            guard tab(app, "Home").waitForExistence(timeout: 20) else { app.terminate(); continue }
            sleep(1)
            var ok = true
            for label in path {
                var b = tab(app, label)
                if !(b.exists && b.isHittable) { b = button(app, containing: label) }
                var tries = 0
                // 6 swipes (was 4): the Today card made Home longer.
                while !(b.exists && b.isHittable) && tries < 6 { app.swipeUp(); sleep(1); b = button(app, containing: label); tries += 1 }
                if b.exists && b.isHittable { b.tap(); sleep(2) } else { ok = false; break }
            }
            if ok { shot(app, name) }
            app.terminate()
        }
    }

    /// Every main screen in each look (Sea, Canvas Dark, Canvas Light, Dark), so the text, tab and card colors can be
    /// checked by eye.
    /// Soft steps: a screen that isn't there is skipped, so one missing button never hides the rest of the pictures.
    func testThemeTour() {
        for mode in ["sea", "canvasDark", "canvasLight", "dark"] {
            let app = launch(["-hs_lang", "en", "-themeMode", mode])
            XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
            sleep(2); shot(app, "T-\(mode)-01-home")
            app.swipeUp(); sleep(1); shot(app, "T-\(mode)-02-home-more")
            let steps: [(String, String)] = [("Faith", "03-faith"), ("Fitness", "04-fitness"), ("Train", "05-fitness-train"),
                                             ("Progress", "06-fitness-progress"), ("Cycle", "07-women"), ("Plan", "08-women-plan"),
                                             ("Insights", "09-women-insights"), ("Profile", "10-profile")]
            for (label, name) in steps {
                let b = tab(app, label)
                if b.exists && b.isHittable { b.tap(); sleep(1); shot(app, "T-\(mode)-\(name)") }
            }
            app.swipeUp(); sleep(1); shot(app, "T-\(mode)-11-profile-more")
            let faith = tab(app, "Faith")
            if faith.exists && faith.isHittable {
                faith.tap(); sleep(1)
                let duels = button(app, containing: "Scripture Duels")
                if !duels.isHittable { app.swipeUp(); sleep(1) }
                if duels.exists && duels.isHittable { duels.tap(); sleep(2); shot(app, "T-\(mode)-12-duels") }
            }
            app.terminate()
        }
    }

    /// Night Home: "Show everything" swaps in the full Home for the rest of the night.
    func testNightShowEverything() {
        var results: [String: Bool] = [:]
        for variant in [""] {
            let app = launch(["-hs_lang", "en", "-hs_nightHome", "YES", "-hs_nightVariant", variant])
            XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
            // The system's notification question can cover the screen on a fresh install: answer it first.
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            for label in ["Allow", "Don\u{2019}t Allow", "Don't Allow"] {
                let b = springboard.buttons[label]
                if b.waitForExistence(timeout: 2) { b.tap(); break }
            }
            sleep(1)
            let night = app.staticTexts["Tonight"]
            print("NIGHT[\(variant)] night at launch=\(night.exists)")
            var show = app.buttons["night-show-everything"]
            if !show.waitForExistence(timeout: 5) { show = button(app, containing: "Show everything") }
            print("NIGHT[\(variant)] button exists=\(show.exists) hittable=\(show.isHittable) frame=\(show.frame)")
            // The first touch right after the system's question closes can be lost: let it settle, and try twice.
            sleep(4)
            var attempt = 0
            while attempt < 3 && night.exists && show.exists {
                attempt += 1
                show.tap(); sleep(3)
                print("NIGHT[\(variant)] attempt \(attempt): night=\(night.exists)")
            }
            shot(app, "9\(results.count)-night-\(variant.isEmpty ? "base" : variant)")
            results[variant] = !night.exists
            print("NIGHT[\(variant)] full Home after tap=\(!night.exists)")
            app.terminate()
        }
        print("NIGHT results \(results)")
        XCTAssertTrue(results[""] == true, "Night Home still showing after Show everything: \(results)")
    }

    /// The clarity-plan Home: first week, rings, verse, tiles, search, Sleep and the weekly recap.
    func testHomePlan() {
        let app = launch(["-hs_lang", "en"])
        XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
        sleep(2)
        shot(app, "40-home-top")
        // The Today card is part of Home's own content (TODAY-SPEC).
        let todayCard = app.descendants(matching: .any).matching(identifier: "today-card-title").firstMatch.waitForExistence(timeout: 10)
        dump(app, todayCard)
        app.swipeUp()
        shot(app, "41-home-middle")
        app.swipeUp()
        sleep(1)
        shot(app, "42-home-bottom")
        // A Home button that switches tabs (today's plan: Pray), then one that pushes a screen.
        app.swipeDown(); app.swipeDown(); sleep(1)
        // The Today card sits above these now: scroll each into view before tapping it.
        let faithTile = scrollTo(app) { button(app, containing: "Start with a short prayer") }
        faithTile.tap()
        let faithShown = app.staticTexts["Daily Devotion"].waitForExistence(timeout: 5)
        shot(app, "42b-faith-from-home")
        tab(app, "Home").tap()
        sleep(1)
        let open = scrollTo(app) { tab(app, "Open") }
        open.tap()
        let reader = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'verse-'")).firstMatch.waitForExistence(timeout: 60)
        shot(app, "42c-verse-open")
        tab(app, "Back").tap()
        sleep(1)
        XCTAssertTrue(faithShown, "Pray in today's plan should open Faith")
        XCTAssertTrue(reader, "Open should show the verse in the Bible")
        // Reported without stopping the walk: the pictures and checks below still run when the card is missing.
        continueAfterFailure = true
        XCTAssertTrue(todayCard, "Home should show the Today card")
        continueAfterFailure = false
        // "Your usual": the things this person uses most (their onboarding picks until there's history).
        app.swipeUp()
        let shortcuts = app.staticTexts["Your usual"].waitForExistence(timeout: 5)
        shot(app, "43-shortcuts")
        // "Your usual" shows only once something has been learned on this phone (a fresh test install has nothing yet).
        if !shortcuts { print("Your usual not shown: nothing learned yet on this fresh install") }
        let first = scrollTo(app) { button(app, containing: "Prayer List") }
        if first.waitForExistence(timeout: 3) {
            first.tap(); sleep(2); shot(app, "43b-shortcut-opened")
            if tab(app, "Back").waitForExistence(timeout: 3) { tab(app, "Back").tap() }
            sleep(1)
        }

        app.swipeDown(); app.swipeDown(); sleep(1)
        // Search is at the top of Home: go on up to it when the steps above scrolled further down than two swipes.
        scrollTo(app, downFirst: true) { tab(app, "Search") }.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("sleep")
        shot(app, "44-search")
        let recap = button(app, containing: "Your week")
        // Home's own "This week" card also says "Your week"; only tap a result the search sheet shows.
        if recap.waitForExistence(timeout: 3), recap.isHittable { recap.tap(); sleep(2); shot(app, "45-recap") }
    }

    /// Fitness, Cycle and Profile, rebuilt to match Android; and the men's Wellness tab.
    func testTabs() {
        let app = launch(["-hs_lang", "en"])
        XCTAssertTrue(tab(app, "Home").waitForExistence(timeout: 20))
        tab(app, "Fitness").tap(); sleep(1)
        shot(app, "50-fitness-today")
        tab(app, "Train").tap(); sleep(1)
        shot(app, "51-fitness-train")
        // "Log a Walk" sits further down Train since its rebuild: scroll to it if needed.
        var logAWalk = button(app, containing: "Log a Walk")
        if !logAWalk.isHittable { app.swipeUp(); sleep(1); logAWalk = button(app, containing: "Log a Walk") }
        logAWalk.tap()
        let log = button(app, containing: "Add walk")   // the "Log a walk" sheet's button
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        log.tap(); sleep(1)
        tab(app, "Progress").tap(); sleep(1)
        shot(app, "52-fitness-progress")
        tab(app, "Cycle").tap(); sleep(1)
        shot(app, "53-cycle-empty")
        button(app, containing: "Log my last period").tap()
        let save = button(app, containing: "Save")   // Period days: today comes marked, Save logs it
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        shot(app, "53b-period-days")
        save.tap(); sleep(1)
        shot(app, "54-cycle-today")
        XCTAssertTrue(app.staticTexts["Day 1"].waitForExistence(timeout: 5))
        tab(app, "Plan").tap(); sleep(1)
        shot(app, "55-cycle-plan")
        tab(app, "Insights").tap(); sleep(1)
        shot(app, "56-cycle-insights")
        tab(app, "Profile").tap(); sleep(1)
        shot(app, "57-profile")
        app.swipeUp(); sleep(1)
        shot(app, "58-profile-more")
        app.terminate()
        let man = launch(["-hs_lang", "en", "-gender", "male"])
        XCTAssertTrue(tab(man, "Men").waitForExistence(timeout: 20))
        tab(man, "Men").tap(); sleep(1)
        shot(man, "59-mens-wellness")
        button(man, containing: "Good").tap()
        button(man, containing: "Save today's check-in").tap(); sleep(1)
        tab(man, "Plan").tap(); sleep(1)
        shot(man, "59b-mens-plan")
    }
}
