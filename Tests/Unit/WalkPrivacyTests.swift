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
        // The person's secret length is 700 m; this walk moves the start by -50 m and the end by +50 m.
        let secret = WalkShareSecret(startExtraM: 150, endExtraM: 250)
        let settings = MapPrivacySettings(trimM: 400, secretTrimM: 700)
        let t = WalkPrivacy.trim(route, settings, secret)
        XCTAssertTrue(t.hiddenStartM >= 650 && t.hiddenStartM < 670, "\(t.hiddenStartM)")
        XCTAssertTrue(t.hiddenEndM >= 750 && t.hiddenEndM < 770, "\(t.hiddenEndM)")
        let first = xy(t.points.first!), last = xy(t.points.last!)
        XCTAssertGreaterThanOrEqual(first.y, 649)
        XCTAssertGreaterThanOrEqual(3000 - last.y, 749)
        // Measured along the route, not as a radius: a zigzag start hides 650 m of walking, though it ends close by.
        let zig = path([(0, 0), (0, 200), (100, 200), (100, 0), (200, 0), (200, 3000)])
        let tz = WalkPrivacy.trim(zig, settings, secret)
        XCTAssertGreaterThanOrEqual(tz.hiddenStartM, 649)
        let fz = xy(tz.points.first!)
        XCTAssertLessThan(hypot(fz.x, fz.y), 650, "straight-line distance is less than the trim here")
    }

    func testSecretLengthIsDrawnOnceInRangeAndKept() throws {
        var rng = SplitMix64(11)
        let draws = (0..<3000).map { _ in WalkPrivacy.drawSecretTrim(&rng) }
        XCTAssertTrue(draws.allSatisfy { (400...1000).contains($0) })
        XCTAssertLessThan(draws.min()!, 420)
        XCTAssertGreaterThan(draws.max()!, 980)
        XCTAssertGreaterThan(Set(draws).count, 400, "uniform over the whole range")
        // Kept in the zone file (so the encrypted backup carries it), and read back the same.
        var st = MapPrivacyState()
        st.settings.secretTrimM = 777
        st.settings.homeAsked = true
        let back = WalkPrivacy.parse(WalkPrivacy.serialize(st))
        XCTAssertEqual(back.settings.secretTrimM, 777)
        XCTAssertTrue(back.settings.homeAsked)
        XCTAssertEqual(back, st)
        // A file from before has none (it is drawn then); a bad value is kept in range.
        XCTAssertNil(WalkPrivacy.parse("{\"trim\":400}").settings.secretTrimM)
        XCTAssertEqual(WalkPrivacy.parse("{\"st\":5}").settings.secretTrimM, 400)
        XCTAssertEqual(WalkPrivacy.parse("{\"st\":99999}").settings.secretTrimM, 1000)
        XCTAssertEqual(WalkPrivacy.secretTrim(MapPrivacySettings()), WalkPrivacy.defaultTrimM)
        let out = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(WalkPrivacy.serialize(st).utf8)) as? [String: Any])
        XCTAssertEqual(out["st"] as? Int, 777)
    }

    func testEachWalkMovesEachEndByAtMost100mAroundTheBase() {
        let settings = MapPrivacySettings(secretTrimM: 640)
        var rng = SplitMix64(5)
        var starts = Set<Int>()
        for _ in 0..<500 {
            let c = WalkPrivacy.endCuts(settings, WalkPrivacy.drawSecret(&rng))
            XCTAssertTrue((540...740).contains(Int(c.start)) && (540...740).contains(Int(c.end)))
            starts.insert(Int(c.start))
        }
        XCTAssertGreaterThan(starts.count, 100, "each walk gets its own")
        XCTAssertEqual(WalkPrivacy.leastHiddenM(settings), 540)
        XCTAssertEqual(WalkPrivacy.leastHiddenM(MapPrivacySettings(secretTrimM: 400)), 300)
    }

    func testYourOwnChoiceNeverGoesUnderYourSecretLength() {
        let s = MapPrivacySettings(trimM: 200, secretTrimM: 800)
        let mid = WalkShareSecret(startExtraM: WalkPrivacy.extraMidM, endExtraM: WalkPrivacy.extraMidM)
        XCTAssertEqual(WalkPrivacy.baseTrims(s, mid).start, 800)
        var w = mid; w.startTrimM = 300; w.endTrimM = 1200
        XCTAssertEqual(WalkPrivacy.baseTrims(s, w).start, 800)
        XCTAssertEqual(WalkPrivacy.baseTrims(s, w).end, 1200)
        XCTAssertEqual(WalkPrivacy.baseTrims(MapPrivacySettings(trimM: 1400, secretTrimM: 500), mid).start, 1400)
        XCTAssertEqual(WalkPrivacy.minChoiceM(s), 800)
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
        XCTAssertGreaterThanOrEqual(o.hiddenStartM, 1100)
        XCTAssertGreaterThanOrEqual(o.hiddenEndM, Double(WalkPrivacy.leastHiddenM(MapPrivacySettings())), "never under the minimum")
        XCTAssertLessThan(d.hiddenStartM, 520)
        // A walk's own shorter end never goes under the person's secret length.
        let withSecret = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400, secretTrimM: 900), custom)
        XCTAssertGreaterThanOrEqual(withSecret.hiddenEndM, 800)
    }

    func testSharedNumbersComeFromTheVisiblePartOnly() throws {
        let route = path([(0, 0), (0, 3000)])
        let t = WalkPrivacy.trim(route, MapPrivacySettings(trimM: 400, secretTrimM: 700), WalkShareSecret(startExtraM: 100, endExtraM: 100))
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
        // 800 m: 300 m off each end (the smallest this walk can hide) leaves about 200 m.
        XCTAssertTrue(WalkPrivacy.trim(path([(0, 0), (0, 800)]), MapPrivacySettings(), noExtra).tooShort)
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

    // MARK: Home-safe sharing (owner decision D1)

    func testHomeSuggestionIsWhereMostWalksStart() throws {
        let home = at(120, -80), shop = at(2500, 2500)
        let starts = [at(100, -70), at(140, -95), at(118, -60), shop, at(2510, 2490)].map { (lat: $0.lat, lon: $0.lon) }
        let s = try XCTUnwrap(WalkPrivacy.homeSuggestion(starts: starts))
        XCTAssertEqual(s.count, 3)
        XCTAssertLessThan(GeoMath.haversineM(s.lat, s.lon, home.lat, home.lon), 40)
        // One walk alone is a fallback place, not a suggestion; none at all gives nothing.
        XCTAssertEqual(WalkPrivacy.homeSuggestion(starts: [(lat: home.lat, lon: home.lon)])?.count, 1)
        XCTAssertNil(WalkPrivacy.homeSuggestion(starts: []))
        // Starts already inside a zone are already hidden: the next place is suggested instead.
        let zone = PrivateZone(id: "h", kind: .home, lat: home.lat, lon: home.lon, radiusM: 400)
        let next = try XCTUnwrap(WalkPrivacy.homeSuggestion(starts: starts, zones: [zone]))
        XCTAssertEqual(next.count, 2)
        XCTAssertLessThan(GeoMath.haversineM(next.lat, next.lon, shop.lat, shop.lon), 40)
        // Bad points are ignored.
        XCTAssertNil(WalkPrivacy.homeSuggestion(starts: [(lat: .nan, lon: 0), (lat: 95, lon: 0)]))
    }

    func testMapSharesNeedAZoneOrAnExplicitShareAnyway() {
        let church = PrivateZone(id: "c", kind: .church, lat: baseLat, lon: baseLon, radiusM: 300)
        let home = PrivateZone(id: "h", kind: .home, lat: baseLat, lon: baseLon, radiusM: 800)
        // The zone file can't be opened: no map share at all, never one without the zones.
        XCTAssertEqual(WalkPrivacy.mapShareGate(MapPrivacySettings(zones: [home]), readable: false), .zonesUnreadable)
        XCTAssertEqual(WalkPrivacy.mapShareGate(MapPrivacySettings(), readable: true), .needsZoneOrShareAnyway)
        XCTAssertEqual(WalkPrivacy.mapShareGate(MapPrivacySettings(zones: [church]), readable: true), .offerHomeZone)
        XCTAssertEqual(WalkPrivacy.mapShareGate(MapPrivacySettings(zones: [church], homeAsked: true), readable: true), .ok)
        XCTAssertEqual(WalkPrivacy.mapShareGate(MapPrivacySettings(zones: [home]), readable: true), .ok)
    }

    func testShareAnywayWithNoZoneStillHidesBothEnds() {
        var rng = SplitMix64(77)
        for trial in 0..<200 {
            let settings = MapPrivacySettings(secretTrimM: WalkPrivacy.drawSecretTrim(&rng))
            let t = WalkPrivacy.trim(gridWalk(&rng, 0, 0), settings, WalkPrivacy.drawSecret(&rng))
            if t.pieces.isEmpty { continue }
            XCTAssertGreaterThanOrEqual(t.hiddenStartM, Double(WalkPrivacy.leastHiddenM(settings)), "trial \(trial)")
            XCTAssertGreaterThanOrEqual(t.hiddenEndM, Double(WalkPrivacy.leastHiddenM(settings)), "trial \(trial)")
            XCTAssertGreaterThanOrEqual(t.hiddenStartM, 300)
        }
    }

    private func median(_ a: [Double]) -> Double { let s = a.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    /// The CI attack test (FIXPLAN S1): ten walk pictures shared from one home with the default settings, which now
    /// means the Home zone the app offers on the first map share, placed where the walks start (homeSuggestion), with
    /// its center moved at random, plus the person's secret length and each walk's ±100 m. Even with the visible
    /// ends' exact positions, neither a circle fit (Hassan et al.) nor the middle of the ends finds home within 250 m.
    func testTenDefaultSharesFromOneHomeDontGiveItAway() {
        var circleMiss: [Double] = [], centroidMiss: [Double] = [], closest: [Double] = []
        for trial in 0..<120 {
            var rng = SplitMix64(UInt64(9000 + trial))
            let hx = Double(rng.int(400)) - 200, hy = Double(rng.int(400)) - 200
            let home = at(hx, hy)
            let walks = (0..<10).map { _ in gridWalk(&rng, hx, hy) }
            // The default flow, as the app runs it: the suggestion from where the walks start, then a Home zone there.
            let starts = walks.compactMap { $0.first }.map { (lat: $0.lat, lon: $0.lon) }
            guard let tip = WalkPrivacy.homeSuggestion(starts: starts), tip.count >= WalkPrivacy.clusterMinWalks else {
                XCTFail("trial \(trial): walks from one door must suggest a Home zone"); continue
            }
            let zone = WalkPrivacy.newZone(id: "home", kind: .home, pickedLat: tip.lat, pickedLon: tip.lon, radiusM: WalkPrivacy.defaultHomeZoneM, rng: &rng)
            let settings = MapPrivacySettings(secretTrimM: WalkPrivacy.drawSecretTrim(&rng), zones: [zone])
            XCTAssertEqual(WalkPrivacy.mapShareGate(settings, readable: true), .ok)
            var ends: [(x: Double, y: Double)] = []
            for w in walks {
                let t = WalkPrivacy.trim(w, settings, WalkPrivacy.drawSecret(&rng))
                if t.tooShort { continue }
                ends.append(xy(t.points.first!)); ends.append(xy(t.points.last!))
                let near = t.points.map { GeoMath.haversineM($0.lat, $0.lon, home.lat, home.lon) }.min() ?? .infinity
                closest.append(near)
                XCTAssertGreaterThan(near, 400, "trial \(trial): nothing shown near home")
            }
            if ends.count < 6 { continue }
            let c = circleFit(ends)
            circleMiss.append(hypot(c.x - hx, c.y - hy))
            let mx = ends.map(\.x).reduce(0, +) / Double(ends.count), my = ends.map(\.y).reduce(0, +) / Double(ends.count)
            centroidMiss.append(hypot(mx - hx, my - hy))
        }
        XCTAssertGreaterThanOrEqual(circleMiss.count, 100, "most trials show maps")
        XCTAssertGreaterThanOrEqual(median(circleMiss), 250, "circle fit median miss \(Int(median(circleMiss))) m")
        XCTAssertGreaterThanOrEqual(median(centroidMiss), 250, "centroid median miss \(Int(median(centroidMiss))) m")
        print("WalkPrivacy attack (10 default shares, \(circleMiss.count) homes): circle fit median \(Int(median(circleMiss))) m, "
              + "centroid median \(Int(median(centroidMiss))) m, closest shown point median \(Int(median(closest))) m")
    }

    func testRouteEndsFadeInsteadOfEndingInADot() {
        let line = (0...20).map { CGPoint(x: Double($0) * 50, y: 0) }    // 1,000 points long
        let split = RouteFade.split(line, fadeShare: 0.08, maxFade: 90, steps: 8)
        // The solid middle starts and stops 80 points in (8%), not at the hidden gap.
        XCTAssertEqual(Double(split.middle.first!.x), 80, accuracy: 0.01)
        XCTAssertEqual(Double(split.middle.last!.x), 920, accuracy: 0.01)
        XCTAssertEqual(split.ends.count, 16)
        // Clearest right at each end, more solid toward the middle; never fully solid in the fade.
        let startFades = split.ends.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
        XCTAssertEqual(Double(startFades.first!.0.first!.x), 0, accuracy: 0.01)
        XCTAssertTrue(zip(startFades, startFades.dropFirst()).allSatisfy { $0.1 < $1.1 })
        XCTAssertTrue(split.ends.allSatisfy { $0.1 > 0 && $0.1 < 1 })
        // Long pieces fade over at most 90 points; tiny ones keep a solid middle; nothing to draw stays nothing.
        let long = RouteFade.split([CGPoint(x: 0, y: 0), CGPoint(x: 5000, y: 0)], fadeShare: 0.08, maxFade: 90, steps: 8)
        XCTAssertEqual(Double(long.middle.first!.x), 90, accuracy: 0.01)
        let short = RouteFade.split([CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 0)], fadeShare: 0.5, maxFade: 90, steps: 4)
        XCTAssertLessThan(Double(short.middle.first!.x), Double(short.middle.last!.x))
        XCTAssertTrue(RouteFade.split([], fadeShare: 0.08, maxFade: 90, steps: 8).ends.isEmpty)
    }
}
