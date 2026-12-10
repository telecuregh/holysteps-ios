import XCTest
import CryptoKit
@testable import HolySteps

/// My Faith Family (TREE-CONTRACT.md, section 9.2): the shared vectors of section 7 (asserted on Android and the server
/// too), the sealed fixed-size count box, typed codes, ISO weeks and buckets, counting, who may choose "who brought you",
/// requests with no account or cookie, decoy padding, teens, `ft` in links, the Link snapshot, Spanish and the wording
/// and motion rules of the new files.
final class FaithFamilyTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }
    private static let newFiles = ["Sources/Core/FaithFamily.swift", "Sources/Core/FaithFamilySync.swift",
                                   "Sources/Screens/FaithFamilyView.swift", "Sources/Screens/FaithFamilyCard.swift"]

    // Section 7.
    private let t = "ABCDEFGHJKLMNPQR"
    private let b = "74103268825825204c986fd04a6985970a9df38ade1c6f5cd7a0f9f3f9c13e84"
    private let k = "50854fb3f6780e852713dbcbc7db5c1035da3591bf49993a1dae9ed9850d1283"
    private let w = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    private let s = "ea866a757e4c38babfa8127cbe9a409d3e1f93a00ff1488ff735fcf917afffd0"
    private let plain = #"{"v":1,"n":5,"k":3,"jw":"2026-W50","p":"000000000000000000000000000000000000000000000000000000"}"#
    private let box = "SFNWAQcHBwcHBwcHBwcHBw4Uug8jNPHOZJR+e0KBPur2i7cOQGfjYWp8u3SF5CgQZ4UFE4IF/ci6Vg8V79Lo/5lM3LOa/47y2QULdOFvDZe7NV4t8bZ5SigN39ZfnPLDhJbPT6vipz6aaFq45b26CL+12pfIprpUWL8QdSeaCn8="

    private var suite: UserDefaults!
    private var suiteName = ""

    override func setUp() {
        super.setUp()
        suiteName = "FaithFamilyTests.\(UUID().uuidString)"
        suite = UserDefaults(suiteName: suiteName)
    }
    override func tearDown() {
        suite.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func hex(_ k: SymmetricKey) -> String { k.withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined() }

    /// A box sealed by hand: any plaintext, any AAD (for the reject cases).
    private func rawSeal(_ plaintext: Data, aad: String, token: String? = nil) throws -> String {
        let tok = token ?? t
        let key = FaithFamily.boxKey(tok, FaithFamily.boxId(tok))
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: AES.GCM.Nonce(data: Data(repeating: 7, count: 12)), authenticating: Data(aad.utf8))
        return (Data([0x48, 0x53, 0x56, 1]) + Data(sealed.nonce) + sealed.ciphertext + sealed.tag).base64EncodedString()
    }

    private func state(first: String = "2026-12-01", slots: [Int] = [], parent: Bool = false) -> FFState {
        var st = FFState(firstOpenDay: first)
        if !slots.isEmpty {
            st.invites = [FFInvite(t: "QRSTUVWXYZ234567", b: FaithFamily.boxId("QRSTUVWXYZ234567"), via: "family", made: "2026-12-02", lastRead: "",
                                   slots: slots.enumerated().map { i, n in
                                       FFSlot(s: String(repeating: "\(i)", count: 64), n: n, k: 0, jw: "2026-W50", seen: "2026-12-10", missing: 0, label: "")
                                   })]
            st.everHadChild = true
        }
        if parent { st.parent = FFParent(t: t, b: b, w: w, jw: "2026-W49", lastPut: "", lastN: -1, lastK: -1, label: "") }
        return st
    }

    // MARK: Vectors

    func testVectorBoxIdKeySlotId() {
        XCTAssertEqual(FaithFamily.boxId(t), b)
        XCTAssertEqual(hex(FaithFamily.boxKey(t, b)), k)
        XCTAssertEqual(FaithFamily.slotSecret(bytes: (0...31).map { UInt8($0) }), w)
        XCTAssertEqual(FaithFamily.slotId(w), s)
        XCTAssertEqual(FaithFamily.plaintext(n: 5, k: 3, jw: "2026-W50"), Data(plain.utf8))
        XCTAssertEqual(Data(plain.utf8).count, 96)
        XCTAssertEqual(FaithFamily.sealSlot(t: t, n: 5, k: 3, jw: "2026-W50", nonce: Array(repeating: 7, count: 12)), box)
        XCTAssertTrue(FaithFamily.isSlotSecret(FaithFamily.newSlotSecret()))
        XCTAssertTrue(FaithFamily.isToken(FaithFamily.newToken()))
    }

    func testVectorOpensSharedBox() {
        XCTAssertEqual(box.count, 172)
        XCTAssertTrue(box.hasPrefix("SFNWAQ"))
        XCTAssertEqual(FaithFamily.openSlot(t: t, box: box), FaithFamily.SlotValue(n: 5, k: 3, jw: "2026-W50"))
        XCTAssertNil(FaithFamily.openSlot(t: "QRSTUVWXYZ234567", box: box), "another token's key can't open it")
    }

    func testSealIsAlways172Chars() throws {
        for n in [0, 1, 99_999] {
            for kk in [0, 10_000] {
                let sealed = try XCTUnwrap(FaithFamily.sealSlot(t: t, n: n, k: kk, jw: "2026-W53"))
                XCTAssertEqual(sealed.count, 172, "n=\(n) k=\(kk)")
                XCTAssertTrue(sealed.range(of: "^SFNWA[Q-Za-f][A-Za-z0-9+/]{165}=$", options: .regularExpression) != nil)
                XCTAssertEqual(FaithFamily.openSlot(t: t, box: sealed), FaithFamily.SlotValue(n: n, k: kk, jw: "2026-W53"))
            }
        }
        XCTAssertNotEqual(FaithFamily.sealSlot(t: t, n: 1, k: 1, jw: "2026-W50"), FaithFamily.sealSlot(t: t, n: 1, k: 1, jw: "2026-W50"),
                          "a fresh nonce every time")
        XCTAssertEqual(FaithFamily.plaintext(n: 100_000, k: 10_000, jw: "2026-W50")?.count, 96)
        XCTAssertNil(FaithFamily.plaintext(n: 100_001, k: 0, jw: "2026-W50"))
        XCTAssertNil(FaithFamily.plaintext(n: 0, k: 10_001, jw: "2026-W50"))
        XCTAssertNil(FaithFamily.plaintext(n: 0, k: 0, jw: "2026-50"))
    }

    func testOpenSlotRejectsBadInput() throws {
        // Wrong size: 97 bytes of plaintext.
        let long = Data((String(plain.dropLast(2)) + "0\"}").utf8)
        XCTAssertEqual(long.count, 97)
        XCTAssertNil(FaithFamily.openSlot(t: t, box: try rawSeal(long, aad: "ff/" + b)))
        // Out of range: n = 100001, still 96 bytes.
        let big = #"{"v":1,"n":100001,"k":3,"jw":"2026-W50","p":"0000000000000000000000000000000000000000000000000"}"#
        XCTAssertEqual(Data(big.utf8).count, 96)
        XCTAssertNil(FaithFamily.openSlot(t: t, box: try rawSeal(Data(big.utf8), aad: "ff/" + b)))
        let negative = #"{"v":1,"n":5,"k":-1,"jw":"2026-W50","p":"00000000000000000000000000000000000000000000000000000"}"#
        XCTAssertEqual(Data(negative.utf8).count, 96)
        XCTAssertNil(FaithFamily.openSlot(t: t, box: try rawSeal(Data(negative.utf8), aad: "ff/" + b)))
        // Wrong AAD.
        XCTAssertNil(FaithFamily.openSlot(t: t, box: try rawSeal(Data(plain.utf8), aad: "ff/" + String(repeating: "0", count: 64))))
        XCTAssertNotNil(FaithFamily.openSlot(t: t, box: try rawSeal(Data(plain.utf8), aad: "ff/" + b)), "control")
        // Not a box at all.
        XCTAssertNil(FaithFamily.openSlot(t: t, box: String(box.dropLast())))
        XCTAssertNil(FaithFamily.openSlot(t: t, box: ""))
        XCTAssertNil(FaithFamily.openSlot(t: t, box: "A" + box.dropFirst()))
    }

    func testTypedForm() {
        XCTAssertEqual(FaithFamily.parseTyped("ff-abcd efgh-jklm npqr"), "ABCDEFGHJKLMNPQR")
        XCTAssertNil(FaithFamily.parseTyped("FF-ABCD-EFGH-JKLM-NPQ0"), "0 is not mapped to O")
        XCTAssertEqual(FaithFamily.typed(t), "FF-ABCD-EFGH-JKLM-NPQR")
        XCTAssertEqual(FaithFamily.parseTyped(FaithFamily.typed(t)), t)
        XCTAssertEqual(FaithFamily.parseTyped("ABCDEFGHJKLMNPQR"), t)
        XCTAssertNil(FaithFamily.parseTyped("ABCDEFGHJKLMNPQ"))
        XCTAssertNil(FaithFamily.parseTyped("FF-ABCD-EFGH-JKLM-NPQI"), "I is not in the alphabet")
        XCTAssertEqual(FaithFamily.parseCode("https://holysteps.org/family#t=ABCDEFGHJKLMNPQR&r=3F9A0C12BD"), t)
        XCTAssertEqual(FaithFamily.parseCode("https://holysteps.org/join#c=CIRCLE-ABCDEFGHJK&k=QRSTUVWXYZ234567&ft=ABCDEFGHJKLMNPQR"), t)
        XCTAssertNil(FaithFamily.parseCode("https://holysteps.org/family?t=ABCDEFGHJKLMNPQR"), "never from the query")
    }

    func testIsoWeekVectors() throws {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        let d1 = try XCTUnwrap(c.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 12)))
        let d2 = try XCTUnwrap(c.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12)))
        XCTAssertEqual(FaithFamily.isoWeek(d1), "2026-W50")
        XCTAssertEqual(FaithFamily.isoWeek(d2), "2026-W53")
        let monday = try XCTUnwrap(FaithFamily.weekStart("2026-W50"))
        XCTAssertEqual(FaithFamily.isoWeek(monday), "2026-W50")
        XCTAssertEqual(c.component(.day, from: monday), 7)
        XCTAssertEqual(FaithFamily.daysBetween("2026-12-01", "2026-12-15"), 14)
    }

    func testBucketVectors() {
        let vectors: [(Int, String)] = [(1, "1"), (2, "2"), (3, "3-5"), (5, "3-5"), (6, "6-10"), (10, "6-10"), (11, "11-25"),
                                        (26, "26-50"), (51, "51-100"), (101, "101+")]
        for (n, want) in vectors { XCTAssertEqual(FaithFamily.bucket(n), want, "\(n)") }
        XCTAssertEqual(FaithFamily.buckets.count, 8)
    }

    // MARK: Counting and headline

    func testCountingDirectAndFurther() {
        let st = state(slots: [0, 2, 3])
        let c = FaithFamily.counts(st)
        XCTAssertEqual(c.direct, 3)
        XCTAssertEqual(c.further, 5)
        XCTAssertEqual(FaithFamily.headline(c, translate: { $0 }), "You brought 3 people to HolySteps, and they brought 5 more.")
        // What this phone writes into its parent's box: n = direct + further, k = direct.
        var withParent = st
        withParent.parent = state(parent: true).parent
        let put = FaithFamily.pendingPut(withParent, today: "2026-12-10")
        XCTAssertEqual(put?.n, 8); XCTAssertEqual(put?.k, 3)
        withParent.parent?.lastPut = "2026-12-10"; withParent.parent?.lastN = 8; withParent.parent?.lastK = 3
        XCTAssertNil(FaithFamily.pendingPut(withParent, today: "2026-12-11"), "nothing changed")
        XCTAssertNotNil(FaithFamily.pendingPut(withParent, today: "2027-01-09"), "30 days old: exp is pushed forward")
        XCTAssertEqual(FaithFamily.pendingTally(st, week: "2026-W50"), "6-10")
        XCTAssertNil(FaithFamily.pendingTally(state(), week: "2026-W50"), "no tally with nobody brought")
    }

    func testHeadlineSingularAndZero() {
        let id: (String) -> String = { $0 }
        XCTAssertEqual(FaithFamily.headline(.init(direct: 0, further: 0), translate: id), "Your tree starts with you. Invite someone to grow it.")
        XCTAssertEqual(FaithFamily.headline(.init(direct: 1, further: 0), translate: id), "You brought 1 person to HolySteps.")
        XCTAssertEqual(FaithFamily.headline(.init(direct: 1, further: 4), translate: id), "You brought 1 person to HolySteps, and they brought 4 more.")
        XCTAssertEqual(FaithFamily.headline(.init(direct: 2, further: 0), translate: id), "You brought 2 people to HolySteps.")
        XCTAssertEqual(FaithFamily.headline(.init(direct: 2, further: 7), translate: id), "You brought 2 people to HolySteps, and they brought 7 more.")
        XCTAssertEqual(FaithFamily.cardLine(.init(direct: 1, further: 0), translate: id), "I brought 1 person to HolySteps.")
        XCTAssertEqual(FaithFamily.cardLine(.init(direct: 1, further: 2), translate: id), "I brought 1 person to HolySteps, and they brought 2 more.")
        XCTAssertEqual(FaithFamily.cardLine(.init(direct: 4, further: 0), translate: id), "I brought 4 people to HolySteps.")
        XCTAssertEqual(FaithFamily.cardLine(.init(direct: 4, further: 9), translate: id), "I brought 4 people to HolySteps, and they brought 9 more.")
    }

    // MARK: Who may choose "who brought you"

    func testEligibilityRules() {
        let today = "2026-12-10", other = "QRSTUVWXYZ234567"
        let fresh = state(first: "2026-12-01")
        XCTAssertNil(FaithFamily.refusal(token: t, fresh, today: today, teen: false, kids: false, flagOn: true), "a new adult gets the sheet")
        XCTAssertEqual(FaithFamily.refusal(token: t, fresh, today: today, teen: true, kids: false, flagOn: true), .teen)
        XCTAssertEqual(FaithFamily.refusal(token: t, fresh, today: today, teen: false, kids: true, flagOn: true), .kids)
        XCTAssertEqual(FaithFamily.refusal(token: t, fresh, today: today, teen: false, kids: false, flagOn: false), .off)
        XCTAssertEqual(FaithFamily.refusal(token: other, state(parent: true), today: today, teen: false, kids: false, flagOn: true), .hasParent)
        XCTAssertEqual(FaithFamily.refusal(token: t, state(slots: [0]), today: today, teen: false, kids: false, flagOn: true), .hasChildren)
        XCTAssertEqual(FaithFamily.refusal(token: t, state(first: "2026-12-01"), today: "2026-12-16", teen: false, kids: false, flagOn: true), .notNew, "day 15")
        XCTAssertNil(FaithFamily.refusal(token: t, state(first: "2026-12-01"), today: "2026-12-15", teen: false, kids: false, flagOn: true), "day 14")
        var own = fresh
        FaithFamily.newInvite(&own, via: "family", today: today, token: t)
        XCTAssertEqual(FaithFamily.refusal(token: t, own, today: today, teen: false, kids: false, flagOn: true), .ownToken)
        XCTAssertEqual(FaithFamily.refusal(token: "nope", fresh, today: today, teen: false, kids: false, flagOn: true), .badCode)
        XCTAssertEqual(FaithFamily.refusalLine(.badCode), "That code isn't valid.")
        XCTAssertEqual(FaithFamily.refusalLine(.notNew), "This invite is for people new to HolySteps.")
        XCTAssertEqual(FaithFamily.refusalLine(.hasParent), "You're already on the tree of the person who brought you.")
        XCTAssertEqual(FaithFamily.refusalLine(.hasChildren), "You've already brought people to HolySteps, so your tree starts with you.")
        // "Yes": a parent with a new slot secret and this ISO week; the pending token is cleared.
        var yes = fresh
        yes.pendingToken = t
        FaithFamily.adopt(&yes, token: t, today: today, week: "2026-W50")
        XCTAssertEqual(yes.parent?.b, b)
        XCTAssertEqual(yes.parent?.jw, "2026-W50")
        XCTAssertTrue(FaithFamily.isSlotSecret(yes.parent?.w ?? ""))
        XCTAssertNil(yes.pendingToken)
        XCTAssertEqual(FaithFamily.pendingPut(yes, today: today)?.n, 0)
        // The sheet is offered once per token.
        var asked = fresh
        XCTAssertTrue(asked.markAsked(t)); XCTAssertFalse(asked.markAsked(t))
    }

    func testNoCycleWhenPhoneHasChildren() throws {
        var st = state(first: "2026-12-09")
        let mine = FaithFamily.newInvite(&st, via: "family", today: "2026-12-09")
        let sealed = try XCTUnwrap(FaithFamily.sealSlot(t: mine, n: 0, k: 0, jw: "2026-W50"))
        let id = FaithFamily.boxId(mine)
        XCTAssertEqual(FaithFamily.readIds(st, today: "2026-12-10"), [id])
        FaithFamily.applyRead(&st, rows: [id: [(s: s, box: sealed)]], asked: [id], today: "2026-12-10")
        XCTAssertEqual(FaithFamily.counts(st).direct, 1)
        XCTAssertTrue(st.everHadChild)
        XCTAssertEqual(FaithFamily.canChooseParent(st, today: "2026-12-10", teen: false, kids: false, flagOn: true), .hasChildren)
        // The child leaves: one read keeps the slot, the second removes it; the phone still can't choose a parent.
        FaithFamily.applyRead(&st, rows: [:], asked: [id], today: "2026-12-11")
        XCTAssertEqual(FaithFamily.counts(st).direct, 1)
        FaithFamily.applyRead(&st, rows: [:], asked: [id], today: "2026-12-12")
        XCTAssertEqual(FaithFamily.counts(st).direct, 0)
        XCTAssertEqual(FaithFamily.canChooseParent(st, today: "2026-12-12", teen: false, kids: false, flagOn: true), .hasChildren)
        // A row that isn't a real box for this invite is ignored.
        FaithFamily.applyRead(&st, rows: [id: [(s: s, box: box)]], asked: [id], today: "2026-12-13")
        XCTAssertEqual(FaithFamily.counts(st).direct, 0)
    }

    // MARK: Requests

    func testRequestsHaveNoAuthorizationOrIds() throws {
        let c = FaithFamilySync.configuration
        XCTAssertNil(c.httpCookieStorage)
        XCTAssertFalse(c.httpShouldSetCookies)
        XCTAssertEqual(c.httpCookieAcceptPolicy, .never)
        XCTAssertNil(c.urlCache)
        XCTAssertNil(c.urlCredentialStorage)
        XCTAssertTrue((c.httpAdditionalHeaders ?? [:]).isEmpty)
        XCTAssertEqual(c.timeoutIntervalForRequest, 15)

        let requests: [(URLRequest, Set<String>)] = [
            (FaithFamilySync.request("/slot", body: FaithFamilySync.slotBody(b: b, w: w, box: box)), ["v", "b", "w", "box"]),
            (FaithFamilySync.request("/slot/delete", body: FaithFamilySync.deleteBody(b: b, w: w)), ["v", "b", "w"]),
            (FaithFamilySync.request("/read", body: FaithFamilySync.readBody(ids: [b])), ["v", "ids"]),
            (FaithFamilySync.request("/tally", body: FaithFamilySync.tallyBody(week: "2026-W50", bucket: "3-5")), ["v", "week", "bucket"]),
        ]
        for (r, keys) in requests {
            XCTAssertEqual(r.httpMethod, "POST")
            XCTAssertEqual(r.url?.host, "holysteps.org")
            XCTAssertTrue(r.url?.path.hasPrefix("/holysteps/api/family/") == true)
            XCTAssertNil(r.url?.query, "ids are never in the address")
            XCTAssertFalse(r.httpShouldHandleCookies)
            XCTAssertEqual(r.allHTTPHeaderFields ?? [:], ["Content-Type": "application/json"])
            XCTAssertNil(r.value(forHTTPHeaderField: "Authorization"))
            XCTAssertNil(r.value(forHTTPHeaderField: "Cookie"))
            let o = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(r.httpBody)) as? [String: Any])
            XCTAssertEqual(Set(o.keys), keys)
            XCTAssertEqual(o["v"] as? Int, 1)
            let text = String(data: r.httpBody ?? Data(), encoding: .utf8) ?? ""
            XCTAssertFalse(text.contains(t), "the token never leaves the phone")
        }
        // No account id, token or device id anywhere in the sync code.
        let sync = try source("Sources/Core/FaithFamilySync.swift")
        for banned in ["Authorization", "Bearer", "accountUid", "AccountStore", "identifierForVendor", "URLSession.shared"] {
            XCTAssertFalse(sync.contains(banned), banned)
        }
    }

    func testReadIsPaddedWithDecoys() {
        let three = (0..<3).map { _ in FaithFamilySync.randomHex64() }
        let one = FaithFamilySync.paddedIdLists(three + [three[0]])
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual(one[0].count, 8)
        XCTAssertTrue(Set(three).isSubset(of: Set(one[0])))
        XCTAssertTrue(one[0].allSatisfy(FaithFamily.isHex64))
        let many = (0..<70).map { _ in FaithFamilySync.randomHex64() }
        let lists = FaithFamilySync.paddedIdLists(many)
        XCTAssertEqual(lists.map(\.count), [64, 8])
        XCTAssertTrue(lists.allSatisfy { $0.count % 8 == 0 && $0.count <= 64 })
        XCTAssertEqual(Set(lists.flatMap { $0 }).intersection(many).count, 70)
        let sixteen = FaithFamilySync.paddedIdLists(Array(many.prefix(9)))
        XCTAssertEqual(sixteen.map(\.count), [16])
        XCTAssertEqual(FaithFamilySync.paddedIdLists([]).count, 0)
        XCTAssertEqual(FaithFamilySync.paddedIdLists(["not hex"]).count, 0)
    }

    // MARK: Teens and links

    func testTeenMakesNoCallsAndNoFt() {
        XCTAssertFalse(FaithFamilySync.canCall(teen: true, kids: false, flagOn: true))
        XCTAssertFalse(FaithFamilySync.canCall(teen: false, kids: true, flagOn: true))
        XCTAssertFalse(FaithFamilySync.canCall(teen: false, kids: false, flagOn: false))
        XCTAssertTrue(FaithFamilySync.canCall(teen: false, kids: false, flagOn: true))
        XCTAssertFalse(FaithFamilyLinks.allowed(teen: true, kids: false, flagOn: true))
        XCTAssertFalse(FaithFamilyLinks.allowed(teen: false, kids: true, flagOn: true))
        XCTAssertFalse(FaithFamilyLinks.allowed(teen: false, kids: false, flagOn: false))
        let teenOK = FaithFamilyLinks.allowed(teen: true, kids: false, flagOn: true)
        let group = InviteLinks.url(code: "CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR")
        XCTAssertEqual(FaithFamilyLinks.invite(group, via: "group", allowed: teenOK, suite), group)
        XCTAssertNil(FaithFamilyLinks.familyLink(ref: "3F9A0C12BD", allowed: teenOK, suite))
        XCTAssertNil(FaithFamilyLinks.token(via: "duel", scope: "duel:K7M2QX9HTW4P", allowed: teenOK, suite))
        XCTAssertNil(FaithFamilyStore.load(suite), "nothing was written")
        // A teen never gets the sheet, and the family screen ignores a link's token (HolyIntents).
        XCTAssertEqual(FaithFamily.canChooseParent(state(), today: "2026-12-10", teen: true, kids: false, flagOn: true), .teen)
        XCTAssertTrue(TeenProfile.allows(.faithFamily("ABCDEFGHJKLMNPQR"), teen: true), "the screen opens as My groups")
    }

    func testLinksCarryFtOnlyWhereAllowed() throws {
        // The owner's switch as the app-config would set it (default on), put back afterwards.
        let saved = UserDefaults.standard.object(forKey: FaithFamilyFlag.key)
        UserDefaults.standard.set(true, forKey: FaithFamilyFlag.key)
        defer { UserDefaults.standard.set(saved, forKey: FaithFamilyFlag.key) }
        // family
        let family = try XCTUnwrap(FaithFamilyLinks.familyLink(ref: "3f9a0c12bd", allowed: true, suite))
        XCTAssertTrue(family.absoluteString.hasPrefix("https://holysteps.org/family#t="))
        XCTAssertTrue(family.absoluteString.hasSuffix("&r=3F9A0C12BD"))
        XCTAssertNil(family.query)
        let ft = try XCTUnwrap(FaithFamily.familyToken(in: family))
        guard case .faithFamily(let routed)? = DeepLinks.route(family) else { return XCTFail("family route") }
        XCTAssertEqual(routed, ft)
        // group, safety, pair
        let group = FaithFamilyLinks.invite(InviteLinks.url(code: "CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR"), via: "group", allowed: true, suite)
        XCTAssertTrue(group.absoluteString.hasPrefix("https://holysteps.org/join#c=CIRCLE-ABCDEFGHJK&k=ABCDEFGHJKLMNPQR&ft="))
        XCTAssertEqual(InviteLinks.parts(group).code, "CIRCLE-ABCDEFGHJK-ABCDEFGHJKLMNPQR", "the join itself ignores ft")
        XCTAssertNotNil(FaithFamily.offeredToken(in: group))
        XCTAssertEqual(FaithFamilyLinks.via(code: "ABCD2345-ABCDEFGHJKLMNPQR", kind: "safety"), "safety")
        let safety = FaithFamilyLinks.invite(InviteLinks.url(code: "ABCD2345-ABCDEFGHJKLMNPQR-3", kind: "safety"), via: "safety", allowed: true, suite)
        XCTAssertTrue(safety.absoluteString.contains("&e=3&ft="))
        XCTAssertEqual(SafetyModel.splitInvite(InviteLinks.parts(safety).code ?? "").kid, 3)
        XCTAssertEqual(FaithFamilyLinks.via(code: "LINK-ABCDEFGHJK-QRSTUVWXYZ234567", kind: nil), "pair")
        XCTAssertEqual(FaithFamilyLinks.via(code: "FAITH-ABCDEFGHJK", kind: nil), "group")
        XCTAssertNil(FaithFamilyLinks.via(code: "ABCD2345", kind: "baby"), "a shared baby log carries no token")
        // duel
        let duelFt = try XCTUnwrap(FaithFamilyLinks.token(via: "duel", scope: "duel:K7M2QX9HTW4P", allowed: true, suite))
        let duel = DuelChallenge.shareURL(code: "K7M2QX9HTW4P", ref: "3F9A0C12BD", ft: duelFt)
        XCTAssertEqual(duel.absoluteString, "https://holysteps.org/duel#d=K7M2QX9HTW4P&r=3F9A0C12BD&ft=" + duelFt)
        XCTAssertEqual(DuelChallenge.code(inLink: duel), "K7M2QX9HTW4P")
        XCTAssertEqual(FaithFamily.offeredToken(in: duel), duelFt)
        XCTAssertEqual(FaithFamilyLinks.token(via: "duel", scope: "duel:K7M2QX9HTW4P", allowed: true, suite), duelFt, "the same share keeps its token")
        // Every token above is an invite of this phone, with its kind.
        let invites = try XCTUnwrap(FaithFamilyStore.load(suite)).invites
        XCTAssertEqual(Set(invites.map(\.via)), ["family", "group", "safety", "duel"])
        XCTAssertTrue(invites.contains { $0.t == ft && $0.b == FaithFamily.boxId(ft) })
        // verse and walk shares: never.
        for kind in [ShareLinks.Kind.verse, .walk, .prayer, .testimony, .recap] {
            XCTAssertFalse(ShareLinks.text(kind).contains("ft="), kind.rawValue)
        }
        XCTAssertFalse(DuelChallenge.shareURL(code: "K7M2QX9HTW4P", ref: nil).absoluteString.contains("ft="))
    }

    // MARK: Backup and HolySteps Link

    func testLinkSnapshotExcludesFaithFamily() {
        XCTAssertEqual(FaithFamily.key, "faithFamily.v1")
        XCTAssertTrue(Backup.isLinkExcludedKey("faithFamily.v1"))
        XCTAssertFalse(Backup.isDeviceKey("faithFamily.v1"), "it travels in the sealed backup")
        XCTAssertTrue(Backup.isLinkExcludedKey("freedom.vault"))
        XCTAssertFalse(Backup.isLinkExcludedKey("journal"))
        XCTAssertTrue(Backup.isDeviceKey(FaithFamilyFlag.key))
        // The state round-trips as the contract's JSON, and Android's JSON (pendingToken null, no "asked") reads.
        var st = state(slots: [2], parent: true)
        st.lastTallyWeek = "2026-W50"
        FaithFamilyStore.save(st, suite)
        XCTAssertEqual(FaithFamilyStore.load(suite), st)
        let android = #"{"v":1,"firstOpenDay":"2026-12-10","parent":null,"invites":[{"t":"ABCDEFGHJKLMNPQR","b":"\#(b)","via":"group","made":"2026-12-10","lastRead":"","slots":[]}],"lastTallyWeek":"","pendingToken":null,"everHadChild":false}"#
        let decoded = try? JSONDecoder().decode(FFState.self, from: Data(android.utf8))
        XCTAssertEqual(decoded?.invites.first?.via, "group")
        XCTAssertNil(decoded?.parent)
    }

    // MARK: Words and motion

    func testSpanishStrings() throws {
        let data: Data
        if let d = Bundle.main.resourceData("ios_es_faithfamily.json") { data = d }
        else { data = try Data(contentsOf: Self.repoRoot.appendingPathComponent("Resources/ios_es_faithfamily.json")) }
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let contract: [String: String] = [
            "My Faith Family": "Mi familia de fe", "My groups": "Mis grupos", "You": "Tú", "Who brought you": "Quien te trajo",
            "Your tree starts with you. Invite someone to grow it.": "Tu árbol empieza contigo. Invita a alguien para que crezca.",
            "You brought {0} people to HolySteps, and they brought {1} more.": "Trajiste a {0} personas a HolySteps, y ellas trajeron a {1} más.",
            "You brought 1 person to HolySteps, and they brought {0} more.": "Trajiste a 1 persona a HolySteps, y esa persona trajo a {0} más.",
            "You brought {0} people to HolySteps.": "Trajiste a {0} personas a HolySteps.",
            "You brought 1 person to HolySteps.": "Trajiste a 1 persona a HolySteps.",
            "{0} more through them": "{0} más por medio de esta persona", "+{0} more": "+{0} más", "Joined in {0}": "Se unió en {0}",
            "Name this branch": "Ponle nombre a esta rama",
            "Only you see this name. It stays on this phone.": "Solo tú ves este nombre. Se queda en este teléfono.",
            "Groups": "Grupos", "Circles": "Círculos", "Family relay": "Relevo familiar", "Faith community": "Comunidad de fe",
            "Challenges": "Retos", "{0} challenges played · {1} rivals": "{0} retos jugados · {1} rivales", "Partners": "Compañeros",
            "Step league · Tier {0}": "Liga de pasos · Nivel {0}", "Walk Safety": "Camina Seguro",
            "Youth group you lead": "Grupo de jóvenes que diriges", "Cycle circle": "Círculo del ciclo", "{0} people": "{0} personas",
            "1 person": "1 persona", "Invite someone": "Invitar a alguien", "Show my code": "Mostrar mi código",
            "Have an invite code?": "¿Tienes un código de invitación?", "Enter the code": "Escribe el código", "Paste": "Pegar",
            "Connect": "Conectar", "Share my faith family": "Compartir mi familia de fe", "Show as list": "Ver como lista",
            "Show as tree": "Ver como árbol", "See your faith family": "Ver tu familia de fe",
            "Couldn't update counts right now. Showing what this phone already knows.": "No se pudieron actualizar los conteos ahora. Mostramos lo que este teléfono ya sabe.",
            "Did this person bring you to HolySteps?": "¿Esta persona te trajo a HolySteps?",
            "Yes, they brought me": "Sí, esa persona me trajo", "No, I was already here": "No, ya estaba aquí",
            "That code isn't valid.": "Ese código no es válido.", "Remove who brought me": "Quitar a quien me trajo",
            "You'll leave their tree. They'll see one less person.": "Saldrás de su árbol. Verá una persona menos.",
            "Counts from further down the tree can take a few days to arrive.": "Los conteos de más abajo en el árbol pueden tardar unos días en llegar.",
            "My faith family": "Mi familia de fe", "Walking in faith together": "Caminando juntos en la fe",
            "I brought {0} people to HolySteps, and they brought {1} more.": "Traje a {0} personas a HolySteps, y ellas trajeron a {1} más.",
            "I brought 1 person to HolySteps, and they brought {0} more.": "Traje a 1 persona a HolySteps, y esa persona trajo a {0} más.",
            "I brought {0} people to HolySteps.": "Traje a {0} personas a HolySteps.", "I brought 1 person to HolySteps.": "Traje a 1 persona a HolySteps.",
            "Join my faith family on HolySteps: {0}": "Únete a mi familia de fe en HolySteps: {0}",
        ]
        for (en, sp) in contract { XCTAssertEqual(es[en], sp, en) }
        for line in [FaithFamily.Refusal.hasChildren, .notNew, .hasParent, .badCode].compactMap(FaithFamily.refusalLine) {
            XCTAssertNotNil(es[line], line)
        }
        for (en, sp) in es {
            XCTAssertEqual(en.components(separatedBy: "{").count, sp.components(separatedBy: "{").count, "placeholders: \(en)")
        }
        // Every English line the new files ask FFCopy for has its Spanish.
        let re = try NSRegularExpression(pattern: #"FFCopy\.(?:tr|fmt)\("((?:[^"\\]|\\.)*)""#)
        for f in Self.newFiles + ["Sources/Screens/Referral.swift"] {
            let src = try source(f), ns = src as NSString
            for m in re.matches(in: src, range: NSRange(location: 0, length: ns.length)) {
                let key = ns.substring(with: m.range(at: 1))
                XCTAssertNotNil(es[key], "\(f): \(key)")
            }
        }
    }

    func testNoBannedWords() throws {
        let data = try Data(contentsOf: Self.repoRoot.appendingPathComponent("Resources/ios_es_faithfamily.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        var texts = Self.newFiles.compactMap { try? source($0) }
        XCTAssertEqual(texts.count, Self.newFiles.count)
        texts += Array(es.keys) + Array(es.values)
        let sparkleGlyphs = ["\u{2728}", "\u{2726}", "\u{2727}"]
        for text in texts {
            let lower = text.lowercased()
            XCTAssertFalse(lower.contains("trial"), String(text.prefix(80)))
            XCTAssertFalse(lower.contains("prueba gratuita"), String(text.prefix(80)))
            XCTAssertFalse(lower.contains("sparkle"), String(text.prefix(80)))
            for g in sparkleGlyphs { XCTAssertFalse(text.contains(g), String(text.prefix(80))) }
            let range = NSRange(location: 0, length: (text as NSString).length)
            XCTAssertNil(NoHotlineTests.hotline.firstMatch(in: text, range: range), String(text.prefix(80)))
        }
        // No church or denomination names in the fixed copy.
        for text in Array(es.keys) + Array(es.values) {
            let lower = text.lowercased()
            for word in ["church", "iglesia", "catholic", "católic", "baptist", "bautista", "methodist", "metodista", "pentecostal",
                         "lutheran", "luterana", "presbyterian", "presbiteriana", "anglican", "anglicana"] {
                XCTAssertFalse(lower.contains(word), "\(word) in fixed copy: \(text)")
            }
        }
    }

    func testNoLoopingAnimation() throws {
        for f in Self.newFiles {
            let src = try source(f)
            XCTAssertFalse(src.contains(".repeatForever"), f)
            XCTAssertFalse(src.contains("TimelineView(.animation"), f)
            XCTAssertFalse(src.contains("TimelineView(.periodic"), f)
            XCTAssertFalse(src.contains("withAnimation"), f)
            XCTAssertFalse(src.contains(".symbolEffect"), f)
            XCTAssertFalse(src.contains("Timer.publish"), f)
        }
    }
}
