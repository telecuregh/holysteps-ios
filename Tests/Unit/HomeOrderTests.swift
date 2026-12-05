import XCTest
@testable import HolySteps

/// Home follows the day (Android's HomeOrderTest): what fits now is on top, and every section shows exactly once
/// whatever the hour.
final class HomeOrderTests: XCTestCase {

    func testMorningStartsWithTheVerseAndTodaysSteps() {
        let first: [HomeOrder.Section] = Array(HomeOrder.forHour(7).prefix(2))
        XCTAssertEqual(first, [.verse, .steps])
    }

    func testAfternoonStartsWithRightNow() {
        XCTAssertEqual(HomeOrder.forHour(13).first, .rightNow)
    }

    func testEveningStartsWithWindingDown() {
        XCTAssertEqual(HomeOrder.forHour(19).first, .suggestions)
    }

    func testWindowEdges() {
        XCTAssertEqual(HomeOrder.forHour(5).first, .verse)
        XCTAssertEqual(HomeOrder.forHour(10).first, .verse)
        XCTAssertEqual(HomeOrder.forHour(11).first, .rightNow)
        XCTAssertEqual(HomeOrder.forHour(16).first, .rightNow)
        XCTAssertEqual(HomeOrder.forHour(17).first, .suggestions)
        let night: [HomeOrder.Section] = HomeOrder.forHour(23)
        XCTAssertEqual(night[3], .verse)
        XCTAssertEqual(HomeOrder.forHour(4), night)
    }

    func testEverySectionOnceAtEveryHour() {
        let all: Set<HomeOrder.Section> = Set(HomeOrder.Section.allCases)
        for h in 0...23 {
            let order: [HomeOrder.Section] = HomeOrder.forHour(h)
            XCTAssertEqual(Set(order), all, "hour \(h)")
            XCTAssertEqual(order.count, all.count, "hour \(h)")
        }
    }
}
