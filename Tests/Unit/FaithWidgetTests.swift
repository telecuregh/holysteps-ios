import XCTest
@testable import HolySteps

final class FaithWidgetTests: XCTestCase {
    func testRotationAndFilters() {
        var art = FaithArt()
        XCTAssertEqual(Set((0..<30).map { art.current(day:$0/3,slot:$0%3)[0] }).count,30)
        art.often = false
        XCTAssertEqual(art.current(day:3,slot:0),art.current(day:3,slot:2))
        for t in FaithArt.topics.dropFirst().dropLast() {
            art.topic = t
            XCTAssertEqual(art.pool.count,3)
        }
        art.saved = ["Psalm 46:10"]
        art.topic = "Favorites"
        XCTAssertEqual(art.pool.first?.first,"Psalm 46:10")
    }
}
