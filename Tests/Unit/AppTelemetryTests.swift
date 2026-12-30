import XCTest
@testable import HolySteps

/// AppTelemetry (monitoring-spec.md): health-area screens always go as "health", nothing leaves that isn't on the
/// allowlist, screens go up at most 100 to a post under their own session, and a new version is noticed.
final class AppTelemetryTests: XCTestCase {

    // MARK: Opt-in

    /// Subpoena-free (Dec 9 2026): there is no per-account screen timeline any more, whatever was chosen before.
    func testScreenTimelineIsGoneForEveryone() {
        XCTAssertFalse(AppTelemetry.shareActivity(stored: nil))
        XCTAssertFalse(AppTelemetry.shareActivity(stored: false))
        XCTAssertFalse(AppTelemetry.shareActivity(stored: true), "an earlier yes no longer ties screens to the account")
        XCTAssertNotEqual(FeatureUse.shared.shareChoice, true)
    }

    // MARK: Masking

    @MainActor func testHealthScreensAlwaysSendHealth() {
        // Every health-area name, and sub-screens named after them.
        for n in AppTelemetry.healthNames { XCTAssertEqual(AppTelemetry.key(n), "health", n) }
        for n in ["cycle_calendar", "Cycle insights", "pregnancy_tools", "Postpartum check", "baby_feeds", "menopause_symptoms",
                  "perimenopause", "mental_health_women", "Freedom urge", "blood_pressure_log", "glucose", "weight_log", "heart_rate",
                  "temperature", "migraine_diary", "symptom_severity", "medications", "check_in", "Mood check", "whole_you",
                  "About you", "doctor_summary", "fertility_signs", "birth_control"] {
            XCTAssertEqual(AppTelemetry.key(n), "health", n)
        }
        // The same screens opened by their titles (search, tool tiles, Home, Profile).
        for t in ["Mood check-in", "Mood and tests", "Freedom", "Accountability partner", "Mind tracks", "About you", "Your rhythms",
                  "Checkups & self-checks", "Know your numbers", "Pregnancy tools", "New parents", "Help list", "Safety plan",
                  "Baby tracker", "Baby log", "Headache diary", "Temperature & fever", "Medicines & supplements", "Wellness helper",
                  "Blood pressure", "Symptom severity", "Skin journal", "Bring your data", "Cycle Circles", "Support her cycle",
                  "Partner coaching", "Calm Check", "Crisis help", "Rings & watches", "Apple Health", "Life & Wellness Trends",
                  "Your week", "Body & energy", "Women", "Vitality", "Wellness"] {
            XCTAssertEqual(AppTelemetry.key(title: t), "health", t)
        }
        // The Cycle and Vitality tabs, and anything opened from inside them.
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.tabName(3, male: false, postMenopause: false)), "health")
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.tabName(3, male: false, postMenopause: true)), "health")
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.tabName(3, male: true, postMenopause: false)), "mens")
        XCTAssertEqual(AppTelemetry.resolve("bible_reader", healthArea: true), "health")
        XCTAssertEqual(AppTelemetry.resolve("bible_reader", healthArea: false), "bible_reader")
        // Mental-health talks in the player are "health"; sermons and sleep stories are themselves.
        func talk(_ g: Sermon.Group, _ kind: String? = nil) -> Sermon {
            Sermon(id: "x", group: g, title: "A title", subtitle: "", scene: "", recorded: [], script: "Hi.", kind: kind)
        }
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.sermonScreen(talk(.mind))), "health")
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.sermonScreen(talk(.weekly))), "sermon")
        XCTAssertEqual(AppTelemetry.key(AppTelemetry.sermonScreen(talk(.sleep, "kids"))), "kids")
    }

    @MainActor func testOnlyAllowlistedKeysLeave() {
        // Allowlisted keys pass as they are; none of them (but "health") is a health name.
        for k in AppTelemetry.allowlist { XCTAssertEqual(AppTelemetry.key(k), k, k) }
        // Anything else, typed text included, is "other".
        for n in ["secret_screen", "My prayer for Anna", "Psalm 23", "", "🙏"] { XCTAssertEqual(AppTelemetry.key(n), "other", n) }
        // Every mapped title lands on the allowlist, and every search title has a deliberate mapping.
        for (title, _) in AppTelemetry.titles { XCTAssertTrue(AppTelemetry.allowlist.contains(AppTelemetry.key(title: title)), title) }
        for gender in ["female", "male", ""] {
            for f in AppFeature.all(gender: gender) {
                XCTAssertNotNil(AppTelemetry.titles[f.title], "map \"\(f.title)\" in AppTelemetry.titles")
            }
        }
        for i in 0..<5 {
            XCTAssertTrue(AppTelemetry.allowlist.contains(AppTelemetry.key(AppTelemetry.tabName(i, male: false, postMenopause: false))))
            XCTAssertTrue(AppTelemetry.allowlist.contains(AppTelemetry.key(AppTelemetry.faithSectionName(i))))
        }
        XCTAssertEqual(AppTelemetry.key(HomeView.screenName(.sanctuary)), "sanctuary")
        XCTAssertEqual(AppTelemetry.key(HomeView.screenName(.aboutYou)), "health")
        XCTAssertEqual(AppTelemetry.key(HomeView.screenName(.calmCheck)), "health")
        XCTAssertEqual(AppTelemetry.key(HomeView.screenName(.feature("Freedom"))), "health")
        XCTAssertEqual(AppTelemetry.key(title: "Journeys"), "journeys")
    }

    // MARK: Batching

    func testBatchesHoldAtMost100PerPost() {
        let events: [TelemetryRecorder.Event] = (1...250).map { TelemetryRecorder.Event(n: $0, sid: "a", s: "home", t: Int64($0)) }
        let batches = TelemetryRecorder.batches(events)
        XCTAssertEqual(batches.map { $0.events.count }, [100, 100, 50])
        XCTAssertEqual(batches.flatMap { $0.events.map(\.n) }, Array(1...250))
        // One session per post; screens still waiting for a session stay behind.
        var mixed: [TelemetryRecorder.Event] = (1...30).map { TelemetryRecorder.Event(n: $0, sid: "a", s: "home", t: Int64($0)) }
        mixed += (31...50).map { TelemetryRecorder.Event(n: $0, sid: "b", s: "bible", t: Int64($0)) }
        mixed.append(TelemetryRecorder.Event(n: 51, sid: nil, s: "faith", t: 51))
        XCTAssertEqual(TelemetryRecorder.batches(mixed).map(\.sessionId), ["a", "b"])
        XCTAssertEqual(TelemetryRecorder.batches(mixed).map { $0.events.count }, [30, 20])
        XCTAssertEqual(TelemetryRecorder.batches([]), [])
    }

    func testRecorderWaitsForItsSessionAndSendsAtMostOnceAMinute() {
        let r = TelemetryRecorder()
        let gen = r.newSession()
        let t0: Int64 = 1_796_400_000_000
        for i in 0..<250 { r.record(i % 2 == 0 ? "home" : "bible", at: t0 + Int64(i) * 1_000) }
        XCTAssertNil(r.takeBatches(now: 1_000, force: true), "nothing goes before the hello's session id")
        // An older hello answering late doesn't take the screens.
        _ = r.newSession()
        r.setSession("old", generation: gen)
        XCTAssertNil(r.takeBatches(now: 1_000, force: true))
        r.setSession("s1", generation: r.generation)
        let batches = r.takeBatches(now: 1_000, force: true)
        XCTAssertEqual(batches?.map { $0.events.count }, [100, 100, 50])
        XCTAssertEqual(Set(batches?.map(\.sessionId) ?? []), ["s1"])
        XCTAssertNil(r.takeBatches(now: 1_000, force: true), "one post at a time")
        r.finished(sent: Set(batches?.flatMap { $0.events.map(\.n) } ?? []), ok: true, now: 1_000)
        XCTAssertTrue(r.pendingEvents.isEmpty)
        // At most once a minute while open; leaving the app (force) doesn't wait.
        r.record("quiz", at: t0 + 300_000)
        XCTAssertNil(r.takeBatches(now: 1_030, force: false))
        XCTAssertNotNil(r.takeBatches(now: 1_061, force: false))
        // A failure waits 2, 4, 8 minutes; the fourth in a row drops what was waiting.
        r.finished(sent: [], ok: false, now: 1_061)
        XCTAssertNil(r.takeBatches(now: 1_161, force: true))   // 1061 + 100
        // 1061 + 121, then + 241, then + 481 (typed and precomputed, so the compiler doesn't have to infer them).
        let tries: [(Int, TimeInterval)] = [(1, 1182), (2, 1423), (3, 1904)]
        for (k, at) in tries {
            XCTAssertNotNil(r.takeBatches(now: at, force: true), "try \(k + 1)")
            r.finished(sent: [], ok: false, now: at)
        }
        XCTAssertTrue(r.pendingEvents.isEmpty, "dropped after the fourth failure")
    }

    func testRecorderSkipsQuickRepeatsAndKeepsTheNewest() {
        let r = TelemetryRecorder()
        XCTAssertTrue(r.record("home", at: 0))
        XCTAssertFalse(r.record("home", at: 5_000), "coming back to the same screen within 30 s")
        XCTAssertTrue(r.record("home", at: 31_000))
        XCTAssertTrue(r.record("bible", at: 32_000))
        let many = TelemetryRecorder()
        for i in 0..<600 { many.record(i % 2 == 0 ? "home" : "bible", at: Int64(i)) }
        XCTAssertEqual(many.pendingEvents.count, TelemetryRecorder.cap)
        XCTAssertEqual(many.pendingEvents.last?.t, 599)
        many.dropScreens()
        XCTAssertTrue(many.pendingEvents.isEmpty)
    }

    // MARK: Versions

    func testVersionChangeDetection() {
        XCTAssertEqual(AppTelemetry.launchKind(stored: nil, current: "1.4.358 (358)", hadData: false), .firstInstall)
        XCTAssertEqual(AppTelemetry.launchKind(stored: nil, current: "1.4.358 (358)", hadData: true), .update,
                       "installed before this build: its first start with it is an update")
        XCTAssertEqual(AppTelemetry.launchKind(stored: "1.4.358 (358)", current: "1.4.358 (358)", hadData: true), .same)
        XCTAssertEqual(AppTelemetry.launchKind(stored: "1.4.357 (357)", current: "1.4.358 (358)", hadData: true), .update)
        XCTAssertEqual(AppTelemetry.launchKind(stored: "1.4.358 (358)", current: "1.4.358 (359)", hadData: true), .update, "a new build")
        XCTAssertTrue(AppTelemetry.versionMark.hasSuffix("(\(AppTelemetry.build))"))
    }

    func testDeviceAndStoreDetails() {
        XCTAssertEqual(AppTelemetry.friendlyName("iPhone15,3"), "iPhone 14 Pro Max")
        XCTAssertEqual(AppTelemetry.friendlyName("iPhone18,4"), "iPhone Air")
        XCTAssertEqual(AppTelemetry.friendlyName("iPad13,1"), "iPad")
        XCTAssertNil(AppTelemetry.friendlyName("iPhone99,9"))
        XCTAssertEqual(AppTelemetry.installer("production"), "appstore")
        XCTAssertEqual(AppTelemetry.installer("sandbox"), "testflight")
        XCTAssertEqual(AppTelemetry.installer("xcode"), "xcode")
        XCTAssertEqual(AppTelemetry.installer("unknown"), "unknown")
        XCTAssertFalse(AppTelemetry.machine.isEmpty)
        // Tests never send anything.
        XCTAssertFalse(AppTelemetry.running)
    }
}
