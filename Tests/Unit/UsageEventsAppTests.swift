import XCTest
@testable import HolySteps

/// The v2 usage counts as the app stores them: kept per day in the sealed store, and never in Teen Mode, a Kids Profile,
/// before the age gate, or while the person's switch is off. (The pure rules are in UsageEventsLogicTests.)
final class UsageEventsAppTests: XCTestCase {
    private func make() throws -> (UsageCounts, UserDefaults, () -> Void) {
        let name = "usage-v2-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        let u = UsageCounts(defaults: d)
        u.ageKnown = { true }
        return (u, d, { d.removePersistentDomain(forName: name) })
    }
    private func day(_ d: UserDefaults, _ k: String) -> [String: Int] {
        ((d.dictionary(forKey: UsageCounts.countsKey) as? [String: [String: Int]]) ?? [:])[k] ?? [:]
    }

    func testEventsAreKeptPerDayAndSurviveAReload() throws {
        guard !UsageCounts.excluded else { return }
        let (u, d, done) = try make(); defer { done() }
        u.record(on: "2026-12-16") { e, day in e.screenOpen("bible", hour: 7, &day); e.lock("chat", &day) }
        u.record(on: "2026-12-16") { e, day in e.screenOpen("bible", hour: 8, &day) }
        let kept = day(d, "2026-12-16")
        XCTAssertEqual(kept["e:open.bible"], 2); XCTAssertEqual(kept["e:first.bible"], 1); XCTAssertEqual(kept["e:lock.chat"], 1)
        XCTAssertEqual(kept["h:bible.07"], 1)
        // A new UsageCounts on the same store remembers what was seen (first is once per install).
        let again = UsageCounts(defaults: d); again.ageKnown = { true }
        again.record(on: "2026-12-17") { e, day in e.screenOpen("bible", hour: 7, &day) }
        XCTAssertNil(day(d, "2026-12-17")["e:first.bible"])
    }

    func testNothingWhileOffBeforeTheAgeGateOrInAKidsProfile() throws {
        guard !UsageCounts.excluded else { return }
        let (u, d, done) = try make(); defer { done() }
        u.enabled = false
        u.record(on: "2026-12-16") { e, day in e.screenOpen("bible", hour: 7, &day) }
        XCTAssertTrue(day(d, "2026-12-16").isEmpty, "off: nothing is kept")
        u.enabled = true
        u.ageKnown = { false }
        u.record(on: "2026-12-16") { e, day in e.screenOpen("bible", hour: 7, &day) }
        XCTAssertTrue(day(d, "2026-12-16").isEmpty, "before the age gate: nothing is kept")
        u.ageKnown = { true }
        let was = KidsMode.active
        KidsMode.active = true
        defer { KidsMode.active = was }
        u.record(on: "2026-12-16") { e, day in e.screenOpen("bible", hour: 7, &day) }
        XCTAssertTrue(day(d, "2026-12-16").isEmpty, "a Kids Profile: nothing is kept")
    }

    func testTurningCountsOffDeletesWhatWaitsAndTheAttribution() throws {
        guard !UsageCounts.excluded else { return }
        let (u, d, done) = try make(); defer { done() }
        u.record(on: "2026-12-16") { e, day in e.screenOpen("chat", hour: 7, &day); e.plansOpened(now: 1, &day) }
        XCTAssertFalse(day(d, "2026-12-16").isEmpty)
        u.enabled = false
        XCTAssertTrue(day(d, "2026-12-16").isEmpty)
        let e = UsageEngine.from(stored: d.dictionary(forKey: UsageCounts.engineKey))
        XCTAssertNil(e.src); XCTAssertNil(e.current)
        XCTAssertTrue(e.seen.contains("chat"), "the once-per-install memory is not what was waiting")
    }

    func testWellnessAreaIsOnlyOpenedYesNoInTheStore() throws {
        guard !UsageCounts.excluded else { return }
        let (u, d, done) = try make(); defer { done() }
        for _ in 0..<4 { u.record(on: "2026-12-16") { e, day in e.screenOpen("cycle", hour: 7, &day); e.use("cycle", &day) } }
        let kept = day(d, "2026-12-16")
        XCTAssertEqual(kept["e:open.cycle"], 1)
        XCTAssertNil(kept["e:use.cycle"]); XCTAssertNil(kept["h:cycle.07"])
    }

    func testTheNewCallSitesAreInPlace() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        func text(_ p: String) throws -> String { try String(contentsOf: root.appendingPathComponent("Sources/" + p), encoding: .utf8) }
        XCTAssertTrue(try text("Core/AppTelemetry.swift").contains("UsageEvents.screen(title: title)"))
        XCTAssertTrue(try text("Core/ActivityLog.swift").contains("UsageEvents.use("))
        XCTAssertTrue(try text("Account/StoreKitManager.swift").contains("UsageEvents.checkoutStarted(item: itemId)"))
        XCTAssertTrue(try text("Account/StoreKitManager.swift").contains("UsageEvents.purchased()"))
        XCTAssertTrue(try text("Account/PlansView.swift").contains("UsageEvents.lock(feature)"))
        XCTAssertTrue(try text("Core/CrashReports.swift").contains("UsageEvents.crashed("))
        // The send no longer treats every answer under 500 as final.
        XCTAssertFalse(try text("Core/UsageCounts.swift").contains("code < 500"))
        // No hotline numbers and no "trial" in what these files say.
        for f in ["Core/UsageEvents.swift", "Core/UsageEventsLogic.swift", "Core/UsageCounts.swift"] {
            let t = try text(f).lowercased()
            XCTAssertFalse(t.contains("trial"), f)
            XCTAssertNil(t.range(of: "\\b988\\b|hotline|helpline", options: .regularExpression), f)
        }
    }
}
