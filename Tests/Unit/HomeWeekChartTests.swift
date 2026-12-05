import XCTest
@testable import HolySteps

/// Home's 7-day chart under the hero line (Android's HomeWeekChart): steps against the goal, the gold dot, the letters.
final class HomeWeekChartTests: XCTestCase {

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 15) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @MainActor func testWeekRunsOldestToTodayWithTodaysLiveCount() {
        let now: Date = day(2026, 12, 4)
        let steps: [String: Int] = ["2026-11-28": 2_000, "2026-12-03": 9_000, "2026-12-04": 100]
        let week = HomeWeekChart.days(now: now, todaySteps: 4_321, stepsByDay: steps, manual: [:],
                                      activity: [:], prayed: [], faith: true)
        let keys: [String] = week.map(\.key)
        XCTAssertEqual(keys, ["2026-11-28", "2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04"])
        let counts: [Int] = week.map(\.steps)
        XCTAssertEqual(counts, [2_000, 0, 0, 0, 0, 9_000, 4_321])
    }

    @MainActor func testWalksLoggedByHandFillDaysHealthDoesNotHave() {
        let now: Date = day(2026, 12, 4)
        let manual: [String: Int] = ["2026-12-02": 3_000]
        let week = HomeWeekChart.days(now: now, todaySteps: 0, stepsByDay: [:], manual: manual,
                                      activity: [:], prayed: [], faith: false)
        XCTAssertEqual(week[4].steps, 3_000)
    }

    @MainActor func testGoldDotFollowsTheMode() {
        let now: Date = day(2026, 12, 4)
        let activity: [String: [String]] = [
            "2026-11-29": ["prayerAudio"],
            "2026-12-01": ["sermon"],
            "2026-12-02": ["sleepStory"],
            "2026-12-03": ["walk", "verse", "journal"],
        ]
        let prayed: Set<String> = ["2026-11-30"]
        // Faith: a guided prayer, a sermon, a sleep story or the prayer log (a verse, the journal or a walk don't count).
        let faith = HomeWeekChart.days(now: now, todaySteps: 0, stepsByDay: [:], manual: [:],
                                       activity: activity, prayed: prayed, faith: true)
        let faithDots: [Bool] = faith.map(\.showedUp)
        XCTAssertEqual(faithDots, [false, true, true, true, true, false, false])
        // Wellness: listening only (a guided session or a sleep story).
        let wellness = HomeWeekChart.days(now: now, todaySteps: 0, stepsByDay: [:], manual: [:],
                                          activity: activity, prayed: [], faith: false)
        let wellnessDots: [Bool] = wellness.map(\.showedUp)
        XCTAssertEqual(wellnessDots, [false, true, false, false, true, false, false])
    }

    @MainActor func testBarHeightsAndDaysAtGoal() {
        XCTAssertEqual(HomeWeekChart.barHeight(steps: 0, goal: 8_000), 3, accuracy: 0.001)
        XCTAssertEqual(HomeWeekChart.barHeight(steps: 4_000, goal: 8_000), 15.5, accuracy: 0.001)
        XCTAssertEqual(HomeWeekChart.barHeight(steps: 8_000, goal: 8_000), 28, accuracy: 0.001)
        XCTAssertEqual(HomeWeekChart.barHeight(steps: 20_000, goal: 8_000), 28, accuracy: 0.001)
        let now: Date = day(2026, 12, 4)
        let steps: [String: Int] = ["2026-11-29": 8_000, "2026-12-01": 12_000, "2026-12-02": 7_999]
        let week = HomeWeekChart.days(now: now, todaySteps: 9_000, stepsByDay: steps, manual: [:],
                                      activity: [:], prayed: [], faith: true)
        XCTAssertEqual(HomeWeekChart.daysAtGoal(week, goal: 8_000), 3)
    }

    @MainActor func testWeekdayLettersFollowTheLanguage() {
        // Saturday Nov 28 through Friday Dec 4, 2026.
        let now: Date = day(2026, 12, 4)
        let week = HomeWeekChart.days(now: now, todaySteps: 0, stepsByDay: [:], manual: [:],
                                      activity: [:], prayed: [], faith: true)
        let english: [String] = HomeWeekChart.letters(week, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(english, ["S", "S", "M", "T", "W", "T", "F"])
        let spanish: [String] = HomeWeekChart.letters(week, locale: Locale(identifier: "es_US"))
        XCTAssertEqual(spanish.count, 7)
        XCTAssertEqual(spanish[2], "L")   // lunes
        XCTAssertEqual(spanish[6], "V")   // viernes
    }
}
