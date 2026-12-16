import XCTest
import CryptoKit
@testable import HolySteps

/// iPhone and Android groups share one message format (RELAY-API.md "Message types v1"): the same mailbox, the same
/// sealed box and the same typed messages, applied by the same rules (Android RelayGroupModel). These vectors are in
/// audit/local-only/vectors: relay_messages_ios_v1.json (this encoder) and relay_messages_android_v1.json (Android's).
final class RelayMessagesTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

    private func vectors(_ name: String) throws -> RelayJSON {
        let data: Data
        if let u = Bundle(for: Self.self).url(forResource: name, withExtension: "json"), let x = try? Data(contentsOf: u) { data = x }
        else { data = try Data(contentsOf: Self.testsDir.appendingPathComponent(name + ".json")) }
        return try XCTUnwrap(RJ.parse(data))
    }

    private func canonical(_ j: Any) -> String {
        String(data: (try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys])) ?? Data(), encoding: .utf8) ?? ""
    }

    func testBothPlatformsVectorsOpenAndMatch() throws {
        for name in ["relay_messages_ios_v1", "relay_messages_android_v1"] {
            let v = try vectors(name)
            let c = RelayCrypto.caps(secret: RJ.str(v["secret"]), epoch: RJ.int(v["epoch"]))
            XCTAssertEqual(c.mb, RJ.str(v["mb"]), name)
            XCTAssertEqual(c.groupId, RJ.str(v["groupId"]), "Android Box.groupId()")
            let msgs = try XCTUnwrap(v["messages"] as? [RelayJSON])
            XCTAssertGreaterThanOrEqual(msgs.count, 10)
            for m in msgs {
                let opened = try XCTUnwrap(RelayCrypto.openMessage(RJ.str(m["box"]), caps: c), "\(name) \(RJ.str(m["type"]))")
                let expected = try XCTUnwrap(RJ.parse(Data(RJ.str(m["json"]).utf8)))
                XCTAssertEqual(canonical(opened), canonical(expected), RJ.str(m["type"]))
                // The envelope is byte for byte the same from this encoder, given the vector's nonce.
                let nonce = try AES.GCM.Nonce(data: Data(hex: RJ.str(m["nonce"])))
                XCTAssertEqual(RelayCrypto.seal(Data(RJ.str(m["json"]).utf8), caps: c, nonce: nonce), RJ.str(m["box"]), RJ.str(m["type"]))
            }
        }
    }

    private func messages(_ name: String) throws -> [RelayJSON] {
        let v = try vectors(name)
        return try XCTUnwrap(v["messages"] as? [RelayJSON]).compactMap { RJ.parse(Data(RJ.str($0["json"]).utf8)) }
    }

    private func empty(_ gid: String = "GID") -> LocalGroup {
        LocalGroup(gid: gid, kind: "", epoch: 0, owner: "", admins: [], members: [], inviteCode: "", gate: 0, meta: nil, at: 0, cap: 50,
                   cards: [:], items: [:], state: [:])
    }

    /// An iPhone applies Android's messages exactly as Android does.
    func testAndroidMessagesApplyOnTheIPhone() throws {
        let m = try messages("relay_messages_android_v1")
        let android = "a1b2c3d4e5f6a7b8c9d0", me = "iosPhone"
        var g = empty()
        g.members = [me]
        // meta, card, post, state
        for i in 0..<4 { g = RelayGroupModel.apply(g, m[i], me: me, now: 1_765_800_000_100).group ?? g }
        XCTAssertEqual(g.meta.map { RJ.str($0["name"]) }, "Our family")
        XCTAssertEqual(g.kind, "family")
        XCTAssertTrue(g.members.contains(android))
        XCTAssertEqual(RJ.str(RJ.obj(g.cards[android]?["data"])?["name"]), "Kofi")
        XCTAssertEqual(RJ.str(g.items["0123456789abcdef0123"]?["ch"]), "baton")
        XCTAssertNotNil(g.state["baton-tag"])
        // Read through the screens' API: Android's spellings become the iPhone's (from/name/displayName).
        let data = SG.normalize(RJ.obj(g.items["0123456789abcdef0123"]?["data"]) ?? [:])
        XCTAssertEqual(data["displayName"] as? String, "Kofi")
        // tomb (its author), unstate
        g = RelayGroupModel.apply(g, m[4], me: me, now: 1).group ?? g
        XCTAssertNil(g.items["0123456789abcdef0123"]); XCTAssertTrue(g.tombs.contains("0123456789abcdef0123"))
        g = RelayGroupModel.apply(g, m[5], me: me, now: 1).group ?? g
        XCTAssertNil(g.state["baton-tag"])
        // rekey to someone else: not for this phone
        XCTAssertNil(RelayGroupModel.apply(g, m[8], me: me, now: 1).rekey)
        XCTAssertNotNil(RelayGroupModel.apply(g, m[8], me: "ffffeeeeddddccccbbbb", now: 1).rekey, "for that member, from the steward")
        // A snapshot fills in a newcomer.
        let joined = RelayGroupModel.apply(empty(), m[9], me: "new", now: 1).group!
        XCTAssertEqual(joined.owner, android)
        XCTAssertEqual(joined.kind, "family")
        // leave: the owner leaving hands the group on.
        var two = g; two.members = [android, me]; two.owner = android
        XCTAssertEqual(RelayGroupModel.apply(two, m[6], me: me, now: 1).group?.owner, me)
    }

    /// The rules Android's LocalOnlyTest checks, on the iPhone's port.
    func testTheSameRulesAsAndroid() throws {
        var g = empty("g1"); g.owner = "a"; g.members = ["a"]; g.meta = ["name": "G"]; g.kind = "faith"
        g = RelayGroupModel.apply(g, ["t": "card", "from": "b", "data": ["name": "Bea"], "pub": "p"], me: "a", now: 1).group!
        XCTAssertEqual(g.members, ["a", "b"])
        g = RelayGroupModel.apply(g, ["t": "post", "from": "b", "id": "i1", "ch": "post", "data": ["text": "hi"], "at": 5], me: "a", now: 6).group!
        XCTAssertNotNil(g.items["i1"])
        XCTAssertNotNil(RelayGroupModel.apply(g, ["t": "tomb", "from": "c", "id": "i1"], me: "a", now: 7).group!.items["i1"], "not the author")
        XCTAssertNil(RelayGroupModel.apply(g, ["t": "tomb", "from": "b", "id": "i1"], me: "a", now: 7).group!.items["i1"])
        XCTAssertEqual(RJ.str(RelayGroupModel.apply(g, ["t": "meta", "from": "b", "meta": ["name": "Mine"]], me: "a", now: 8).group!.meta?["name"]), "G")
        XCTAssertEqual(RJ.str(RelayGroupModel.apply(g, ["t": "meta", "from": "a", "meta": ["name": "New"]], me: "a", now: 8).group!.meta?["name"]), "New")
        let eff = RelayGroupModel.apply(g, ["t": "card", "from": "c", "pub": "q"], me: "a", now: 9)
        XCTAssertEqual(eff.sendSnapshotFor, "c")
        let moved = RelayGroupModel.apply(g, ["t": "card", "from": "b2", "was": "b", "pub": "p"], me: "a", now: 10).group!
        XCTAssertEqual(moved.members, ["a", "b2"])
        XCTAssertEqual(RelayGroupModel.apply(g, ["t": "leave", "from": "a"], me: "b", now: 11).group!.owner, "b")
        XCTAssertTrue(RelayGroupModel.apply(g, ["t": "remove", "from": "a", "member": "b"], me: "b", now: 12).group!.removed)
        // State: last writer wins.
        let s1 = RelayGroupModel.apply(g, ["t": "state", "from": "a", "sid": "s", "data": ["v": 2], "at": 20], me: "a", now: 20).group!
        XCTAssertEqual(RJ.int(RJ.obj(RelayGroupModel.apply(s1, ["t": "state", "from": "b", "sid": "s", "data": ["v": 1], "at": 10], me: "a", now: 21)
            .group!.state["s"]?["data"])?["v"]), 2)
        // A snapshot round-trips into an empty phone, under 64 KB.
        let snap = RelayGroupModel.snapshot(g, from: "a", now: 30)
        XCTAssertLessThan(RJ.data(snap)!.count, RelayGroups.maxSnapshot)
        let rebuilt = RelayGroupModel.apply(empty("g1"), snap, me: "z", now: 31).group!
        XCTAssertEqual(rebuilt.members, g.members)
        XCTAssertEqual(RJ.str(rebuilt.meta?["name"]), "G")
        // The stored copy keeps every field (Android's toJson names).
        let back = LocalGroup.from(RJ.parse(RJ.data(g.toJSON())!)!)
        XCTAssertEqual(back.members, g.members); XCTAssertEqual(back.owner, g.owner); XCTAssertEqual(Set(back.items.keys), Set(g.items.keys))
        XCTAssertEqual(Set(g.toJSON().keys), ["gid", "kind", "epoch", "owner", "admins", "members", "code", "gate", "meta", "at", "cap",
                                              "cards", "items", "state", "tombs", "seq", "closed", "removed", "snapFor"])
    }

    /// Invites from either platform: 26-character secrets (and older 16-character ones), links with g and e.
    func testInvitesFromEitherPlatform() throws {
        let typed = try XCTUnwrap(SGInvite.parse("RELAY-ABCDEFGHJK-ABCDEFGHJKLMNPQRSTUVWXYZ23"))
        XCTAssertEqual(typed.code, "RELAY-ABCDEFGHJK"); XCTAssertEqual(typed.secret.count, 26)
        XCTAssertNotNil(SGInvite.parse("CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR"))
        let link = try XCTUnwrap(SGInvite.parse("https://holysteps.org/join#c=FAITH-ABCDEFGHJK&k=ABCDEFGHJKLMNPQRSTUVWXYZ23&g=70498fbd47a752678d86&e=2"))
        XCTAssertEqual(link.gid, "70498fbd47a752678d86"); XCTAssertEqual(link.kid, 2)
        XCTAssertEqual(SG.kind(forCode: "RELAY-ABCDEFGHJK"), "family")
        XCTAssertEqual(SG.kind(forCode: "CIRCLE-ABCDEFGHJK"), "cycle")
        XCTAssertEqual(SG.capFor("church"), 200); XCTAssertEqual(SG.capFor("pair"), 2); XCTAssertEqual(SG.capFor("faith"), 50)
        XCTAssertEqual(SG.channelName(["post"]), "post")
    }

    /// The rekey box is Android's SealedCrypto.wrap: P-256, wrapKey(shared, gid, kid, uid), {"s": secret}.
    func testRekeyWrapsForOneMember() {
        let me = SGKeys.deviceKey()
        let pub = SGCrypto.publicKeyB64(me)
        XCTAssertEqual(pub.count, 88)
        let w = RelayGroups.wrap(secret: "NEWSECRET", toPub: pub, gid: "g", kid: 3, uid: "u")!
        XCTAssertEqual(RelayGroups.unwrap(["kid": 3, "epk": w.epk, "box": w.box], gid: "g", me: "u"), "NEWSECRET")
        XCTAssertNil(RelayGroups.unwrap(["kid": 3, "epk": w.epk, "box": w.box], gid: "g", me: "other"))
    }
}

private extension Data {
    init(hex: String) {
        var d = Data(); var i = hex.startIndex
        while i < hex.endIndex { let j = hex.index(i, offsetBy: 2); d.append(UInt8(hex[i..<j], radix: 16) ?? 0); i = j }
        self = d
    }
}
