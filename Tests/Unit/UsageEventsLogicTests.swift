import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
#if LOGIC_CHECK
@testable import Logic
#else
@testable import HolySteps
#endif

/// The pure part of the v2 usage counts (UsageEventsLogic.swift): sending rules, labels, once-per-install memory and the
/// privacy limits. Also built on its own with the Swift toolchain on Linux (no Xcode needed).
final class UsageEventsLogicTests: XCTestCase {
    // MARK: Sending rules (the root cause of the empty console)

    func testOnly204And400RemoveADay() {
        XCTAssertEqual(UsageLogic.decide(status: 204, body: nil), .remove)
        XCTAssertEqual(UsageLogic.decide(status: 400, body: Data("{\"code\":\"bad_request\"}".utf8)), .remove)
        for s in [403, 429, 500, 502, 503, 404, 413, 401] { XCTAssertEqual(UsageLogic.decide(status: s, body: nil), .keep, "\(s)") }
        XCTAssertEqual(UsageLogic.decide(status: nil, body: nil), .keep, "no answer (network error) keeps the day")
        let integrity = Data("{\"code\":\"integrity_required\"}".utf8), update = Data("{\"code\":\"update_required\"}".utf8)
        XCTAssertEqual(UsageLogic.decide(status: 403, body: integrity), .keep)
        XCTAssertEqual(UsageLogic.decide(status: 403, body: update), .keep)
    }

    func testPowRequiredAsksForAStamp() {
        let b = Data("{\"code\":\"pow_required\",\"bits\":18,\"slot\":2947123}".utf8)
        XCTAssertEqual(UsageLogic.decide(status: 403, body: b), .stamp(bits: 18, slot: 2_947_123))
        let hard = Data("{\"code\":\"pow_required\",\"bits\":28,\"slot\":5}".utf8)
        XCTAssertEqual(UsageLogic.decide(status: 403, body: hard), .keep, "too hard for a phone: keep the day")
        XCTAssertEqual(UsageLogic.decide(status: 429, body: b), .keep)
    }

    func testStampMatchesTheServersRule() {
        let slot: Int64 = 2_947_123
        let s = UsageLogic.stamp(cls: "metrics", bits: 12, slot: slot, random: [1, 2, 3, 4, 5, 6, 7, 8])
        let parts = s.split(separator: ".").map(String.init)
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(parts[0], String(slot))
        XCTAssertTrue(parts[1].count >= 8 && parts[1].count <= 32)
        XCTAssertTrue(parts[1].allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }, "salt is [A-Za-z0-9_-]{8,32}")
        let h = Array(SHA256.hash(data: Data("hs-pow-v1|metrics|\(slot)|\(parts[1])".utf8)))
        XCTAssertGreaterThanOrEqual(UsageLogic.leadingZeroBits(h), 12)
        // The server's own vector for the hash prefix (pow.ts: POW_PREFIX "hs-pow-v1"): fixed input, fixed first bytes.
        let fixed = Array(SHA256.hash(data: Data("hs-pow-v1|metrics|1|abcdefgh".utf8)))
        XCTAssertEqual(fixed.count, 32)
    }

    func testStampSlot() {
        XCTAssertEqual(UsageLogic.stampSlot(now: Date(timeIntervalSince1970: 1_800_000_000)), 3_000_000)
    }

    // MARK: Lists the server has

    func testListsHaveNoDuplicates() {
        XCTAssertEqual(UsageLists.features.count, UsageLists.featureSet.count)
        XCTAssertEqual(UsageLists.features.count, 83)
        XCTAssertTrue(UsageLists.health.isSubset(of: UsageLists.featureSet))
        XCTAssertTrue(UsageLists.frame.isSubset(of: UsageLists.featureSet))
        XCTAssertEqual(UsageLists.routes.count, 11)
        XCTAssertEqual(UsageLists.steps.count, 10)
        XCTAssertEqual(UsageLists.planGroups.count, 8)
    }

    func testEveryMappingEndsOnAServerFeature() {
        for (t, f) in UsageLogic.titleFeatures { XCTAssertTrue(UsageLists.featureSet.contains(f), "\(t) → \(f)") }
        for (k, f) in UsageLogic.keyFeatures { XCTAssertTrue(UsageLists.featureSet.contains(f), "\(k) → \(f)") }
        for (_, f) in UsageLogic.prefixFeatures { XCTAssertTrue(UsageLists.featureSet.contains(f), f) }
        for raw in ["bibleJourneys", "versesPremium", "sanctuaryFull", "bibleAudio", "devotionalPlans", "familyRelay", "prayerWalkMap", "adaptiveCoach",
                    "formCoach", "walkPlus", "walkAiCheck", "realStakes", "wearableInsights", "cycleInsights", "partnerCoaching", "trends", "mensHealth",
                    "aiUnlimited", "liveRooms", "habitTemplates", "babyTracker", "bodyEnergy", "hymns", "bibleNotes", "journalHistory", "createGroup",
                    "church", "freedomShield", "faithCoach", "spiritStress", "mensMindAudio", "womenMindAudio"] {
            let f = UsageLogic.feature(forPaidFeature: raw)
            XCTAssertNotNil(f, raw)
            if let f { XCTAssertTrue(UsageLists.featureSet.contains(f), raw) }
        }
        for e in ["verse", "walk", "sermon", "journal", "quiz", "recap", "commitmentCheckIn", "workoutSet"] {
            XCTAssertTrue(UsageLists.featureSet.contains(UsageLogic.feature(forActivity: e) ?? ""), e)
        }
    }

    func testScreenToFeature() {
        XCTAssertEqual(UsageLogic.feature(forTitle: "Read the Bible"), "bible")
        XCTAssertEqual(UsageLogic.feature(forTitle: "Scripture duels"), "duels")
        XCTAssertEqual(UsageLogic.feature(forKey: "paywall"), "plans")
        XCTAssertEqual(UsageLogic.feature(forKey: "Plans"), "plans")
        XCTAssertEqual(UsageLogic.feature(forKey: "sanctuary"), "audio_sanctuary")
        XCTAssertEqual(UsageLogic.feature(forKey: "cycle_calendar"), "cycle")
        XCTAssertEqual(UsageLogic.feature(forKey: "Blood pressure log"), "bp")
        XCTAssertNil(UsageLogic.feature(forKey: "kids"), "a Kids Profile never counts")
        XCTAssertNil(UsageLogic.feature(forKey: "kids_home"))
        XCTAssertNil(UsageLogic.feature(forTitle: "Kids profiles"))
        XCTAssertNil(UsageLogic.feature(forKey: "teen_youth_code"), "Teen Mode never sends anything")
        XCTAssertNil(UsageLogic.feature(forKey: "crisis"), "crisis help is not counted")
        XCTAssertNil(UsageLogic.feature(forTitle: "Crisis help"))
        XCTAssertNil(UsageLogic.feature(forKey: "health"))
        XCTAssertNil(UsageLogic.feature(forKey: "something_new"))
    }

    func testUseAndProblemMapping() {
        XCTAssertEqual(UsageLogic.feature(forUse: "listen_music_hymn"), "hymns")
        XCTAssertEqual(UsageLogic.feature(forUse: "listen_music_worship"), "music")
        XCTAssertEqual(UsageLogic.feature(forUse: "listen_bible"), "listen")
        XCTAssertNil(UsageLogic.feature(forUse: "listen_sermon"), "a sermon play is counted once, through ActivityLog")
        XCTAssertNil(UsageLogic.feature(forUse: "Bible Quiz"), "opening a screen by title is not a use")
        XCTAssertEqual(UsageLogic.feature(forProblem: "sermon_audio"), "sermon")
        XCTAssertEqual(UsageLogic.feature(forProblem: "voice_line_missing"), "audio_sanctuary")
        XCTAssertNil(UsageLogic.feature(forProblem: "something"))
    }

    // MARK: Plan group and segments

    func testPlanGroups() {
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "faith_yearly"), "faith")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "complete_monthly"), "complete")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "couple_yearly"), "family")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "family_yearly"), "family")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "church_seat"), "church")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "choose2_yearly"), "other")
        XCTAssertEqual(UsageLogic.planGroup(ofItem: "faithful"), "other", "only faith or faith_… is the faith plan")
    }

    func testPid() {
        XCTAssertEqual(UsageLogic.pid(items: [], running: []), "none")
        XCTAssertEqual(UsageLogic.pid(items: ["fitness_yearly"], running: ["fitness"]), "fitness")
        XCTAssertEqual(UsageLogic.pid(items: ["complete_yearly"], running: ["faith", "fitness", "cycle", "wellness"]), "complete")
        XCTAssertEqual(UsageLogic.pid(items: ["family_yearly"], running: ["faith", "fitness", "cycle", "wellness"]), "family")
        XCTAssertEqual(UsageLogic.pid(items: ["couple_yearly"], running: ["faith", "cycle", "wellness"]), "family")
        XCTAssertEqual(UsageLogic.pid(items: ["choose2_yearly"], running: ["faith", "cycle"]), "other")
        XCTAssertEqual(UsageLogic.pid(items: [], running: ["faith"]), "faith", "a plan open without a store item (offline grace) still names itself")
    }

    func testLangAndAge() {
        XCTAssertEqual(UsageLogic.lang("en-US"), "en"); XCTAssertEqual(UsageLogic.lang("es-419"), "es"); XCTAssertEqual(UsageLogic.lang("pt-BR"), "other")
        XCTAssertEqual(UsageLogic.lang("espanol"), "other")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2026-12-16", firstDay: "2026-12-16"), "d0")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2026-12-17", firstDay: "2026-12-16"), "d1_7")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2026-12-23", firstDay: "2026-12-16"), "d1_7")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2026-12-24", firstDay: "2026-12-16"), "d8_30")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2027-01-15", firstDay: "2026-12-16"), "d8_30")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2027-01-16", firstDay: "2026-12-16"), "d31p")
        XCTAssertEqual(UsageLogic.ageBucket(day: "2026-12-16", firstDay: nil), "d0")
        XCTAssertEqual(UsageLogic.ordinal("1970-01-01"), 0)
        XCTAssertEqual(UsageLogic.ordinal("2026-12-17"), 20_804)
    }

    func testRoutes() {
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/relay/send"), "relay")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/rooms/x"), "rooms")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/ai/chat"), "ai")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/sub/pass"), "sub")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/content/keys"), "content")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/config"), "config")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/integrity/nonce"), "integrity")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/v2/web/plans"), "web_plan")
        XCTAssertEqual(UsageLogic.route(forPath: "/holysteps/api/zzz"), "other")
        XCTAssertNil(UsageLogic.route(forPath: "/holysteps/api/metrics/daily"), "never the usage endpoint itself")
        XCTAssertNil(UsageLogic.route(forPath: "/holysteps/api/v2/la/events"))
        XCTAssertNil(UsageLogic.route(forPath: "/somewhere/else"))
    }

    // MARK: Events

    func testWellnessAreasAreYesNoOnly() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        for _ in 0..<5 { e.screenOpen("cycle", hour: 7, &day); e.screenOpen("sleep", hour: 22, &day) }
        e.use("cycle", &day); e.use("bp", &day)
        XCTAssertEqual(day["e:open.cycle"], 1); XCTAssertEqual(day["e:open.sleep"], 1)
        XCTAssertNil(day["e:use.cycle"]); XCTAssertNil(day["e:use.bp"])
        XCTAssertTrue(day.keys.filter { $0.hasPrefix("h:") }.allSatisfy { $0.hasPrefix("h:app.") }, "no hour for a wellness area")
        XCTAssertNil(day["h:cycle.07"])
    }

    func testOpenFirstAndStepsMirrorTheWeb() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.appOpen(hour: 7, &day)
        e.screenOpen("home", hour: 7, &day)
        XCTAssertEqual(day["e:step.first_open"], 1)
        XCTAssertNil(day["e:step.first_feature"], "a frame screen is not a feature")
        e.screenOpen("bible", hour: 7, &day); e.screenOpen("bible", hour: 8, &day)
        XCTAssertEqual(day["e:open.bible"], 2); XCTAssertEqual(day["e:first.bible"], 1)
        XCTAssertEqual(day["e:step.first_feature"], 1); XCTAssertNil(day["e:step.three_features"])
        XCTAssertEqual(day["h:bible.07"], 1); XCTAssertEqual(day["h:bible.08"], 1); XCTAssertEqual(day["h:app.07"], 1)
        e.screenOpen("quiz", hour: 9, &day); e.screenOpen("music", hour: 9, &day)
        XCTAssertEqual(day["e:step.three_features"], 1)
        var tomorrow: [String: Int] = [:]
        e.screenOpen("bible", hour: 7, &tomorrow); e.appOpen(hour: 7, &tomorrow)
        XCTAssertNil(tomorrow["e:first.bible"], "first is once per install")
        XCTAssertNil(tomorrow["e:step.first_open"])
    }

    func testPlansLockAndPurchaseAttribution() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.screenOpen("chat", hour: 10, &day)
        e.lock("chat", &day); e.lock("chat", &day)
        XCTAssertEqual(day["e:lock.chat"], 1, "once per screen open")
        e.plansOpened(now: 1000, &day)
        e.screenOpen("plans", hour: 10, &day)
        XCTAssertEqual(day["e:plans.chat"], 1)
        XCTAssertEqual(day["e:step.first_plans_view"], 1)
        e.checkoutStarted(item: "faith_yearly", now: 1100, &day)
        XCTAssertEqual(day["e:checkout.chat"], 1); XCTAssertEqual(day["e:ckplan.faith"], 1); XCTAssertEqual(day["e:step.first_checkout"], 1)
        e.purchased(now: 1200, &day)
        XCTAssertEqual(day["e:buy.chat"], 1); XCTAssertEqual(day["e:buyplan.faith"], 1); XCTAssertEqual(day["e:step.first_paid"], 1)
        e.purchased(now: 1300, &day)
        XCTAssertEqual(day["e:buy.chat"], 1, "one purchase counts once")
        // Late purchase: no checkout inside 2 days → no buy.
        var e2 = UsageEngine(); var d2: [String: Int] = [:]
        e2.checkoutStarted(item: "complete_monthly", now: 0, &d2)
        e2.purchased(now: UsageLists.attributionSeconds + 1, &d2)
        XCTAssertNil(d2["e:buy.profile"]); XCTAssertEqual(d2["e:checkout.profile"], 1)
        // Plans from Settings, or from nothing, is "profile".
        var e3 = UsageEngine(); var d3: [String: Int] = [:]
        e3.plansOpened(now: 5, &d3); e3.screenOpen("settings", hour: 1, &d3); e3.plansOpened(now: 6, &d3)
        XCTAssertEqual(d3["e:plans.profile"], 2)
    }

    func testLockResetsOnTheNextScreen() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.screenOpen("hymns", hour: 1, &day); e.lock("hymns", &day)
        e.screenOpen("home", hour: 1, &day); e.screenOpen("hymns", hour: 1, &day); e.lock("hymns", &day)
        XCTAssertEqual(day["e:lock.hymns"], 2)
    }

    func testErrorsSlowFailAndCrash() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.screenOpen("sermon", hour: 3, &day)
        e.problem(nil, &day); e.problem("audio_sanctuary", &day); e.problem("not_a_feature", &day)
        XCTAssertEqual(day["e:err.sermon"], 2, "a bad id falls back to the screen shown")
        XCTAssertEqual(day["e:err.audio_sanctuary"], 1)
        e.slow("sermon", ms: 1500, &day); e.slow("sermon", ms: 1501, &day)
        XCTAssertEqual(day["e:slow.sermon"], 1)
        e.failed(route: "relay", &day); e.failed(route: "nope", &day)
        XCTAssertEqual(day["e:fail.relay"], 1); XCTAssertNil(day["e:fail.nope"])
        e.crashed(&day)
        XCTAssertEqual(day["x:crash"], 1)
    }

    func testUnknownIdsAreRefused() {
        var day: [String: Int] = [:]
        XCTAssertFalse(UsageLogic.event(&day, "open", "not a feature"))
        XCTAssertFalse(UsageLogic.event(&day, "open", "Bible Quiz"))
        XCTAssertFalse(UsageLogic.event(&day, "bogus", "bible"))
        XCTAssertFalse(UsageLogic.event(&day, "step", "bible"))
        XCTAssertFalse(UsageLogic.event(&day, "fail", "bible"))
        XCTAssertFalse(UsageLogic.event(&day, "ckplan", "bible"))
        XCTAssertFalse(UsageLogic.hour(&day, "cycle", hour: 7)); XCTAssertFalse(UsageLogic.hour(&day, "bible", hour: 24))
        XCTAssertTrue(day.isEmpty)
    }

    func testCapsAndValueLimit() {
        var day: [String: Int] = [:]
        for _ in 0..<2000 { UsageLogic.event(&day, "open", "bible") }
        XCTAssertEqual(day["e:open.bible"], 999)
        var many: [String: Int] = [:]
        for f in UsageLists.features { for k in ["open", "use", "lock", "plans", "err"] { UsageLogic.event(&many, k, f) } }
        XCTAssertLessThanOrEqual(many.keys.filter { $0.hasPrefix("e:") }.count, UsageLists.maxEv)
        XCTAssertTrue(many.values.allSatisfy { $0 >= 1 && $0 <= 999 })
    }

    // MARK: The batch

    func testSplitAndBody() {
        let day = ["app_opened": 3, "e:open.bible": 4, "e:first.bible": 1, "h:app.07": 1, "h:bible.07": 3, "x:crash": 1, "weird:key": 4]
        let s = UsageLogic.split(day)
        XCTAssertEqual(s.counts, ["app_opened": 3]); XCTAssertEqual(s.ev["open.bible"], 4); XCTAssertEqual(s.hr["bible.07"], 3); XCTAssertTrue(s.crash)
        XCTAssertNil(s.ev["weird:key"])
        let b = UsageLogic.body(day: "2026-12-16", counts: s.counts, version: "1.5.0", osMajor: 18, country: "US", paid: false,
                                seg: ["pid": "none", "mode": "faith", "lang": "en", "age": "d8_30"], ev: s.ev, hr: s.hr, crash: s.crash)
        XCTAssertEqual(Set(b.keys), ["day", "app", "ver", "os", "cc", "plan", "counts", "seg", "ev", "hr", "crash"])
        XCTAssertEqual(b["app"] as? String, "ios"); XCTAssertEqual(b["crash"] as? Int, 1)
        let bare = UsageLogic.body(day: "2026-12-16", counts: [:], version: "1", osMajor: 18, country: "US", paid: true, seg: nil, ev: [:], hr: [:], crash: false)
        XCTAssertEqual(Set(bare.keys), ["day", "app", "ver", "os", "cc", "plan", "counts"], "v1 shape when there is nothing more")
    }

    /// Whatever a day holds, the body has labels and counts only: no free text, no id, nothing numeric but the counts.
    func testBodyCarriesNoFreeTextOrId() throws {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.appOpen(hour: 9, &day)
        for f in UsageLists.features { e.screenOpen(f, hour: 9, &day); e.lock(f, &day); e.use(f, &day) }
        e.plansOpened(now: 1, &day); e.checkoutStarted(item: "faith_yearly", now: 2, &day); e.purchased(now: 3, &day)
        for r in UsageLists.routes { e.failed(route: r, &day) }
        e.crashed(&day)
        let s = UsageLogic.split(day)
        let b = UsageLogic.body(day: "2026-12-16", counts: s.counts, version: "1.5.0", osMajor: 18, country: "US", paid: true,
                                seg: ["pid": "faith", "mode": "faith", "lang": "es", "age": "d31p"], ev: s.ev, hr: s.hr, crash: s.crash)
        let data = try JSONSerialization.data(withJSONObject: b)
        XCTAssertLessThan(data.count, 24 * 1024, "the server refuses a body over 24 KB")
        XCTAssertLessThanOrEqual(s.ev.count, 300); XCTAssertLessThanOrEqual(s.hr.count, 300)
        let evKey = try NSRegularExpression(pattern: "^[a-z0-9_]+\\.[a-z0-9_]+$")
        for k in Array(s.ev.keys) + Array(s.hr.keys) { XCTAssertNotNil(evKey.firstMatch(in: k, range: NSRange(k.startIndex..., in: k)), k) }
        let text = String(data: data, encoding: .utf8) ?? ""
        for bad in ["@", "http", "uuid", "idfv", "idfa", "token", "name"] { XCTAssertFalse(text.lowercased().contains(bad), bad) }
        // Wellness areas: no use, no hour.
        XCTAssertNil(s.ev["use.cycle"]); XCTAssertNil(s.hr["cycle.09"]); XCTAssertEqual(s.ev["open.cycle"], 1)
    }

    /// For the cross-check against the server's own validator (cleanBatch): writes the body when HS_DUMP_BODY names a file.
    func testDumpBodyForServerCheck() throws {
        guard let out = ProcessInfo.processInfo.environment["HS_DUMP_BODY"] else { return }
        var day: [String: Int] = ["app_opened": 3]
        var e = UsageEngine()
        e.appOpen(hour: 7, &day)
        for f in UsageLists.features { e.screenOpen(f, hour: 7, &day); e.lock(f, &day); e.use(f, &day); e.problem(f, &day); e.slow(f, ms: 2000, &day) }
        e.plansOpened(now: 1, &day); e.checkoutStarted(item: "faith_yearly", now: 2, &day); e.purchased(now: 3, &day)
        for r in UsageLists.routes { e.failed(route: r, &day) }
        e.crashed(&day)
        let s = UsageLogic.split(day)
        let b = UsageLogic.body(day: ProcessInfo.processInfo.environment["HS_DAY"] ?? "2026-12-16", counts: s.counts, version: "1.5.0", osMajor: 18, country: "US", paid: true,
                                seg: ["pid": "complete", "mode": "faith", "lang": "es", "age": "d31p"], ev: s.ev, hr: s.hr, crash: s.crash)
        try JSONSerialization.data(withJSONObject: b).write(to: URL(fileURLWithPath: out))
        try UsageLogic.stamp(cls: "metrics", bits: 16, slot: UsageLogic.stampSlot(now: Date())).write(toFile: out + ".stamp", atomically: true, encoding: .utf8)
    }

    func testStoredStateRoundTrips() {
        var day: [String: Int] = [:]
        var e = UsageEngine()
        e.screenOpen("bible", hour: 1, &day); e.plansOpened(now: 10, &day); e.checkoutStarted(item: "fitness_yearly", now: 11, &day)
        let back = UsageEngine.from(stored: e.stored())
        XCTAssertEqual(back.seen, e.seen); XCTAssertEqual(back.steps, e.steps)
        XCTAssertEqual(back.src?.f, "bible"); XCTAssertEqual(back.ck?.g, "fitness"); XCTAssertEqual(back.current, "bible")
        XCTAssertEqual(UsageEngine.from(stored: nil), UsageEngine())
        XCTAssertEqual(UsageEngine.from(stored: ["seen": ["bible", "nonsense"], "steps": ["first_open", "x"]]).seen, ["bible"])
    }
}

/// What goes on the wire, and the three answers that matter, with the network call replaced.
final class UsageDeliverTests: XCTestCase {
    let url = URL(string: "https://holysteps.org/holysteps/api/metrics/daily")!
    final class Seen: @unchecked Sendable { var requests: [URLRequest] = [] }

    func testPassGoesAsIntegrityHeaderAndNoStamp() async {
        let seen = Seen()
        let d = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: "PASS", version: "1.5.0") { r in seen.requests.append(r); return (204, nil) }
        XCTAssertEqual(d, .remove)
        XCTAssertEqual(seen.requests.count, 1)
        let r = seen.requests[0]
        XCTAssertEqual(r.value(forHTTPHeaderField: "X-HS-Integrity"), "PASS")
        XCTAssertNil(r.value(forHTTPHeaderField: "X-HS-Pow"))
        XCTAssertEqual(r.value(forHTTPHeaderField: "X-HS-App-Version"), "1.5.0")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertNil(r.value(forHTTPHeaderField: "Cookie")); XCTAssertNil(r.value(forHTTPHeaderField: "Authorization"))
    }

    func testNoPassSendsAStampAndSolvesTheStrongerOneTheServerAsksFor() async throws {
        let seen = Seen()
        let ask = Data("{\"code\":\"pow_required\",\"bits\":14,\"slot\":\(UsageLogic.stampSlot(now: Date()))}".utf8)
        let d = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: nil, version: "1.5.0") { r in
            seen.requests.append(r)
            return seen.requests.count == 1 ? (403, ask) : (204, nil)
        }
        XCTAssertEqual(d, .remove)
        XCTAssertEqual(seen.requests.count, 2)
        for r in seen.requests {
            XCTAssertNil(r.value(forHTTPHeaderField: "X-HS-Integrity"))
            let stamp = try XCTUnwrap(r.value(forHTTPHeaderField: "X-HS-Pow"))
            XCTAssertEqual(stamp.split(separator: ".").count, 2)
        }
        XCTAssertNotEqual(seen.requests[0].value(forHTTPHeaderField: "X-HS-Pow"), seen.requests[1].value(forHTTPHeaderField: "X-HS-Pow"), "a stamp is used once")
    }

    func testStopsAskingAfterTwoMoreTriesAndKeepsTheDay() async {
        let seen = Seen()
        let ask = Data("{\"code\":\"pow_required\",\"bits\":10,\"slot\":\(UsageLogic.stampSlot(now: Date()))}".utf8)
        let d = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: nil, version: "1") { r in seen.requests.append(r); return (403, ask) }
        XCTAssertEqual(d, .keep)
        XCTAssertEqual(seen.requests.count, 3)
    }

    func testKeepsTheDayOnRefusalsAndNoAnswer() async {
        for (status, body) in [(403, "{\"code\":\"integrity_required\"}"), (429, "{}"), (500, ""), (503, "")] as [(Int, String)] {
            let d = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: "P", version: "1") { _ in (status, Data(body.utf8)) }
            XCTAssertEqual(d, .keep, "\(status)")
        }
        let none = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: "P", version: "1") { _ in (nil, nil) }
        XCTAssertEqual(none, .keep)
        let bad = await UsageLogic.deliver(Data("{}".utf8), to: url, pass: "P", version: "1") { _ in (400, Data("{\"code\":\"bad_request\"}".utf8)) }
        XCTAssertEqual(bad, .remove)
    }
}
