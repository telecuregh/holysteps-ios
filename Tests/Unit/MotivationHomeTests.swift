import XCTest
import Foundation
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// The Home motivation card's choice (MotivationHome.swift): same message as the widget, off when the switch is off, closed
/// for the day, no faith wording in Wellness mode, nothing in Teen Mode. Also built on its own with the Swift toolchain on Linux.
final class MotivationHomeTests: XCTestCase {
    private func library() throws -> MotivationLibrary {
        #if LOGIC_CHECK
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("motivation_v1.json")
        return try XCTUnwrap(MotivationLibrary.decode(Data(contentsOf: url)))
        #else
        return try XCTUnwrap(MotivationLibrary.bundled())
        #endif
    }
    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/New_York")!; return c }
    private func date(_ h: Int, day: Int = 17) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: 5))! }

    func testOffGivesNoCard() throws {
        let lib = try library()
        XCTAssertNil(MotivationHome.card(library: lib, on: false, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: date(9), dismissedDay: nil, calendar: cal))
        XCTAssertNil(MotivationHome.card(library: lib, on: true, chosenTopics: [], faith: true, teen: false, lang: "en", date: date(9), dismissedDay: nil, calendar: cal))
        XCTAssertNil(MotivationHome.card(library: nil, on: true, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: date(9), dismissedDay: nil, calendar: cal))
    }

    func testSameMessageAsTheWidget() throws {
        let lib = try library()
        let topics = ["strength", "rest", "hope"]
        for h in [6, 13, 20, 2] {
            let d = date(h)
            let (slot, day) = MotivationPicker.slotNow(d, calendar: cal)
            let want = MotivationPicker.pick(lib, topics: lib.effectiveTopics(chosen: topics, faith: true, teen: false), counter: MotivationPicker.slotIndex(slot, day: day))
            let card = MotivationHome.card(library: lib, on: true, chosenTopics: topics, faith: true, teen: false, lang: "de", date: d, dismissedDay: nil, calendar: cal)
            XCTAssertEqual(card?.id, want?.id)
            XCTAssertEqual(card?.text, want.map { MotivationLibrary.text($0.text, "de") })
            XCTAssertEqual(card?.day, day)
        }
    }

    func testClosedForTheDayComesBackTomorrow() throws {
        let lib = try library()
        let today = MotivationPicker.dayNumber(date(9), calendar: cal)
        XCTAssertNil(MotivationHome.card(library: lib, on: true, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: date(9), dismissedDay: today, calendar: cal))
        XCTAssertNil(MotivationHome.card(library: lib, on: true, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: date(20), dismissedDay: today, calendar: cal))
        XCTAssertNotNil(MotivationHome.card(library: lib, on: true, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: date(9, day: 18), dismissedDay: today, calendar: cal))
        // The hours after midnight still belong to the evening before.
        let late = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 1))!
        XCTAssertNil(MotivationHome.card(library: lib, on: true, chosenTopics: ["strength"], faith: true, teen: false, lang: "en", date: late, dismissedDay: today, calendar: cal))
    }

    func testWellnessModeShowsNoFaithTopicOrWording() throws {
        let lib = try library()
        let faithIds = Set(lib.topics.filter(\.faith).map(\.id))
        // Only faith topics chosen, Faith off: nothing at all.
        XCTAssertNil(MotivationHome.card(library: lib, on: true, chosenTopics: Array(faithIds), faith: false, teen: false, lang: "en", date: date(9), dismissedDay: nil, calendar: cal))
        let banned = try NSRegularExpression(pattern: #"\b(god|lord|jesus|christ|pray|prayer|bible|scripture|faith|psalm|spirit|church|heaven|amen|gospel|dios|se[ñn]or|oraci[óo]n|gott|herr|gebet|beten|glaube|preghiera|fede|signore)\b"#, options: .caseInsensitive)
        for lang in MotivationLibrary.languages {
            for day in 1...28 { for h in [6, 13, 20] {
                guard let c = MotivationHome.card(library: lib, on: true, chosenTopics: lib.topics.map(\.id), faith: false, teen: false, lang: lang, date: date(h, day: day), dismissedDay: nil, calendar: cal) else { return XCTFail("no card") }
                let m = lib.messages.first { $0.id == c.id }!
                XCTAssertFalse(faithIds.contains(m.topic))
                let t = c.text + " " + c.footer
                XCTAssertNil(banned.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), t)
                XCTAssertFalse(c.quoted)
            } }
        }
    }

    func testTeenModeShowsNoCard() throws {
        XCTAssertNil(MotivationHome.card(library: try library(), on: true, chosenTopics: ["strength"], faith: true, teen: true, lang: "en", date: date(9), dismissedDay: nil, calendar: cal))
    }
}
