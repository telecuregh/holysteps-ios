import XCTest
@testable import HolySteps

final class PerinatalSafetyTests: XCTestCase {
    private let today = "2026-12-06"

    func testPregnancyAndRecentBirthEnableSaferThresholds() {
        XCTAssertEqual(PerinatalSafety.resolve(goal: "PREGNANT", babyBirths: [], checks: [], today: today).source, .pregnancy)
        XCTAssertEqual(PerinatalSafety.resolve(goal: "TRACK", babyBirths: ["2026-01-01"], checks: [], today: today).source, .recentBirth)
    }

    /// Pregnancy mode (a due date saved, PregnancyMode.shared.on) is pregnant even when the Cycle goal says otherwise,
    /// so blood pressure uses the pregnancy thresholds: 140/90 calls the doctor today, 160/110 is urgent.
    func testPregnancyModeUsesPregnancyThresholds() {
        let status = PerinatalSafety.resolve(goal: "WELLNESS", pregnancyMode: true, babyBirths: [], checks: [], today: today)
        XCTAssertTrue(status.active)
        XCTAssertEqual(status.source, .pregnancy)
        XCTAssertFalse(PerinatalSafety.resolve(goal: "WELLNESS", pregnancyMode: false, babyBirths: [], checks: [], today: today).active)

        XCTAssertEqual(Numbers.judge(.bp, 142, 85, male: false, heightIn: 0, perinatal: status.active)?.band, .high)
        XCTAssertTrue(Numbers.judge(.bp, 142, 85, male: false, heightIn: 0, perinatal: status.active)?.words.hasPrefix("High for pregnancy") ?? false)
        XCTAssertTrue(Numbers.judge(.bp, 130, 92, male: false, heightIn: 0, perinatal: status.active)?.words.hasPrefix("High for pregnancy") ?? false)
        // Outside pregnancy the same 162/95 is "stage 2", not urgent.
        XCTAssertEqual(Numbers.judge(.bp, 162, 95, male: false, heightIn: 0, perinatal: false)?.band, .high)
        XCTAssertEqual(Numbers.judge(.bp, 162, 95, male: false, heightIn: 0, perinatal: status.active)?.band, .urgent)
        XCTAssertEqual(Numbers.judge(.bp, 150, 112, male: false, heightIn: 0, perinatal: status.active)?.band, .urgent)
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
