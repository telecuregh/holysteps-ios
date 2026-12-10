import XCTest
@testable import HolySteps

/// Fixes from the Dec 10 2026 whole-app QA pass (audit/qa/IOS-QA.md).
final class QAFixesTests: XCTestCase {

    // MARK: SOS countdown (QA-SOS-1)

    func testCancelledSosCountdownNeverSends() {
        // A countdown run is still on only while it is the newest run and nobody cancelled it.
        XCTAssertTrue(SafetyModel.sosStillOn(run: 3, current: 3, countdown: 4))
        XCTAssertFalse(SafetyModel.sosStillOn(run: 3, current: 3, countdown: nil), "cancelled")
        // Cancelled, then SOS tapped again within the second: the new run's countdown must not keep the old one alive.
        XCTAssertFalse(SafetyModel.sosStillOn(run: 3, current: 5, countdown: 5), "an older run")
    }

    // MARK: Duel first-launch question (QA-DUEL-2)

    @MainActor func testDuelLinkAnswersTheFirstLaunchQuestion() {
        let d = UserDefaults.standard, k = DuelChallengeFirstLaunch.shownKey
        let was = d.object(forKey: k)
        d.removeObject(forKey: k)
        defer {
            if let was { d.set(was, forKey: k) } else { d.removeObject(forKey: k) }
            TabRouter.shared.quick = nil
        }
        XCTAssertTrue(DeepLinks.open(URL(string: "https://holysteps.org/duel#d=K7M2QX9HTW4P")!))
        XCTAssertTrue(d.bool(forKey: k), "a new install opened from a duel link is never asked to paste one")
    }
}
