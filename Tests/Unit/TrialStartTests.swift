import XCTest
@testable import HolySteps

/// The free week starts by itself only when it was never used on this account, no plan runs, and the server has said
/// it can still start for this account on this phone. Nothing offers it.
final class TrialStartTests: XCTestCase {

    // MARK: Automatic start

    func testStartsOnlyWhenServerSaysAvailable() {
        XCTAssertTrue(AccountStore.shouldStartTrial(trialUsedAt: 0, hasPlan: false, serverAvailable: true))
        // The server hasn't answered yet (or couldn't be reached): not started; asked again next time.
        XCTAssertFalse(AccountStore.shouldStartTrial(trialUsedAt: 0, hasPlan: false, serverAvailable: nil))
        // This phone (or account) already had a free week.
        XCTAssertFalse(AccountStore.shouldStartTrial(trialUsedAt: 0, hasPlan: false, serverAvailable: false))
    }

    func testNeverStartsAgainAfterItWasUsedOrWithAPlan() {
        let used: Int64 = 1_764_806_400_000
        // Tried and expired (or still running): never started again, whatever the server said before.
        XCTAssertFalse(AccountStore.shouldStartTrial(trialUsedAt: used, hasPlan: false, serverAvailable: true))
        XCTAssertFalse(AccountStore.shouldStartTrial(trialUsedAt: used, hasPlan: true, serverAvailable: true))
        // A plan already running.
        XCTAssertFalse(AccountStore.shouldStartTrial(trialUsedAt: 0, hasPlan: true, serverAvailable: true))
    }

    func testTrialEndsSevenDaysAfterItStarted() {
        let used: Int64 = 1_764_806_400_000
        let end: Date = AccountStore.trialEnd(trialUsedAt: used)
        let expected: TimeInterval = 1_764_806_400 + 7 * 86_400
        XCTAssertEqual(end.timeIntervalSince1970, expected, accuracy: 0.001)
    }

    func testFirstWeekCountsFromTheTrialStart() {
        // Before the free week starts: the day HolySteps was first opened.
        XCTAssertEqual(FirstWeek.startKey(installed: "2026-11-20", trialUsedAt: 0), "2026-11-20")
        // Once it has started: its own first day (Android's FirstWeek.dayOf(trialUsedAt)).
        let started: Date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 15))!
        let ms: Int64 = Int64(started.timeIntervalSince1970 * 1000)
        XCTAssertEqual(FirstWeek.startKey(installed: "2026-11-20", trialUsedAt: ms), "2026-12-02")
    }
}
