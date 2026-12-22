import XCTest
@testable import HolySteps

/// Fixes from the Dec 10 2026 second, deeper QA pass (audit/qa2/IOS.md).
final class QA2FixesTests: XCTestCase {

    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: App Store purchases (QA2-IAP-1)

    /// Local-only: a purchase Apple's signature verifies on the phone is finished at once (nothing waits on HolySteps'
    /// server); one that fails verification is never finished or granted.
    func testVerifiedPurchasesFinishOnThePhone() {
        XCTAssertTrue(StoreKitManager.finishesTransaction(verified: true))
        XCTAssertFalse(StoreKitManager.finishesTransaction(verified: false))
    }

    // MARK: Year in Review (QA2-YIR-1)

    /// HolySteps keeps only 120 days of steps; Apple Health's own days fill in the rest of the year, never twice.
    func testYearReviewCountsTheWholeYearsSteps() {
        let kept = ["2026-11-02": 9000, "2026-12-01": 4000]
        let health = ["2026-02-14": 12000, "2026-11-02": 8000, "2026-12-01": 5000]
        let merged = YearReview.mergedSteps(kept: kept, health: health)
        XCTAssertEqual(merged, ["2026-02-14": 12000, "2026-11-02": 9000, "2026-12-01": 5000])
        let s = YearReview.compute(year: 2026, activeDays: [], stepHistory: merged, prayers: [], highlights: [], quizLog: [:],
                                   readingDay: 1, adventDays: 0)
        XCTAssertEqual(s.steps, 26000)
        XCTAssertEqual(s.bestDay, "2026-02-14", "a February walk counts in December's review")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let jan1 = YearReview.firstDay(of: 2026, calendar: cal)
        let c = cal.dateComponents([.year, .month, .day, .hour], from: jan1)
        XCTAssertEqual([c.year, c.month, c.day, c.hour], [2026, 1, 1, 0])
    }

    // MARK: Weekly report (QA2-WR-1)

    /// Last week's steps come from the days the phone kept, so "up … on last week" can show (Health gives 7 days).
    func testWeeklyReportComparesWithLastWeekFromKeptDays() {
        let today = "2026-12-10"
        let d = { (n: Int) in WeeklyReport.plusDays(today, -n) }
        let recent = Dictionary(uniqueKeysWithValues: (0..<7).map { (d($0), 6000) })
        var kept = Dictionary(uniqueKeysWithValues: (7..<14).map { (d($0), 4000) })
        kept[d(2)] = 1000   // an older reading of a day Health has again: Health's wins
        let history = WeeklyReport.withKept(recent, kept: kept)
        XCTAssertEqual(history[d(2)], 6000)
        XCTAssertEqual(history[d(10)], 4000)
        let r = WeeklyReport.build(WeeklyReport.Input(today: today, faith: true, stepGoal: 8000, stepHistory: history, checkIns: [], coachDays: []))
        let body = r.sections.first { $0.title == "Body" }?.lines ?? []
        XCTAssertTrue(body.contains("Steps: about 6,000 a day, up 2,000 on last week."), "\(body)")

        // With only Health's 7 days (before the fix) there was no comparison at all.
        let before = WeeklyReport.build(WeeklyReport.Input(today: today, faith: true, stepGoal: 8000, stepHistory: recent, checkIns: [], coachDays: []))
        XCTAssertEqual(before.sections.first?.lines.first, "Steps: about 6,000 a day.")
    }

    // MARK: Bible (QA2-BIB-1)

    /// When the server lists a newer file for a translation and it can't be downloaded, the one on the phone still opens.
    func testBibleFindsTheCopyAlreadyDownloaded() {
        let files = ["kjv.0123456789ab.json.gz", "rves.aaaaaaaaaaaa.json.gz", "index.json", "kjvx.bbbbbbbbbbbb.json.gz"]
        XCTAssertEqual(BibleRepository.olderCopy(id: "KJV", files: files, newest: "kjv.ffffffffffff.json.gz"), "kjv.0123456789ab.json.gz")
        XCTAssertNil(BibleRepository.olderCopy(id: "KJV", files: files, newest: "kjv.0123456789ab.json.gz"), "that is the newest itself")
        XCTAssertNil(BibleRepository.olderCopy(id: "ASV", files: files, newest: "asv.ffffffffffff.json.gz"))
        XCTAssertNil(BibleRepository.olderCopy(id: "KJV", files: ["kjv.partial"], newest: "kjv.ffffffffffff.json.gz"), "only a real Bible file")
    }

    // MARK: Spanish (QA2-ES-1)

    /// SwiftUI's Text("…"), Toggle("…"), Label("…") and the like never pass through the app's Spanish table, so a line
    /// written that way stays English in Spanish mode. Every visible line goes through tr() or T() instead.
    func testNoSwiftUILiteralSkipsTheSpanishTable() throws {
        let opener = try NSRegularExpression(pattern: #"(?:(?<![A-Za-z_.])(?:Text|Toggle|Label|Button|Link|Section|Picker|Stepper|DatePicker|TextField|SecureField|Menu|LabeledContent)|\.(?:navigationTitle|alert|confirmationDialog|accessibilityLabel|accessibilityHint))\(\s*""#)
        let lowerWord = try NSRegularExpression(pattern: "[a-z]{3}")
        let dir = Self.repoRoot.appendingPathComponent("Sources")
        var found: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            let src = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
            let u = Array(src.utf16)
            for m in opener.matches(in: src, range: NSRange(location: 0, length: u.count)) {
                let end = m.range.location + m.range.length
                if end + 1 < u.count, u[end] == 34, u[end + 1] == 34 { continue }   // a multi-line literal
                guard let s = SpanishCoverageTests.literal(u, from: end) else { continue }
                let letters = s.replacingOccurrences(of: "{X}", with: "")
                // Codes, placeholders and capitals ("FAITH-…", "HOLYSTEPS") read the same in Spanish; so does the name.
                if lowerWord.firstMatch(in: letters, range: NSRange(location: 0, length: (letters as NSString).length)) == nil { continue }
                if s.trimmingCharacters(in: .whitespaces) == "HolySteps" { continue }
                let line = u[..<m.range.location].filter { $0 == 10 }.count + 1
                found.append("Sources/\(path):\(line) \(s)")
            }
        }
        XCTAssertTrue(found.isEmpty, "Use tr() or T() for these, and add their Spanish:\n" + found.sorted().joined(separator: "\n"))
    }

    /// Lines whose English lost its Spanish when " — " became ", " (onboarding, Profile › Your season, the coach), and the
    /// lines above, now have Spanish.
    func testOnboardingAndSeasonLinesHaveSpanish() {
        let table = I18n.Table.parse(I18n.spanishEntries())
        let stages: [String] = Profile.lifeStages.map { $0.3 }
        let regularity: [String] = Profile.regularity.map { $0.2 }
        let seasons: [String] = Profile.seasons.map { $0.label } + Profile.seasons.map { $0.description }
        let lines: [String] = stages + regularity + seasons
            + ["Not sure? Keep the defaults, HolySteps learns your real cycle length each time you log a period.",
               "📝  Prayer list, watch God answer", "You can log it later from the Cycle tab",
               "You checked in at energy 1/5, today is about recovery.", "Poor sleep logged, recovery beats intensity today.",
               "Low mood today, moderate movement lifts mood without draining you.",
               "Warm, simple food today, soup, eggs, oats. Be kind to your body.",
               "My partner says I snore", "I wake gasping or my partner reports I stop breathing", "Session complete",
               "Accountability questions", Fertility.avoidingNote,
               // The consent screen, the first thing a Spanish-speaking person reads.
               "Your account never includes anything you write, log, pray or listen to. Nothing is sold or used to market to you.",
               "HolySteps is not a medical device. Talk to a doctor about heavy bleeding, severe pain, or missed periods."]
        for en in lines {
            XCTAssertNotEqual(table.translate(en, depth: 0), en, en)
        }
    }

    // MARK: Scripture Duel challenges, Amendment 1 (DUEL-CHALLENGE-CONTRACT.md A1.2)

    /// The result batch names the new result in the counter update ("last"), so the rules can tell a real result from a
    /// bare bump of `players`.
    func testDuelResultNamesTheNewResultInTheCounterUpdate() throws {
        let s = try source("Sources/Screens/DuelChallengeView.swift")
        XCTAssertTrue(s.contains(#".update(DuelChallenge.docPath(e.cid), ["last": .string(e.myPid)], increments: ["players": 1])"#))
        XCTAssertFalse(s.contains(#".update(DuelChallenge.docPath(e.cid), [:], increments: ["players": 1])"#), "the old counter-only bump")
        // The host's hide proof carries the creator token, whose SHA-256 is the challenge's `ah` (A1.1).
        XCTAssertTrue(s.contains(#"["t": .string(token)]"#))
        let e = DuelChallengeEntry.make(code: "K7M2QX9HTW4P", host: true)
        XCTAssertEqual(e.myPid.count, 24)
        XCTAssertEqual(DuelChallenge.authorHash(try XCTUnwrap(e.creatorToken)).count, 64)
    }

    // MARK: VoiceOver (QA2-A11Y-1)

    /// A button that shows only an icon says what it does to VoiceOver, in the app's language (an SF Symbol's own name,
    /// such as "xmark" or "pencil", is English and often meaningless).
    func testIconOnlyButtonsHaveAVoiceOverLabel() throws {
        let iconOnly = try NSRegularExpression(pattern: #"label:\s*\{\s*Image\(systemName:\s*"[^"]+"\)[^}]*\}"#)
        let words = try NSRegularExpression(pattern: #"\b(?:T|D|Text|Label)\("#)
        let dir = Self.repoRoot.appendingPathComponent("Sources")
        var found: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            let lines = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8).components(separatedBy: "\n")
            for (i, line) in lines.enumerated() {
                let ns = line as NSString
                guard let m = iconOnly.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
                let label = ns.substring(with: m.range)
                if words.firstMatch(in: label, range: NSRange(location: 0, length: (label as NSString).length)) != nil { continue }
                let near = lines[max(0, i - 2)..<min(lines.count, i + 4)].joined(separator: "\n")
                if near.contains("accessibilityLabel") || near.contains("accessibilityHidden") { continue }
                found.append("Sources/\(path):\(i + 1) \(label)")
            }
        }
        XCTAssertTrue(found.isEmpty, "Add .accessibilityLabel(tr(\"…\")) to:\n" + found.sorted().joined(separator: "\n"))
    }

    // MARK: Kids mode, forgotten PIN (QA2-KIDS-5)

    /// Kids mode reopens at every launch, so a forgotten PIN locked the parent out of the whole app. After the phone's own
    /// lock proves a grown-up, the child's space closes, the PIN is cleared and the next launch opens the grown-up app.
    @MainActor func testForgotPinClosesKidsModeAndClearsThePin() {
        let store = KidsStore.shared, d = UserDefaults.hs
        let hash = d.string(forKey: "kidsPinHash"), salt = d.string(forKey: "kidsPinSalt"), was = store.active
        defer {
            store.active = was
            if let hash { d.set(hash, forKey: "kidsPinHash") } else { d.removeObject(forKey: "kidsPinHash") }
            if let salt { d.set(salt, forKey: "kidsPinSalt") } else { d.removeObject(forKey: "kidsPinSalt") }
        }
        let child = Kids.Profile(id: "qa2", name: "Ava", age: 6, emoji: "🦁")
        store.setPin("4321")
        store.active = child
        XCTAssertEqual(KidsStore.resume(savedId: d.string(forKey: KidsMode.activeKey), kids: [child], pinSet: store.hasPin), child)
        store.forgotPin()
        XCTAssertNil(store.active)
        XCTAssertFalse(KidsMode.active)
        XCTAssertFalse(store.hasPin, "a new PIN is set before a child's space opens again")
        XCTAssertNil(KidsStore.resume(savedId: d.string(forKey: KidsMode.activeKey), kids: [child], pinSet: store.hasPin))
        // The way out is offered only with the phone's own lock, never by default.
        let src = (try? String(contentsOf: Self.repoRoot.appendingPathComponent("Sources/Screens/Kids.swift"), encoding: .utf8)) ?? ""
        XCTAssertTrue(src.contains("if KidsStore.deviceLock {"))
        XCTAssertTrue(src.contains("guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { done(false); return }"))
    }

    // MARK: Kids mode and the update question (QA2-KIDS-6)

    /// "A new version is ready · Update" never shows over a child's space (Update opens the App Store).
    func testUpdateRequiresAvailableTarget() {
        XCTAssertFalse(UpdateCheck.enforce("", current: "1.4.9", latest: "1.4.12"))
        XCTAssertFalse(UpdateCheck.enforce("1.4.13", current: "1.4.9", latest: "1.4.12"))
        XCTAssertFalse(UpdateCheck.enforce("1.4.9", current: "1.4.9", latest: "1.4.12"))
        XCTAssertTrue(UpdateCheck.enforce("1.4.10", current: "1.4.9", latest: "1.4.12"))
    }

    func testUpdateQuestionWaitsUntilKidsModeCloses() {
        XCTAssertTrue(UpdateCheck.asksToUpdate(offered: "1.4.200", required: false, kidsOpen: false))
        XCTAssertFalse(UpdateCheck.asksToUpdate(offered: "1.4.200", required: false, kidsOpen: true))
        XCTAssertFalse(UpdateCheck.asksToUpdate(offered: nil, required: false, kidsOpen: false))
        XCTAssertFalse(UpdateCheck.asksToUpdate(offered: "1.4.200", required: true, kidsOpen: false), "the required screen shows instead")
    }

    // MARK: Verse Memory in Spanish (QA2-ES-2)

    /// Verse Memory showed the KJV words and English book names in Spanish mode (Android's Text translates them): the
    /// verses now go through the table, which has the Reina-Valera for them.
    func testVerseMemoryShowsTheSpanishBible() throws {
        let table = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(table.translate("John 3:16", depth: 0), "Juan 3:16")
        let verses = VerseMemory.all
        XCTAssertGreaterThan(verses.count, 30)
        let spanish = verses.filter { table.translate($0.text, depth: 0) != $0.text }
        XCTAssertGreaterThanOrEqual(spanish.count, verses.count - 2, "nearly every memory verse has its Reina-Valera text")
        let src = try source("Sources/Screens/VerseMemory.swift")
        for use in ["tr(v.ref)", "tr(v.text)", "tr(verse.text).split", "navigationTitle(tr(verse.ref))"] { XCTAssertTrue(src.contains(use), use) }
    }
}
