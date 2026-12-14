import XCTest
@testable import HolySteps

final class HealthTruthTests: XCTestCase {
    func testStepReceiptSeparatesMeasuredAndEnteredSteps() {
        let receipt = HealthTruth.stepReceipt(health: 7_000, manual: 1_000, sources: ["Apple Watch", "iPhone"])
        XCTAssertTrue(receipt.title.contains("steps used today"))
        XCTAssertTrue(receipt.detail.contains("one combined total"))
        XCTAssertTrue(receipt.detail.contains("entered"))
    }

    func testSleepReceiptSaysOverlapIsCountedOnce() {
        let receipt = HealthTruth.sleepReceipt(minutes: 425, sources: ["Oura"])
        XCTAssertTrue(receipt?.contains("7h 5m") == true)
        XCTAssertTrue(receipt?.contains("counted once") == true)
    }
}
