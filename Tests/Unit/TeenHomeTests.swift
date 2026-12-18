import XCTest
@testable import HolySteps

/// Teen Mode's Home (the owner's Dec 10 design): the four tiles for a girl or a boy in Faith or Wellness mode, the
/// "More for you" chips that keep everything teens had on Home, the day count's words, the greeting, the verse's place
/// in the Bible for the bookmark, and Spanish for every new line.
final class TeenHomeTests: XCTestCase {
    private typealias L = TeenHomeLayout
    private let same: (String) -> String = { (s: String) -> String in s }

    func testTilesForGirlsAndBoysInFaithAndWellness() {
        XCTAssertEqual(L.tiles(female: true, faith: true), [.cycle, .bodyMind, .sleep, .sermons])
        XCTAssertEqual(L.tiles(female: false, faith: true), [.bodyMind, .sleep, .sermons, .walk])
        XCTAssertEqual(L.tiles(female: true, faith: false), [.cycle, .bodyMind, .sleep, .walk])
        XCTAssertEqual(L.tiles(female: false, faith: false), [.bodyMind, .sleep, .walk, .phoneFast])
        for female in [true, false] {
            for faith in [true, false] {
                let t = L.tiles(female: female, faith: faith)
                XCTAssertEqual(t.count, 4, "the grid stays full")
                XCTAssertEqual(Set(t).count, 4, "no tile twice")
                XCTAssertEqual(t.contains(.cycle), female, "My Cycle is for girls only")
                XCTAssertEqual(t.contains(.sermons), faith, "Teen Sermons only in Faith mode")
            }
        }
    }

    func testNothingTeensHadOnHomeDisappears() {
        for female in [true, false] {
            for faith in [true, false] {
                let tiles = L.tiles(female: female, faith: faith)
                let chips = L.chips(tiles: tiles)
                let shown = Set(tiles + chips + L.smallTiles)
                for p: L.Place in [.walk, .phoneFast, .seasons, .exam, .everything, .bodyMind, .sleep, .bible, .prayerList, .sleepSounds] {
                    XCTAssertTrue(shown.contains(p), "\(p) is gone (female \(female), faith \(faith))")
                }
                XCTAssertTrue(Set(tiles).isDisjoint(with: chips), "a chip repeats a tile")
            }
        }
        XCTAssertEqual(L.chips(tiles: L.tiles(female: true, faith: true)), [.walk, .phoneFast, .seasons, .exam, .everything, .search])
        XCTAssertEqual(L.chips(tiles: L.tiles(female: false, faith: false)), [.seasons, .exam, .everything, .search])
        XCTAssertEqual(L.smallTiles, [.bible, .prayerList, .sleepSounds])
    }

    func testTitlesFollowFaithMode() {
        XCTAssertEqual(L.title(.walk, faith: true), "Walk & Pray")
        XCTAssertEqual(L.title(.walk, faith: false), "Walk challenge")
        XCTAssertEqual(L.todayTitle(faith: true), "Today: Grace for Teens")
        XCTAssertEqual(L.todayTitle(faith: false), "Today: A short reset")
        XCTAssertEqual(L.subtitle(.cycle), "Log period & mood • On-device")
        XCTAssertEqual(L.subtitle(.walk), "14 days, 15–30 minutes")
        // Every tile has a line under its title; no icon is an emoji or a sparkle.
        let tileKinds: [L.Place] = L.tiles(female: true, faith: true) + [L.Place.walk, L.Place.phoneFast]
        for p in L.Place.allCases {
            if tileKinds.contains(p) { XCTAssertNotNil(L.subtitle(p), "\(p)") }
            XCTAssertFalse(L.symbol(p).contains("sparkle"), "\(p)")
            XCTAssertTrue(L.symbol(p).unicodeScalars.allSatisfy { $0.isASCII }, "\(p)")
        }
    }

    func testDayCountWords() {
        XCTAssertEqual(L.streakText(0, translate: same), "0 days showing up")
        XCTAssertEqual(L.streakText(1, translate: same), "1 day showing up")
        XCTAssertEqual(L.streakText(12, translate: same), "12 days showing up")
        let es = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(es.translate("1 day showing up", depth: 0), "1 día presente")
        XCTAssertEqual(es.translate("12 days showing up", depth: 0), "12 días presente")
        XCTAssertEqual(es.translate("Grace days active", depth: 0), "Días de gracia activos")
    }

    func testDayCountComesFromTheGentleStreak() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .current
        let today = Date()
        let day: (Int) -> String = { (back: Int) -> String in AppStore.dayKey(cal.date(byAdding: .day, value: -back, to: today)!) }
        // One day missed is covered by grace; the count keeps going.
        XCTAssertEqual(GentleStreak.count(days: [day(0), day(1), day(3)], today: today, calendar: cal), 3)
        XCTAssertEqual(L.streakText(GentleStreak.count(days: [], today: today, calendar: cal), translate: same), "0 days showing up")
    }

    func testGreeting() {
        XCTAssertEqual(L.greeting(name: "Ava", translate: same), "Hi, Ava")
        XCTAssertEqual(L.greeting(name: "  Ava ", translate: same), "Hi, Ava")
        XCTAssertEqual(L.greeting(name: "", translate: same), "Hi there")
        XCTAssertEqual(L.greeting(name: "   ", translate: same), "Hi there")
        let es = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(es.translate("Hi there", depth: 0), "Hola")
        XCTAssertEqual(es.translate("Hi, {0}", depth: 0), "Hola, {0}")
    }

    /// The bookmark saves each teen verse to the Bible highlights: every reference has a place in the canon.
    func testEveryTeenVerseCanBeSaved() throws {
        for v in DailyVerses.teen {
            let spot = try XCTUnwrap(L.bibleSpot(v.ref), v.ref)
            XCTAssertTrue(Bible.canonNames.contains(spot.book), v.ref)
            XCTAssertGreaterThan(spot.ch, 0)
            XCTAssertGreaterThan(spot.v, 0)
        }
        let psalm = try XCTUnwrap(L.bibleSpot("Psalm 139:14"))
        XCTAssertEqual(psalm.book, "Psalms"); XCTAssertEqual(psalm.ch, 139); XCTAssertEqual(psalm.v, 14)
        let pair = try XCTUnwrap(L.bibleSpot("1 Samuel 16:7"))
        XCTAssertEqual(pair.book, "1 Samuel"); XCTAssertEqual(pair.v, 7)
        XCTAssertEqual(L.bibleSpot("Psalm 121:1-2")?.v, 1)
        XCTAssertNil(L.bibleSpot("Nowhere 1:1"))
        XCTAssertNil(L.bibleSpot("John"))
    }

    func testResetLineChangesDailyAndHasNoFaithWords() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let start = cal.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 12))!
        var seen = Set<String>()
        for i in 0..<L.resetLines.count {
            seen.insert(L.resetLine(cal.date(byAdding: .day, value: i, to: start)!, calendar: cal))
        }
        XCTAssertEqual(seen.count, L.resetLines.count, "a week shows every line once")
        for line in L.resetLines {
            for w in ["god", "pray", "lord", "jesus", "bible", "verse", "amen"] {
                XCTAssertNil(line.lowercased().range(of: w), "\(line) has \(w)")
            }
        }
    }

    /// The Today card on teen Home (owner decision, Dec 18): where its Word step opens, no days in a row, the teen tips
    /// and no plan line; and the older "3–5 minutes" card is gone, so there is one card for today.
    func testTodayCardOnTeenHome() throws {
        XCTAssertEqual(L.todayRoute(word: .reading), .devotional)
        XCTAssertEqual(L.todayRoute(word: .verse), .verse)
        XCTAssertNil(L.todayRoute(word: .thought), "a thought shows on the card itself")
        XCTAssertNotEqual(L.TodayRoute.walk(10), L.TodayRoute.walk(15))
        // Teen Mode never shows days in a row; everyone else sees the count.
        for n in [0, 1, 7, 365] {
            XCTAssertEqual(TodayTeen.shownStreak(n, teen: true), 0)
            XCTAssertEqual(TodayTeen.shownStreak(n, teen: false), n)
        }
        XCTAssertEqual(TodayTeen.shownStreak(-3, teen: false), 0)
        // The day's plan for a teen: their own tips and never a plan line, even after a free week has ended.
        var input = TodayInput(date: "2026-12-18", dayOfYear: 352)
        input.teen = true
        input.freeWeekEnded = true
        input.female = true
        input.access = [.cycle]
        input.cyclePhase = .luteal
        let plan = try XCTUnwrap(buildToday(input))
        XCTAssertNil(plan.upsell)
        XCTAssertTrue(plan.care.tipId.hasPrefix("teen-cycle-luteal-"))
        XCTAssertNotNil(TodayContent.tip(plan.care.tipId))
        input.kids = true
        XCTAssertNil(buildToday(input), "no card in a Kids Profile")

        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        let home = try String(contentsOf: root.appendingPathComponent("Sources/Screens/TeenHome.swift"), encoding: .utf8)
        XCTAssertTrue(home.contains("TodayCard(now: todayNow,"))
        XCTAssertFalse(home.contains("private var todayCard: some View"), "the older card is gone")
        XCTAssertFalse(home.contains("private var startButton: some View"))
        let card = try String(contentsOf: root.appendingPathComponent("Sources/Screens/TodayCard.swift"), encoding: .utf8)
        XCTAssertTrue(card.contains("TodayTeen.shownStreak(today.streak(today: dayKey), teen: input.teen)"))
    }

    /// Spanish for every line teen Home adds (Resources/ios_es_teen.json).
    func testEveryNewLineHasSpanish() throws {
        let entries = I18n.spanishEntries()
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_teen.json"))
        let teenFile = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for line in L.newLines {
            let es = try XCTUnwrap(entries[line], "no Spanish for \"\(line)\"")
            XCTAssertFalse(es.trimmingCharacters(in: .whitespaces).isEmpty, line)
        }
        for line in ["Teen Mode • private on this phone", "Today: Grace for Teens", "Today: A short reset", "Youth Group Code",
                     "Got a code from your youth leader? Enter it here.", "Sleep Sounds", "Teen Sermons"] {
            XCTAssertNotNil(teenFile[line], line)
        }
    }
}
