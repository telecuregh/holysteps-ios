import XCTest
@testable import HolySteps

/// The My Cycle hero for teens: ring state, ring sizes, the range text (a range, never one date) and the symptom chips.
final class TeenCycleHeroTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private func day(_ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: 12))! }

    func testStates() {
        let today = day(3, 10)
        XCTAssertEqual(TeenCycleHero.state(starts: [], noFirstYet: true, today: today, calendar: cal), .waitingForFirst)
        XCTAssertEqual(TeenCycleHero.state(starts: [], noFirstYet: false, today: today, calendar: cal), .noneLogged)
        // The day a period starts is day 1.
        XCTAssertEqual(TeenCycleHero.state(starts: [day(3, 10)], noFirstYet: false, today: today, calendar: cal), .day(1))
        XCTAssertEqual(TeenCycleHero.state(starts: [day(2, 1), day(3, 3)], noFirstYet: true, today: today, calendar: cal), .day(8))
        // A start logged in the future never gives day 0 or a negative day.
        XCTAssertEqual(TeenCycleHero.state(starts: [day(3, 20)], noFirstYet: false, today: today, calendar: cal), .day(1))
    }

    func testRingSizes() {
        // One period: the stored length, kept inside the teen range of 21 to 45 days.
        XCTAssertEqual(TeenCycleHero.cycleLength(starts: [day(3, 1)], fallback: 28, calendar: cal), 28)
        XCTAssertEqual(TeenCycleHero.cycleLength(starts: [], fallback: 60, calendar: cal), 45)
        XCTAssertEqual(TeenCycleHero.cycleLength(starts: [], fallback: 14, calendar: cal), 21)
        // Two periods 32 days apart: that gap.
        XCTAssertEqual(TeenCycleHero.cycleLength(starts: [day(1, 1), day(2, 2)], fallback: 28, calendar: cal), 32)
        // The ring never has fewer slots than the day we are on.
        XCTAssertEqual(TeenCycleHero.ringLength(day: 40, cycleLength: 28), 40)
        XCTAssertEqual(TeenCycleHero.ringLength(day: 5, cycleLength: 28), 28)
        XCTAssertEqual(TeenCycleHero.ringPeriod(stored: 9, ring: 5), 5)
        XCTAssertEqual(TeenCycleHero.ringPeriod(stored: 0, ring: 28), 1)
        XCTAssertTrue(TeenCycleHero.stripVisible(length: 45))
        XCTAssertFalse(TeenCycleHero.stripVisible(length: 61))
    }

    func testAverageGap() {
        XCTAssertNil(TeenCycleHero.averageGap(starts: [day(1, 1)], calendar: cal))
        XCTAssertEqual(TeenCycleHero.averageGap(starts: [day(1, 1), day(1, 31), day(3, 3)], calendar: cal), 31)
    }

    func testRangeTextIsARange() {
        let en = Locale(identifier: "en_US")
        XCTAssertEqual(TeenCycleHero.rangeText(from: day(3, 3), to: day(3, 17), calendar: cal, locale: en, english: true), "Mar 3–17")
        XCTAssertEqual(TeenCycleHero.rangeText(from: day(3, 30), to: day(4, 12), calendar: cal, locale: en, english: true), "Mar 30 – Apr 12")
        // Whatever the language, there are two ends.
        let es = TeenCycleHero.rangeText(from: day(3, 3), to: day(3, 17), calendar: cal, locale: Locale(identifier: "es"), english: false)
        XCTAssertTrue(es.contains("–"))
    }

    func testSymptomChipsHaveIconsNotEmoji() {
        XCTAssertEqual(TeenSymptom.all.count, 12)
        XCTAssertEqual(TeenSymptom.words("😣 Cramps"), "Cramps")
        XCTAssertEqual(TeenSymptom.words("Ánimo bajo"), "Ánimo bajo")
        XCTAssertEqual(TeenSymptom.words("Cramps"), "Cramps")
        for s in TeenSymptom.all {
            XCTAssertFalse(s.symbol.isEmpty)
            XCTAssertFalse(s.symbol.contains("sparkle"), "no sparkle icons")
        }
        // The saved keys stay the ones the adult list uses, so the history reads the same.
        for s in TeenSymptom.all { XCTAssertTrue(CycleLog.common.contains(s.key), s.key) }
    }
}
