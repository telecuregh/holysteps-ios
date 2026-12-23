import XCTest
@testable import HolySteps

final class VisionBoardTests: XCTestCase {
    func testMilestonesCarryAndPhotoRoundTrip() throws {
        var goal = VisionGoal(year: 2026)
        goal.milestones = ["Save","Book"]
        goal.checked = ["Save","Old"]
        goal.memory = "My year"
        goal.photo = Data([2,5])
        XCTAssertEqual(goal.progress(999), 1)
        let copy = goal.nextYear()
        XCTAssertEqual(copy.milestones, ["Book"])
        XCTAssertEqual(copy.year, 2027)
        XCTAssertEqual(copy.origin, goal.id)
        XCTAssertNotEqual(copy.id, goal.id)
        XCTAssertEqual(copy.memory, "")
        XCTAssertEqual(copy.progress(10), 0)
        let book = VisionBook(goals: [goal,copy], reflections: [2026:"Gratitude"])
        let restored = try JSONDecoder().decode(VisionBook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(restored.goals, book.goals)
        XCTAssertEqual(restored.reflections, book.reflections)
        XCTAssertTrue(Backup.isLinkExcludedKey("visionBoard.v1"))
    }
    func testAutomaticGoalsUseActualCounts() {
        var goal = VisionGoal(year: 2027)
        goal.metric = "Steps"
        goal.target = 1000
        goal.finished = true
        XCTAssertEqual(goal.progress(41), 41)
        XCTAssertEqual(goal.total,1000)
        XCTAssertEqual(goal.progress(-1),0)
    }
}
