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
    // Sealed by the Android app's LinkBox on an API 35 emulator with synthetic records and a test-only zero key.
    func testAndroidToIPhoneRecords() throws {
        let key = Data(repeating: 0, count: 32)
        let transfer = "move1|virtual-qa|test-records"
        let box = [
            "AAAAAAAAAAAAAAAAtYU0H3dCGQtkIbe3ydGxOgQJcKNYyAhOqoCS4RRqRqznEcoKNC-ACWPSaxR1OxrVLiXp26P5PQFYPyuh6CEJXpGFokcQ",
            "6hkaIaKfpGzXVpT67HyH9vbjbNCeMEQgN2nBzthN7yLgu1YxkFtSQMpghVKgf4kEFYOSF-LQYeFuQihhJ6bOBbmA2FiSyhgO9b310X0w95Yb",
            "B8bHN9cVhCelEdRVhJ_Jdc8YnTXQ7h4ipOjJQAByQGcFBN43lgvBcGkHGP4ZrGl4x2qUiGCAcoFl9JyVfU3w41WVxgSwCwrt5QxH5MEoCMxv",
            "n6XuN5Fn_lwKbLW3C-Gq2qMIY_Zx-rSFRglOD1RyHynJt4XS9oyUlXgnPwETTTmoFPw7MRMSIYplgOu50u9htA4oRfdkESIWuiFVSaEYki71",
            "ryLaxomIB9sQ-Tc9fGIX6X3Gy_oDrpDCKdXS_2aJggL7wHpJEmr21vvAgA1k66lSw3OSdsM_X6yvgK407lCLVFN3AUflvPQpsRvbacm2kdpS",
            "jITXowFbu2zPkbG5808A3R6N0J50jdmdvCj7EvPvENaX2EvU2JzKOhaEsYOiQD_aFVu8tZxOUddlV6xNKZ0OWREe0IYe-Ey4TIHbRphFQX4y",
            "R76D8welclm2SkakzUS8MjOENtjnDzCsR5KHltrJjOoRbI9gPMOVfsBXqeEwpeHAOvSlplzWt5PqgwJtafBvWOCAjx3IZUAOiALGptu-DNQ2",
            "9f5J2ahzxrgFIYYk_fQyLQOm8aMbB2AGODi-k-VLIY1bmod3Zj8luJj4Hv2-HqI64qWVxHx1YBYOlY9kcXPWHmjpsVzOm5eOd2hgoIdIgFqn",
            "rJp3BuSE3fSMkJ1uFaL-2EhkT2zJfG3jkoddcyt_EyM-W5ckX7IVc9HKYC7wdvGxweIm7hwaO5R4Ch2APTrYK9e7OJ5Ru-yuvWVttowjyL7p",
            "NmB57z5Xu_9HJPusexyWYAAwCuVpMUJ3Mgy84THPDDncMlTmsx-t7cAezkKmr6B7zYCX2kk-EhuvmgCIVDQlaUQXKYCawqUNdQ2iE-ZK",
        ].joined()
        let message = try XCTUnwrap(HSLink.open(box, key: key, sid: transfer, from: .phone))
        XCTAssertEqual(message["t"] as? String, "records")
        XCTAssertEqual(message["stepGoal"] as? Int, 7000)
        XCTAssertEqual(message["readDays"] as? [String], ["2027-01-01"])
        let book = try PhoneMoveWire.decodeBoard(XCTUnwrap(message["vision"] as? [String: Any]))
        let goal = try XCTUnwrap(book.goals.first)
        XCTAssertEqual(goal.title, "Learn 日本語")
        XCTAssertEqual(goal.checked, ["Start"])
        XCTAssertEqual(goal.completedGuide, ["Read"])
        XCTAssertEqual(book.reflections[2027], "Progress")
        let notes = try XCTUnwrap(message["journal"] as? [[String: Any]])
        XCTAssertEqual(notes.compactMap { $0["text"] as? String }, ["Same words ☀", "Same words ☀"])
        XCTAssertEqual(Set(notes.compactMap { $0["at"] as? Int64 }).count, 2)
        let prayers = try XCTUnwrap(message["prayers"] as? [[String: Any]])
        XCTAssertEqual(prayers.first?["answered"] as? Bool, true)
        XCTAssertEqual(prayers.first?["answeredAt"] as? Int64, 1_800_000_005_000)
        // Re-encode this fixed, entirely synthetic fixture with the iOS wire format.
        // This never reads device storage or uses account credentials.
        var outgoing = message
        outgoing["vision"] = try PhoneMoveWire.board(book)
        let response = try HSLink.seal(outgoing, key: key, sid: transfer, from: .phone)
        XCTAssertEqual(HSLink.open(response, key: key, sid: transfer, from: .phone)?["t"] as? String, "records")
        print("QA_SYNTHETIC_RETURN " + response)
        XCTAssertNil(HSLink.open(box, key: key, sid: "move1|other|test-records", from: .phone))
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
