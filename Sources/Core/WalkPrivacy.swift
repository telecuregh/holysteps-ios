import Foundation
import Security

// ═════════════════════════════════════════════════════════════════════════════
// Map privacy for shared walks (Android's data/WalkPrivacy.kt and MapPrivacyStore.kt, same algorithm, numbers and
// stored keys). Pure Swift, unit tested; the share picture and the owner's gray "hidden" parts both come from
// WalkPrivacy.trim, so every renderer hides exactly the same thing.
//
// The recipe (see the Strava benchmark): hide a stretch measured ALONG THE ROUTE at the start and end of every walk
// (the person's base, 400 m by default, plus a random 100–300 m drawn once per walk and stored); hide every point in any
// private zone, where a zone is a circle whose center was moved by a random offset ONCE, when it was made; past a zone's
// edge, hide that walk's random extra too, so the visible ends don't sit on the circle (Hassan et al., USENIX 2018);
// cut only at points the route really has; and work every shared number out from the visible part alone, so the hidden
// distance never leaks (Dhondt et al., CCS 2022). Trimming is done when the picture is drawn, so changes to the settings
// or zones apply to old walks too. Nothing is re-randomized per share: the same walk always shares the same way.
// ═════════════════════════════════════════════════════════════════════════════

/// Miles or kilometers (Profile › Distance Units; Android's DistanceUnit).
enum DistanceUnit: Equatable {
    case miles, kilometers
    static var current: DistanceUnit { usesKm ? .kilometers : .miles }
    func fromKm(_ km: Double) -> Double { self == .miles ? km / 1.609344 : km }
    /// Meters in one of this unit (a mile or a kilometer).
    var meters: Double { self == .miles ? 1609.344 : 1000 }
    var short: String { self == .miles ? "mi" : "km" }
}

enum GeoMath {
    static let metersPerDegree = 111_320.0

    static func haversineM(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_008.8
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}

/// Random numbers for the privacy secrets: the system's secure generator (SecRandomCopyBytes, falling back to
/// SystemRandomNumberGenerator, which is also cryptographically secure on Apple platforms).
struct SecureRNG: RandomNumberGenerator {
    mutating func next() -> UInt64 {
        var v: UInt64 = 0
        let ok = withUnsafeMutableBytes(of: &v) { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return SecRandomCopyBytes(kSecRandomDefault, buf.count, base) == errSecSuccess
        }
        if ok { return v }
        var sys = SystemRandomNumberGenerator()
        return sys.next()
    }
}

enum ZoneKind: String, CaseIterable, Identifiable {
    case home = "HOME", work = "WORK", church = "CHURCH", school = "SCHOOL", family = "FAMILY", other = "OTHER"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .home: return "Home"
        case .work: return "Work"
        case .church: return "Church"
        case .school: return "School"
        case .family: return "Family"
        case .other: return "Other"
        }
    }
    var symbol: String {
        switch self {
        case .home: return "house"
        case .work: return "briefcase"
        case .church: return "building.columns"
        case .school: return "graduationcap"
        case .family: return "person.3"
        case .other: return "mappin"
        }
    }
}

/// Who the person usually shares walk pictures with. The app never posts anything itself; this sets the reminders.
enum ShareAudience: String, CaseIterable, Identifiable {
    case onlyMe = "ONLY_ME", people = "PEOPLE", everyone = "PUBLIC"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .onlyMe: return "Only me"
        case .people: return "People I choose"
        case .everyone: return "Anyone"
        }
    }
    var detail: String {
        switch self {
        case .onlyMe: return "Pictures stay with you. The app asks before you send one anywhere."
        case .people: return "Family, friends or your church group, in a message you send."
        case .everyone: return "A public post. Route only, with no street map, is the safest look."
        }
    }
}

/// A private zone: everything within radiusM of (lat, lon) is hidden. (lat, lon) is NOT the place the person picked:
/// it was moved a random 30–55% of the radius in a random direction when the zone was made, and only the moved center
/// is kept, so the zone file doesn't hold the exact address and the circle isn't centered on it.
struct PrivateZone: Equatable, Identifiable {
    let id: String
    let kind: ZoneKind
    let lat: Double
    let lon: Double
    let radiusM: Int
}

/// What is drawn once for each walk and kept with it, plus that walk's own start/end setting (nil: use the default).
struct WalkShareSecret: Equatable {
    var startExtraM: Int
    var endExtraM: Int
    var startTrimM: Int? = nil
    var endTrimM: Int? = nil
}

struct MapPrivacySettings: Equatable {
    var trimM: Int = WalkPrivacy.defaultTrimM
    var zones: [PrivateZone] = []
    var audience: ShareAudience = .people
    var hidePace = true
    var hideStartTime = true
    var hideMap = false
    /// The short explainer was shown and acknowledged (first share).
    var explained = false
}

/// The whole file: settings plus each walk's secret, by walk id. [walkOrder] is the order the secrets were added in
/// this session (oldest first), used only to decide which to drop past the cap; it isn't part of equality.
struct MapPrivacyState: Equatable {
    var settings = MapPrivacySettings()
    var walks: [String: WalkShareSecret] = [:]
    var walkOrder: [String] = []

    static func == (a: MapPrivacyState, b: MapPrivacyState) -> Bool { a.settings == b.settings && a.walks == b.walks }
}

/// The route as others see it. [visible] has one entry per input point.
struct TrimmedWalk {
    let visible: [Bool]
    /// Runs of visible points that are joined by a line (each run is its own seg, so nothing is drawn across a gap).
    let pieces: [[RoutePoint]]
    /// Meters of line others see, and of the whole recorded line (gaps between segments don't count in either).
    let visibleM: Double
    let fullM: Double
    /// How far along the route the visible part starts, and how far before the end it stops (0 when nothing shows).
    let hiddenStartM: Double
    let hiddenEndM: Double

    var visiblePoints: Int { pieces.reduce(0) { $0 + $1.count } }
    /// Too little is left to show a map safely (a short stub right outside a zone points straight at it).
    var tooShort: Bool { visibleM < WalkPrivacy.minVisibleM || visiblePoints < WalkPrivacy.minVisiblePoints }
    /// The visible points, flattened (for bounds and drawing).
    var points: [RoutePoint] { pieces.flatMap { $0 } }
}

/// The numbers printed on a share. [distanceTenths] is tenths of the person's unit, rounded DOWN, so the hidden part is
/// never in it; [coarse] numbers are the whole walk rounded down to half a unit, 500 steps and 5 minutes (used only
/// when no map is shown at all). [paceSecPerUnit] is nil when pace is hidden or unknown.
struct SharedWalkStats: Equatable {
    let distanceTenths: Int
    let minutes: Int
    let steps: Int
    let paceSecPerUnit: Int?
    let coarse: Bool
    let unit: DistanceUnit

    var distanceText: String { coarse && distanceTenths < 5 ? "Under 0.5" : "\(distanceTenths / 10).\(distanceTenths % 10)" }
    var paceText: String? { paceSecPerUnit.map { String(format: "%d:%02d", $0 / 60, $0 % 60) } }
}

enum WalkPrivacy {
    static let defaultTrimM = 400
    static let minTrimM = 200
    static let maxTrimM = 1600
    static let extraMinM = 100
    static let extraMaxM = 300
    static let defaultZoneM = 800
    static let minZoneM = 200
    static let maxZoneM = 1600
    static let offsetMinFrac = 0.30
    static let offsetMaxFrac = 0.55
    static let minVisibleM = 300.0
    static let minVisiblePoints = 10
    static let maxZones = 12
    static let maxSecrets = 600

    private static func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }

    // MARK: Randomness: drawn once, then stored

    /// A whole number in 0..<upper from [rng] (the bias of the modulo is under 1e-16 for these ranges).
    static func randInt<R: RandomNumberGenerator>(_ upper: Int, _ rng: inout R) -> Int {
        guard upper > 1 else { return 0 }
        return Int(rng.next() % UInt64(upper))
    }

    /// A number in [0, 1) from [rng], with 53 random bits.
    static func randUnit<R: RandomNumberGenerator>(_ rng: inout R) -> Double {
        Double(rng.next() >> 11) * (1.0 / 9_007_199_254_740_992.0)
    }

    /// A new walk's random extras (start and end drawn separately).
    static func drawSecret<R: RandomNumberGenerator>(_ rng: inout R) -> WalkShareSecret {
        let s = extraMinM + randInt(extraMaxM - extraMinM + 1, &rng)
        let e = extraMinM + randInt(extraMaxM - extraMinM + 1, &rng)
        return WalkShareSecret(startExtraM: s, endExtraM: e)
    }

    /// A zone around the picked place, its center moved once at random. The picked place itself is not kept.
    static func newZone<R: RandomNumberGenerator>(id: String, kind: ZoneKind, pickedLat: Double, pickedLon: Double, radiusM: Int,
                                                  rng: inout R) -> PrivateZone {
        let r = clamp(radiusM, minZoneM, maxZoneM)
        let dist = Double(r) * (offsetMinFrac + randUnit(&rng) * (offsetMaxFrac - offsetMinFrac))
        let bearing = randUnit(&rng) * 2 * .pi
        let moved = moveM(pickedLat, pickedLon, northM: dist * cos(bearing), eastM: dist * sin(bearing))
        return PrivateZone(id: id, kind: kind, lat: moved.lat, lon: moved.lon, radiusM: r)
    }

    /// The point [northM] north and [eastM] east of (lat, lon) (flat-earth; fine within a few km).
    static func moveM(_ lat: Double, _ lon: Double, northM: Double, eastM: Double) -> (lat: Double, lon: Double) {
        let dLat = northM / GeoMath.metersPerDegree
        let dLon = eastM / (GeoMath.metersPerDegree * max(cos(lat * .pi / 180), 0.01))
        return (min(max(lat + dLat, -89.9), 89.9), normLon(lon + dLon))
    }

    private static func normLon(_ l: Double) -> Double { l > 180 ? l - 360 : (l < -180 ? l + 360 : l) }

    // MARK: Trimming

    /// The start and end trims for this walk (its own setting if it has one, else the default), before the random extra.
    static func baseTrims(_ settings: MapPrivacySettings, _ secret: WalkShareSecret) -> (start: Int, end: Int) {
        (clamp(secret.startTrimM ?? settings.trimM, minTrimM, maxTrimM), clamp(secret.endTrimM ?? settings.trimM, minTrimM, maxTrimM))
    }

    static func trim(_ route: [RoutePoint], _ settings: MapPrivacySettings, _ secret: WalkShareSecret) -> TrimmedWalk {
        let n = route.count
        let none = TrimmedWalk(visible: Array(repeating: false, count: n), pieces: [], visibleM: 0, fullM: fullLength(route),
                               hiddenStartM: 0, hiddenEndM: 0)
        if n < 2 { return none }
        var cum = [Double](repeating: 0, count: n)
        for i in 1..<n { cum[i] = cum[i - 1] + GeoMath.haversineM(route[i - 1].lat, route[i - 1].lon, route[i].lat, route[i].lon) }
        let total = cum[n - 1]
        let hit = zoneHits(route, settings.zones)
        let base = baseTrims(settings, secret)
        let sx = Double(clamp(secret.startExtraM, extraMinM, extraMaxM))
        let ex = Double(clamp(secret.endExtraM, extraMinM, extraMaxM))

        // Start: the first point at least (base + extra) along the route; if that is in a zone, the first point the
        // extra past where the route leaves it, and so on. Cuts land on points the route has (never mid-line).
        var cutS = Double(base.start) + sx
        var s = 0
        while true {
            guard let first = (0..<n).first(where: { cum[$0] >= cutS }) else { return none }
            s = first
            if !hit[s] { break }
            guard let out = ((s + 1)..<n).first(where: { !hit[$0] }) else { return none }
            cutS = cum[out] + sx
        }
        var cutE = Double(base.end) + ex
        var e = 0
        while true {
            guard let last = (0..<n).reversed().first(where: { total - cum[$0] >= cutE }) else { return none }
            e = last
            if !hit[e] { break }
            guard let out = (0..<e).reversed().first(where: { !hit[$0] }) else { return none }
            cutE = total - cum[out] + ex
        }
        if s >= e { return none }

        var vis = (0..<n).map { $0 >= s && $0 <= e && !hit[$0] }
        // A zone passed in the middle: hide its points, and the extra on each side so the gap doesn't trace the circle.
        var i = s
        while i <= e {
            if !hit[i] { i += 1; continue }
            var j = i
            while j + 1 <= e && hit[j + 1] { j += 1 }
            let from = cum[i] - sx, to = cum[j] + ex
            for k in s...e where cum[k] > from && cum[k] < to { vis[k] = false }
            i = j + 1
        }
        // Pieces: visible points joined by visible lines in the same segment. A lone point is dropped.
        var pieces: [[RoutePoint]] = []
        var cur: [RoutePoint] = []
        var piece = 0
        var visibleM = 0.0
        func flush() {
            if cur.count >= 2 { pieces.append(cur.map { $0.with(seg: piece) }); piece += 1 }
            cur = []
        }
        for k in 0..<n {
            if !vis[k] { flush(); continue }
            if !cur.isEmpty && route[k - 1].seg != route[k].seg { flush() }
            if !cur.isEmpty { visibleM += cum[k] - cum[k - 1] }
            cur.append(route[k])
        }
        flush()
        // Points left out of every piece (lone points) are hidden too, so the owner's gray matches what others see.
        var keep = [Bool](repeating: false, count: n)
        var p = 0
        while p < n {
            if !vis[p] { p += 1; continue }
            var j = p
            while j + 1 < n && vis[j + 1] && route[j + 1].seg == route[j].seg { j += 1 }
            if j > p { for q in p...j { keep[q] = true } }
            p = j + 1
        }
        if pieces.isEmpty { return none }
        return TrimmedWalk(visible: keep, pieces: pieces, visibleM: visibleM, fullM: fullLength(route),
                           hiddenStartM: cum[s], hiddenEndM: total - cum[e])
    }

    /// Line length with no jump across a segment gap.
    static func fullLength(_ route: [RoutePoint]) -> Double {
        guard route.count >= 2 else { return 0 }
        var d = 0.0
        for i in 1..<route.count where route[i].seg == route[i - 1].seg {
            d += GeoMath.haversineM(route[i - 1].lat, route[i - 1].lon, route[i].lat, route[i].lon)
        }
        return d
    }

    /// Points inside a zone, or at either end of a line that passes through one (a long straight line can skip a zone's points).
    static func zoneHits(_ route: [RoutePoint], _ zones: [PrivateZone]) -> [Bool] {
        var hit = [Bool](repeating: false, count: route.count)
        if zones.isEmpty || route.isEmpty { return hit }
        for (k, p) in route.enumerated() where zones.contains(where: { GeoMath.haversineM(p.lat, p.lon, $0.lat, $0.lon) <= Double($0.radiusM) }) {
            hit[k] = true
        }
        if route.count >= 2 {
            for k in 1..<route.count {
                if hit[k] && hit[k - 1] { continue }
                let a = route[k - 1], b = route[k]
                if zones.contains(where: { lineDistanceM(a, b, $0.lat, $0.lon) <= Double($0.radiusM) }) { hit[k] = true; hit[k - 1] = true }
            }
        }
        return hit
    }

    /// Shortest distance from (lat, lon) to the line a–b, in meters, in a flat projection around the point.
    static func lineDistanceM(_ a: RoutePoint, _ b: RoutePoint, _ lat: Double, _ lon: Double) -> Double {
        let c = cos(lat * .pi / 180)
        let m = GeoMath.metersPerDegree
        let ax = (a.lon - lon) * m * c, ay = (a.lat - lat) * m
        let bx = (b.lon - lon) * m * c, by = (b.lat - lat) * m
        let dx = bx - ax, dy = by - ay
        let len2 = dx * dx + dy * dy
        let t = len2 <= 0 ? 0 : min(max(-(ax * dx + ay * dy) / len2, 0), 1)
        let px = ax + t * dx, py = ay + t * dy
        return (px * px + py * py).squareRoot()
    }

    // MARK: Shared numbers

    /// Numbers for a share that shows the trimmed route: distance of the visible line (rounded down to 0.1), and time
    /// and steps worked out as the visible share of the walk (steps are a distance proxy, so a full count beside a
    /// trimmed map would give the hidden distance away). Pace from the visible part, unless hidden.
    static func sharedStats(_ record: WalkRecord, _ t: TrimmedWalk, unit: DistanceUnit, hidePace: Bool) -> SharedWalkStats {
        let ratio = t.fullM > 0 ? min(max(t.visibleM / t.fullM, 0), 1) : 0
        let visKm = t.visibleM / 1000
        let tenths = max(0, Int(floor(unit.fromKm(visKm) * 10 + 1e-9)))
        let sec = Double(record.activeSec) * ratio
        let minutes = Int(floor(sec / 60))
        let steps = max(0, Int(floor(Double(record.steps) * ratio / 10)) * 10)
        let units = unit.fromKm(visKm)
        var pace: Int? = nil
        if !hidePace && units >= 0.05 && sec >= 60 {
            let p = Int(sec / units)
            if (120...3600).contains(p) { pace = p }
        }
        return SharedWalkStats(distanceTenths: tenths, minutes: minutes, steps: steps, paceSecPerUnit: pace, coarse: false, unit: unit)
    }

    /// Numbers for a card with no map at all: the whole walk, rounded down coarsely (half a unit, 500 steps, 5 minutes), no pace.
    static func coarseStats(_ record: WalkRecord, unit: DistanceUnit) -> SharedWalkStats {
        let half = Int(floor(unit.fromKm(Double(record.distanceM) / 1000) * 2 + 1e-9))
        return SharedWalkStats(distanceTenths: max(0, half) * 5, minutes: (record.activeSec / 300) * 5, steps: (record.steps / 500) * 500,
                               paceSecPerUnit: nil, coarse: true, unit: unit)
    }

    // MARK: Storage format (the file itself is encrypted on the phone; the same keys Android writes)

    static func serialize(_ s: MapPrivacyState) -> String {
        let st = s.settings
        var o: [String: Any] = ["v": 1, "trim": st.trimM, "aud": st.audience.rawValue, "hp": st.hidePace, "ht": st.hideStartTime,
                                "hm": st.hideMap, "ex": st.explained]
        o["zones"] = st.zones.map { z -> [String: Any] in ["id": z.id, "k": z.kind.rawValue, "lat": z.lat, "lon": z.lon, "r": z.radiusM] }
        // The newest secrets past the cap: in the order they were added, then any others (sorted, so it's stable).
        var ids = s.walkOrder.filter { s.walks[$0] != nil }
        let listed = Set(ids)
        ids = s.walks.keys.filter { !listed.contains($0) }.sorted() + ids
        var w: [String: Any] = [:]
        for id in ids.suffix(maxSecrets) {
            guard let x = s.walks[id] else { continue }
            var e: [String: Any] = ["s": x.startExtraM, "e": x.endExtraM]
            if let os = x.startTrimM { e["os"] = os }
            if let oe = x.endTrimM { e["oe"] = oe }
            w[id] = e
        }
        o["walks"] = w
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), let text = String(data: d, encoding: .utf8) else { return "{}" }
        return text
    }

    /// A whole number from a JSON value (number or numeric text), as Android's optInt reads it.
    private static func int(_ v: Any?) -> Int? {
        if let n = v as? NSNumber {
            let d = n.doubleValue
            guard d.isFinite, abs(d) < 1e12 else { return nil }
            return Int(d)
        }
        if let s = v as? String, let d = Double(s.trimmingCharacters(in: .whitespaces)), d.isFinite, abs(d) < 1e12 { return Int(d) }
        return nil
    }

    private static func double(_ v: Any?) -> Double? {
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func bool(_ v: Any?, _ fallback: Bool) -> Bool {
        if let b = v as? Bool { return b }
        if let s = v as? String { if s.lowercased() == "true" { return true }; if s.lowercased() == "false" { return false } }
        return fallback
    }

    /// Walk ids this app makes (a UUID here; letters and digits on Android). Anything else is ignored.
    static func isSafeWalkId(_ id: String) -> Bool {
        (1...64).contains(id.count) && id.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "_" || $0 == "-") }
    }

    static func parse(_ raw: String?) -> MapPrivacyState {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let data = raw.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return MapPrivacyState() }
        var zones: [PrivateZone] = []
        for (i, item) in ((o["zones"] as? [Any]) ?? []).enumerated() {
            guard let z = item as? [String: Any], let lat = double(z["lat"]), let lon = double(z["lon"]),
                  lat.isFinite, lon.isFinite, (-90...90).contains(lat), (-180...180).contains(lon) else { continue }
            let id = ((z["id"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            zones.append(PrivateZone(id: id.isEmpty ? "z\(i)" : id, kind: ZoneKind(rawValue: (z["k"] as? String) ?? "") ?? .other,
                                     lat: lat, lon: lon, radiusM: clamp(int(z["r"]) ?? defaultZoneM, minZoneM, maxZoneM)))
            if zones.count >= maxZones { break }
        }
        let settings = MapPrivacySettings(
            trimM: clamp(int(o["trim"]) ?? defaultTrimM, minTrimM, maxTrimM), zones: zones,
            audience: ShareAudience(rawValue: (o["aud"] as? String) ?? "") ?? .people,
            hidePace: bool(o["hp"], true), hideStartTime: bool(o["ht"], true), hideMap: bool(o["hm"], false), explained: bool(o["ex"], false))
        var walks: [String: WalkShareSecret] = [:]
        if let w = o["walks"] as? [String: Any] {
            for (id, value) in w {
                guard isSafeWalkId(id), let x = value as? [String: Any] else { continue }
                walks[id] = WalkShareSecret(
                    startExtraM: clamp(int(x["s"]) ?? extraMaxM, extraMinM, extraMaxM),
                    endExtraM: clamp(int(x["e"]) ?? extraMaxM, extraMinM, extraMaxM),
                    startTrimM: int(x["os"]).map { clamp($0, minTrimM, maxTrimM) },
                    endTrimM: int(x["oe"]).map { clamp($0, minTrimM, maxTrimM) })
            }
        }
        return MapPrivacyState(settings: settings, walks: walks, walkOrder: walks.keys.sorted())
    }

    /// This walk's secret, drawing and adding one if it has none yet. Returns the (possibly new) state and the secret.
    static func secretFor<R: RandomNumberGenerator>(_ state: MapPrivacyState, walkId: String, rng: inout R) -> (state: MapPrivacyState, secret: WalkShareSecret) {
        if let s = state.walks[walkId] { return (state, s) }
        let s = drawSecret(&rng)
        var next = state
        next.walks[walkId] = s
        next.walkOrder.append(walkId)
        return (next, s)
    }
}

// MARK: - Where it's kept

/// Map privacy on this phone: one small file, encrypted with this phone's own key (SecureStore), outside walks.json so
/// "Delete all walks" doesn't take the private zones with it. It holds the settings, the zones (their moved centers
/// only) and each walk's random extras. Nothing here is sent anywhere; the encrypted backup carries its text
/// (Backup.swift "mapPrivacy", the same JSON Android keeps) so a restored phone shares walks the same way.
@MainActor
final class MapPrivacyStore: ObservableObject {
    static let shared = MapPrivacyStore()
    @Published private(set) var state = MapPrivacyState()
    private var rng = SecureRNG()
    /// False while the file is there but can't be opened (a launch before the phone's first unlock): nothing is
    /// written over it then, so the zones are never lost.
    private var readable = true

    private init() { reload() }

    nonisolated static let fileName = "map_privacy.hs"
    nonisolated private static let sealContext = "mapPrivacy"
    nonisolated static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("privacy", isDirectory: true).appendingPathComponent(fileName)
    }

    private enum Read { case absent, text(String), unreadable }

    nonisolated private static func read() -> Read {
        guard FileManager.default.fileExists(atPath: url.path) else { return .absent }
        guard let sealed = try? Data(contentsOf: url), let plain = SecureStore.openData(sealed, context: sealContext),
              let text = String(data: plain, encoding: .utf8) else { return .unreadable }
        return .text(text)
    }

    @discardableResult
    nonisolated private static func writeText(_ text: String) -> Bool {
        guard let sealed = SecureStore.sealData(Data(text.utf8), context: sealContext) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try sealed.write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch { return false }
    }

    func reload() {
        switch Self.read() {
        case .absent: state = MapPrivacyState(); readable = true
        case .text(let t): state = WalkPrivacy.parse(t); readable = true
        case .unreadable: readable = false
        }
    }

    private func ensureLoaded() { if !readable { reload() } }

    private func save(_ s: MapPrivacyState) {
        state = s
        if readable { Self.writeText(WalkPrivacy.serialize(s)) }
    }

    func update(_ change: (inout MapPrivacySettings) -> Void) {
        ensureLoaded()
        var s = state
        change(&s.settings)
        save(s)
    }

    /// This walk's stored secret; drawn (once, with the secure random source) and saved the first time it is needed.
    /// Call it from a task or an action, never while a view is being drawn.
    func secretFor(_ walkId: String) -> WalkShareSecret {
        ensureLoaded()
        let (next, secret) = WalkPrivacy.secretFor(state, walkId: walkId, rng: &rng)
        if next.walks.count != state.walks.count { save(next) }
        return secret
    }

    /// Saves this walk's own start/end trims (nil: back to the default). Its random extras never change.
    func setWalkTrims(_ walkId: String, start: Int?, end: Int?) {
        _ = secretFor(walkId)
        var s = state
        guard var cur = s.walks[walkId] else { return }
        cur.startTrimM = start; cur.endTrimM = end
        if s.walks[walkId] == cur { return }
        s.walks[walkId] = cur
        save(s)
    }

    /// Adds a zone around the picked place; its center is moved at random once, here, and the picked place isn't kept.
    @discardableResult
    func addZone(kind: ZoneKind, lat: Double, lon: Double, radiusM: Int) -> Bool {
        ensureLoaded()
        guard state.settings.zones.count < WalkPrivacy.maxZones, lat.isFinite, lon.isFinite else { return false }
        let id = "z" + String(Int64(Date().timeIntervalSince1970 * 1000), radix: 36) + String(WalkPrivacy.randInt(1000, &rng))
        let z = WalkPrivacy.newZone(id: id, kind: kind, pickedLat: lat, pickedLon: lon, radiusM: radiusM, rng: &rng)
        update { $0.zones.append(z) }
        return true
    }

    func removeZone(_ id: String) { update { $0.zones.removeAll { $0.id == id } } }

    /// "Erase all my data on this phone": the zones, settings and secrets go too.
    func erase() {
        state = MapPrivacyState(); readable = true
        try? FileManager.default.removeItem(at: Self.url)
    }

    // MARK: Backup

    /// The file's plain text for the encrypted backup, or nil when there is none (or it can't be opened right now).
    nonisolated static func backupText() -> String? {
        if case .text(let t) = read() { return t }
        return nil
    }

    /// Puts a backup's map privacy back (checked and rewritten in this version's format, sealed with this phone's key).
    nonisolated static func restoreText(_ text: String) {
        let parsed = WalkPrivacy.parse(text)
        writeText(WalkPrivacy.serialize(parsed))
        Task { @MainActor in MapPrivacyStore.shared.reload() }
    }
}
