import XCTest
@testable import HolySteps

final class PhoneMoveTests: XCTestCase {
    @MainActor func testHomeProfilePortrait() {
        XCTAssertEqual(TrainerClips.art("male"), "strength")
        XCTAssertEqual(TrainerClips.art("female"), "bloom")
        XCTAssertEqual(TrainerClips.art(""), "together")
    }
    func testPortableBoard() throws {
        var goal = VisionGoal(year: 2027)
        goal.title = "Learn"
        goal.completedGuide = ["Read"]
        goal.photo = Data([1, 2, 3])
        let raw = try PhoneMoveWire.board(VisionBook(goals: [goal], reflections: [2027: "Progress"]))
        let goals = try XCTUnwrap(raw["goals"] as? [[String: Any]])
        XCTAssertEqual(goals.first?["guideChecks"] as? [String], ["Read"])
        XCTAssertEqual(goals.first?["photo"] as? String, "AQID")
        let decoded = try PhoneMoveWire.decodeBoard(raw)
        XCTAssertEqual(decoded.goals, [goal])
        XCTAssertEqual(decoded.reflections[2027], "Progress")
    }
    func testTransfer() throws {
        let key = Data(repeating: 0, count: 32)
        let code = "HS-MOVE1|192.168.2.4|54545|" + HSLink.base64url(key)
        XCTAssertEqual(PhoneMoveWire.parse(code)?.2, key)
        XCTAssertNil(PhoneMoveWire.parse(code.replacingOccurrences(of: "192.168.2.4", with: "127.0.0.1")))
        let box = "AAAAAAAAAAAAAAAAtYU0H3dCGQtkK6yl39HgCJvoet5xT4NMHnLQtm3ueA"
        XCTAssertEqual(HSLink.open(box, key: key, sid: "move1|a|fp", from: .web)?["t"] as? String, "receive")
        XCTAssertNil(HSLink.open(box, key: key, sid: "move1|b|fp", from: .web))
        XCTAssertEqual(PhoneMoveWire.frame(box).prefix(4), Data([0,0,0,UInt8(box.utf8.count)]))
    }
}
