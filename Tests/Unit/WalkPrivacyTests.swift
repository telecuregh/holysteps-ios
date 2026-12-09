import XCTest
@testable import HolySteps

/// A seeded generator (SplitMix64), so the tests draw the same numbers on every run.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func int(_ n: Int) -> Int { WalkPrivacy.randInt(n, &self) }
}

/// The map-privacy engine (Android's WalkPrivacyTest): along-route trims, private zones, stored randomness, recomputed
/// numbers, the stored format, and the attacks.
final class WalkPrivacyTests: XCTestCase {
    private let baseLat = 39.95
    private let baseLon = -75.16

    /// A point [x] m east and [y] m north of the base.
    private func at(_ x: Double, _ y: Double, seg: Int = 0) -> RoutePoint {
        let m = WalkPrivacy.moveM(baseLat, baseLon, northM: y, eastM: x)
        return RoutePoint(lat: m.lat, lon: m.lon, band: 2, seg: seg)
    }

    /// Local meters (east, north) of a point.
    private func xy(_ p: RoutePoint) -> (x: Double, y: Double) {
        let y = GeoMath.haversineM(baseLat, baseLon, p.lat, baseLon) * (p.lat >= baseLat ? 1 : -1)
        let x = GeoMath.haversineM(baseLat, baseLon, baseLat, p.lon) * (p.lon >= baseLon ? 1 : -1)
        return (x, y)
    }

    /// A line of points every [step] m through the given corners (meters).
    private func path(_ corners: [(Double, Double)], step: Double = 20) -> [RoutePoint] {
        var out = [at(corners[0].0, corners[0].1)]
        for k in 1..<corners.count {
            let (ax, ay) = corners[k - 1], (bx, by) = corners[k]
            let len = hypot(bx - ax, by - ay)
            let n = max(Int(len / step), 1)
            for i in 1...n { out.append(at(ax + (bx - ax) * Double(i) / Double(n), ay + (by - ay) * Double(i) / Double(n))) }
        }
        return out
    }

    private func record(_ distanceM: Int, steps: Int = 4000, activeSec: Int = 1800) -> WalkRecord {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return WalkRecord(id: "w1", start: start, end: start.addingTimeInterval(TimeInterval(activeSec)), outdoor: true, planId: "free",
                          activeSec: activeSec, stillSec: 0, distanceM: distanceM, steps: steps, bandSec: [0, 0, 0, 0, 0], avgKmh: 5,
                          kcal: 200, route: [])
    }

    private let noExtra = WalkShareSecret(startExtraM: WalkPrivacy.extraMinM, endExtraM: WalkPrivacy.extraMinM)

    func testTrimsAlongTheRouteAtBothEnds() {
        let route = path([(0, 0), (0, 3000)])
        let secret = WalkShareSecret(startExtraM: 150, endExtraM: 250)
        let t = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400), secret)
        XCTAssertTrue(t.hiddenStartM >= 550 && t.hiddenStartM < 570)
        XCTAssertTrue(t.hiddenEndM >= 650 && t.hiddenEndM < 670)
        let first = xy(t.points.first!), last = xy(t.points.last!)
        XCTAssertGreaterThanOrEqual(first.y, 549)
        XCTAssertGreaterThanOrEqual(3000 - last.y, 649)
        // Measured along the route, not as a radius: a zigzag start hides 550 m of walking, though it ends close by.
        let zig = path([(0, 0), (0, 200), (100, 200), (100, 0), (200, 0), (200, 3000)])
        let tz = WalkPrivacy.trim(zig, MapPrivacySettings(trimM: 400), secret)
        XCTAssertGreaterThanOrEqual(tz.hiddenStartM, 550)
        let fz = xy(tz.points.first!)
        XCTAssertLessThan(hypot(fz.x, fz.y), 550, "straight-line distance is less than the trim here")
    }

    func testCutsSnapToRealPointsOfTheTrack() {
        let route = path([(0, 0), (0, 1500), (1500, 1500)], step: 37)
        let t = WalkPrivacy.trim(route, MapPrivacySettings(), WalkShareSecret(startExtraM: 180, endExtraM: 220))
        let original = Set(route.map { "\($0.lat),\($0.lon)" })
        XCTAssertFalse(t.points.isEmpty)
        XCTAssertTrue(t.points.allSatisfy { original.contains("\($0.lat),\($0.lon)") })
        // The owner's mask matches what is drawn.
        XCTAssertEqual(t.visible.filter { $0 }.count, t.visiblePoints)
    }

    func testZonesClipEveryPointInsideThemAndApplyToOldWalks() {
        let route = path([(0, 0), (0, 4000)])
        let before = WalkPrivacy.trim(route, MapPrivacySettings(), noExtra)
        // A church zone in the middle, added after the walk: applied when the picture is drawn.
        let c = at(0, 2000)
        let zone = PrivateZone(id: "c", kind: .church, lat: c.lat, lon: c.lon, radiusM: 300)
        let after = WalkPrivacy.trim(route, MapPrivacySettings(zones: [zone]), noExtra)
        XCTAssertTrue(before.points.contains { GeoMath.haversineM($0.lat, $0.lon, zone.lat, zone.lon) <= 300 })
        XCTAssertFalse(after.points.contains { GeoMath.haversineM($0.lat, $0.lon, zone.lat, zone.lon) <= Double(300 + WalkPrivacy.extraMinM - 1) })
        XCTAssertEqual(after.pieces.count, 2)
        XCTAssertLessThan(after.visibleM, before.visibleM - 600)
        // A long straight line with no point inside the zone still counts as passing through it.
        let hits = WalkPrivacy.zoneHits([at(0, 1000), at(0, 3000)], [zone])
        XCTAssertTrue(hits.allSatisfy { $0 })
    }

    func testZoneCenterIsOffsetOnceAndStored() {
        var rng = SplitMix64(7)
        let home = at(0, 0)
        let z = WalkPrivacy.newZone(id: "h", kind: .home, pickedLat: home.lat, pickedLon: home.lon, radiusM: 800, rng: &rng)
        let off = GeoMath.haversineM(home.lat, home.lon, z.lat, z.lon)
        XCTAssertTrue(off >= 800 * WalkPrivacy.offsetMinFrac - 1 && off <= 800 * WalkPrivacy.offsetMaxFrac + 1, "offset \(off)")
        XCTAssertLessThan(off, 800 * 0.6, "the picked place is still well inside")
        // Saved and read back: the same moved center, not a fresh draw.
        let st = MapPrivacyState(settings: MapPrivacySettings(zones: [z]))
        let back = WalkPrivacy.parse(WalkPrivacy.serialize(st))
        XCTAssertEqual(back.settings.zones.count, 1)
        XCTAssertEqual(z.lat, back.settings.zones[0].lat, accuracy: 1e-12)
        XCTAssertEqual(z.lon, back.settings.zones[0].lon, accuracy: 1e-12)
        XCTAssertEqual(back.settings.zones[0].kind, .home)
        XCTAssertEqual(WalkPrivacy.parse(WalkPrivacy.serialize(back)).settings.zones, back.settings.zones)
        // Sizes are kept in range.
        XCTAssertEqual(WalkPrivacy.newZone(id: "x", kind: .other, pickedLat: home.lat, pickedLon: home.lon, radiusM: 50, rng: &rng).radiusM, WalkPrivacy.minZoneM)
        XCTAssertEqual(WalkPrivacy.newZone(id: "x", kind: .other, pickedLat: home.lat, pickedLon: home.lon, radiusM: 99_999, rng: &rng).radiusM, WalkPrivacy.maxZoneM)
    }

    func testEachWalkGetsOneStoredSecretSoSharesAreIdentical() {
        var rng = SplitMix64(3)
        var st = MapPrivacyState()
        let r1 = WalkPrivacy.secretFor(st, walkId: "walk1", rng: &rng); st = r1.state
        let r2 = WalkPrivacy.secretFor(st, walkId: "walk1", rng: &rng); st = r2.state
        let a = r1.secret, b = r2.secret
        XCTAssertEqual(a, b)
        XCTAssertEqual(r1.state, r2.state)
        XCTAssertEqual(st.walks.count, 1)
        XCTAssertTrue((100...300).contains(a.startExtraM) && (100...300).contains(a.endExtraM))
        // Survives saving (iPhone walk ids are UUIDs, with hyphens).
        let uuid = UUID().uuidString
        var withMore = st
        withMore.walks["walk2"] = WalkShareSecret(startExtraM: 111, endExtraM: 299, startTrimM: 900, endTrimM: nil)
        withMore.walks[uuid] = WalkShareSecret(startExtraM: 222, endExtraM: 101)
        let back = WalkPrivacy.parse(WalkPrivacy.serialize(withMore))
        XCTAssertEqual(back.walks["walk1"], a)
        XCTAssertEqual(back.walks["walk2"], WalkShareSecret(startExtraM: 111, endExtraM: 299, startTrimM: 900, endTrimM: nil))
        XCTAssertEqual(back.walks[uuid], WalkShareSecret(startExtraM: 222, endExtraM: 101))
        // The same walk trims the same way every time.
        let route = path([(0, 0), (0, 2500), (800, 2500)])
        let x = WalkPrivacy.trim(route, back.settings, a), y = WalkPrivacy.trim(route, back.settings, back.walks["walk1"]!)
        XCTAssertEqual(x.points, y.points)
        XCTAssertEqual(x.visible, y.visible)
        // Many draws cover the range and never go outside it.
        var draws: [WalkShareSecret] = []
        for _ in 0..<500 { draws.append(WalkPrivacy.drawSecret(&rng)) }
        XCTAssertTrue(draws.allSatisfy { (100...300).contains($0.startExtraM) && (100...300).contains($0.endExtraM) })
        XCTAssertGreaterThan(Set(draws.map(\.startExtraM)).count, 50)
        // Bad input never breaks it.
        XCTAssertEqual(WalkPrivacy.parse("not json"), MapPrivacyState())
        XCTAssertEqual(WalkPrivacy.parse(nil), MapPrivacyState())
        XCTAssertEqual(WalkPrivacy.parse("{\"trim\":5}").settings.trimM, WalkPrivacy.minTrimM)
        XCTAssertNil(WalkPrivacy.parse("{\"walks\":{\"../etc\":{\"s\":150,\"e\":150}}}").walks["../etc"])
    }

    func testStoredKeysMatchAndroid() throws {
        // What Android writes (WalkPrivacy.kt serialize), read here as it is, so backups and the format stay the same.
        let android = """
        {"v":1,"trim":800,"aud":"ONLY_ME","hp":false,"ht":true,"hm":true,"ex":true,\
        "zones":[{"id":"zk1","k":"CHURCH","lat":39.951,"lon":-75.161,"r":1200},{"id":"","k":"NOPE","lat":91,"lon":0,"r":800}],\
        "walks":{"abc123":{"s":150,"e":250,"os":1000}}}
        """
        let s = WalkPrivacy.parse(android)
        XCTAssertEqual(s.settings.trimM, 800)
        XCTAssertEqual(s.settings.audience, .onlyMe)
        XCTAssertFalse(s.settings.hidePace)
        XCTAssertTrue(s.settings.hideStartTime)
        XCTAssertTrue(s.settings.hideMap)
        XCTAssertTrue(s.settings.explained)
        XCTAssertEqual(s.settings.zones, [PrivateZone(id: "zk1", kind: .church, lat: 39.951, lon: -75.161, radiusM: 1200)])
        XCTAssertEqual(s.walks["abc123"], WalkShareSecret(startExtraM: 150, endExtraM: 250, startTrimM: 1000, endTrimM: nil))
        // And this side writes the same keys.
        let out = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(WalkPrivacy.serialize(s).utf8)) as? [String: Any])
        for k in ["v", "trim", "aud", "hp", "ht", "hm", "ex", "zones", "walks"] { XCTAssertNotNil(out[k], k) }
        let zone = try XCTUnwrap((out["zones"] as? [[String: Any]])?.first)
        for k in ["id", "k", "lat", "lon", "r"] { XCTAssertNotNil(zone[k], k) }
        let walk = try XCTUnwrap((out["walks"] as? [String: Any])?["abc123"] as? [String: Any])
        XCTAssertEqual(walk["s"] as? Int, 150)
        XCTAssertEqual(walk["e"] as? Int, 250)
        XCTAssertEqual(walk["os"] as? Int, 1000)
        XCTAssertNil(walk["oe"])
        XCTAssertEqual(WalkPrivacy.parse(WalkPrivacy.serialize(s)), s)
    }

    func testLinkCopyNeverCarriesZones() {
        // HolySteps Link's copy for the person's browser leaves map privacy out (like the routes themselves).
        XCTAssertNil(Backup.snapshotBody(forLink: true)["mapPrivacy"])
    }

    func testPerWalkTrimOverridesTheDefault() {
        let route = path([(0, 0), (0, 4000)])
        let d = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400), noExtra)
        var custom = noExtra
        custom.startTrimM = 1200; custom.endTrimM = 50
        let o = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400), custom)
        XCTAssertGreaterThanOrEqual(o.hiddenStartM, 1300)
        XCTAssertGreaterThanOrEqual(o.hiddenEndM, Double(WalkPrivacy.minTrimM + WalkPrivacy.extraMinM), "never under the minimum")
        XCTAssertLessThan(d.hiddenStartM, 520)
    }

    func testSharedNumbersComeFromTheVisiblePartOnly() throws {
        let route = path([(0, 0), (0, 3000)])
        let t = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400), WalkShareSecret(startExtraM: 100, endExtraM: 100))
        let r = record(3000, steps: 4000, activeSec: 1800)
        let s = WalkPrivacy.sharedStats(r, t, unit: .miles, hidePace: true)
        let ratio = t.visibleM / t.fullM
        XCTAssertLessThan(ratio, 0.7)
        // Distance: rounded down to 0.1 mi, never more than what's visible.
        XCTAssertLessThanOrEqual(Double(s.distanceTenths) / 10, t.visibleM / 1609.344)
        XCTAssertGreaterThan(Double(s.distanceTenths) / 10, t.visibleM / 1609.344 - 0.1)
        // Steps and minutes scaled to the visible share and rounded down.
        XCTAssertTrue(Double(s.steps) <= 4000 * ratio && Double(s.steps) > 4000 * ratio - 10)
        XCTAssertEqual(s.steps % 10, 0)
        XCTAssertTrue(Double(s.minutes) <= 30 * ratio && Double(s.minutes) >= 30 * ratio - 1)
        XCTAssertNil(s.paceSecPerUnit)
        let withPace = WalkPrivacy.sharedStats(r, t, unit: .miles, hidePace: false)
        let pace = try XCTUnwrap(withPace.paceSecPerUnit)
        // Same pace as the whole walk (time and distance scaled together): 1800 s per 3 km is 16:05 a mile.
        XCTAssertEqual(1800 / (3.0 / 1.609344), Double(pace), accuracy: 15)
        // Kilometers, too.
        let km = WalkPrivacy.sharedStats(r, t, unit: .kilometers, hidePace: true)
        XCTAssertLessThanOrEqual(Double(km.distanceTenths) / 10, t.visibleM / 1000)
        // The coarse card (no map) rounds the whole walk down.
        let c = WalkPrivacy.coarseStats(r, unit: .miles)
        XCTAssertEqual(c.distanceText, "1.5")
        XCTAssertEqual(c.steps, 4000)
        XCTAssertEqual(c.minutes, 30)
        XCTAssertNil(c.paceSecPerUnit)
        XCTAssertEqual(WalkPrivacy.coarseStats(record(700), unit: .miles).distanceText, "Under 0.5")
    }

    func testTooLittleLeftHidesTheMap() {
        // 1.2 km: 500 m off each end leaves about 200 m.
        XCTAssertTrue(WalkPrivacy.trim(path([(0, 0), (0, 1200)]), MapPrivacySettings(), noExtra).tooShort)
        // Long enough, but only a few points left (a sparse track).
        let sparse = WalkPrivacy.trim(path([(0, 0), (0, 3000)], step: 250), MapPrivacySettings(), noExtra)
        XCTAssertGreaterThanOrEqual(sparse.visibleM, 300)
        XCTAssertLessThan(sparse.visiblePoints, 10)
        XCTAssertTrue(sparse.tooShort)
        // A walk that stays inside the home zone shows nothing at all.
        let zone = PrivateZone(id: "h", kind: .home, lat: baseLat, lon: baseLon, radiusM: 1600)
        let inside = WalkPrivacy.trim(path([(0, 0), (0, 1200), (600, 1200), (0, 0)]), MapPrivacySettings(zones: [zone]), noExtra)
        XCTAssertTrue(inside.pieces.isEmpty)
        XCTAssertTrue(inside.tooShort)
        XCTAssertFalse(inside.visible.contains(true))
        // And a long walk is fine.
        XCTAssertFalse(WalkPrivacy.trim(path([(0, 0), (0, 3000)]), MapPrivacySettings(), noExtra).tooShort)
        // Nothing to trim.
        XCTAssertTrue(WalkPrivacy.trim([], MapPrivacySettings(), noExtra).tooShort)
    }

    func testSegmentsAreNeverJoinedAcrossAGap() {
        let a = path([(0, 0), (0, 2000)])
        let b = path([(500, 2000), (500, 4000)]).map { $0.with(seg: 1) }
        let t = WalkPrivacy.trim(a + b, MapPrivacySettings(), noExtra)
        XCTAssertEqual(t.pieces.count, 2)
        XCTAssertLessThan(t.visibleM, WalkPrivacy.fullLength(a + b))
    }

    // MARK: Attacks

    /// A walk on a 100 m street grid that leaves home, wanders 2–4 km and comes back.
    private func gridWalk(_ rng: inout SplitMix64, _ hx: Double, _ hy: Double) -> [RoutePoint] {
        var corners: [(Double, Double)] = [(hx, hy)]
        var x = hx, y = hy
        let dirs: [(Double, Double)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        var d = dirs[rng.int(4)]
        var walked = 0.0
        let target = 2000.0 + Double(rng.int(2000))
        var first = true
        while walked < target {
            let len = first ? 100.0 * Double(9 + rng.int(8)) : 100.0 * Double(2 + rng.int(6))
            first = false
            x += d.0 * len; y += d.1 * len; walked += len
            corners.append((x, y))
            // Turn left or right.
            d = d.0 != 0 ? dirs[2 + rng.int(2)] : dirs[rng.int(2)]
        }
        // Home again: across, then along.
        if x != hx { corners.append((hx, y)) }
        if y != hy { corners.append((hx, hy)) }
        return path(corners)
    }

    /// Least-squares circle through the points (Kåsa), as in Hassan et al.'s intersection attack. Returns the center.
    private func circleFit(_ pts: [(x: Double, y: Double)]) -> (x: Double, y: Double) {
        // Solve for D, E, F in x² + y² + Dx + Ey + F = 0.
        var m = [[Double]](repeating: [0, 0, 0], count: 3)
        var v = [0.0, 0.0, 0.0]
        for p in pts {
            let row = [p.x, p.y, 1.0], rhs = -(p.x * p.x + p.y * p.y)
            for i in 0..<3 { for j in 0..<3 { m[i][j] += row[i] * row[j] }; v[i] += row[i] * rhs }
        }
        for c in 0..<3 {
            let p = (c..<3).max { abs(m[$0][c]) < abs(m[$1][c]) }!
            m.swapAt(c, p); v.swapAt(c, p)
            for r in 0..<3 where r != c {
                let f = m[r][c] / m[c][c]
                for k in c..<3 { m[r][k] -= f * m[c][k] }
                v[r] -= f * v[c]
            }
        }
        return (-v[0] / m[0][0] / 2, -v[1] / m[1][1] / 2)
    }

    func testIntersectionAttackFailsWithTheZoneOn() {
        for trial in 0..<25 {
            var rng = SplitMix64(UInt64(1000 + trial))
            let hx = Double(rng.int(400)) - 200, hy = Double(rng.int(400)) - 200
            let home = at(hx, hy)
            let zone = WalkPrivacy.newZone(id: "h", kind: .home, pickedLat: home.lat, pickedLon: home.lon, radiusM: WalkPrivacy.defaultZoneM, rng: &rng)
            let settings = MapPrivacySettings(zones: [zone])
            var walks: [[RoutePoint]] = []
            for _ in 0..<10 { walks.append(gridWalk(&rng, hx, hy)) }
            var ends: [(x: Double, y: Double)] = []
            var naive: [(x: Double, y: Double)] = []
            for w in walks {
                let secret = WalkPrivacy.drawSecret(&rng)
                let t = WalkPrivacy.trim(w, settings, secret)
                if t.pieces.isEmpty { continue }
                ends.append(xy(t.points.first!)); ends.append(xy(t.points.last!))
                // Nothing shown is near home.
                XCTAssertFalse(t.points.contains { GeoMath.haversineM($0.lat, $0.lon, home.lat, home.lon) < 400 }, "trial \(trial)")
                // Shared distance never includes the hidden part.
                let s = WalkPrivacy.sharedStats(record(Int(WalkPrivacy.fullLength(w))), t, unit: .miles, hidePace: true)
                XCTAssertLessThanOrEqual(Double(s.distanceTenths) / 10 * 1609.344, t.fullM - t.hiddenStartM - t.hiddenEndM + 1e-6)
                XCTAssertLessThanOrEqual(Double(s.distanceTenths) / 10 * 1609.344, t.visibleM + 1e-6)
                // The naive version (circle centered on home, cut exactly at its edge), for comparison.
                let far = { (p: RoutePoint) in GeoMath.haversineM(p.lat, p.lon, home.lat, home.lon) > 800 }
                if let i0 = w.firstIndex(where: far), let i1 = w.lastIndex(where: far) { naive.append(xy(w[i0])); naive.append(xy(w[i1])) }
            }
            XCTAssertGreaterThanOrEqual(ends.count, 10, "trial \(trial): some walks show a map")
            let n = circleFit(naive)
            XCTAssertLessThan(hypot(n.x - hx, n.y - hy), 60, "trial \(trial): the attack does find home without the defenses")
            let c = circleFit(ends)
            let miss = hypot(c.x - hx, c.y - hy)
            XCTAssertGreaterThan(miss, 200, "trial \(trial): circle fit lands \(miss) m from home")
        }
    }
}
