import XCTest
@testable import HolySteps

/// Fixes from the Dec 10 2026 second, deeper QA pass (audit/qa2/IOS.md).
final class QA2FixesTests: XCTestCase {

    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: App Store purchases (QA2-IAP-1)

    /// A purchase the server never confirmed stays unfinished, so StoreKit hands it over again at the next launch and the
    /// plan still switches on; only an answer that settles it finishes the transaction.
    func testServerUnreachableLeavesThePurchaseUnfinished() {
        XCTAssertFalse(StoreKitManager.finishesTransaction(serverStatus: nil), "offline, or no sign-in yet")
        for transient in [401, 408, 429, 500, 502, 503] {
            XCTAssertFalse(StoreKitManager.finishesTransaction(serverStatus: transient), "\(transient)")
        }
        for settled in [200, 201, 400, 403, 409] {
            XCTAssertTrue(StoreKitManager.finishesTransaction(serverStatus: settled), "\(settled)")
        }
    }

    // MARK: Year in Review (QA2-YIR-1)

    /// HolySteps keeps only 120 days of steps; Apple Health's own days fill in the rest of the year, never twice.
    func testYearReviewCountsTheWholeYearsSteps() {
        let kept = ["2026-11-02": 9000, "2026-12-01": 4000]
        let health = ["2026-02-14": 12000, "2026-11-02": 8000, "2026-12-01": 5000]
        let merged = YearReview.mergedSteps(kept: kept, health: health)
        XCTAssertEqual(merged, ["2026-02-14": 12000, "2026-11-02": 9000, "2026-12-01": 5000])
        let s = YearReview.compute(year: 2026, activeDays: [], stepHistory: merged, prayers: [], highlights: [], quizLog: [:],
                                   readingDay: 1, adventDays: 0)
        XCTAssertEqual(s.steps, 26000)
        XCTAssertEqual(s.bestDay, "2026-02-14", "a February walk counts in December's review")

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Chicago")!
        let jan1 = YearReview.firstDay(of: 2026, calendar: cal)
        let c = cal.dateComponents([.year, .month, .day, .hour], from: jan1)
        XCTAssertEqual([c.year, c.month, c.day, c.hour], [2026, 1, 1, 0])
    }

}
