import XCTest
@testable import HolySteps

/// Training analytics (Android's WalkAnalyticsTest): splits, elevation, best efforts, Effort (TRIMP and METs),
/// Fitness & Freshness, goals, recap, and routes keeping their timing through storage.
final class WalkAnalyticsTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ ymd: String, hour: Int = 8) -> Date {
        WalkAnalytics.day(ymd)!.addingTimeInterval(TimeInterval(hour * 3600))
    }

    private func walk(_ id: String, _ day: String, _ distanceM: Int, _ activeSec: Int, steps: Int? = nil, stillSec: Int = 0,
                      bandSec: [Int]? = nil) -> WalkRecord {
        let start = date(day)
        return WalkRecord(id: id, start: start, end: start.addingTimeInterval(TimeInterval(activeSec)), outdoor: true, planId: "free",
                          activeSec: activeSec, stillSec: stillSec, distanceM: distanceM, steps: steps ?? distanceM * 13 / 10,
                          bandSec: bandSec ?? [0, 0, activeSec - stillSec, 0, 0],
                          avgKmh: activeSec > 0 ? Double(distanceM) / 1000 / (Double(activeSec) / 3600) : 0, kcal: 0, route: [])
    }

    /// A straight route with a point every [stepM] meters, [secPerM] seconds a meter, and an altitude for each meter.
    private func route(_ totalM: Int, stepM: Int = 50, secPerM: (Int) -> Double = { _ in 0.6 }, alt: (Int) -> Double? = { _ in nil }) -> [RoutePoint] {
        var t = 0.0
        return stride(from: 0, through: totalM, by: stepM).map { m -> RoutePoint in
            if m > 0 { t += ((m - stepM)..<m).reduce(0.0) { $0 + secPerM($1) } }
            return RoutePoint(lat: 40 + Double(m) / 111_320, lon: -75, band: 2, seg: 0, tSec: Int(t), dM: m, altM: alt(m))
        }
    }

    // MARK: Splits

    func testKilometerSplitsWithPartialLast() {
        let s = WalkAnalytics.splits(route(2500), splitM: 1000)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s[0].seconds, 600); XCTAssertEqual(s[1].seconds, 600)
        XCTAssertFalse(s[0].partial)
        XCTAssertTrue(s[2].partial)
        XCTAssertEqual(s[2].meters, 500, accuracy: 0.5)
        XCTAssertEqual(s[2].seconds, 300)
        XCTAssertEqual(s[0].kmh, 6.0, accuracy: 0.01)
    }

    func testMileSplitsInterpolateBetweenPoints() {
        let s = WalkAnalytics.splits(route(3500), splitM: WalkAnalytics.metersPerMile)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(Double(s[0].seconds), WalkAnalytics.metersPerMile * 0.6, accuracy: 1.5)
        XCTAssertEqual(s[2].meters, 3500 - 2 * WalkAnalytics.metersPerMile, accuracy: 0.5)
        // 3,300 m leaves 81 m, under a tenth of a mile: two splits.
        XCTAssertEqual(WalkAnalytics.splits(route(3300), splitM: WalkAnalytics.metersPerMile).count, 2)
    }

    func testTinyTailIsDropped() {
        // 2,050 m in km splits: the last 50 m is under a tenth of a split and is left off.
        XCTAssertEqual(WalkAnalytics.splits(route(2050), splitM: 1000).count, 2)
    }

    func testOldRoutesWithoutTimingHaveNoSplits() {
        let old = (0...20).map { RoutePoint(lat: 40 + Double($0) * 0.001, lon: -75) }
        XCTAssertTrue(WalkAnalytics.splits(old, splitM: 1000).isEmpty)
        XCTAssertFalse(WalkAnalytics.elevation(old).hasData)
    }

    func testSplitsCarryTheirClimb() {
        // Up 20 m over the first km, down 20 m over the second.
        let r = route(2000, alt: { (m: Int) -> Double? in m <= 1000 ? Double(m) / 50 : Double(2000 - m) / 50 })
        let s = WalkAnalytics.splits(r, splitM: 1000)
        // Counted in steps of at least 3 m, so up to 3 m at the very top can stay uncounted.
        XCTAssertEqual(s[0].gainM, 20, accuracy: 3); XCTAssertEqual(s[0].lossM, 0, accuracy: 1e-9)
        XCTAssertEqual(s[1].gainM, 0, accuracy: 1e-9); XCTAssertEqual(s[1].lossM, 20, accuracy: 3)
    }

    // MARK: Elevation

    func testClimbHysteresisIgnoresWobble() {
        let wobble = WalkAnalytics.climb([100, 101, 99.5, 100.8, 99.2, 100.5])
        XCTAssertEqual(wobble.gain, 0); XCTAssertEqual(wobble.loss, 0)
        let c = WalkAnalytics.climb([100, 105, 110, 130, 120, 110])
        XCTAssertEqual(c.gain, 30, accuracy: 1e-9); XCTAssertEqual(c.loss, 20, accuracy: 1e-9)
    }

    func testElevationGainAndLoss() {
        let r = route(3000, alt: { (m: Int) -> Double? in m <= 1000 ? 50 + Double(m) * 0.03 : (m <= 2000 ? 80.0 : 80 - Double(m - 2000) * 0.02) })
        let e = WalkAnalytics.elevation(r)
        XCTAssertTrue(e.hasData)
        XCTAssertEqual(e.gainM, 30, accuracy: 3)
        XCTAssertEqual(e.lossM, 20, accuracy: 3)
        XCTAssertEqual(e.profile.last!.along, 3000, accuracy: 1e-9)
    }

    // MARK: Best efforts

    func testFastestMileFindsTheQuickestStretch() throws {
        // 1 km easy (0.6 s/m), then 2 km brisk (0.45 s/m), then 1 km easy.
        let r = route(4000, stepM: 10, secPerM: { (m: Int) -> Double in (1000..<3000).contains(m) ? 0.45 : 0.6 })
        let w = walk("a", "2026-03-02", 4000, r.last!.tSec)
        let mile = try XCTUnwrap(WalkAnalytics.fastestWithin(w, route: r, meters: WalkAnalytics.metersPerMile))
        XCTAssertEqual(Double(mile), WalkAnalytics.metersPerMile * 0.45, accuracy: 3)
        XCTAssertNil(WalkAnalytics.fastestWithin(w, route: r, meters: 5000))
    }

    func testWithoutARouteBestEffortsUseAveragePace() throws {
        let w = walk("b", "2026-03-03", 5000, 3000)
        XCTAssertEqual(WalkAnalytics.fastestWithin(w, route: [], meters: 5000), 3000)
        let mile = try XCTUnwrap(WalkAnalytics.fastestWithin(w, route: [], meters: WalkAnalytics.metersPerMile))
        XCTAssertEqual(Double(mile), 3000 * WalkAnalytics.metersPerMile / 5000, accuracy: 1)
    }

    func testBestEffortsPickTheRecordHolders() {
        let slow = walk("slow", "2026-03-01", 5200, 3600)
        let fast = walk("fast", "2026-03-02", 5100, 3000)
        let long = walk("long", "2026-03-04", 11000, 8000)
        let bests = WalkAnalytics.bestEfforts([slow, fast, long], routes: { _ in [] }, stepHistory: ["2026-03-01": 9000, "2026-03-04": 15000])
        func of(_ k: String) -> BestEffort? { bests.first { $0.key == k } }
        XCTAssertEqual(of("TEN_K")?.walkId, "long")
        XCTAssertEqual(of("LONGEST")?.walkId, "long")
        XCTAssertEqual(of("STEPS_DAY")?.day, "2026-03-04")
        XCTAssertEqual(of("STEPS_DAY")?.value, 15000)
        // 5K and mile: fast covers 5 km in 3000×5000/5100 ≈ 2,941 s; long needs 8000×5000/11000 ≈ 3,636 s.
        XCTAssertEqual(of("FIVE_K")?.walkId, "fast")
        XCTAssertEqual(of("FIVE_K")?.value, 2941)
        XCTAssertEqual(of("MILE")?.walkId, "fast")
        XCTAssertTrue(WalkAnalytics.bestsHeld(by: "slow", bests).isEmpty)
        XCTAssertEqual(Set(WalkAnalytics.bestsHeld(by: "fast", bests).map(\.key)), ["MILE", "FIVE_K"])
        XCTAssertEqual(Set(WalkAnalytics.bestsHeld(by: "long", bests).map(\.key)), ["TEN_K", "LONGEST"])
    }

    // MARK: Effort

    func testTrimpMatchesBanister() {
        // 30 one-minute samples at a heart-rate reserve of 0.5 (rest 60, max 180 → 120 bpm), a man: k = 1.92.
        let samples = (0...30).map { (ms: Int64($0) * 60_000, bpm: 120) }
        XCTAssertEqual(WalkAnalytics.trimp(samples, restHr: 60, maxHr: 180, female: false), 30 * 0.5 * 0.64 * exp(1.92 * 0.5), accuracy: 0.01)
        XCTAssertEqual(WalkAnalytics.trimp(samples, restHr: 60, maxHr: 180, female: true), 30 * 0.5 * 0.64 * exp(1.67 * 0.5), accuracy: 0.01)
    }

    func testZonesAndMaxHeartRate() {
        XCTAssertEqual(WalkAnalytics.maxHeartRate(birthYear: 1986, thisYear: 2026), 180)   // 208 − 0.7 × 40
        XCTAssertEqual(WalkAnalytics.maxHeartRate(birthYear: 0, thisYear: 2026), 180)      // unknown age: 40
        XCTAssertEqual(WalkAnalytics.hrZone(100, maxHr: 180), 0)
        XCTAssertEqual(WalkAnalytics.hrZone(130, maxHr: 180), 2)
        XCTAssertEqual(WalkAnalytics.hrZone(170, maxHr: 180), 4)
        let secs = WalkAnalytics.hrZoneSeconds([(ms: 0, bpm: 100), (ms: 60_000, bpm: 130), (ms: 120_000, bpm: 170)], maxHr: 180)
        XCTAssertEqual(secs[0], 60); XCTAssertEqual(secs[2], 60); XCTAssertEqual(secs[4], 5)
        // A gap longer than a minute counts as a minute.
        XCTAssertEqual(WalkAnalytics.hrZoneSeconds([(ms: 0, bpm: 100), (ms: 600_000, bpm: 100)], maxHr: 180)[0] - 5, 60)
    }

    func testEffortFallsBackToMetsWithoutHeartRate() {
        let w = walk("c", "2026-03-05", 2500, 1800)          // 30 min in the Moderate band
        let e = WalkAnalytics.effort(w, hr: [], restHr: nil, maxHr: 180, female: false)
        XCTAssertFalse(e.fromHeart)
        // Moderate band ≈ 4.8 km/h ≈ 3.6 METs: (3.6 − 1) × 30 × 0.2 ≈ 16.
        XCTAssertEqual(Double(e.score), 16, accuracy: 2)
        let start = Int64(date("2026-03-05").timeIntervalSince1970 * 1000)
        let hr = (0...30).map { (ms: start + Int64($0) * 60_000, bpm: 120) }
        XCTAssertTrue(WalkAnalytics.effort(w, hr: hr, restHr: 60, maxHr: 180, female: false).fromHeart)
    }

    // MARK: Fitness & Freshness

    func testCtlAtlTsbOneDay() throws {
        let f = try XCTUnwrap(WalkAnalytics.fitnessFreshness(["2026-03-10": 100], days: ["2026-03-10"], warmUp: 0).first)
        XCTAssertEqual(f.fitness, 100 * (1 - exp(-1.0 / 42)), accuracy: 1e-9)
        XCTAssertEqual(f.fatigue, 100 * (1 - exp(-1.0 / 7)), accuracy: 1e-9)
        XCTAssertEqual(f.form, f.fitness - f.fatigue, accuracy: 1e-12)
        XCTAssertLessThan(f.form, 0)
    }

    func testSteadyLoadConvergesAndRestFreshens() {
        let days = (0..<200).map { WalkAnalytics.addDays("2026-01-01", $0) }
        var loads: [String: Double] = [:]
        for d in days.prefix(180) { loads[d] = 30 }
        let s = WalkAnalytics.fitnessFreshness(loads, days: days, warmUp: 0)
        XCTAssertEqual(s[179].fitness, 30, accuracy: 0.5)
        XCTAssertEqual(s[179].fatigue, 30, accuracy: 0.01)
        XCTAssertEqual(s[179].form, 0, accuracy: 0.5)
        // Ten days of rest: fatigue falls much faster than fitness, so form turns positive.
        XCTAssertGreaterThan(s[189].form, 5)
        XCTAssertTrue(WalkAnalytics.formSentence(s[189]).hasPrefix("Fresh"))
        XCTAssertTrue(WalkAnalytics.formSentence(nil).hasPrefix("Walk a few times"))
    }

    func testDailyLoadsSumAWalksDay() {
        let a = walk("a", "2026-03-05", 2500, 1800), b = walk("b", "2026-03-05", 1000, 600)
        let loads = WalkAnalytics.dailyLoads([a, b], tz: utc)
        XCTAssertEqual(loads["2026-03-05"] ?? -1, Double(WalkAnalytics.metEffort(a) + WalkAnalytics.metEffort(b)), accuracy: 1e-9)
    }

    // MARK: Goals

    func testPeriodStarts() {
        XCTAssertEqual(WalkAnalytics.periodStart(.week, today: "2026-12-09"), "2026-12-07")    // a Wednesday → Monday
        XCTAssertEqual(WalkAnalytics.periodStart(.week, today: "2026-12-07"), "2026-12-07")
        XCTAssertEqual(WalkAnalytics.periodStart(.week, today: "2026-12-13"), "2026-12-07")    // Sunday ends the week
        XCTAssertEqual(WalkAnalytics.periodStart(.month, today: "2026-12-09"), "2026-12-01")
        XCTAssertEqual(WalkAnalytics.periodStart(.year, today: "2026-12-09"), "2026-01-01")
    }

    func testGoalProgressAndRings() {
        let records = [walk("old", "2026-12-06", 3000, 1800), walk("a", "2026-12-07", 4000, 2400), walk("b", "2026-12-09", 2000, 1200)]
        let steps = ["2026-12-06": 9000, "2026-12-07": 8000, "2026-12-08": 6000, "2026-12-09": 1000]
        let p = WalkAnalytics.goalProgress(.week, today: "2026-12-09", records: records, stepHistory: steps, todaySteps: 4000, tz: utc)
        XCTAssertEqual(p.walks, 2)
        XCTAssertEqual(p.distanceKm, 6.0, accuracy: 1e-9)
        XCTAssertEqual(p.minutes, 60)
        XCTAssertEqual(p.steps, 8000 + 6000 + 4000)     // today: the live count when it's ahead of the stored one
        let rings = Dictionary(uniqueKeysWithValues: p.fractions(GoalSet(distanceKm: 12, minutes: 30, walks: 0, steps: 36000)).map { ($0.key, $0.fraction) })
        XCTAssertEqual(Set(rings.keys), ["steps", "time", "distance"])
        XCTAssertEqual(rings["steps"] ?? -1, 0.5, accuracy: 1e-6)
        XCTAssertEqual(rings["time"] ?? -1, 1, accuracy: 1e-6)       // capped at a full ring
        XCTAssertEqual(rings["distance"] ?? -1, 0.5, accuracy: 1e-6)
    }

    func testGoalsRoundTrip() {
        let g = WalkGoals(week: GoalSet(distanceKm: 10.5, minutes: 150, walks: 4, steps: 50000), month: GoalSet(),
                          year: GoalSet(distanceKm: 1000, minutes: 0, walks: 200, steps: 3_000_000))
        XCTAssertEqual(WalkGoals.parse(g.serialize()), g)
        XCTAssertEqual(g.serialize(), "10.50|150|4|50000;0.00|0|0|0;1000.00|0|200|3000000")   // Android's text
        XCTAssertEqual(WalkGoals.parse(nil), WalkGoals())
        XCTAssertEqual(WalkGoals.parse("garbage"), WalkGoals())
        XCTAssertTrue(GoalSet().isEmpty)
    }

    // MARK: Training log and recap

    func testTrainingLogWeeks() {
        let log = WalkAnalytics.trainingLog([walk("a", "2026-12-07", 3000, 1800), walk("b", "2026-12-07", 1000, 600)], today: "2026-12-09", weeks: 2, tz: utc)
        XCTAssertEqual(log.count, 2)
        XCTAssertEqual(log[0][0].day, "2026-11-30")
        XCTAssertEqual(log[1][0].day, "2026-12-07")
        XCTAssertEqual(log[1][0].meters, 4000)
        XCTAssertEqual(log[1][6].meters, -1)    // Sunday hasn't happened yet
    }

    func testYearRecapTotals() {
        let steps = ["2026-01-01": 8000, "2026-01-02": 8000, "2026-01-03": 8000, "2026-01-05": 9000, "2026-02-01": 3000, "2025-12-31": 20000]
        let r = WalkAnalytics.yearRecap(2026, records: [walk("a", "2026-01-02", 6000, 3600), walk("x", "2025-12-31", 9000, 5000)],
                                        stepHistory: steps, stepGoal: 7500, tz: utc)
        XCTAssertEqual(r.steps, 36000)
        XCTAssertEqual(r.walks, 1)
        XCTAssertEqual(r.longestWalk?.id, "a")
        XCTAssertEqual(r.longestStreak, 3)
        XCTAssertEqual(r.goalDays, 4)
        XCTAssertEqual(r.topMonth, 1)
        XCTAssertEqual(r.topMonthSteps, 33000)
        XCTAssertEqual(WalkAnalytics.longestRun([]), 0)
    }

    // MARK: Routes keep their timing through storage

    func testRouteRoundTripKeepsTimingAndAltitude() throws {
        let pts = [RoutePoint(lat: 40, lon: -75, band: 2, seg: 0, tSec: 0, dM: 0, altM: 12.5),
                   RoutePoint(lat: 40.001, lon: -75, band: 2, seg: 0, tSec: 60, dM: 111, altM: nil),
                   RoutePoint(lat: 40.002, lon: -75)]
        let back = try JSONDecoder().decode([RoutePoint].self, from: JSONEncoder().encode(pts))
        XCTAssertEqual(back, pts)
        XCTAssertEqual(back[1].tSec, 60); XCTAssertEqual(back[1].dM, 111); XCTAssertNil(back[1].altM)
        XCTAssertEqual(back[0].altM ?? 0, 12.5, accuracy: 0.05)
        XCTAssertEqual(back[2].tSec, -1)
        // Points without timing are written as before (four fields), and old walks still read.
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(pts[2])) as? [String: Any])
        XCTAssertEqual(Set(plain.keys), ["lat", "lon", "band", "seg"])
        let old = """
        [{"id":"x","start":700000000,"end":700000600,"outdoor":true,"planId":"free","activeSec":600,"stillSec":0,"distanceM":800,\
        "steps":1000,"bandSec":[0,0,600,0,0],"avgKmh":4.8,"kcal":40,"route":[{"lat":40,"lon":-75,"band":2,"seg":0}]}]
        """
        let walks = try JSONDecoder().decode([WalkRecord].self, from: Data(old.utf8))
        XCTAssertEqual(walks.first?.route.first?.tSec, -1)
        XCTAssertEqual(walks.first?.route.first?.dM, -1)
        XCTAssertNil(walks.first?.route.first?.altM)
        XCTAssertTrue(WalkAnalytics.splits(walks[0].route, splitM: 1000).isEmpty)
    }
}
