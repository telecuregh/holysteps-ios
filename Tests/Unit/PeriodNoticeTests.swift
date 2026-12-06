import XCTest
@testable import HolySteps

/**
 iOS shipped with no period notification of any kind — the one thing a period tracker is actually for. These cover the
 rules, which is where the mistakes live; the scheduling itself is three lines around UNUserNotificationCenter.

 The suppression rules matter more than the happy path. Guessing a date for someone who has just lost a pregnancy, or
 who has told us her cycles are irregular, is worse than saying nothing.
 */
final class PeriodNoticeTests: XCTestCase {

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    /// A last period far enough in the future that both notices are still ahead of "now".
    private func soon(_ daysFromNow: Int) -> String {
        let d = cal.date(byAdding: .day, value: daysFromNow, to: Date())!
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    private func dates(lastPeriod: String, cycleLength: Int = 28, paused: Bool = false,
                       gender: String = "female", lifeStage: String = "CYCLING",
                       irregular: Bool = false) -> (due: Date?, late: Date?) {
        WomenReminders.periodNoticeDates(lastPeriod: lastPeriod, cycleLength: cycleLength, paused: paused,
                                         gender: gender, lifeStage: lifeStage, irregular: irregular,
                                         hour: 9, calendar: cal)
    }

    // MARK: The happy path

    func testBothNoticesAreScheduledForAnUpcomingCycle() {
        // Period started today: due notice at day 26, late notice at day 31. Both ahead of now.
        let r = dates(lastPeriod: soon(0))
        XCTAssertNotNil(r.due)
        XCTAssertNotNil(r.late)
    }

    func testTheDueNoticeComesTwoDaysBeforeTheLateNoticeIsFiveDaysAfterIt() {
        let r = dates(lastPeriod: soon(0))
        guard let due = r.due, let late = r.late else { return XCTFail("expected both notices") }
        let gap = cal.dateComponents([.day], from: due, to: late).day
        XCTAssertEqual(gap, 5, "2 days before expected to 3 days after is a 5-day span")
    }

    func testTheNoticeFiresInTheMorningNotAtMidnight() {
        guard let due = dates(lastPeriod: soon(0)).due else { return XCTFail("expected a due notice") }
        XCTAssertEqual(cal.component(.hour, from: due), 9)
        XCTAssertEqual(cal.component(.minute, from: due), 0)
    }

    func testALongerCycleMovesBothNoticesLater() {
        guard let a = dates(lastPeriod: soon(0), cycleLength: 28).due,
              let b = dates(lastPeriod: soon(0), cycleLength: 35).due else { return XCTFail("expected notices") }
        XCTAssertEqual(cal.dateComponents([.day], from: a, to: b).day, 7)
    }

    // MARK: Suppression — the half that matters

    func testNothingIsGuessedWhilePredictionsArePaused() {
        // Pregnancy-loss support active: the app must not announce an expected period.
        let r = dates(lastPeriod: soon(0), paused: true)
        XCTAssertNil(r.due); XCTAssertNil(r.late)
    }

    func testNothingForAnIrregularCycle() {
        let r = dates(lastPeriod: soon(0), irregular: true)
        XCTAssertNil(r.due); XCTAssertNil(r.late)
    }

    func testNothingOutsideTheCyclingLifeStage() {
        for stage in ["PERIMENOPAUSE", "POSTMENOPAUSE", "PREGNANT"] {
            let r = dates(lastPeriod: soon(0), lifeStage: stage)
            XCTAssertNil(r.due, "\(stage) should get no period notice")
            XCTAssertNil(r.late, "\(stage) should get no period notice")
        }
    }

    func testNothingForANonFemaleProfile() {
        let r = dates(lastPeriod: soon(0), gender: "male")
        XCTAssertNil(r.due); XCTAssertNil(r.late)
    }

    func testCaseDoesNotDecideWhetherSheGetsHerNotice() {
        // The flags come from UserDefaults and have been written in several casings over the app's life.
        let r = dates(lastPeriod: soon(0), gender: "FEMALE", lifeStage: "cycling")
        XCTAssertNotNil(r.due)
    }

    // MARK: Bad input and the past

    func testAPastCycleProducesNoNoticeRatherThanFiringImmediately() {
        // Period started 60 days ago on a 28-day cycle: both dates are long gone.
        let r = dates(lastPeriod: soon(-60))
        XCTAssertNil(r.due); XCTAssertNil(r.late)
    }

    func testMalformedOrImplausibleInputIsRefused() {
        for bad in ["", "not-a-date", "2026-13", "20261201"] {
            let r = dates(lastPeriod: bad)
            XCTAssertNil(r.due, "\(bad) should be refused")
        }
        // Cycle lengths outside the range the app itself accepts.
        XCTAssertNil(dates(lastPeriod: soon(0), cycleLength: 3).due)
        XCTAssertNil(dates(lastPeriod: soon(0), cycleLength: 400).due)
    }
}
