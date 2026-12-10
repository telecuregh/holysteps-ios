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
}
