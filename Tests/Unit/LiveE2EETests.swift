import XCTest
import CryptoKit
@testable import HolySteps

/// Live Rooms E2EE and invite revocation (shared spec, web + Android + iOS). The vector is the web's
/// (e2ee-vectors.json): Kg = 0x00..0x1f, room "hs-g-test-room".
final class LiveE2EETests: XCTestCase {
    static let kg = Data((0..<32).map { UInt8($0) })
    static let room = "hs-g-test-room"
    static let keyB64url = "fuWH0A2tn81BGBaQxOF8vRqdKHW6I5KaIgwAKmk2ghc"

    func testSharedVector() {
        XCTAssertEqual(LiveE2EE.roomKey(kgBytes: Self.kg, roomName: Self.room), Self.keyB64url)
        XCTAssertEqual(LiveE2EE.roomKey(kg: SymmetricKey(data: Self.kg), roomName: Self.room), Self.keyB64url)
    }

    func testNoKeyNoRoom() {
        XCTAssertNil(LiveE2EE.roomKey(kgBytes: Self.kg, roomName: ""), "no room name: the room must not open")
        XCTAssertNil(LiveE2EE.roomKey(kgBytes: Data(repeating: 1, count: 16), roomName: Self.room), "only a 32-byte group key")
        XCTAssertNotEqual(LiveE2EE.roomKey(kgBytes: Self.kg, roomName: "hs-other"), Self.keyB64url, "each room has its own key")
        XCTAssertFalse(Self.keyB64url.contains("="), "base64url without padding")
    }

    func testRoomNameFromToken() {
        func part(_ o: [String: Any]) -> String { LiveE2EE.b64url(try! JSONSerialization.data(withJSONObject: o)) }
        let t = part(["alg": "HS256"]) + "." + part(["sub": "p_x", "video": ["room": "hs-abc", "roomJoin": true]]) + ".sig"
        XCTAssertEqual(LiveE2EE.roomName(fromToken: t), "hs-abc")
        XCTAssertNil(LiveE2EE.roomName(fromToken: "nope"))
        XCTAssertNil(LiveE2EE.roomName(fromToken: part(["a": 1]) + "." + part(["video": [String: Any]()]) + ".s"))
    }

    func testOldMailboxClosesWhenEveryoneMovedOrAfterSevenDays() {
        var p = PendingClose(gid: "g", epoch: 0, at: 1_000, waitingFor: ["a", "b"])
        XCTAssertFalse(p.due(now: 2_000, members: ["me", "a", "b"]))
        p.heard(from: "a")
        XCTAssertFalse(p.due(now: 2_000, members: ["me", "a", "b"]), "b hasn't taken the new key yet")
        XCTAssertTrue(p.due(now: 2_000, members: ["me", "a"]), "b left or was removed: not waited for")
        p.heard(from: "b")
        XCTAssertTrue(p.due(now: 2_000, members: ["me", "a", "b"]))
        let late = PendingClose(gid: "g", epoch: 0, at: 1_000, waitingFor: ["c"])
        XCTAssertFalse(late.due(now: 1_000 + PendingClose.maxWaitMs - 1, members: ["c"]))
        XCTAssertTrue(late.due(now: 1_000 + PendingClose.maxWaitMs, members: ["c"]), "the relay's 7-day expiry")
        XCTAssertEqual(PendingClose.from(p.toJSON()), p)
        XCTAssertNil(PendingClose.from(["gid": "", "epoch": 0, "at": 1]))
    }

    @MainActor func testInviteGoneWording() {
        XCTAssertEqual(SG.inviteGoneText, "That invite no longer works. Ask the group for a new one.")
        XCTAssertEqual(LiveRoomSession.noKeyText.contains("end-to-end"), true)
    }
}
