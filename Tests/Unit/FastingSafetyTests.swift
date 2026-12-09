import XCTest
@testable import HolySteps

/// Food fasts (12, 16 and 24 hours) are hidden in pregnancy mode and after a birth (Fasting.swift).
final class FastingSafetyTests: XCTestCase {
    func testFoodFastsPausedInPregnancyAndPostpartum() {
        XCTAssertTrue(FastLogic.foodFastsPaused(pregnancyMode: true, goal: "WELLNESS"))
        XCTAssertTrue(FastLogic.foodFastsPaused(pregnancyMode: false, goal: "PREGNANT"))
        XCTAssertTrue(FastLogic.foodFastsPaused(pregnancyMode: false, goal: "POSTPARTUM"))
        XCTAssertFalse(FastLogic.foodFastsPaused(pregnancyMode: false, goal: "WELLNESS"))
        XCTAssertFalse(FastLogic.foodFastsPaused(pregnancyMode: false, goal: "CONCEIVE"))
        XCTAssertFalse(FastLogic.foodFastsPaused(pregnancyMode: false, goal: ""))
    }
}
