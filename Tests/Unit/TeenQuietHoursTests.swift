import XCTest
@testable import HolySteps

/// Teen Mode's notifications (NY SAFE for Kids, CA AB 1709, teen-features.md §2.6): nothing from 10 pm to 6 am, no
/// engagement pushes at any hour, only reminders the teen set. Also the gentle streak, the honest cycle range, the
/// no-map walk card numbers and the Spanish lines.
final class TeenQuietHoursTests: XCTestCase {
    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func at(_ h: Int, _ m: Int = 0, day: Int = 10) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))! }

    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    func testQuietHoursAreTenToSix() {
        XCTAssertTrue(TeenQuiet.isQuiet(hour: 22, minute: 0))
        XCTAssertTrue(TeenQuiet.isQuiet(hour: 23, minute: 59))
        XCTAssertTrue(TeenQuiet.isQuiet(hour: 0, minute: 0))
        XCTAssertTrue(TeenQuiet.isQuiet(hour: 5, minute: 59))
        XCTAssertFalse(TeenQuiet.isQuiet(hour: 6, minute: 0))
        XCTAssertFalse(TeenQuiet.isQuiet(hour: 21, minute: 59))
        XCTAssertFalse(TeenQuiet.isQuiet(hour: 12, minute: 0))
        XCTAssertTrue(TeenQuiet.isQuiet(at(22, 30), calendar: cal))
        XCTAssertFalse(TeenQuiet.isQuiet(at(7), calendar: cal))
    }

    func testOnlyTeenSetRemindersOutsideQuietHoursAreKept() {
        // The teen's own reminder at 8 pm stays; the same one at 10:30 pm or 5 am doesn't.
        XCTAssertTrue(TeenQuiet.keeps(id: "daily", fireDate: at(20), calendar: cal))
        XCTAssertFalse(TeenQuiet.keeps(id: "daily", fireDate: at(22, 30), calendar: cal))
        XCTAssertFalse(TeenQuiet.keeps(id: "bedtime", fireDate: at(5), calendar: cal))
        // Engagement pushes never, at any hour.
        for id in ["dayNudge.walk", "rhythm.prayer", "weeklyRecap", "planEnding", "streak.lost", "comeback.1", "duel.turn", "league.week"] {
            XCTAssertFalse(TeenQuiet.keeps(id: id, fireDate: at(12), calendar: cal), id)
        }
        // The wake-up alarm the teen set is an alarm, not a notification.
        XCTAssertTrue(TeenQuiet.keeps(id: "wake", fireDate: at(5, 30), calendar: cal))
        // A notification that arrives in quiet hours isn't shown.
        XCTAssertFalse(TeenQuiet.presents(id: "remote", now: at(23), calendar: cal))
        XCTAssertTrue(TeenQuiet.presents(id: "remote", now: at(9), calendar: cal))
    }

    func testPendingRemindersAreTrimmedForTeens() {
        let pending: [(id: String, next: Date?)] = [
            ("daily", at(8)), ("bedtime", at(22, 15)), ("listen.morning", at(6, 30)), ("dayNudge.stretch", at(10)),
            ("selfcare.water", at(3)), ("wake", at(5, 45)), ("sermon", nil),
        ]
        let drops = Set(NotificationBudget.teenDrops(pending, calendar: cal))
        XCTAssertEqual(drops, ["bedtime", "dayNudge.stretch", "selfcare.water"])
    }

    func testGentleStreakForgivesOneDayAndSellsNothing() {
        let today = at(12, day: 20)
        func key(_ d: Int) -> String { AppStore.dayKey(cal.date(byAdding: .day, value: -d, to: today)!) }
        // Today, yesterday, (missed), 3 and 4 days ago: one missed day is covered by grace.
        XCTAssertEqual(GentleStreak.count(days: [key(0), key(1), key(3), key(4)], today: today, calendar: cal), 4)
        // Two missed days in a row start a new count, quietly.
        XCTAssertEqual(GentleStreak.count(days: [key(0), key(3), key(4)], today: today, calendar: cal), 1)
        // Not yet today: yesterday's count still shows.
        XCTAssertEqual(GentleStreak.count(days: [key(1), key(2)], today: today, calendar: cal), 2)
        XCTAssertEqual(GentleStreak.count(days: [], today: today, calendar: cal), 0)
    }

    func testTeenCycleRangeIsHonest() {
        let a = at(12, day: 1)
        XCTAssertNil(TeenCycleRange.next(starts: [a], calendar: cal), "no prediction from one period")
        let b = cal.date(byAdding: .day, value: 28, to: a)!
        let r = TeenCycleRange.next(starts: [a, b], calendar: cal)
        XCTAssertNotNil(r)
        XCTAssertEqual(cal.dateComponents([.day], from: b, to: r!.from).day, 21)
        XCTAssertEqual(cal.dateComponents([.day], from: b, to: r!.to).day, 35)
        // Long first cycles stay inside the teen range (21 to 45 days).
        let c = cal.date(byAdding: .day, value: 44, to: b)!
        let r2 = TeenCycleRange.next(starts: [a, b, c], calendar: cal)!
        XCTAssertLessThanOrEqual(cal.dateComponents([.day], from: c, to: r2.to).day!, 45)
        XCTAssertGreaterThanOrEqual(cal.dateComponents([.day], from: c, to: r2.from).day!, 21)
        XCTAssertEqual(TeenCycleRange.redFlags.count, 6)
    }

    /// The share card has steps, minutes and distance only, rounded; nothing about where or when.
    func testWalkCardNumbersOnly() {
        func walk(_ h: Int, steps: Int, meters: Int, sec: Int) -> WalkRecord {
            WalkRecord(id: UUID().uuidString, start: at(h), end: at(h, 30), outdoor: true, planId: "free", activeSec: sec, stillSec: 0,
                       distanceM: meters, steps: steps, bandSec: [0, 0, sec, 0, 0], avgKmh: 5, kcal: 120,
                       route: [], prayer: true)
        }
        let n = TeenWalkCard.numbers(walks: [walk(11, steps: 2345, meters: 1609, sec: 1200), walk(12, steps: 1000, meters: 1609, sec: 600)],
                                     day: AppStore.dayKey(at(11)), km: false)
        XCTAssertEqual(n.steps, 3300)
        XCTAssertEqual(n.minutes, 30)
        XCTAssertEqual(n.distance, "2.0 mi")
        let msg = TeenShareWithParentView.message(plan: "Wednesday night group")
        XCTAssertTrue(msg.contains("Teen Mode"))
        XCTAssertTrue(msg.contains("https://holysteps.org/get"))
    }

    /// Every Teen Mode line has Spanish, loads through I18n, and gives no phone number.
    func testTeenLinesHaveSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_teen.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertGreaterThan(table.count, 150)
        I18n.shared.setChoice(.es)
        for (en, es) in table where !en.contains("{0}") {
            XCTAssertFalse(es.trimmingCharacters(in: .whitespaces).isEmpty, en)
            XCTAssertEqual(I18n.shared.tr(en), es, "loaded by I18n: \(en)")
        }
        for line in [TeenHelp.talk, TeenHelp.danger, TeenHelp.crisis, TeenHelp.crisisDanger, TeenHelp.crisisTeen, TeenHelp.pregnancy,
                     "What's in Teen Mode?", "Not in Teen Mode", "My Cycle", "Awaiting medical review"] {
            XCTAssertNotEqual(I18n.shared.tr(line), line, line)
        }
        let all = (Array(table.keys) + Array(table.values)).joined(separator: "\n")
        let range = NSRange(location: 0, length: (all as NSString).length)
        XCTAssertNil(NoHotlineTests.hotline.firstMatch(in: all, range: range), "a number in the Teen Mode lines")
    }

    /// The bundled teen content loads (whatever packs this build has), is all marked for teens, and gives no number.
    func testBundledTeenContentLoads() throws {
        var found = 0
        for pack in TeenContent.allPackNames {
            for lang in ["en", "es"] {
                guard let data = Bundle.main.resourceData(TeenContent.fileName(pack, lang)) else { continue }
                found += 1
                let text = String(decoding: data, as: UTF8.self)
                let range = NSRange(location: 0, length: (text as NSString).length)
                XCTAssertNil(NoHotlineTests.hotline.firstMatch(in: text, range: range), "\(pack) \(lang) gives a number")
                let any = TeenContent.narrated(pack, lang: lang) != nil || TeenContent.cards(pack, lang: lang) != nil
                    || TeenContent.days(pack, lang: lang) != nil || (pack == TeenContent.sermonTopicsPack && TeenContent.topics(lang: lang) != nil)
                XCTAssertTrue(any, "\(pack) \(lang) doesn't load")
            }
        }
        XCTAssertGreaterThan(found, 0)
        if let g = TeenContent.narrated(TeenContent.gracePack, lang: "en") {
            for s in g.studies { if let d = s.day { XCTAssertEqual(s.free, d <= 7, "Grace day \(d): days 1–7 free, then Faith") } }
        }
    }
}
