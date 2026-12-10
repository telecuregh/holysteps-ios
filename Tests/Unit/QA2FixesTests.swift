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

    // MARK: Weekly report (QA2-WR-1)

    /// Last week's steps come from the days the phone kept, so "up … on last week" can show (Health gives 7 days).
    func testWeeklyReportComparesWithLastWeekFromKeptDays() {
        let today = "2026-12-10"
        let d = { (n: Int) in WeeklyReport.plusDays(today, -n) }
        let recent = Dictionary(uniqueKeysWithValues: (0..<7).map { (d($0), 6000) })
        var kept = Dictionary(uniqueKeysWithValues: (7..<14).map { (d($0), 4000) })
        kept[d(2)] = 1000   // an older reading of a day Health has again: Health's wins
        let history = WeeklyReport.withKept(recent, kept: kept)
        XCTAssertEqual(history[d(2)], 6000)
        XCTAssertEqual(history[d(10)], 4000)
        let r = WeeklyReport.build(WeeklyReport.Input(today: today, faith: true, stepGoal: 8000, stepHistory: history, checkIns: [], coachDays: []))
        let body = r.sections.first { $0.title == "Body" }?.lines ?? []
        XCTAssertTrue(body.contains("Steps: about 6,000 a day, up 2,000 on last week."), "\(body)")

        // With only Health's 7 days (before the fix) there was no comparison at all.
        let before = WeeklyReport.build(WeeklyReport.Input(today: today, faith: true, stepGoal: 8000, stepHistory: recent, checkIns: [], coachDays: []))
        XCTAssertEqual(before.sections.first?.lines.first, "Steps: about 6,000 a day.")
    }

    // MARK: Bible (QA2-BIB-1)

    /// When the server lists a newer file for a translation and it can't be downloaded, the one on the phone still opens.
    func testBibleFindsTheCopyAlreadyDownloaded() {
        let files = ["kjv.0123456789ab.json.gz", "rves.aaaaaaaaaaaa.json.gz", "index.json", "kjvx.bbbbbbbbbbbb.json.gz"]
        XCTAssertEqual(BibleRepository.olderCopy(id: "KJV", files: files, newest: "kjv.ffffffffffff.json.gz"), "kjv.0123456789ab.json.gz")
        XCTAssertNil(BibleRepository.olderCopy(id: "KJV", files: files, newest: "kjv.0123456789ab.json.gz"), "that is the newest itself")
        XCTAssertNil(BibleRepository.olderCopy(id: "ASV", files: files, newest: "asv.ffffffffffff.json.gz"))
        XCTAssertNil(BibleRepository.olderCopy(id: "KJV", files: ["kjv.partial"], newest: "kjv.ffffffffffff.json.gz"), "only a real Bible file")
    }

}
