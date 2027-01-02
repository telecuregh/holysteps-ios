import XCTest
@testable import HolySteps

final class VisionBoardTests: XCTestCase {
    func testHomeOnlyShowsTheExactOptedInGoal() throws {
        let other = VisionGoal(year: 2026, title: "Private", photo: Data([1]))
        var selected = VisionGoal(year: 2027, title: "My 5K", photo: Data([2]))
        let id = selected.id.uuidString
        func home(_ goals: [VisionGoal], _ featured: String, picker: Bool = false) throws -> VisionHome {
            let data = try JSONEncoder().encode(VisionBook(goals: goals))
            return try VisionHome(data: data, featuredID: featured, picker: picker)
        }
        XCTAssertTrue(try home([], "").empty)
        let hidden = try home([other, selected], "")
        XCTAssertFalse(hidden.empty)
        XCTAssertNil(hidden.goal)
        XCTAssertTrue(hidden.choices.isEmpty)
        let picker = try home([other, selected], id, picker: true)
        XCTAssertNil(picker.goal)
        XCTAssertEqual(picker.choices.map { $0.id }, [selected.id, other.id])
        XCTAssertEqual(try home([other, selected], id).goal, selected)
        selected.title = "My 10K"
        XCTAssertEqual(try home([other, selected], id).goal, selected)
        XCTAssertNil(try home([other], id).goal)
        XCTAssertNil(try home([selected, selected], id).goal)
    }

    func testHomeUsesRealMilestonesOrAdoptedActions() {
        var goal = VisionGoal(year: 2027, title: "Walk")
        XCTAssertNil(goal.homeMeter(50))
        XCTAssertNil(goal.marked(true).homeMeter(50))
        let guided = goal.toggleAction(goal.suggestedActions[0])
        XCTAssertEqual(guided.homeMeter(50)?.value, 1)
        XCTAssertEqual(guided.homeMeter(50)?.unit, "actions")
        goal.milestones = ["Start", "Walk", "Finish"]
        goal.checked = ["Walk", "Deleted"]
        XCTAssertEqual(goal.homeMeter(50)?.value, 1)
        XCTAssertEqual(goal.homeMeter(50)?.total, 3)
        goal.metric = "Steps"
        goal.target = 500
        XCTAssertEqual(goal.homeMeter(120)?.value, 120)
        XCTAssertEqual(goal.homeMeter(120)?.total, 500)
        goal.metric = "Roadmap"
        goal.route = VisionRoute()
        goal.route?.start = 3
        XCTAssertEqual(goal.homeMeter(90)?.value, 3)
    }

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
