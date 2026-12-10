import XCTest
@testable import HolySteps

/// Year in Review (QA-PAR-1; Android YearReviewTest).
final class YearReviewTests: XCTestCase {
    // MARK: Year in Review (QA-PAR-1)

    func testYearReviewWindow() {
        XCTAssertNil(YearReview.reviewYear("2026-11-20"))
        XCTAssertNil(YearReview.reviewYear("2026-12-14"))
        XCTAssertEqual(YearReview.reviewYear("2026-12-15"), 2026)
        XCTAssertEqual(YearReview.reviewYear("2026-12-31"), 2026)
        XCTAssertEqual(YearReview.reviewYear("2027-01-01"), 2026)
        XCTAssertEqual(YearReview.reviewYear("2027-01-31"), 2026)
        XCTAssertNil(YearReview.reviewYear("2027-02-01"))
        XCTAssertNil(YearReview.reviewYear("nonsense"))
        XCTAssertTrue(YearReviewHomeCard.shows("2026-12-20", uiTest: false))
        XCTAssertFalse(YearReviewHomeCard.shows("2026-12-20", uiTest: true), "UI tests never see it")
        XCTAssertFalse(YearReviewHomeCard.shows("2026-12-10", uiTest: false))
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ cal: Calendar) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
    }

    private func prayer(_ text: String, created: Date, answeredAt: Date? = nil, testimony: String = "") -> PrayerItem {
        var p = PrayerItem(text: text)
        p.created = created
        if let answeredAt { p.answered = true; p.answeredAt = answeredAt }
        p.testimony = testimony
        return p
    }

    func testYearReviewCountsOnlyTheYear() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let ms = { (y: Int, m: Int, d: Int) in Int64(self.date(y, m, d, cal).timeIntervalSince1970 * 1000) }
        let prayers = [
            prayer("Mom's surgery", created: date(2026, 2, 1, cal), answeredAt: date(2026, 2, 10, cal), testimony: "Home in two days"),
            prayer("New job", created: date(2026, 6, 1, cal), answeredAt: date(2026, 7, 1, cal)),
            prayer("Old one", created: date(2025, 6, 1, cal), answeredAt: date(2025, 7, 1, cal)),
            prayer("Still waiting", created: date(2026, 9, 1, cal)),
        ]
        let highlights = [
            Highlight(book: "Psalms", ch: 23, v: 1, color: .GOLD, text: "The Lord is my shepherd", translation: "KJV", atMs: ms(2026, 3, 1), note: "Dad's verse"),
            Highlight(book: "John", ch: 3, v: 16, color: .GOLD, text: "For God so loved", translation: "KJV", atMs: ms(2026, 8, 1)),
            Highlight(book: "Genesis", ch: 1, v: 1, color: .GOLD, text: "In the beginning", translation: "KJV", atMs: ms(2025, 8, 1)),
        ]
        let s = YearReview.compute(
            year: 2026,
            activeDays: ["2026-03-01", "2026-03-02", "2025-12-31"],
            stepHistory: ["2026-05-01": 10_000, "2026-05-02": 4_000, "2025-12-31": 99_999],
            prayers: prayers, highlights: highlights,
            quizLog: ["2026-12-01": 3, "2026-12-02": 2, "2025-12-30": 3],
            readingDay: 41, adventDays: 2, calendar: cal)
        XCTAssertEqual(s.prayerDays, 2)
        XCTAssertEqual(s.steps, 14_000)
        XCTAssertEqual(s.km, 14_000 * 0.762 / 1000, accuracy: 0.0001)
        XCTAssertEqual(s.bestDay, "2026-05-01")
        XCTAssertEqual(s.bestDaySteps, 10_000)
        XCTAssertEqual(s.prayersPlanted, 3)
        XCTAssertEqual(s.prayersAnswered, 2)
        XCTAssertEqual(s.answeredExample?.text, "Mom's surgery", "the answer with a story")
        XCTAssertEqual(s.highlights, 2)
        XCTAssertEqual(s.verseToKeep?.ref.hasSuffix("23:1"), true, "the verse with a note")
        XCTAssertEqual(s.quizCorrect, 5)
        XCTAssertEqual(s.quizDays, 2)
        XCTAssertEqual(s.bibleDays, 40)
        XCTAssertEqual(s.adventDays, 2)
        XCTAssertTrue(s.worthShowing)
    }

    func testYearReviewWithNothingThisYear() {
        let empty = YearReview.compute(year: 2026, activeDays: [], stepHistory: [:], prayers: [], highlights: [], quizLog: [:],
                                       readingDay: 1, adventDays: 0)
        XCTAssertFalse(empty.worthShowing)
        XCTAssertNil(empty.bestDay)
        XCTAssertNil(empty.answeredExample)
        XCTAssertEqual(empty.bibleDays, 0)
        // Steps alone count once they pass 10,000 for the year.
        let walker = YearReview.compute(year: 2026, activeDays: [], stepHistory: ["2026-04-01": 10_001], prayers: [], highlights: [],
                                        quizLog: [:], readingDay: 1, adventDays: 0)
        XCTAssertTrue(walker.worthShowing)
        // Without a story, the latest answer is the example.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let two = YearReview.compute(year: 2026, activeDays: [], stepHistory: [:],
                                     prayers: [prayer("First", created: date(2026, 1, 5, cal), answeredAt: date(2026, 2, 1, cal)),
                                               prayer("Later", created: date(2026, 1, 6, cal), answeredAt: date(2026, 11, 1, cal))],
                                     highlights: [], quizLog: [:], readingDay: 1, adventDays: 0, calendar: cal)
        XCTAssertEqual(two.answeredExample?.text, "Later")
    }

    func testYearReviewLinesHaveSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_kidsyear.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for en in ["Your Year with God", "Your year in review is ready", "Look back on {0}: every prayer, step and answer.",
                   "Advent days you prayed"] {
            let es = try XCTUnwrap(table[en], en)
            XCTAssertNotEqual(es, en, en)
        }
        I18n.shared.setChoice(.es)
        defer { I18n.shared.setChoice(.system) }
        XCTAssertEqual(tr("Look back on 2026: every prayer, step and answer."), "Mira hacia atrás en 2026: cada oración, cada paso y cada respuesta.")
    }
}
