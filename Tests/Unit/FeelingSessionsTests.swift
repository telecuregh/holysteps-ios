import XCTest
@testable import HolySteps

/// The three feelings Android has and the iPhone now has too ("Just worked out", "Period days", "Menopause symptoms"),
/// and the Sanctuary sessions behind them (Android's POST_WORKOUT, CYCLE and MENOPAUSE journeys, read by Grace).
final class FeelingSessionsTests: XCTestCase {

    private let newIds: Set<String> = [
        "post_workout_gratitude", "post_workout_temple", "post_workout_race",
        "w_post_workout_thanks", "w_post_workout_keep_going", "w_cooldown",
        "follicular_fresh_start", "cycle_comfort", "cycle_gentle_day", "cycle_knit_together",
        "w_cycle_gentle", "w_cycle_listen", "w_cycle_comfort", "w_fresh_start",
        "hot_flash_calm", "night_sweats_reset", "wisdom_season_evening", "menopause_carry_you", "menopause_still_bearing_fruit",
        "w_menopause_cool", "w_menopause_growing", "w_hot_flash_calm", "w_night_sweats",
    ]

    @MainActor func testTodayGracePrayer() throws {
        let prayer = try XCTUnwrap(AudioPrayerSession.find("strength_grace_enough"))
        XCTAssertEqual(prayer.title, "My Grace Is Enough")
        XCTAssertEqual(prayer.durationSeconds, 180)
        XCTAssertFalse(prayer.premium)
        let keys: Set<String> = ["011e9524d67dae52", "0c3fab83b72dd577", "22af7405da076397", "251ae9e67f577ac9", "31efff2627d2936f", "3d1436de1134dc33", "502450ab7b317fe3", "506c6f8ca1d5db3e", "5aa990a1a2fb073f", "5ca0e0bedf8f8a68", "760f2fcd24f3db28", "82ce818a0ee5ec04", "8e11c8f66ca75510", "95841a6c360267d7", "be454d964720e7dc", "c0ac77d8f670ede5", "f5d45bb6e844d71c"]
        let items = GraceSessionReader.items(prayer.script)
        XCTAssertEqual(GraceSessionReader.spokenLines(items), keys.count)
        XCTAssertTrue(GraceSessionReader.unrecorded(items) { keys.contains(Narration.key($0)) }.isEmpty)
    }

    @MainActor func testEverySessionIsBundled() {
        let byId = Dictionary(uniqueKeysWithValues: audioPrayerSessions.map { ($0.id, $0) })
        XCTAssertEqual(audioPrayerSessions.count, 39)
        for id in newIds {
            guard let s = byId[id] else { XCTFail("\(id) missing from sanctuary.json"); continue }
            XCTAssertTrue(["After a workout", "Cycle care", "Menopause care"].contains(s.category), id)
            XCTAssertEqual(s.mode, id.hasPrefix("w_") ? "WELLNESS" : "FAITH", id)
            XCTAssertGreaterThan(s.durationSeconds, 60, id)
            XCTAssertFalse(GraceSessionReader.items(s.script).isEmpty, id)
        }
        // The original prayers keep working in every mode, as before.
        XCTAssertNil(byId["anxiety_anchor"]?.mode)
        // Android's PREMIUM_JOURNEY_IDS and premium flags.
        let paid = Set(audioPrayerSessions.filter(\.premium).map(\.id))
        XCTAssertEqual(paid, ["follicular_fresh_start", "night_sweats_reset", "wisdom_season_evening", "menopause_carry_you",
                              "menopause_still_bearing_fruit", "w_fresh_start", "w_menopause_cool", "w_menopause_growing", "w_night_sweats"])
    }

    /// The lines the iPhone cuts are exactly the lines Grace recorded (keys from the server's packs).
    @MainActor func testLinesMatchGracesRecordings() {
        let expected: [String: [String]] = [
            "cycle_gentle_day": ["96ad605f9868590d", "366b86ed8d0225d1", "9713cda05bca047f", "7e16d45e2353dc20", "3a0b09298685514b",
                                 "b1461ed4e5207db9", "81d2904f667ee1a1", "fd66133e31e09240", "944f33db8237def5", "ee63b6ba87df9dcb",
                                 "145ff0842e8a01d8", "a4ff9fbc78402291", "147326c4b491cb7a", "8cf49877fa783f98", "8caa72dcb68f6bfe",
                                 "251ae9e67f577ac9", "bb5547950418d4e1", "7aa414c1e8adc570"],
            "w_cooldown": ["b344ef2b0a5f0fc9", "563d1076359b23e0", "4b39d1df6ae5acd5", "bade1434e447c802", "64866411d18dcf2b",
                           "6e28117fb202dcc7", "1f42c25f93b5e495", "bf536f772ce909c2", "a4294c98df131aa6", "15f0ce9c64836ca6",
                           "d3248bc4a196e42a", "dc27d7783f4a13d0", "c98d77c42b9ee89e", "d92d7cededfe990d", "765ddc58e9d5db38",
                           "51e554522f8bc5d1", "b805f7191031f65e"],
        ]
        for (id, keys) in expected {
            guard let s = audioPrayerSessions.first(where: { $0.id == id }) else { XCTFail(id); continue }
            let said = GraceSessionReader.items(s.script).compactMap { item -> String? in
                if case .say(let t) = item { return Narration.key(t) } else { return nil }
            }
            XCTAssertEqual(said, keys, id)
        }
    }

    @MainActor func testPoolKeepsModeAndPlan() {
        let faith = ListenPlanner.pool("Menopause care", mode: "FAITH", paid: false)
        XCTAssertEqual(faith.map(\.id), ["hot_flash_calm"])
        XCTAssertEqual(ListenPlanner.pool("Menopause care", mode: "FAITH", paid: true).count, 5)
        let wellness = ListenPlanner.pool("Cycle care", mode: "WELLNESS", paid: false)
        XCTAssertFalse(wellness.isEmpty)
        XCTAssertTrue(wellness.allSatisfy { $0.mode == "WELLNESS" && !$0.premium })
        XCTAssertTrue(ListenPlanner.pool("After a workout", mode: "FAITH", paid: false).allSatisfy { $0.mode == "FAITH" })
        // The original prayers have no mode: every mode keeps them.
        XCTAssertEqual(ListenPlanner.pool("Crisis", mode: "WELLNESS", paid: false).count, 3)
        // Nothing free: everything is offered (the plan screen takes it from there), like Android's ifEmpty.
        let onlyPaid = [AudioPrayerSession(id: "x", title: "X", durationSeconds: 90, category: "C", script: "Hi.", premium: true, mode: "FAITH")]
        XCTAssertEqual(ListenPlanner.pool("C", mode: "FAITH", paid: false, in: onlyPaid).count, 1)
    }

    @MainActor func testWhoSeesWhichFeeling() {
        XCTAssertTrue(HomeView.feelingShows("Just worked out", gender: "male", tracksCycle: false, lifeStage: "CYCLING"))
        XCTAssertTrue(HomeView.feelingShows("Period days", gender: "female", tracksCycle: true, lifeStage: "CYCLING"))
        XCTAssertFalse(HomeView.feelingShows("Period days", gender: "female", tracksCycle: false, lifeStage: "CYCLING"))
        XCTAssertFalse(HomeView.feelingShows("Period days", gender: "male", tracksCycle: true, lifeStage: "CYCLING"))
        XCTAssertFalse(HomeView.feelingShows("Period days", gender: "female", tracksCycle: true, lifeStage: "POSTMENOPAUSE"))
        XCTAssertTrue(HomeView.feelingShows("Menopause symptoms", gender: "female", tracksCycle: true, lifeStage: "PERIMENOPAUSE"))
        XCTAssertTrue(HomeView.feelingShows("Menopause symptoms", gender: "female", tracksCycle: false, lifeStage: "POSTMENOPAUSE"))
        XCTAssertFalse(HomeView.feelingShows("Menopause symptoms", gender: "female", tracksCycle: true, lifeStage: "CYCLING"))
        XCTAssertFalse(HomeView.feelingShows("Menopause symptoms", gender: "male", tracksCycle: false, lifeStage: "POSTMENOPAUSE"))
    }

    @MainActor func testContextLiftsTheNewFeelings() {
        let labels = HomeView.feelingLabels
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 4, hour: 15))!
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(workedOut: true), taps: [], now: now).first, "Just worked out")
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(periodNear: true), taps: [], now: now).first, "Period days")
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(menopause: true), taps: [], now: now).first, "Menopause symptoms")
        var t = LivingHome.Today()
        t.periMeno = true
        XCTAssertTrue(LivingHome.feelingContext(t).menopause)
    }
}
