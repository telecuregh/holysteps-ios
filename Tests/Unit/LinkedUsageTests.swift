import XCTest
import Foundation
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// Linked usage details (LinkedUsageLogic.swift, the iPhone twin of the web's linked.ts) and campaign attribution
/// (AttributionLogic.swift): closed vocabulary, health areas coarsened, no free text or numbers, the gate, the queue, the answers
/// to a batch, and the daily batch's `att`. Mirrors test/webappLinked.test.ts. Also built with the Swift toolchain on Linux.
final class LinkedUsageTests: XCTestCase {
    private let secrets = ["Wisdom for my family", "Kofi", "Grateful for a quiet morning", "ama@example.com", "Accra"]
    private let now: Double = 1_790_000_000_000
    private func state() -> LinkedState { LinkedState(id: String(repeating: "a1b2c3d4", count: 4), noticeSeen: true) }

    // MARK: Small checks

    func testSlugAndIDRules() {
        XCTAssertTrue(LinkedLogic.isSlug("bible")); XCTAssertTrue(LinkedLogic.isSlug("faith_tab")); XCTAssertTrue(LinkedLogic.isSlug("a1"))
        for bad in ["", "Bible", "1bible", "bp_120", "has space", "a-b", String(repeating: "a", count: 41), "day14"] { XCTAssertFalse(LinkedLogic.isSlug(bad), bad) }
        XCTAssertTrue(LinkedLogic.isID(String(repeating: "0f", count: 16)))
        for bad in ["", String(repeating: "0f", count: 15), String(repeating: "0F", count: 16), String(repeating: "zz", count: 16)] { XCTAssertFalse(LinkedLogic.isID(bad), bad) }
        XCTAssertEqual(LinkedLogic.newID(from: Array(0..<16).map(UInt8.init)), "000102030405060708090a0b0c0d0e0f")
        XCTAssertNil(LinkedLogic.newID(from: [1, 2, 3]))
        XCTAssertEqual(LinkedLogic.supportID("000102030405060708090a0b0c0d0e0f"), "0001 0203 0405 0607 0809 0a0b 0c0d 0e0f")
        XCTAssertNil(LinkedLogic.supportID("nope")); XCTAssertNil(LinkedLogic.supportID(nil))
    }

    func testDurationAndTenureBuckets() {
        XCTAssertEqual([0, 4_999, 5_000, 29_999, 30_000, 119_999, 120_000, 599_999, 600_000].map { LinkedLogic.durationBucket(ms: Double($0)) },
                       ["instant", "instant", "short", "short", "medium", "medium", "long", "long", "very_long"])
        XCTAssertEqual([0, 0.99, 1, 6.9, 7, 29.9, 30, 89.9, 90, 400].map { LinkedLogic.tenure(days: $0) },
                       ["day0", "day0", "week1", "week1", "month1", "month1", "month3", "month3", "older", "older"])
    }

    // MARK: Closed vocabulary and wellness coarsening

    func testSanitizeDropsAnythingNotOnTheLists() {
        let e = LinkedLogic.sanitize(LinkedEvent(n: "screen", t: 5, p: ["s": "bible", "feature": secrets[2], "code": "120", "note": "spotting", "d": "12", "plan": "faith", "from": "home"]))!
        XCTAssertEqual(e.p, ["s": "bible", "plan": "faith", "from": "home"])
        XCTAssertNil(LinkedLogic.sanitize(LinkedEvent(n: "journal_opened", t: 5, p: nil)), "not on the list")
        XCTAssertNil(LinkedLogic.sanitize(LinkedEvent(n: "Screen", t: 5, p: nil)))
        XCTAssertEqual(LinkedLogic.sanitize(LinkedEvent(n: "upgrade", t: 5, p: ["plan": "wellness", "src": "web_plan"]))?.p, ["plan": "health_area", "src": "web_plan"])
        XCTAssertNil(LinkedLogic.sanitize(LinkedEvent(n: "screen", t: 5, p: ["s": "Grateful for a quiet morning"]))?.p, "free text never passes")
        XCTAssertEqual(LinkedLogic.sanitize(LinkedEvent(n: "screen", t: 5, p: ["d": "short"]))?.p, ["d": "short"])
    }

    func testWellnessAreasAreNeverNamed() {
        for v in ["cycle", "bp", "freedom", "baby", "men_mood", "family_baby", "family_preg", "profile_wellness", "wearables", "mindlib_item", "w_breast", "sleep", "cyclecircles", "mood_checkin"] {
            XCTAssertEqual(LinkedLogic.coarsen(v), "health_area", v)
        }
        for v in ["bible", "faith_tab", "plans", "walks", "treadmill", "relay", "first_open"] { XCTAssertEqual(LinkedLogic.coarsen(v), v, v) }
        var s = state()
        _ = LinkedLogic.screen(&s, "cycle", nowMs: now); _ = LinkedLogic.screen(&s, "bp", nowMs: now + 1000); _ = LinkedLogic.screen(&s, "bible", nowMs: now + 2000)
        LinkedLogic.record(&s, "paywall_hit", ["feature": "cyclecircles", "s": "cyclecircles"], nowMs: now + 3000)
        let json = String(data: try! JSONEncoder().encode(s.q), encoding: .utf8)!
        for w in ["\"cycle\"", "\"bp\"", "\"cyclecircles\"", "\"freedom\""] { XCTAssertFalse(json.contains(w), w) }
        XCTAssertTrue(json.contains("health_area")); XCTAssertTrue(json.contains("bible"))
    }

    func testFeatureEventsBecomeLinkedEventsUnderTheSameNames() {
        func f(_ k: String, _ id: String, _ screen: String? = "bible") -> LinkedEvent? { LinkedLogic.fromFeatureEvent(kind: k, id: id, screen: screen, nowMs: 7) }
        XCTAssertEqual(f("lock", "chat")?.p, ["feature": "chat", "s": "bible"])
        XCTAssertEqual(f("open", "cycle")?.p, ["feature": "health_area", "s": "bible"])
        XCTAssertEqual(f("fail", "relay")?.p, ["code": "relay", "s": "bible"])
        XCTAssertEqual(f("step", "first_open")?.p, ["code": "first_open", "s": "bible"])
        XCTAssertEqual(f("buyplan", "faith")?.p, ["plan": "faith", "s": "bible"])
        XCTAssertEqual(f("ckplan", "cycle")?.p, ["plan": "health_area", "s": "bible"])
        XCTAssertEqual(f("open", "home", nil)?.p, ["feature": "home"])
        XCTAssertNil(f("hr", "home"))
        // Every kind the counts use is a linked event name.
        for k in UsageLists.kinds { XCTAssertTrue(LinkedLogic.eventNames.contains(k), k) }
    }

    // MARK: Gate

    func testTheGate() {
        func allowed(_ server: Bool = true, adult: Bool = true, counts: Bool = true, notice: Bool = true, off: Bool = false, ok: Bool = true) -> Bool {
            LinkedLogic.allowed(serverOn: server, adult: adult, countsOn: counts, countsNoticeSeen: notice, linkedOff: off, linkedNoticeSeen: ok)
        }
        XCTAssertTrue(allowed())
        XCTAssertFalse(allowed(false)); XCTAssertFalse(allowed(adult: false)); XCTAssertFalse(allowed(counts: false))
        XCTAssertFalse(allowed(notice: false)); XCTAssertFalse(allowed(off: true)); XCTAssertFalse(allowed(ok: false))
        func needs(_ server: Bool = true, adult: Bool = true, counts: Bool = true, notice: Bool = true, off: Bool = false, ok: Bool = false) -> Bool {
            LinkedLogic.needsNotice(serverOn: server, adult: adult, countsOn: counts, countsNoticeSeen: notice, linkedOff: off, linkedNoticeSeen: ok)
        }
        XCTAssertTrue(needs())
        XCTAssertFalse(needs(false), "server off: never shown"); XCTAssertFalse(needs(adult: false)); XCTAssertFalse(needs(counts: false))
        XCTAssertFalse(needs(notice: false), "after the counts' own notice"); XCTAssertFalse(needs(off: true)); XCTAssertFalse(needs(ok: true))
    }

    // MARK: Queue and payload

    func testPayloadHoldsNoFreeTextAndNoNumbersExceptTimes() throws {
        var s = state()
        let t0 = now - 600_000
        _ = LinkedLogic.screen(&s, "home", nowMs: t0)
        _ = LinkedLogic.screen(&s, "journal", nowMs: t0 + 20_000)
        LinkedLogic.record(&s, "journal_opened", ["s": "journal", "feature": secrets[2]], nowMs: t0 + 30_000)
        LinkedLogic.record(&s, "screen", ["s": "bp", "code": "120"], nowMs: t0 + 40_000)
        LinkedLogic.record(&s, "error_shown", ["code": "save_failed", "s": "journal", "d": "12"], nowMs: t0 + 60_000)
        LinkedLogic.record(&s, "upgrade", ["plan": "faith", "src": "web_plan"], nowMs: t0 + 70_000)
        LinkedLogic.record(&s, "paywall_hit", ["s": "plans", "feature": secrets[3]], nowMs: t0 + 80_000)
        let body = try XCTUnwrap(LinkedLogic.payload(&s, version: "1.4.412", plan: "paid", lang: "es", tenureDays: 3, camp: nil, nowMs: now))
        XCTAssertEqual(Set(body.keys), ["id", "app", "ver", "seg", "events"])
        XCTAssertEqual(body["app"] as? String, "ios")
        let seg = try XCTUnwrap(body["seg"] as? [String: String])
        XCTAssertEqual(seg, ["plan": "paid", "lang": "es", "age": "adult", "tenure": "week1"])
        let events = try XCTUnwrap(body["events"] as? [[String: Any]])
        XCTAssertEqual(events.first?["n"] as? String, "session_start")
        let json = String(data: try JSONSerialization.data(withJSONObject: body), encoding: .utf8)!
        for secret in secrets { XCTAssertFalse(json.contains(secret), secret) }
        for e in events {
            XCTAssertEqual(Set(e.keys).subtracting(["n", "t", "p"]), [])
            XCTAssertTrue(e["t"] is Int)
            XCTAssertTrue(LinkedLogic.eventNames.contains(e["n"] as! String))
            for (k, v) in (e["p"] as? [String: String]) ?? [:] {
                XCTAssertTrue(["s", "from", "feature", "code", "src", "tab", "d", "plan"].contains(k))
                XCTAssertTrue(LinkedLogic.isSlug(v), "\(k)=\(v) is a slug or a bucket")
            }
        }
        // The duration of "home" (20 s) is on the next screen.
        let j = events.first { ($0["p"] as? [String: String])?["s"] == "journal" && ($0["n"] as? String) == "screen" }
        XCTAssertEqual((j?["p"] as? [String: String])?["d"], "short")
        XCTAssertEqual((j?["p"] as? [String: String])?["from"], "home")
        XCTAssertNil(events.first { ($0["p"] as? [String: String])?["s"] == "bp" }, "bp is coarsened")
        XCTAssertNotNil(events.first { ($0["p"] as? [String: String])?["s"] == "health_area" })
    }

    func testSessionsQueueCapAndTheCampaign() throws {
        var s = state()
        LinkedLogic.record(&s, "open", ["feature": "bible"], nowMs: now)
        LinkedLogic.record(&s, "open", ["feature": "walks"], nowMs: now + 60_000)
        XCTAssertEqual(s.q.map(\.n), ["session_start", "open", "open"])
        LinkedLogic.record(&s, "open", ["feature": "plans"], nowMs: now + 60_000 + LinkedLogic.sessionGapMs + 1)
        XCTAssertEqual(s.q.map(\.n), ["session_start", "open", "open", "session_start", "open"])
        XCTAssertFalse(LinkedLogic.screen(&s, "plans", nowMs: now + 5_000_000) && LinkedLogic.screen(&s, "plans", nowMs: now + 5_001_000), "the same screen twice is one")
        for i in 0..<600 { LinkedLogic.record(&s, "open", ["feature": "bible"], nowMs: now + 10_000_000 + Double(i)) }
        XCTAssertEqual(s.q.count, LinkedLogic.maxQueue)
        let camp = AttributionLogic.cleanSlug("spring-ad")
        let b = try XCTUnwrap(LinkedLogic.payload(&s, version: "1.4.412", plan: "free", lang: "en", tenureDays: 0, camp: camp, nowMs: now + 10_001_000))
        XCTAssertEqual(b["camp"] as? String, "spring-ad")
        XCTAssertEqual((b["events"] as? [Any])?.count, LinkedLogic.batch)
        let none = LinkedLogic.payload(&s, version: "1.4.412", plan: "free", lang: "en", tenureDays: 0, camp: "bad slug!", nowMs: now + 10_001_000)
        XCTAssertNil(none?["camp"])
        // Events older than the server takes are dropped, never sent.
        var old = state(); LinkedLogic.record(&old, "open", ["feature": "bible"], nowMs: now - 9 * 86_400_000)
        XCTAssertNil(LinkedLogic.payload(&old, version: "1.4.412", plan: "free", lang: "en", tenureDays: 0, camp: nil, nowMs: now))
    }

    func testAnswersToABatch() {
        XCTAssertEqual(LinkedLogic.decide(status: 204), .drop)
        XCTAssertEqual(LinkedLogic.decide(status: 400), .drop)
        XCTAssertEqual(LinkedLogic.decide(status: 404), .off)
        XCTAssertEqual(LinkedLogic.decide(status: 429), .dropAndWait)
        XCTAssertEqual(LinkedLogic.decide(status: 500), .keep)
        XCTAssertEqual(LinkedLogic.decide(status: 503), .keep)
        XCTAssertEqual(LinkedLogic.decide(status: nil), .keep)
        XCTAssertEqual(LinkedLogic.serverSays(["linked_analytics": true, "linked_analytics_days": 30]).days, 30)
        XCTAssertTrue(LinkedLogic.serverSays(["linked_analytics": true]).on)
        XCTAssertEqual(LinkedLogic.serverSays(["linked_analytics": true, "linked_analytics_days": 400]).days, 90)
        XCTAssertFalse(LinkedLogic.serverSays(["linked_analytics": "yes"]).on)
        XCTAssertFalse(LinkedLogic.serverSays(nil).on)
        XCTAssertFalse(LinkedLogic.serverSays([:]).on)
    }

    // MARK: Campaign attribution

    func testCampaignSlugRules() {
        XCTAssertEqual(AttributionLogic.cleanSlug(" Spring-Ad "), "spring-ad")
        XCTAssertEqual(AttributionLogic.cleanSlug("2026_launch"), "2026_launch")
        XCTAssertEqual(AttributionLogic.cleanSlug("a"), "a")
        for bad in ["", "-x", "_x", "x y", "x/y", "x.y", "call5551234567", "123456", String(repeating: "a", count: 41), "é", "x@y"] { XCTAssertNil(AttributionLogic.cleanSlug(bad), bad) }
        XCTAssertEqual(AttributionLogic.cleanSlug("ab12345cd"), "ab12345cd", "five digits in a row are fine")
        XCTAssertNil(AttributionLogic.cleanSlug(nil))
        func slug(_ s: String) -> String? { AttributionLogic.slug(inLink: URL(string: s)!) }
        XCTAssertEqual(slug("https://holysteps.org/get?c=spring-ad"), "spring-ad")
        XCTAssertEqual(slug("https://holysteps.org/get?utm_campaign=Fall_Push&utm_source=share"), "fall_push")
        XCTAssertEqual(slug("holysteps://get?c=winter"), "winter")
        XCTAssertNil(slug("https://holysteps.org/get?utm_source=share&utm_content=verse&r=AB12CD"), "a share link is not a campaign")
        XCTAssertNil(slug("https://holysteps.org/get?c=bad%20slug"))
        XCTAssertNil(slug("https://holysteps.org/get?gclid=abc&fbclid=def"), "no ad-network parameter is read")
        XCTAssertEqual(slug("https://holysteps.org/get?c=ok&gclid=abc"), "ok")
    }

    func testFirstTouchWinsAndExpires() {
        let t: Double = 1_790_000_000
        let first = AttributionLogic.touch(existing: nil, slug: "spring-ad", installAgeDays: 0, now: t)
        XCTAssertEqual(first?.c, "spring-ad")
        XCTAssertEqual(AttributionLogic.touch(existing: first, slug: "other", installAgeDays: 1, now: t + 86_400)?.c, "spring-ad", "first touch wins")
        XCTAssertNil(AttributionLogic.touch(existing: nil, slug: "late", installAgeDays: 30, now: t), "an old install tapping a link is not a new install")
        XCTAssertNotNil(AttributionLogic.touch(existing: nil, slug: "now", installAgeDays: nil, now: t))
        XCTAssertNil(AttributionLogic.touch(existing: nil, slug: "bad slug", installAgeDays: 0, now: t))
        XCTAssertNotNil(AttributionLogic.live(first, now: t + 29 * 86_400))
        XCTAssertNil(AttributionLogic.live(first, now: t + 31 * 86_400))
        XCTAssertEqual(AttributionLogic.touch(existing: first, slug: "newer", installAgeDays: 0, now: t + 31 * 86_400)?.c, "newer", "after 30 days a new touch may start again")
        XCTAssertEqual(AttributionLogic.linkedCamp(first, now: t + 6 * 86_400), "spring-ad")
        XCTAssertNil(AttributionLogic.linkedCamp(first, now: t + 8 * 86_400), "the linked layer only in the first week")
    }

    func testCampaignKindsOncePerInstallAndTheBatchField() throws {
        let t: Double = 1_790_000_000
        var memo: AttributionLogic.Memo? = AttributionLogic.Memo(c: "spring-ad", at: t)
        var day: [String: Int] = [:]
        let k1 = AttributionLogic.kinds(before: [:], after: ["e:step.first_open": 1, "e:ckplan.faith": 1, "e:use.bible": 3])
        XCTAssertEqual(Set(k1), ["app_open", "checkout", "ck_faith"])
        AttributionLogic.add(k1, to: &day, memo: &memo, now: t)
        AttributionLogic.add(["app_open", "plans", "checkout", "ck_faith"], to: &day, memo: &memo, now: t)
        XCTAssertEqual(day, ["a:app_open": 1, "a:checkout": 2, "a:ck_faith": 2, "a:plans": 1], "app_open and plans once per install; a checkout each start")
        let k2 = AttributionLogic.kinds(before: ["e:buyplan.faith": 1], after: ["e:buyplan.faith": 2, "e:buyplan.complete": 1])
        XCTAssertEqual(Set(k2), ["purchase", "buy_faith", "buy_complete"])
        XCTAssertEqual(AttributionLogic.kinds(before: ["e:step.first_open": 1], after: ["e:step.first_open": 1]), [])
        XCTAssertFalse(AttributionLogic.isKind("visit"), "a phone never sends visit")
        XCTAssertFalse(AttributionLogic.isKind("ck_cycle2"))
        // The batch field: exactly c and ev.
        let split = UsageLogic.split(day.merging(["bible": 4, "e:use.bible": 2]) { a, _ in a })
        XCTAssertEqual(split.att["checkout"], 2)
        XCTAssertNil(split.counts["a:checkout"])
        let att = try XCTUnwrap(AttributionLogic.body(ev: split.att, memo: memo, now: t))
        XCTAssertEqual(Set(att.keys), ["c", "ev"])
        XCTAssertEqual(att["c"] as? String, "spring-ad")
        let b = UsageLogic.body(day: "2026-12-17", counts: split.counts, version: "1.4.412", osMajor: 18, country: "US", paid: false, seg: nil, ev: split.ev, hr: [:], crash: false, att: att)
        XCTAssertNotNil(b["att"])
        XCTAssertNil(UsageLogic.body(day: "2026-12-17", counts: [:], version: "1.4.412", osMajor: 18, country: "US", paid: false, seg: nil, ev: [:], hr: [:], crash: false)["att"])
        // No campaign on file, or one that expired: nothing is added or sent.
        var none: AttributionLogic.Memo?
        var d2: [String: Int] = [:]
        AttributionLogic.add(["app_open"], to: &d2, memo: &none, now: t)
        XCTAssertTrue(d2.isEmpty)
        XCTAssertNil(AttributionLogic.body(ev: ["checkout": 1], memo: memo, now: t + 31 * 86_400))
        XCTAssertNil(AttributionLogic.body(ev: [:], memo: memo, now: t))
    }

    func testHowDidYouHearListMatchesAndHidesChurchInWellness() {
        XCTAssertEqual(AttributionLogic.heardFrom.map(\.key), ["friend", "church", "instagram", "tiktok", "youtube", "facebook", "app_store", "other"])
        XCTAssertEqual(AttributionLogic.heardOptions(faith: true).count, 8)
        XCTAssertFalse(AttributionLogic.heardOptions(faith: false).contains { $0.key == "church" })
        XCTAssertTrue(AttributionLogic.isHeardKey("tiktok")); XCTAssertFalse(AttributionLogic.isHeardKey("gclid"))
    }

    // MARK: Name for support (people-contract.md)

    func testNameAcceptsContractExamples() {
        XCTAssertEqual(LinkedName.check("José"), .ok("José"))
        XCTAssertEqual(LinkedName.check("小明"), .ok("小明"))
        XCTAssertEqual(LinkedName.check("Mary-Ann"), .ok("Mary-Ann"))
        XCTAssertEqual(LinkedName.check("  Mary   Ann  "), .ok("Mary Ann"), "trimmed, spaces collapsed")
        XCTAssertEqual(LinkedName.check("Jose\u{0301}"), .ok("Jos\u{00E9}"), "NFC")
        XCTAssertEqual(LinkedName.check("O\u{2019}Neil"), .ok("O'Neil"))
        XCTAssertEqual(LinkedName.check("Sam_2"), .ok("Sam_2"))
        XCTAssertEqual(LinkedName.check("Al 12345"), .ok("Al 12345"), "five digits are fine")
        XCTAssertEqual(LinkedName.check(String(repeating: "a", count: 24)), .ok(String(repeating: "a", count: 24)))
        XCTAssertEqual(LinkedName.check("Jo"), .ok("Jo"))
    }

    func testNameRejectsContactsAndBadShapes() {
        XCTAssertEqual(LinkedName.check(""), .empty); XCTAssertEqual(LinkedName.check("   "), .empty)
        XCTAssertEqual(LinkedName.check("a@b.co"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("me@example.com"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("http://x.co"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("WWW.site.com"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("Kofi 2025551234"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("123456"), .rejected(.looksLikeContact))
        XCTAssertEqual(LinkedName.check("12"), .rejected(.looksLikeContact), "only digits")
        XCTAssertEqual(LinkedName.check("J"), .rejected(.tooShort))
        XCTAssertEqual(LinkedName.check(String(repeating: "a", count: 25)), .rejected(.tooLong))
        XCTAssertEqual(LinkedName.check("Joe!"), .rejected(.badCharacters))
        XCTAssertEqual(LinkedName.check("Joe/Ann"), .rejected(.badCharacters))
        XCTAssertEqual(LinkedName.check("Joe \u{1F600}"), .rejected(.badCharacters))
    }

    func testNameBodyAndAnswers() {
        let id = String(repeating: "a1b2c3d4", count: 4)
        XCTAssertEqual(LinkedName.body(id: id, name: "Kofi"), ["id": id, "app": "ios", "name": "Kofi"])
        XCTAssertEqual(LinkedName.body(id: id, name: "")["name"], "")
        XCTAssertEqual(LinkedName.decide(status: 204), .saved)
        XCTAssertEqual(LinkedName.decide(status: 400), .invalid)
        XCTAssertEqual(LinkedName.decide(status: 404), .off)
        XCTAssertEqual(LinkedName.decide(status: 429), .failed); XCTAssertEqual(LinkedName.decide(status: 503), .failed); XCTAssertEqual(LinkedName.decide(status: nil), .failed)
        XCTAssertTrue(LinkedLogic.namePath.hasSuffix("/la/name"))
    }

    func testNameStaysOutOfBatches() throws {
        var s = state(); s.name = "Kofi Mensah"
        _ = LinkedLogic.record(&s, "screen", ["s": "bible"], nowMs: now)
        let b = try XCTUnwrap(LinkedLogic.payload(&s, version: "1.4.412", plan: "free", lang: "en", tenureDays: 3, camp: nil, nowMs: now + 1000))
        let data = try JSONSerialization.data(withJSONObject: b)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("Kofi"))
        // An older saved state without a name still decodes.
        let old = try JSONDecoder().decode(LinkedState.self, from: Data(#"{"id":"\#(s.id)","noticeSeen":true,"q":[],"lastAt":0}"#.utf8))
        XCTAssertNil(old.name)
    }
}
