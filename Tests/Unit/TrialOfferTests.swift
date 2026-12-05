import XCTest
@testable import HolySteps

/// The free week's offer rule: shown only when it was never used on this account, no plan runs, and the server has said
/// it can still start for this account on this phone.
final class TrialOfferTests: XCTestCase {

    // MARK: Free week offer

    func testTrialOfferedOnlyWhenServerSaysAvailable() {
        XCTAssertTrue(AccountStore.trialOffered(trialUsedAt: 0, hasPlan: false, serverAvailable: true))
        // The server hasn't answered yet (or couldn't be reached): no offer, since it might not work.
        XCTAssertFalse(AccountStore.trialOffered(trialUsedAt: 0, hasPlan: false, serverAvailable: nil))
        // This phone (or account) already had a free week.
        XCTAssertFalse(AccountStore.trialOffered(trialUsedAt: 0, hasPlan: false, serverAvailable: false))
    }

    func testNoTrialOfferAfterItWasUsedOrWithAPlan() {
        let used: Int64 = 1_764_806_400_000
        // Tried and expired (or still running): never offered again, whatever the server said before.
        XCTAssertFalse(AccountStore.trialOffered(trialUsedAt: used, hasPlan: false, serverAvailable: true))
        XCTAssertFalse(AccountStore.trialOffered(trialUsedAt: used, hasPlan: true, serverAvailable: true))
        // A plan already running.
        XCTAssertFalse(AccountStore.trialOffered(trialUsedAt: 0, hasPlan: true, serverAvailable: true))
    }

    func testTrialEndsSevenDaysAfterItStarted() {
        let used: Int64 = 1_764_806_400_000
        let end: Date = AccountStore.trialEnd(trialUsedAt: used)
        let expected: TimeInterval = 1_764_806_400 + 7 * 86_400
        XCTAssertEqual(end.timeIntervalSince1970, expected, accuracy: 0.001)
    }
}
