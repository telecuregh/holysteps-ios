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
            let c = RelayCrypto.legacyCaps(secret: RJ.str(v["secret"]), epoch: RJ.int(v["epoch"]))
            XCTAssertEqual(c.mb, RJ.str(v["mb"]), name)
            XCTAssertEqual(c.groupId, RJ.str(v["groupId"]), "Android Box.groupId()")
            let msgs = try XCTUnwrap(v["messages"] as? [RelayJSON])
            XCTAssertGreaterThanOrEqual(msgs.count, 10)
            for m in msgs {
                let env = try XCTUnwrap(RelayCrypto.openMessage(RJ.str(m["box"]), caps: c), "\(name) \(RJ.str(m["type"]))")
                let expected = try XCTUnwrap(RJ.parse(Data(RJ.str(m["json"]).utf8)))
                XCTAssertEqual(canonical(env), canonical(expected), RJ.str(m["type"]))
                // Signed by its sender for this mailbox; the message inside is the vector's.
                let msg = try XCTUnwrap(RelaySign.verified(mb: c.mb, env: env), "\(name) \(RJ.str(m["type"])) verifies")
                XCTAssertEqual(canonical(msg), canonical(RJ.parse(Data(RJ.str(m["message"]).utf8)) ?? [:]))
                // The box is byte for byte the same from this encoder, given the vector's nonce.
                let nonce = try AES.GCM.Nonce(data: Data(hex: RJ.str(m["nonce"])))
                XCTAssertEqual(RelayCrypto.seal(Data(RJ.str(m["json"]).utf8), caps: c, nonce: nonce), RJ.str(m["box"]), RJ.str(m["type"]))
            }
        }
    }

    private func messages(_ name: String) throws -> [RelayJSON] {
        let v = try vectors(name)
        let c = RelayCrypto.legacyCaps(secret: RJ.str(v["secret"]), epoch: RJ.int(v["epoch"]))
        return try XCTUnwrap(v["messages"] as? [RelayJSON]).compactMap { RelayCrypto.openMessage(RJ.str($0["box"]), caps: c).flatMap { RelaySign.verified(mb: c.mb, env: $0) } }
    }

    private func empty(_ gid: String = "GID") -> LocalGroup {
        LocalGroup(gid: gid, kind: "", epoch: 0, owner: "", admins: [], members: [], inviteCode: "", gate: 0, meta: nil, at: 0, cap: 50,
                   cards: [:], items: [:], state: [:])
    }

    /// An iPhone applies Android's (signed) messages exactly as Android does.
    func testAndroidMessagesApplyOnTheIPhone() throws {
        let m = try messages("relay_messages_android_v1")
        XCTAssertEqual(m.count, 10, "every Android message verifies")
        let android = "a47ceed8e5fd6a98d8df", me = "iosPhone"
        var g = empty()
        g.members = [me]
        for i in 0..<4 { g = RelayGroupModel.apply(g, m[i], me: me, now: 1_765_800_000_100).group ?? g }
        XCTAssertEqual(g.meta.map { RJ.str($0["name"]) }, "Our family")
        XCTAssertEqual(g.kind, "family")
        XCTAssertTrue(g.members.contains(android))
        XCTAssertEqual(RJ.str(RJ.obj(g.cards[android]?["data"])?["name"]), "Kofi")
        XCTAssertEqual(RJ.str(g.items["0123456789abcdef0123"]?["ch"]), "baton")
        XCTAssertNotNil(g.state["baton-tag"])
        let data = SG.normalize(RJ.obj(g.items["0123456789abcdef0123"]?["data"]) ?? [:])
        XCTAssertEqual(data["displayName"] as? String, "Kofi")
        g = RelayGroupModel.apply(g, m[4], me: me, now: 1).group ?? g
        XCTAssertNil(g.items["0123456789abcdef0123"]); XCTAssertTrue(g.tombs.contains("0123456789abcdef0123"))
        g = RelayGroupModel.apply(g, m[5], me: me, now: 1).group ?? g
        XCTAssertNil(g.state["baton-tag"], "its author removes it")
        XCTAssertNil(RelayGroupModel.apply(g, m[8], me: me, now: 1).rekey)
        XCTAssertNotNil(RelayGroupModel.apply(g, m[8], me: "ffffeeeeddddccccbbbb", now: 1).rekey, "for that member, from the steward")
        let joined = RelayGroupModel.apply(empty(), m[9], me: "new", now: 1).group!
        XCTAssertEqual(joined.owner, android)
        XCTAssertEqual(joined.kind, "family")
        XCTAssertNotNil(joined.cards[android], "a verified card is taken")
        var two = g; two.members = [android, me]; two.owner = android
        XCTAssertEqual(RelayGroupModel.apply(two, m[6], me: me, now: 1).group?.owner, me)
    }

    private struct Who { let key = P256.Signing.PrivateKey(); var pub: String { key.publicKey.x963Representation.base64EncodedString() }; var id: String { RelaySign.idOf(pub)! } }

    /// The rules Android's tests check, on the iPhone's port (proven senders).
    func testTheSameRulesAsAndroid() throws {
        let a = Who(), b = Who(), c = Who()
        var g = empty("g1"); g.owner = a.id; g.members = [a.id]; g.meta = ["name": "G"]; g.kind = "faith"; g.cards[a.id] = ["pub": a.pub, "data": [:] as RelayJSON]
        g = RelayGroupModel.apply(g, ["t": "card", "from": b.id, "data": ["name": "Bea"], "pub": b.pub], me: a.id, now: 1).group!
        XCTAssertEqual(g.members, [a.id, b.id])
        XCTAssertEqual(RelayGroupModel.apply(g, ["t": "card", "from": b.id, "data": [:] as RelayJSON, "pub": c.pub], me: a.id, now: 2).group!.cards[b.id]?["pub"] as? String,
                       b.pub, "a member's key never changes")
        XCTAssertFalse(RelayGroupModel.apply(g, ["t": "card", "from": "notahash", "pub": c.pub], me: a.id, now: 2).group!.members.contains("notahash"))
        g = RelayGroupModel.apply(g, ["t": "post", "from": b.id, "id": "i1", "ch": "post", "data": ["text": "hi", "from": a.id], "at": 5], me: a.id, now: 6).group!
        XCTAssertEqual(RJ.str(RJ.obj(g.items["i1"]?["data"])?["from"]), b.id, "the author is the proven sender")
        XCTAssertNotNil(RelayGroupModel.apply(g, ["t": "tomb", "from": c.id, "id": "i1"], me: a.id, now: 7).group!.items["i1"], "not the author")
        XCTAssertNil(RelayGroupModel.apply(g, ["t": "tomb", "from": b.id, "id": "i1"], me: a.id, now: 7).group!.items["i1"])
        XCTAssertEqual(RJ.str(RelayGroupModel.apply(g, ["t": "meta", "from": b.id, "at": 8, "meta": ["name": "Mine"]], me: a.id, now: 8).group!.meta?["name"]), "G")
        let renamed = RelayGroupModel.apply(g, ["t": "meta", "from": a.id, "at": 8, "meta": ["name": "New"]], me: a.id, now: 8).group!
        XCTAssertEqual(RJ.str(renamed.meta?["name"]), "New")
        XCTAssertEqual(RJ.str(RelayGroupModel.apply(renamed, ["t": "meta", "from": a.id, "at": 7, "meta": ["name": "Old"]], me: a.id, now: 9).group!.meta?["name"]), "New",
                       "an older meta is a replay")
        // Leaders: an admin can rename but can't change the owner; the owner can hand the group on.
        var led = renamed; led.admins = [b.id]
        XCTAssertEqual(RelayGroupModel.apply(led, ["t": "meta", "from": b.id, "at": 10, "meta": ["name": "N"], "owner": b.id, "admins": [String]()], me: a.id, now: 10).group!.owner, a.id)
        XCTAssertEqual(RelayGroupModel.apply(led, ["t": "meta", "from": a.id, "at": 10, "meta": ["name": "N"], "owner": b.id, "admins": [a.id]], me: a.id, now: 10).group!.owner, b.id)
        XCTAssertTrue(RelayGroupModel.apply(led, ["t": "remove", "from": b.id, "member": a.id], me: a.id, now: 11).group!.members.contains(a.id), "an admin can't remove the owner")
        let eff = RelayGroupModel.apply(g, ["t": "card", "from": c.id, "pub": c.pub], me: a.id, now: 9)
        XCTAssertEqual(eff.sendSnapshotFor, c.id)
        // `was`: an older id whose card holds the same key moves over; someone else's id doesn't.
        var legacy = g; legacy.members.append("oldRandomId"); legacy.cards["oldRandomId"] = ["pub": c.pub, "data": [:] as RelayJSON]
        XCTAssertTrue(RelayGroupModel.apply(legacy, ["t": "card", "from": c.id, "pub": c.pub, "was": "oldRandomId"], me: a.id, now: 10).group!.members.contains(c.id))
        XCTAssertFalse(RelayGroupModel.apply(legacy, ["t": "card", "from": c.id, "pub": c.pub, "was": "oldRandomId"], me: a.id, now: 10).group!.members.contains("oldRandomId"))
        let grab = RelayGroupModel.apply(g, ["t": "card", "from": c.id, "pub": c.pub, "was": a.id], me: b.id, now: 10).group!
        XCTAssertEqual(grab.owner, a.id, "no takeover"); XCTAssertTrue(grab.members.contains(a.id))
        XCTAssertEqual(RelayGroupModel.apply(g, ["t": "leave", "from": a.id], me: b.id, now: 11).group!.owner, b.id)
        XCTAssertTrue(RelayGroupModel.apply(g, ["t": "remove", "from": a.id, "member": b.id], me: b.id, now: 12).group!.removed)
        // State: last writer wins; only its author or a steward removes it.
        let s1 = RelayGroupModel.apply(g, ["t": "state", "from": b.id, "sid": "s", "data": ["v": 2], "at": 20], me: a.id, now: 20).group!
        XCTAssertNotNil(RelayGroupModel.apply(s1, ["t": "unstate", "from": c.id, "sid": "s"], me: a.id, now: 21).group!.state["s"])
        XCTAssertNil(RelayGroupModel.apply(s1, ["t": "unstate", "from": b.id, "sid": "s"], me: a.id, now: 21).group!.state["s"])
        // A snapshot round-trips into an empty phone; a forged card in it is left out.
        var snap = RelayGroupModel.snapshot(g, from: a.id, now: 30)
        var cards = RJ.objs(snap["cards"]); cards["0123456789abcdef0123"] = ["pub": c.pub]; snap["cards"] = cards
        let rebuilt = RelayGroupModel.apply(empty("g1"), snap, me: "z", now: 31).group!
        XCTAssertEqual(rebuilt.members, g.members)
        XCTAssertEqual(RJ.str(rebuilt.meta?["name"]), "G")
        XCTAssertNil(rebuilt.cards["0123456789abcdef0123"])
        XCTAssertNotNil(rebuilt.cards[b.id])
        let back = LocalGroup.from(RJ.parse(RJ.data(renamed.toJSON())!)!)
        XCTAssertEqual(back.members, g.members); XCTAssertEqual(back.metaAt, 8)
    }

    /// Android's signing vectors (relay_signing_v1.json): valid ones verify, invalid ones fail for the given reason, and
    /// the rule cases verify but change nothing they mustn't.
    func testSigningVectors() throws {
        let v = try vectors("relay_signing_v1")
        let mb = RJ.str(v["mb"])
        let keys = RJ.objs(v["keys"])
        for (_, k) in keys { XCTAssertEqual(RelaySign.idOf(RJ.str(k["pub"])), RJ.str(k["id"])) }
        let valid = try XCTUnwrap(v["valid"] as? [RelayJSON])
        var msgs: [RelayJSON] = []
        for e in valid {
            let env = try XCTUnwrap(RJ.obj(e["env"]))
            guard case .ok = RelaySign.open(mb: mb, env: env) else { XCTFail(RJ.str(e["name"])); continue }
            XCTAssertEqual(RelaySign.open(mb: RJ.str(v["otherMb"]), env: env), .bad("bad_signature"), "bound to its mailbox")
            msgs.append(RelaySign.verified(mb: mb, env: env)!)
        }
        for e in try XCTUnwrap(v["invalid"] as? [RelayJSON]) {
            XCTAssertEqual(RelaySign.open(mb: mb, env: RJ.obj(e["env"]) ?? [:]), .bad(RJ.str(e["reason"])), RJ.str(e["name"]))
        }
        let owner = RJ.str(keys["owner"]?["id"]), member = RJ.str(keys["member"]?["id"]), attacker = RJ.str(keys["attacker"]?["id"])
        var g = empty("70498fbd47a752678d86")
        for m in msgs.prefix(4) { g = RelayGroupModel.apply(g, m, me: "observer", now: 1).group ?? g }
        XCTAssertEqual(g.owner, owner); XCTAssertEqual(Set(g.members), [owner, member])
        let transferred = RelayGroupModel.apply(g, msgs[4], me: "observer", now: 2).group!
        XCTAssertEqual(transferred.owner, member, "owner transfer signed by the owner")
        // The rule cases, on the group before the transfer, with the member as an admin.
        g.admins = [member]
        g.state["baton"] = ["data": [:] as RelayJSON, "at": 1, "from": owner, "exp": Int64.max]
        let rules = try XCTUnwrap(v["rules"] as? [RelayJSON]).map { try XCTUnwrap(RelaySign.verified(mb: mb, env: RJ.obj($0["env"]) ?? [:]), RJ.str($0["name"])) }
        XCTAssertEqual(rules.count, 4)
        XCTAssertEqual(RelayGroupModel.apply(g, rules[0], me: "observer", now: 3).group!.owner, owner, "an admin can't take the group")
        let afterCard = RelayGroupModel.apply(g, rules[1], me: "observer", now: 3).group!
        XCTAssertEqual(afterCard.owner, owner); XCTAssertTrue(afterCard.members.contains(owner)); XCTAssertTrue(afterCard.members.contains(attacker))
        XCTAssertNotNil(RelayGroupModel.apply(afterCard, rules[2], me: "observer", now: 3).group!.state["baton"])
        XCTAssertTrue(RelayGroupModel.apply(g, rules[3], me: "observer", now: 3).group!.members.contains(owner))
        // Signing here verifies there.
        let mine = P256.Signing.PrivateKey()
        let pub = mine.publicKey.x963Representation.base64EncodedString()
        let env = try XCTUnwrap(RelaySign.sign(mine, mb: mb, msg: ["t": "post", "from": RelaySign.idOf(pub)!, "id": "x"]))
        guard case .ok = RelaySign.open(mb: mb, env: env) else { return XCTFail("own signature") }
    }

    /// Board author caps (Boards v1): Android's chain vector, and a reader's checks.
    @MainActor func testBoardChain() throws {
        let v = try vectors("relay_signing_v1")
        let bc = try XCTUnwrap(RJ.obj(v["boardChain"]))
        let chain = try XCTUnwrap(RJ.obj(bc["chain"]))
        let cap0 = RJ.str(bc["cap0"]), n = RJ.int(bc["N"])
        for k in 0...n { XCTAssertEqual(BoardCap.hn(cap0, k), RJ.str(chain["H^\(k)"])) }
        let v0 = BoardCap.version(cap0: cap0, n: n, k: 0), v1 = BoardCap.version(cap0: cap0, n: n, k: 1)
        XCTAssertEqual(v0.ah, RJ.str(chain["H^\(n)"]))
        XCTAssertTrue(BoardCap.accepts(held: v0.ah, proof: v1.ah))
        XCTAssertFalse(BoardCap.accepts(held: v0.ah, proof: v0.ah), "a value readers saw never works twice")
        XCTAssertFalse(BoardCap.accepts(held: v1.ah, proof: v0.ah))
        XCTAssertEqual(BoardCap.h(v1.unputAc), v1.ah, "the server's unput check")
        let board = RelayBoard(name: "t-\(UUID().uuidString)", secret: "T", keepDays: 7)
        board.applyItem(["t": "post", "id": "p", "ah": v0.ah, "text": "x"])
        board.applyItem(["t": "post", "id": "p", "ah": v0.ah, "text": "forged edit"])
        XCTAssertEqual(RJ.str(board.items["p"]?["text"]), "x")
        board.applyItem(["t": "tomb", "id": "p", "ah": v0.ah])
        XCTAssertNotNil(board.items["p"], "a seen value can't delete")
        board.applyItem(["t": "tomb", "id": "p", "ah": v1.ah])
        XCTAssertNil(board.items["p"])
        // A tomb that comes first waits for its item and applies only if the chain checks.
        let b2 = RelayBoard(name: "t-\(UUID().uuidString)", secret: "T", keepDays: 7)
        b2.applyItem(["t": "tomb", "id": "q", "ah": v1.ah])
        b2.applyItem(["t": "post", "id": "q", "ah": v0.ah])
        XCTAssertNil(b2.items["q"])
        b2.applyItem(["t": "tomb", "id": "r", "ah": "0000"])
        b2.applyItem(["t": "post", "id": "r", "ah": v0.ah])
        XCTAssertNotNil(b2.items["r"], "a stray tomb never blocks an item")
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
        XCTAssertEqual(RelayBoard.leagueSecret(code: "ABCDEFGHJKLMNPQRSTUVWXYZ23", weekStart: "2026-12-14"), "holysteps-league-v1|ABCDEFGHJKLMNPQRSTUVWXYZ23|2026-12-14")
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
