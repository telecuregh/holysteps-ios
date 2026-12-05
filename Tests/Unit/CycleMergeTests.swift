import XCTest
@testable import HolySteps

/// Logging "period start" again on day 2, 3… of a period keeps it one period (it used to start over at Day 1).
final class CycleMergeTests: XCTestCase {
    private func d(_ s: String) -> Date {
        let f = DateFormatter(); f.calendar = Calendar.current; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return Calendar.current.startOfDay(for: f.date(from: s)!)
    }

    func testDaysOfOnePeriodStayOnePeriod() {
        XCTAssertEqual(CycleLogic.mergeStarts([d("2026-12-01"), d("2026-12-02"), d("2026-12-04")]), [d("2026-12-01")])
    }

    func testAnEarlierDayMovesTheStartBack() {
        XCTAssertEqual(CycleLogic.mergeStarts([d("2026-12-01"), d("2026-11-29")]), [d("2026-11-29")])
    }

    func testANewCycleIsStillANewPeriod() {
        XCTAssertEqual(CycleLogic.mergeStarts([d("2026-11-03"), d("2026-11-05"), d("2026-12-01"), d("2026-12-03")]),
                       [d("2026-11-03"), d("2026-12-01")])
    }

    func testDayOfLoggedPeriod() {
        let starts = [d("2026-11-03"), d("2026-12-01")]
        XCTAssertEqual(CycleLogic.dayOfLoggedPeriod(d("2026-12-03"), starts: starts), 3)
        XCTAssertNil(CycleLogic.dayOfLoggedPeriod(d("2026-12-01"), starts: starts))
        XCTAssertNil(CycleLogic.dayOfLoggedPeriod(d("2026-12-20"), starts: starts))
    }
}
