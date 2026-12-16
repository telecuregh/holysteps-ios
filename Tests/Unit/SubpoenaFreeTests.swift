import XCTest
import CryptoKit
@testable import HolySteps

/// The subpoena-free guarantees (Dec 9 2026, CONTRACT.md): the crypto matches Android byte for byte, group documents
/// hold only ciphertext, Prayer Wall posts carry no account, the AI request carries only typed text, nothing sends a
/// session log or a hello, personal folders stay out of device backups, and new keys travel only in the E2E backup.
final class SubpoenaFreeTests: XCTestCase {
    private func hex(_ k: SymmetricKey) -> String { k.withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined() }

    // MARK: Crypto vectors (computed independently with Python's hashlib/hmac, the same as Android's Vault)

    func testGroupKeyTagAndWrapMatchTheContract() {
        let secret = "ABCDEFGHJKLMNPQR", gid = "AbCdEfGhIjKlMnOpQrSt"
        XCTAssertEqual(hex(SGCrypto.groupKey(secret: secret, gid: gid, kid: 0)),
                       "83c5c4176b9c72ea02167cc0a6580accc50b9baecf35f5c60283170285dc47dc")
        XCTAssertEqual(hex(SGCrypto.safetyKey(secret: secret, cid: "CID123", kid: 0)),
                       "86fee07c15cf313e8eb7d653a3c861a1f8a642e4346826c47a63e172c1002cb4")
        XCTAssertEqual(SGCrypto.tag(tagSeed: "STUVWXYZ23456789", gid: gid, ["post"]), "7d9efb1a9e7b")
        XCTAssertEqual(SGCrypto.tag(tagSeed: "STUVWXYZ23456789", gid: gid, ["stats", "uid123"]), "21bb7d8d8a21")
        XCTAssertEqual(hex(SGCrypto.wrapKey(shared: Data(0..<32), scope: gid, kid: 1, uid: "uid123")),
                       "09cb803f0ad530d5b3ca8bb155d6b671665e239e84d2ec123c00fa3088e95ca8")
        XCTAssertEqual(SGCrypto.authorHash(String(repeating: "a", count: 43)),
                       "66d34fba71f8f450f7e45598853e53bfc23bbd129027cbb131a2f4ffd7878cd0")
    }

    func testEnvelopeIsBoundToItsPathAndExpires() throws {
        let k = SGCrypto.groupKey(secret: "ABCDEFGHJKLMNPQR", gid: "AbCdEfGhIjKlMnOpQrSt", kid: 0)
        let path = "sg/AbCdEfGhIjKlMnOpQrSt/items/x1"
        let f = try XCTUnwrap(SGCrypto.envelope(key: k, kid: 0, payload: ["text": "Pray for my mom"], path: path, ttl: 3600, now: 1_000))
        XCTAssertEqual(Set(f.keys), ["v", "kid", "box", "at", "exp"])
        XCTAssertFalse(f["box"]!.string.contains("Pray"), "ciphertext only")
        // A tenth of the TTL (at most an hour) short of the ceiling, so a phone clock running ahead is never refused
        // (CONTRACT section 4): 1 h - 6 min.
        XCTAssertEqual(f["exp"], .timestamp(1_000 + 3_600_000 - 360_000))
        XCTAssertEqual(f["exp"]!.json["timestampValue"] as? String, "1970-01-01T00:54:01.000Z")
        XCTAssertEqual(Firestore.expMs(SGCrypto.days(90), from: 0), 90 * 86_400_000 - 3_600_000, "never more than an hour short")
        let d = FSDoc(path: path, fields: f)
        XCTAssertEqual(SGCrypto.open(key: k, doc: d)?["text"] as? String, "Pray for my mom")
        XCTAssertNil(SGCrypto.open(key: k, doc: FSDoc(path: "sg/AbCdEfGhIjKlMnOpQrSt/items/x2", fields: f)), "a box can't move to another doc")
        XCTAssertTrue(SGCrypto.expired(d, now: 1_000 + 3_240_001))
        XCTAssertFalse(SGCrypto.expired(d, now: 2_000))
    }

    func testAuthorTokenShape() {
        let t = SGCrypto.newAuthorToken()
        XCTAssertEqual(t.count, 43)
        XCTAssertNil(t.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")), "base64url, no padding")
        let ah = SGCrypto.authorHash(t)
        XCTAssertEqual(ah.count, 64)
        XCTAssertNotNil(ah.range(of: "^[0-9a-f]{64}$", options: .regularExpression))
    }

    func testKeyWrapWorksBothWays() throws {
        let a = P256.KeyAgreement.PrivateKey(), b = P256.KeyAgreement.PrivateKey()
        XCTAssertEqual(SGCrypto.publicKeyB64(a).count, 88)
        let bPub = try XCTUnwrap(SGCrypto.publicKey(SGCrypto.publicKeyB64(b)))
        let aPub = try XCTUnwrap(SGCrypto.publicKey(SGCrypto.publicKeyB64(a)))
        let k1 = try XCTUnwrap(SGCrypto.wrapKey(mine: a, theirs: bPub, scope: "G", kid: 2, uid: "u"))
        let k2 = try XCTUnwrap(SGCrypto.wrapKey(mine: b, theirs: aPub, scope: "G", kid: 2, uid: "u"))
        XCTAssertEqual(hex(k1), hex(k2))
        let k3 = try XCTUnwrap(SGCrypto.wrapKey(mine: b, theirs: aPub, scope: "G", kid: 2, uid: "someone-else"))
        XCTAssertNotEqual(hex(k1), hex(k3), "bound to the member it is for")
    }

    // MARK: Invites carry the key only after "#"

    func testSealedInvitesParseInEveryForm() throws {
        let inv = SGInvite(code: "CIRCLE-ABCDEFGHJK", secret: "ABCDEFGHJKLMNPQR", gid: "AbCdEfGhIjKlMnOpQrSt", kid: 3)
        let url = inv.url()
        let comps = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertNil(comps.query, "nothing in the query: \(url)")
        XCTAssertEqual(SGInvite.parse(url.absoluteString), inv)
        XCTAssertEqual(SGInvite.parse("https://holysteps.org/join?c=CIRCLE-ABCDEFGHJK#g=AbCdEfGhIjKlMnOpQrSt&k=ABCDEFGHJKLMNPQR&e=3"), inv)
        let typed = try XCTUnwrap(SGInvite.parse("circle-abcdefghjk-abcdefghjklmnpqr"))
        XCTAssertEqual(typed.code, "CIRCLE-ABCDEFGHJK"); XCTAssertEqual(typed.secret, "ABCDEFGHJKLMNPQR"); XCTAssertNil(typed.kid)
        XCTAssertNil(SGInvite.parse("CIRCLE-ABCDEFGHJK"), "an older code has no key")
        XCTAssertNil(SGInvite.parse("LINK-ABCDEFGHJK-QRSTUVWXYZ234567"), "partner invites keep their own form")
        // The invite inbox and scanned QR codes keep the key as the typed form.
        XCTAssertEqual(InviteLinks.parts(url).code, "CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR")
        XCTAssertEqual(InviteLinks.url(code: "CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR").absoluteString,
                       "https://holysteps.org/join#c=CIRCLE-ABCDEFGHJK&k=ABCDEFGHJKLMNPQR")
    }

    func testSafetyInviteCarriesTheCircleKeyAfterTheHash() throws {
        XCTAssertEqual(SafetyModel.splitInvite("abcd-2345-ABCDEFGHJKLMNPQR").code, "ABCD2345")
        XCTAssertEqual(SafetyModel.splitInvite("ABCD2345ABCDEFGHJKLMNPQR").secret, "ABCDEFGHJKLMNPQR")
        XCTAssertNil(SafetyModel.splitInvite("ABCD-2345").secret, "an older invite")
        let url = InviteLinks.url(code: "ABCD2345-ABCDEFGHJKLMNPQR", kind: "safety")
        XCTAssertNil(URLComponents(url: url, resolvingAgainstBaseURL: false)?.query)
        XCTAssertTrue(url.absoluteString.contains("k=ABCDEFGHJKLMNPQR"))
        let back = InviteLinks.parts(url)
        XCTAssertEqual(back.kind, "safety")
        XCTAssertEqual(SafetyModel.splitInvite(back.code ?? "").secret, "ABCDEFGHJKLMNPQR")
        // After a rotation (integration, Dec 9): the epoch travels as "-KID" typed and &e=KID in the link, as Android.
        let r = SafetyModel.splitInvite("ABCD-2345-ABCDEFGHJKLMNPQR-3")
        XCTAssertEqual(r.code, "ABCD2345"); XCTAssertEqual(r.secret, "ABCDEFGHJKLMNPQR"); XCTAssertEqual(r.kid, 3)
        XCTAssertEqual(SafetyModel.splitInvite("ABCD2345-ABCDEFGHJKLMNPQR").kid, 0)
        let u3 = InviteLinks.url(code: "ABCD2345-ABCDEFGHJKLMNPQR-3", kind: "safety")
        XCTAssertEqual(u3.absoluteString, "https://holysteps.org/join#c=ABCD2345&t=safety&k=ABCDEFGHJKLMNPQR&e=3")
        XCTAssertEqual(SafetyModel.splitInvite(InviteLinks.parts(u3).code ?? "").kid, 3)
        // Android's link for the same invite reads the same.
        let android = try XCTUnwrap(URL(string: "https://holysteps.org/join#c=ABCD2345&t=safety&k=ABCDEFGHJKLMNPQR&e=3"))
        XCTAssertEqual(InviteLinks.parts(android).code, "ABCD2345-ABCDEFGHJKLMNPQR-3")
    }

    // MARK: Ciphertext-only group documents

    /// A group's meta and cards travel only inside sealed relay boxes (RelayGroups): nothing readable reaches the server.
    func testNewGroupMessagesHoldNoNamesOrText() throws {
        let c = RelayCrypto.caps(secret: "ABCDEFGHJKLMNPQRSTUVWXYZ23", epoch: 0)
        let meta: RelayJSON = ["t": "meta", "from": "uid-test", "at": 1_000, "meta": ["kind": "cycle", "name": "Endo sisters"], "owner": "uid-test", "admins": [String]()]
        let card: RelayJSON = ["t": "card", "from": "uid-test", "at": 1_001, "data": ["name": "Ama"], "pub": "P"]
        var wire = ""
        for m in [meta, card] {
            let box = try XCTUnwrap(RelayCrypto.sealMessage(m, caps: c))
            wire += box
            XCTAssertEqual(RJ.str(RelayCrypto.openMessage(box, caps: c)?["t"]), RJ.str(m["t"]))
            XCTAssertEqual(Data(base64Encoded: box)?.count, 1024, "padded to a bucket")
        }
        for secret in ["Endo sisters", "Ama", "cycle", "uid-test"] {
            XCTAssertFalse(wire.contains(secret), secret)
            XCTAssertFalse(wire.contains(Data(secret.utf8).base64EncodedString()), secret)
        }
    }

    // MARK: Prayer Wall

    @MainActor func testWallPostsCarryNoAccountOrWallKey() {
        let f = WallModel.postFields(ah: String(repeating: "0", count: 64), name: "Ama", anonymous: true, type: .PRAYER_REQUEST,
                                     text: "Please pray", flagged: false, now: 1_000)
        for banned in ["authorKey", "authorUid", "uid", "reportCount"] { XCTAssertNil(f[banned], banned) }
        XCTAssertEqual(f["authorName"] as? String, "", "anonymous: no name")
        XCTAssertEqual(RJ.int(f["v"]), 3, "Android's wallPostFields")
        XCTAssertEqual(RJ.long(f["exp"]), 1_000 + 7 * 86_400_000, "7 days, the relay's limit")
        XCTAssertEqual(Set(f.keys), ["v", "ah", "authorName", "anonymous", "type", "text", "createdAt", "exp", "flagged"])
    }

    /// The Prayer Wall is Android's board: posts, praying (+1/-1), answers by the author, comments and tombs.
    @MainActor func testWallBoardItemsAsAndroidWritesThem() {
        // The post's `ah` and the next value down its chain (what its own author proves next, to answer or tomb it).
        let nextAh = BoardCap.h("test-wall-seed"), postAh = BoardCap.h(nextAh)
        let items: [String: RelayJSON] = [
            "p1": ["t": "post", "id": "p1", "ah": postAh, "authorName": "Kofi", "anonymous": false, "type": "PRAYER_REQUEST", "text": "Pray for my mum",
                   "createdAt": 10, "exp": 99_999, "flagged": false, "v": 3],
            "pray:1": ["t": "pray", "id": "pray:1", "post": "p1", "d": 1], "pray:2": ["t": "pray", "id": "pray:2", "post": "p1", "d": 1],
            "pray:3": ["t": "pray", "id": "pray:3", "post": "p1", "d": -1],
            "c:x": ["t": "c", "id": "c:x", "post": "p1", "text": "Praying", "createdAt": 11, "ah": "B"],
            "ans:p1": ["t": "ans", "id": "ans:p1", "post": "p1", "answered": true, "note": "She is home", "ah": nextAh],
        ]
        let p = WallModel.posts(from: items).first!
        XCTAssertEqual(p.id, "p1"); XCTAssertEqual(p.prayingCount, 1); XCTAssertEqual(p.commentCount, 1)
        XCTAssertTrue(p.answered); XCTAssertEqual(p.answeredNote, "She is home")
        var forged = items; forged["ans:p1"]?["ah"] = "Z"
        XCTAssertFalse(WallModel.posts(from: forged).first!.answered, "only the author marks it answered")
        let board = RelayBoard(name: "test-\(UUID().uuidString)", secret: "TEST-BOARD", keepDays: 7)
        board.applyItem(items["p1"]!)
        board.applyItem(["t": "tomb", "id": "p1", "ah": "Z"])
        XCTAssertNotNil(board.items["p1"], "not the author")
        board.applyItem(["t": "tomb", "id": "p1", "ah": nextAh])
        XCTAssertNil(board.items["p1"])
        board.applyItem(items["p1"]!)
        XCTAssertNil(board.items["p1"], "a tombed id never comes back")
        XCTAssertEqual(RelayBoard.wallSecret, "HOLYSTEPS-PRAYER-WALL-V1")
    }

    // MARK: AI

    @MainActor func testAIRequestCarriesOnlyTypedText() {
        let p = AIProxy.payload(system: "Be kind.", conversation: [(mine: true, text: "How do I pray?")], spanish: false)
        XCTAssertEqual(Set(p.keys), ["system", "messages", "ageConfirmed", "userInitiatedChat", "privacyMode"])
        XCTAssertEqual(p["privacyMode"] as? String, "typed_text_only_v1")
        XCTAssertEqual(p["userInitiatedChat"] as? Bool, true)
        XCTAssertNil(p["birthYear"]); XCTAssertNil(p["healthContext"]); XCTAssertNil(p["uid"])
        XCTAssertFalse(FaithCoach.typedOnlySystem(question: "How do I pray?").contains("Their name is"))
    }

    // MARK: Nothing logs a session, a hello or an avatar upload

    func testNoSessionLogHelloOrAvatarUploadInTheApp() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        let dir = root.appendingPathComponent("Sources")
        guard FileManager.default.fileExists(atPath: dir.path) else { throw XCTSkip("sources not next to the tests") }
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") {
            let text = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
            for banned in ["\"/holysteps/api/session\"", "uploadType=media", "\"birthYear\": birthYear", "\"healthContext\"] ="] {
                XCTAssertFalse(text.contains(banned), "\(banned) in \(path)")
            }
        }
        XCTAssertFalse(AppTelemetry.shareActivity(stored: true))
    }

    // MARK: Device backups and the encrypted backup

    @MainActor func testPersonalFoldersAreExcludedFromDeviceBackups() {
        DeviceBackupExclusion.apply()
        for dir in DeviceBackupExclusion.personalFolders() { XCTAssertTrue(DeviceBackupExclusion.isExcluded(dir), dir.path) }
        XCTAssertTrue(Backup.backedUpFiles.contains(AvatarStore.fileName), "the photo comes back through the encrypted backup")
    }

    func testNewKeysTravelOnlyInTheEncryptedBackup() {
        XCTAssertTrue(Backup.isPairingItem(SGKeys.prefix + "abc"))
        XCTAssertTrue(Backup.isPairingItem(SGKeys.deviceKeyName))
        XCTAssertTrue(Backup.isPairingItem(AuthorTokens.keyName))
        XCTAssertFalse(Backup.isPairingItem("backupCode"))
    }

    // MARK: Recovery escrow ends

    func testNoNewRecoveryEscrow() async {
        XCTAssertTrue(Recovery.newEnrollmentEnded)
        let err = await Recovery.enroll("someone@example.com")
        XCTAssertEqual(err, Recovery.endedMessage)
    }

    func testEverySubpoenaFreeLineHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_subpoena.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertGreaterThan(table.count, 25)
        for line in [Recovery.endedMessage, RecoveryText.sealedCopy, "Save your recovery code", "Show my recovery code"] {
            XCTAssertNotNil(table[line], line)
        }
    }
}

/// The independent review's fixes (REVIEW.md, Dec 9 2026).
final class SubpoenaReviewFixTests: XCTestCase {
    /// Live rooms in a sealed circle name the sealed group, as the server's live.ts maps it (must-fix 1).
    func testLiveRoomsNameTheSealedGroup() {
        let b = LiveAPI.body("join", circle: "AbCdEfGhIjKlMnOpQrSt", rid: "room1")
        XCTAssertEqual(b["gt"] as? String, "sg")
        XCTAssertEqual(b["gid"] as? String, "AbCdEfGhIjKlMnOpQrSt")
        XCTAssertEqual(LiveAPI.roomsParent("AbCdEfGhIjKlMnOpQrSt"), "sg/AbCdEfGhIjKlMnOpQrSt")
    }

    /// An SOS box carries its kind, time and request id; a box re-posted or relabeled doesn't match (S2).
    @MainActor func testSafetyAlertIsBoundToItsKindAndTime() {
        let t0: Int64 = 1_000_000_000, now = t0 + 120_000
        let p = SafetyModel.alertPayload(kind: "SOS", rid: "r-1", at: t0, from: "u1", name: "Ama", lat: 1, lng: 2, accuracy: 5)
        let opened = p.mapValues(SG.fs)
        XCTAssertEqual(Set(opened.keys), ["kind", "rid", "at", "from", "name", "lat", "lng", "accuracy"])
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0 + 60_000, sealed: opened, id: "a1b2c3_r-1", now: now), .bound)
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0, sealed: opened, id: "a1b2c3_other", now: now), .mismatch, "another request's id")
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SAFE", at: t0, sealed: opened, now: now), .mismatch, "relabeled")
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0 + 73 * 3_600_000, sealed: opened, now: now), .mismatch, "sealed > 72 h before the server's time")
        var noRid = opened; noRid["rid"] = nil
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0, sealed: noRid, now: now), .mismatch)
        let old: [String: FSValue] = ["from": .string("u1"), "name": .string("Ama")]
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0, sealed: old, now: now), .unverified, "an older app's box, marked")
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: t0, sealed: old, now: t0 + 73 * 3_600_000), .mismatch)
    }

    /// The sender's phone clock can be hours off: the sealed time is judged only against the server's alert time, and a
    /// clock gap alone never hides an SOS (CONTRACT 2.6, "SOS clock gap"; the same cases as Android's
    /// sosIsNeverHiddenByAClockGap).
    @MainActor func testSOSIsNeverHiddenByAClockGap() {
        let server: Int64 = 1_800_000_000_000, hour: Int64 = 3_600_000
        func sealed(_ at: Int64, kind: String = "SOS", rid: String = "r1") -> [String: FSValue] {
            SafetyModel.alertPayload(kind: kind, rid: rid, at: at, from: "u1", name: "Ama", lat: 1, lng: 2, accuracy: 5).mapValues(SG.fs)
        }
        // The receiver's own clock plays no part in the time check: try it far ahead and far behind too.
        for now in [server + 60_000, server + 50 * hour, server - 30 * hour] {
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 2 * hour), id: "p_r1", now: now), .bound, "2 h behind")
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server + 2 * hour), id: "p_r1", now: now), .bound, "2 h ahead")
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 11 * hour), id: "p_r1", now: now), .bound, "11 h behind")
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server + 11 * hour), id: "p_r1", now: now), .bound, "11 h ahead")
            // A bigger gap still shows, marked "Time may be off".
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 30 * hour), id: "p_r1", now: now), .timeOff)
            XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server + 120 * hour), id: "p_r1", now: now), .timeOff)
        }
        // Replays: sealed more than 72 h before the server's time, or a request id already shown under another alert.
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 73 * hour), id: "p_r1", now: server), .mismatch)
        let seen = ["r1": "q_r1"]
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 2 * hour), id: "p_r1", now: server, seen: seen), .mismatch, "replayed old id")
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server - 2 * hour), id: "q_r1", now: server, seen: seen), .bound, "the same alert again")
        // Kind mismatch both ways, and a request id that isn't the alert id's.
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server, kind: "SAFE"), id: "p_r1", now: server), .mismatch)
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SAFE", at: server, sealed: sealed(server), id: "p_r1", now: server), .mismatch)
        XCTAssertEqual(SafetyModel.alertBinding(kind: "SOS", at: server, sealed: sealed(server), id: "p_r2", now: server), .mismatch)
    }

    /// The support key is pinned in the app; with no pin the app sends nothing (S1).
    func testSupportKeyIsPinned() throws {
        let raw = try XCTUnwrap(HSLink.fromBase64url("B6N8vBQgk8i3VdwbEOhstCY3StFqqFPtC9_AsrhtHHw"))
        XCTAssertTrue(SupportReport.isPinned(raw, pin: SupportReport.sha256Hex(raw)))
        XCTAssertTrue(SupportReport.isPinned(raw, pin: "aaa8fff703b50b22"))
        XCTAssertFalse(SupportReport.isPinned(raw, pin: "0000000000000000"))
        XCTAssertFalse(SupportReport.isPinned(raw, pin: ""), "fails closed")
        XCTAssertFalse(SupportReport.isPinned(Data(repeating: 9, count: 32), pin: SupportReport.sha256Hex(raw)))
        // The production key (CONTRACT "Server agent answers (Dec 9, review fixes)"): pinned by its full fingerprint,
        // which also gives the kid Android pins.
        let prod = try XCTUnwrap(HSLink.fromBase64url("XzVAv64ouDn6a-Yjskgq6h0-vzfCBCCFBEs39ZnGtWE"))
        XCTAssertTrue(SupportReport.isPinned(prod))
        XCTAssertEqual(SupportReport.kid(of: prod), "81850204404eec87")
        XCTAssertFalse(SupportReport.isPinned(raw), "the test vector's key isn't trusted by the app")
    }

    /// Only the group's steward (owner, an admin, or anyone once the owner is gone) wraps keys for others (S6).
    func testOnlyTheStewardWrapsKeys() {
        let g = SGGroup(gid: "AbCdEfGhIjKlMnOpQrSt", memberUids: ["owner", "admin", "member"], ownerUid: "owner",
                        inviteCode: "CHURCH-ABCDEFGHJK", keyEpoch: 0, gate: 0, meta: ["kind": .string("church")], adminUids: ["admin"])
        XCTAssertTrue(SG.mayWrapKeys(g, me: "owner"))
        XCTAssertTrue(SG.mayWrapKeys(g, me: "admin"))
        XCTAssertFalse(SG.mayWrapKeys(g, me: "member"))
        XCTAssertFalse(SG.mayWrapKeys(g, me: "outsider"))
        let ownerGone = SGGroup(gid: g.gid, memberUids: ["member"], ownerUid: "owner", inviteCode: g.inviteCode, keyEpoch: 0, gate: 0, meta: [:])
        XCTAssertTrue(SG.mayWrapKeys(ownerGone, me: "member"))
    }

    /// A moved group never locks its members out: without the plan, it is made free (CONTRACT "Review fixes").
    func testMovedGroupGate() {
        XCTAssertEqual(SG.moveGate(1, anyPlan: true, faith: false), 1)
        XCTAssertEqual(SG.moveGate(1, anyPlan: false, faith: false), 0)
        XCTAssertEqual(SG.moveGate(2, anyPlan: true, faith: false), 0)
        XCTAssertEqual(SG.moveGate(2, anyPlan: true, faith: true), 2)
        XCTAssertEqual(SG.moveGate(0, anyPlan: false, faith: false), 0)
    }

    /// The promise says only what is true now, in English and Spanish (REVIEW 1.1); the AI providers match the website.
    func testPromiseAndAIProvidersSayOnlyWhatIsTrue() throws {
        XCTAssertFalse(PrivacyPromise.text.contains("can't hand over"))
        XCTAssertTrue(PrivacyPromise.text.contains("could be required to hand them over"))
        XCTAssertFalse(ConsentText.activity.contains("no log of when you open the app"))
        // Owner, Dec 15: the app never names the AI provider or its terms; one neutral line says where AI chat goes.
        XCTAssertEqual(AIConsent.providerLine, "AI chat is sent to our AI provider to answer you. HolySteps doesn't keep it.")
        XCTAssertTrue(AIConsent.baseItems.contains { $0.hasPrefix("Journal reflections:") })
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_subpoena.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for line in [PrivacyPromise.text, ConsentText.activity, SupportReport.legalNote, SupportReport.updateNeeded,
                     DeviceBackupNotice.title, DeviceBackupNotice.body, DeviceBackupNotice.action, DeviceBackupNotice.backupOn] {
            XCTAssertNotNil(table[line], line)
        }
        XCTAssertNil(table["We can't hand over what we don't have. Your health, faith and group posts stay on your phone or are encrypted so only you and your group can read them."])
    }

    /// Own legacy words are kept on the phone (once each) and travel in the encrypted backup (S8).
    func testLegacyArchiveKeepsOwnWordsOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let e = LegacyArchive.Entry(kind: "sermonComment", path: "churches/c/sermons/s/comments/x", group: "Grace", text: "Amen", at: 5, ref: "s")
        XCTAssertTrue(LegacyArchive.keep([e], at: url))
        XCTAssertTrue(LegacyArchive.keep([e, LegacyArchive.Entry(kind: "readingNote", path: "readingGroups/r/notes/n", group: "R", text: "Day 1", at: 2)], at: url))
        let all = LegacyArchive.all(at: url)
        XCTAssertEqual(all.map(\.path), ["readingGroups/r/notes/n", "churches/c/sermons/s/comments/x"])
        XCTAssertTrue(Backup.backedUpFiles.contains(LegacyArchive.fileName))
    }

    /// Someone who used HolySteps before is told once that iCloud no longer carries it; a new install isn't (S12).
    func testDeviceBackupNoticeOnlyForEarlierUsers() throws {
        let suite = "deviceBackupNoticeTest", d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        d.removePersistentDomain(forName: suite)
        DeviceBackupNotice.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: DeviceBackupNotice.stateKey), "skip")
        d.removePersistentDomain(forName: suite)
        d.set("Ama", forKey: "name")
        DeviceBackupNotice.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: DeviceBackupNotice.stateKey), "due")
        DeviceBackupNotice.markSeen(defaults: d)
        DeviceBackupNotice.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: DeviceBackupNotice.stateKey), "seen", "once")
        d.removePersistentDomain(forName: suite)
        d.set(true, forKey: "onboarded")
        DeviceBackupNotice.decide(defaults: d, uiTest: true)
        XCTAssertEqual(d.string(forKey: DeviceBackupNotice.stateKey), "skip", "UI test runs never see it")
    }
}

/// "Share with support": sealed to the support key, and only the support private key opens it.
final class SupportReportTests: XCTestCase {
    private func bytes(_ hex: String) -> Data {
        Data(stride(from: 0, to: hex.count, by: 2).map { UInt8(hex.dropFirst($0).prefix(2), radix: 16)! })
    }

    /// The shared vector (integration, Dec 9): the same numbers are in server-fix test/subpoenaFree.test.ts and
    /// Android's SubpoenaFreeTest, so the phone, the server and the console agree byte for byte.
    func testSealMatchesTheServerVector() throws {
        let sup = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: bytes("0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20"))
        XCTAssertEqual(HSLink.base64url(sup.publicKey.rawRepresentation), "B6N8vBQgk8i3VdwbEOhstCY3StFqqFPtC9_AsrhtHHw")
        XCTAssertEqual(SupportReport.kid(of: sup.publicKey.rawRepresentation), "aaa8fff703b50b22")
        let key = SupportReport.Key(kid: "aaa8fff703b50b22", pub: sup.publicKey)
        let eph = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: bytes("404142434445464748494a4b4c4d4e4f505152535455565758595a5b5c5d5e5f"))
        let s = try XCTUnwrap(SupportReport.seal(Data(#"{"v":1,"note":"test vector"}"#.utf8), to: key, ephemeral: eph,
                                                 iv: try AES.GCM.Nonce(data: Data(repeating: 7, count: 12))))
        XCTAssertEqual(s.epk, "eaYx7t4b-cmPEgMs3q3Q56B5OY_HhriMyEbsia-FpRo")
        XCTAssertEqual(s.iv, "BwcHBwcHBwcHBwcH")
        XCTAssertEqual(s.ct, "o8hjRNYpOh9kManrAUEAW5hxu7Ut4ltmO_g4qg3DRlGzErDwP0fkr7x266Y")
        // A key whose id doesn't match isn't used.
        XCTAssertNil(SupportReport.seal(["a": 1], to: SupportReport.Key(kid: "0000000000000000", pub: sup.publicKey)))
    }

    func testReportOpensOnlyWithTheSupportKey() throws {
        let support = Curve25519.KeyAgreement.PrivateKey()
        let key = SupportReport.Key(kid: SupportReport.kid(of: support.publicKey.rawRepresentation), pub: support.publicKey)
        let s = try XCTUnwrap(SupportReport.seal(["app": "1.4.0", "note": "Audio stops"], to: key))
        XCTAssertFalse(s.ct.contains("Audio"))
        let q = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(s.qrText.utf8)) as? [String: Any])
        XCTAssertEqual(Set(q.keys), ["v", "kid", "epk", "iv", "ct"])
        // What the admin console does with the private key.
        func open(_ priv: Curve25519.KeyAgreement.PrivateKey) -> [String: Any]? {
            guard let epkRaw = HSLink.fromBase64url(s.epk), let epk = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: epkRaw),
                  let shared = try? priv.sharedSecretFromKeyAgreement(with: epk), let raw = HSLink.fromBase64url(s.ct),
                  let iv = HSLink.fromBase64url(s.iv), let nonce = try? AES.GCM.Nonce(data: iv),
                  let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: raw.dropLast(16), tag: raw.suffix(16)),
                  let plain = try? AES.GCM.open(box, using: SupportReport.key(shared: shared, epkRaw: epkRaw, pubRaw: support.publicKey.rawRepresentation),
                                                authenticating: Data("\(SupportReport.info)|\(key.kid)".utf8)) else { return nil }
            return try? JSONSerialization.jsonObject(with: plain) as? [String: Any]
        }
        XCTAssertEqual(open(support)?["note"] as? String, "Audio stops")
        XCTAssertNil(open(Curve25519.KeyAgreement.PrivateKey()))
    }

    @MainActor func testNoHealthUnlessTicked() {
        XCTAssertNil(SupportReport.report(includeFeatures: true, includeHealth: false, note: "")["health"])
        XCTAssertNotNil(SupportReport.report(includeFeatures: false, includeHealth: true, note: "")["health"])
    }

    func testPromiseHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_subpoena.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertNotNil(table[PrivacyPromise.text])
        XCTAssertNotNil(table["Share with support"])
    }
}

final class TrustReportTests: XCTestCase {
    /// One rounded number, as Android and the server's trustCore.ts: average unbacked steps over the last 7 finished days.
    func testUnverifiedDailyIsOneRoundedNumber() {
        var days: [String: [Int]] = [:]
        for d in 1...8 { days[String(format: "2026-12-%02d", d)] = [9_400, 1_000] }
        XCTAssertEqual(StepTrust.unverifiedDaily(days, today: "2026-12-09"), 8_000)
        XCTAssertNil(StepTrust.unverifiedDaily(["2026-12-07": [5000, 0], "2026-12-08": [5000, 0]], today: "2026-12-09"))
        XCTAssertNil(StepTrust.unverifiedDaily(days, today: "2026-12-05"), "only finished days count")
    }
}

final class LinkRelayTokenTests: XCTestCase {
    /// The shared vector (integration, Dec 9): k = bytes 00..1f. The same numbers are in server-fix
    /// test/subpoenaFree.test.ts (sync.ts v2) and Android's SubpoenaFreeTest.linkTokenSharedVector.
    func testRelayTokenMatchesTheServerAndAndroid() {
        let k = Data((0..<32).map { UInt8($0) })
        XCTAssertEqual(HSLink.relayToken(key: k), "2iTR2k-SmWyYufRaZg61I4fZybXJl6Dcuf6TxLPMoeQ")
        XCTAssertEqual(HSLink.webToken(key: k), "A2ml3VXBjKkpwZEwHjYHyjlJTYbJk2zOUwYGa2bKfWA")
        // What the browser registers (POST /sync/session {v:2, webHash, phoneHash}).
        XCTAssertEqual(HSLink.sha256Hex(Data(HSLink.relayToken(key: k).utf8)), "bb9c0f9e7b873490b62482348d59dcce3c92edba0d95ddd23332f62aac8026a9")
        XCTAssertEqual(HSLink.sha256Hex(Data(HSLink.webToken(key: k).utf8)), "7fe0e660e8f87502a374555095b918e12e4c58e1f6c7048132d657a71dd3b608")
        XCTAssertNotEqual(HSLink.relayToken(key: k), HSLink.relayToken(key: Data(repeating: 1, count: 32)))
    }
}
