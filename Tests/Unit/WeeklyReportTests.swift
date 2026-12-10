import XCTest
@testable import HolySteps

/// The weekly whole-person report (Android's WeeklyReportTest, same cases): what helps is found from the person's own
/// days, short sleep becomes the focus, and an empty week says so honestly.
final class WeeklyReportTests: XCTestCase {
    private let today = "2026-11-12"
    private func d(_ n: Int) -> String { WeeklyReport.plusDays(today, -n) }
    private func input(faith: Bool = true, steps: [String: Int] = [:], checkIns: [CheckIn] = [], coach: Set<String> = []) -> WeeklyReport.Input {
        WeeklyReport.Input(today: today, faith: faith, stepGoal: 8000, stepHistory: steps, checkIns: checkIns, coachDays: coach)
    }

    func testDayKeysCountWholeDays() {
        XCTAssertEqual(WeeklyReport.plusDays("2026-03-08", 1), "2026-03-09")     // across the US clock change
        XCTAssertEqual(WeeklyReport.plusDays("2026-01-01", -1), "2025-12-31")
        XCTAssertEqual(WeeklyReport.daysBetween("2026-11-01", "2026-11-12"), 11)
        XCTAssertEqual(WeeklyReport.hm(425), "7h 05m")
    }

    func testFindsWhatHelps() {
        let light = Set(stride(from: 0, to: 28, by: 2).map { d($0) })
        let checkIns = (0..<28).map { n in CheckIn(date: d(n), mood: light.contains(d(n)) ? 4 : 3, energy: 3, clarity: 3, peace: 4, sleep: "") }
        var i = input(steps: Dictionary(uniqueKeysWithValues: (0..<14).map { (d($0), 6000 + $0 * 100) }), checkIns: checkIns)
        i.lightDays = light; i.prayerStreak = 5
        let r = WeeklyReport.build(i)
        XCTAssertTrue(r.hasEnough)
        XCTAssertTrue(r.helps.contains { $0.hasPrefix("Morning light lifts you") })
        XCTAssertEqual(r.sections.map(\.title), ["Body", "Mind", "Faith"])
        XCTAssertFalse(r.focus.isEmpty)
        XCTAssertTrue(r.sections[2].lines.contains("Prayer streak: 5 days."))
    }

    func testShortSleepBecomesTheFocusAndEmptyIsHonest() {
        var i = input(faith: false)
        i.sleepByDay = Dictionary(uniqueKeysWithValues: (0..<7).map { (d($0), 330) })
        let r = WeeklyReport.build(i)
        XCTAssertTrue(r.focus.contains("protect your sleep"))
        XCTAssertTrue(r.focus.contains("wind-down"))
        XCTAssertEqual(r.sections.first?.lines.first, "Sleep: 5h 30m a night on average (0 nights of 7 hours or more).")
        let empty = WeeklyReport.build(input(faith: false))
        XCTAssertFalse(empty.hasEnough)
        XCTAssertTrue(empty.helps.isEmpty)
        XCTAssertTrue(empty.sections.isEmpty)
    }

    func testWellnessModeSaysPeaceNotFaith() {
        let checkIns = (0..<3).map { CheckIn(date: d($0), mood: 4, energy: 4, clarity: 4, peace: 5, sleep: "") }
        var i = input(faith: false, checkIns: checkIns); i.prayerStreak = 9
        let r = WeeklyReport.build(i)
        XCTAssertEqual(r.sections.last?.title, "Peace")
        XCTAssertEqual(r.sections.last?.lines, ["Inner peace: 5.0/5."])
    }

    func testStepsCompareWithLastWeekAndGoal() {
        var steps: [String: Int] = [:]
        for n in 0..<7 { steps[d(n)] = 9000 }
        for n in 7..<14 { steps[d(n)] = 7000 }
        let r = WeeklyReport.build(input(steps: steps))
        XCTAssertEqual(r.sections.first?.lines, ["Steps: about 9,000 a day, up 2,000 on last week.", "Goal reached on 7 of 7 days."])
    }

    func testActivityCountsTheLastSevenDaysOnly() {
        let a = WeeklyReport.activity(sessions: [d(0): ["STRENGTH:20", "YOGA:15"], d(3): ["CARDIO:30"], d(9): ["STRENGTH:40"]],
                                      walkMinutesByDay: [d(1): 25, d(10): 60], today: today)
        XCTAssertEqual(a.minutes, 75)
        XCTAssertEqual(a.strengthDays, 1)
        var i = input(); i.activeMinutes = 160; i.strengthDays = 2
        XCTAssertEqual(WeeklyReport.build(i).sections.first?.lines,
                       ["Active minutes: 160, past the 150 a week guidelines recommend.", "Strength days: 2, the 2 a week guidelines recommend."])
    }

    func testCompareNeedsThreeDaysEachSide() {
        let days = (0..<6).map { d($0) }
        XCTAssertNil(WeeklyReport.compare(days, [d(0), d(1)], { _ in 3 }))
        let r = WeeklyReport.compare(days, [d(0), d(1), d(2)], { $0 == self.d(0) || $0 == self.d(1) || $0 == self.d(2) ? 4 : 2 })
        XCTAssertEqual(r?.with, 4); XCTAssertEqual(r?.without, 2)
        XCTAssertEqual(WeeklyReport.wakeDays(listenedEvenings: ["2026-11-10"]), ["2026-11-11"])
    }

    /// Every line the report can show has Spanish (Resources/ios_es_parity.json).
    func testReportLinesHaveSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_parity.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for key in ["The whole you", "What helps you", "Your focus", "Unlock what helps you", "Body", "Sleep", "Mind", "Faith", "Peace",
                    "Goal reached on {0} of {1} days.", "Workouts: {0} this week.", "Your mood is brighter than last week.",
                    "This week: a little more movement. Add one 10-minute walk a day, ideally in the morning light."] {
            XCTAssertNotNil(es[key], key)
        }
    }
}
