import XCTest
@testable import HolySteps

final class PerinatalSafetyTests: XCTestCase {
    private let today = "2026-12-06"

    func testPregnancyAndRecentBirthEnableSaferThresholds() {
        XCTAssertEqual(PerinatalSafety.resolve(goal: "PREGNANT", babyBirths: [], checks: [], today: today).source, .pregnancy)
        XCTAssertEqual(PerinatalSafety.resolve(goal: "TRACK", babyBirths: ["2026-01-01"], checks: [], today: today).source, .recentBirth)
    }

    func testBirthEvidenceExpiresAndRejectsFutureDates() {
        XCTAssertFalse(PerinatalSafety.resolve(goal: "TRACK", babyBirths: ["2025-12-05"], checks: [], today: today).active)
        XCTAssertFalse(PerinatalSafety.resolve(goal: "TRACK", babyBirths: ["2026-12-07"], checks: [], today: today).active)
    }

    func testOnlyMothersPostpartumCheckIsPhysicalContext() {
        func check(_ role: Postpartum.Role) -> Postpartum.Check { .init(date: "2026-11-20", role: role, phq: Array(repeating: 0, count: 9), gad: Array(repeating: 0, count: 2)) }
        XCTAssertTrue(PerinatalSafety.resolve(goal: "TRACK", babyBirths: [], checks: [check(.MOM)], today: today).active)
        XCTAssertFalse(PerinatalSafety.resolve(goal: "TRACK", babyBirths: [], checks: [check(.PARTNER)], today: today).active)
    }

    func testUndatedPostpartumModeFailsSafe() {
        let status = PerinatalSafety.resolve(goal: "POSTPARTUM", babyBirths: [], checks: [], today: today)
        XCTAssertTrue(status.active)
        XCTAssertFalse(status.dated)
        XCTAssertEqual(status.source, .undatedPostpartum)
    }
}
