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

    /// The server's id (relayCore.ts mbFor), computed independently for secret ABCDEFGHJKLMNPQRSTUVWXYZ23, epoch 0.
    func testMailboxIdIsBoundToCapsLikeTheServer() {
        let s = "ABCDEFGHJKLMNPQRSTUVWXYZ23"
        let want = [0: "78daf250f6ce7c35a1f745b727ea9c45", 2: "78ab4cea83f31e88ef4f2d50dd31eefe",
                    50: "b9a61bc2263b7443806bbe61106cbc93", 200: "de852b14d318f98d40243981a101a011"]
        for (cap, mb) in want {
            let c = RelayCrypto.caps(secret: s, cap: cap)
            XCTAssertEqual(c.mb, mb, "cap \(cap)")
            XCTAssertEqual(c.cap, cap)
        }
        XCTAssertEqual(RelayCrypto.caps(secret: s, cap: 50).w, "orzWDtAH_aKyNsWPmMmhPWUdnUC-OP8d-NyEhHfekHg")
        XCTAssertNotEqual(RelayCrypto.legacyCaps(secret: s).mb, RelayCrypto.caps(secret: s).mb, "the Dec 15 id is not used any more")
        // The seal's AAD is "relay|" + the id the server knows, so a different cap can't open the box.
        let c50 = RelayCrypto.caps(secret: s, cap: 50), c2 = RelayCrypto.caps(secret: s, cap: 2)
        let box = RelayCrypto.seal(Data("{}".utf8), caps: c50)!
        XCTAssertNotNil(RelayCrypto.open(box, caps: c50))
        XCTAssertNil(RelayCrypto.open(box, caps: c2))
    }

    func testCloseCapIsRandomAndNotTheIdOrAnyCap() {
        let a = RelayCrypto.newCloseCap(), b = RelayCrypto.newCloseCap()
        XCTAssertNotEqual(a, b)
        XCTAssertNotNil(a.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression))
        let c = RelayCrypto.caps(secret: "ABCDEFGHJKLMNPQRSTUVWXYZ23", cap: 50)
        XCTAssertFalse([c.w, c.r, c.live].contains(a))
    }

    func testRoomsAndGroupsUseTheirCaps() {
        XCTAssertEqual(RelayDocs.cap(ofScope: "sg/abc"), 50)
        XCTAssertEqual(RelayDocs.cap(ofScope: "partnerLinks/x"), 2)
        XCTAssertEqual(RelayDocs.cap(ofScope: "churches/x"), 200)
        XCTAssertEqual(RelayDocs.cap(ofScope: "pub:testimonies"), 0)
        XCTAssertEqual(RelayDocs.cap(ofScope: "inviteCodes/HABIT-X"), 0)
    }

    @MainActor func testInviteGoneWording() {
        XCTAssertEqual(SG.inviteGoneText, "That invite no longer works. Ask the group for a new one.")
        XCTAssertEqual(LiveRoomSession.noKeyText.contains("end-to-end"), true)
    }
}
