import SwiftUI
import MapKit
import CoreLocation
import CoreMotion
import AVFoundation

// Android's live walk (data/WalkCoach.kt, WalkRecorder.kt; ui/screens/WalkLiveScreens.kt, WalkSummaryScreens.kt):
// plans with warm-up and cool-down, pace bands, a one-line coach, calories from the 2024 Compendium of Physical
// Activities, the route on a map, and the finished walks kept on the phone.

enum PaceBand: Int, CaseIterable, Codable {
    case stroll, easy, moderate, brisk, power
    var label: String { ["Stroll", "Easy", "Moderate", "Brisk", "Power"][rawValue] }
    var minKmh: Double { [0, 3.2, 4.0, 5.6, 7.0][rawValue] }
    var minCadence: Int { [0, 90, 100, 120, 130][rawValue] }
    var color: Color { Color(hex: [0x9F948B, 0x64A5E8, 0x56B892, HS.peachHex, 0xE57A9E][rawValue]) }
    var counts: Bool { rawValue >= PaceBand.moderate.rawValue }
    static func from(kmh: Double) -> PaceBand { allCases.last { kmh >= $0.minKmh } ?? .stroll }
    static func from(cadence: Int) -> PaceBand { allCases.last { cadence >= $0.minCadence } ?? .stroll }
}

struct WalkPhase { enum Kind: String { case warmUp = "Warm-up", main = "Main", recover = "Recover", coolDown = "Cool-down" }
    let kind: Kind; let seconds: Int; let target: PaceBand; let cue: String }

struct WalkPlan: Identifiable {
    let id, title, emoji, about: String
    let phases: [WalkPhase]
    var isFree: Bool { phases.isEmpty }
    var minutes: Int { Int((Double(phases.reduce(0) { $0 + $1.seconds }) / 60).rounded()) }
    func withoutWarmCool() -> WalkPlan {
        WalkPlan(id: id, title: title, emoji: emoji, about: about, phases: phases.filter { $0.kind != .warmUp && $0.kind != .coolDown })
    }
    /// (phase index, phase, seconds left in it, plan finished)
    func cursor(_ elapsed: Int) -> (Int, WalkPhase?, Int, Bool) {
        guard !phases.isEmpty else { return (0, nil, 0, false) }
        var start = 0
        for (i, p) in phases.enumerated() {
            let end = start + p.seconds
            if elapsed < end { return (i, p, end - elapsed, false) }
            start = end
        }
        return (phases.count - 1, phases.last, 0, true)
    }

    static let warmCue = "Start slow. Roll your shoulders, swing your arms, and let your breathing build."
    static let coolCue = "Ease off gradually. Breathe deep, and stretch your calves and hips when you stop."
    static func cue(_ b: PaceBand) -> String {
        switch b {
        case .power: "Drive your arms and push off each step. You should only manage short sentences."
        case .brisk: "Quicker, shorter steps. Arms bent, posture tall, eyes ahead."
        case .moderate: "A pace where you can talk, but not sing. Steady rhythm."
        default: "Relaxed and easy. Breathe through your nose if you can."
        }
    }
    static let recoverCue = "Let your breathing settle. Easy steps."
    private static func warm(_ s: Int) -> WalkPhase { WalkPhase(kind: .warmUp, seconds: s, target: .easy, cue: warmCue) }
    private static func cool(_ s: Int) -> WalkPhase { WalkPhase(kind: .coolDown, seconds: s, target: .easy, cue: coolCue) }
    private static func main(_ s: Int, _ b: PaceBand) -> WalkPhase { WalkPhase(kind: .main, seconds: s, target: b, cue: cue(b)) }
    private static func recover(_ s: Int, _ b: PaceBand = .easy) -> WalkPhase { WalkPhase(kind: .recover, seconds: s, target: b, cue: recoverCue) }

    /// Guided plans past Easy 20 come with the Fitness plan (Feature.WALK_PLUS).
    var plus: Bool { id != "free" && id != "easy_20" }
    static let free = WalkPlan(id: "free", title: "Free walk", emoji: "🧭", about: "No plan, no targets. Just walk at your own pace.", phases: [])
    static let all: [WalkPlan] = [
        free,
        WalkPlan(id: "easy_20", title: "Easy 20", emoji: "🌿", about: "A gentle start: 3 min warm-up, 14 min easy, 3 min cool-down.",
                 phases: [warm(180), main(840, .easy), cool(180)]),
        WalkPlan(id: "steady_30", title: "Steady 30", emoji: "🚶", about: "5 min warm-up, 20 min at a moderate pace, 5 min cool-down.",
                 phases: [warm(300), main(1200, .moderate), cool(300)]),
        WalkPlan(id: "brisk_30", title: "Brisk 30", emoji: "⚡", about: "5 min warm-up, 20 min brisk, 5 min cool-down.",
                 phases: [warm(300), main(1200, .brisk), cool(300)]),
        WalkPlan(id: "intervals_30", title: "Brisk Intervals 30", emoji: "⏱️", about: "4 rounds of 3 min brisk and 2 min easy, with warm-up and cool-down.",
                 phases: [warm(300)] + (1...4).flatMap { _ in [main(180, .brisk), recover(120)] } + [cool(300)]),
        WalkPlan(id: "long_45", title: "Long & Moderate 45", emoji: "🏞️", about: "5 min warm-up, 35 min moderate, 5 min cool-down. Builds endurance.",
                 phases: [warm(300), main(2100, .moderate), cool(300)]),
        WalkPlan(id: "power_25", title: "Power Intervals 25", emoji: "🔥", about: "5 rounds of 2 min power and 1 min moderate, with warm-up and cool-down.",
                 phases: [warm(300)] + (1...5).flatMap { _ in [main(120, .power), recover(60, .moderate)] } + [cool(300)]),
    ]
    static func byId(_ id: String) -> WalkPlan { all.first { $0.id == id } ?? free }
}

/// coachLine: one short line for right now.
func walkCoachLine(_ phase: WalkPhase?, _ band: PaceBand?) -> String {
    guard let phase else {
        switch band {
        case nil: return "Walk when you're ready."
        case .stroll: return "Easy stroll. Pick it up whenever you like."
        case .easy: return "Nice easy pace."
        case .moderate: return "Moderate pace. This counts toward your weekly active minutes."
        case .brisk: return "Brisk. Great for your heart."
        case .power: return "Power pace. Each minute here counts as two active minutes."
        }
    }
    guard let band else { return "Start moving when you're ready. \(phase.cue)" }
    let diff = band.rawValue - phase.target.rawValue
    switch phase.kind {
    case .warmUp, .coolDown: return diff > 1 ? "A little fast for a \(phase.kind.rawValue.lowercased()). Ease off." : phase.cue
    case .recover: return diff > 1 ? "Recovery time. Ease off and breathe." : phase.cue
    case .main:
        if diff < 0 { return "Pick it up to \(phase.target.label.lowercased()). \(phase.cue)" }
        if diff > 1 { return "Ease back to \(phase.target.label.lowercased()). You'll last longer." }
        return "On target. \(phase.cue)"
    }
}

/// WalkEnergy: METs for walking at a speed on level ground (2024 Adult Compendium, read off the line between rows).
enum WalkEnergy {
    static let walking: [(Double, Double)] = [(2.41, 2.3), (3.54, 2.8), (4.02, 3.0), (4.99, 3.8), (5.95, 4.8), (6.76, 5.5), (7.56, 7.0), (8.45, 8.5)]
    static let treadmill: [(Double, Double)] = [(1.20, 2.1), (1.61, 2.3), (2.49, 2.8), (3.54, 3.0), (4.35, 3.5), (5.15, 3.8), (5.95, 4.8), (6.76, 5.8), (7.56, 6.8), (8.45, 8.3)]
    static let stillMet = 1.5
    static func between(_ t: [(Double, Double)], _ x: Double) -> Double {
        if x.isNaN || x <= t[0].0 { return t[0].1 }
        for i in 1..<t.count where x <= t[i].0 {
            let (x0, y0) = t[i - 1], (x1, y1) = t[i]
            return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
        }
        return t[t.count - 1].1
    }
    static func met(kmh: Double, treadmill tm: Bool) -> Double { between(tm ? treadmill : walking, kmh) }
    /// Active calories for [seconds] on foot at [met]: (MET − 1) × kg × hours, so what the body burns at rest is left out.
    static func activeKcal(met: Double, kg: Double, seconds: Double) -> Double { max(0, met - 1) * kg * seconds / 3600 }
}

/// One second of a live walk, decided from what the phone's sensors said (pure, unit tested in WalkTickTests).
/// The walk counts only while there are footsteps: no new steps from the pedometer for [stillAfterSec] seconds, or a
/// ride in a vehicle, and the walk pauses itself ("Paused · not moving"): the clock stops, no calories, no pace band,
/// and the time goes to standing still. GPS speed alone, with no footsteps, never counts as walking (standing still,
/// GPS drifts a few meters and reads as 1 to 3 km/h). The first steps again and the walk goes on by itself.
enum WalkTick {
    static let stillAfterSec: TimeInterval = 8

    enum Motion: Equatable { case moving, still, paused }

    struct Sensors {
        /// Seconds since the step count last went up (the walk's start and a manual resume count as a step); nil: none yet.
        var sinceStep: TimeInterval?
        /// The phone says it's in a car, bus or train.
        var inVehicle = false
        var outdoor = true
        /// GPS speed over the last seconds, only while the fixes are fresh.
        var gpsKmh: Double?
        /// Steps a minute from the pedometer.
        var cadence: Int?
        var strideM = 0.7
        /// The phone counts steps for HolySteps. False when Motion & Fitness is off for the app or the phone can't count
        /// steps: outdoors the GPS decides ([gpsFallbackKmh] or faster over the speed window), indoors the clock runs.
        var stepsAvailable = true
    }

    /// With no step counting, outdoors: walking only at this GPS speed or faster (drift standing still stays below it).
    static let gpsFallbackKmh = 2.5

    struct State: Equatable {
        var activeSec = 0
        var stillSec = 0
        var bandSec = [0, 0, 0, 0, 0]
        var kcal = 0.0
    }

    struct Out: Equatable {
        let motion: Motion
        let band: PaceBand?
        /// The speed the second was counted at (km/h); nil unless moving.
        let kmh: Double?
    }

    // A display estimate only. Do not infer a gait from the indoor timer.
    static func gait(_ s: Sensors) -> String? {
        guard moving(s) else { return nil }
        let speed = s.outdoor ? (s.gpsKmh ?? 0) : 0
        let cadence = s.stepsAvailable ? (s.cadence ?? 0) : 0
        if speed >= 14 && cadence < 60 { return nil }
        if cadence >= 160 || (speed >= 9.5 && (cadence == 0 || cadence >= 110)) { return "Running" }
        if cadence >= 140 { return "Jogging" }
        if cadence >= 20 || speed >= gpsFallbackKmh { return "Walking" }
        return nil
    }

    static func moving(_ s: Sensors) -> Bool {
        guard !s.inVehicle else { return false }
        guard s.stepsAvailable else { return s.outdoor ? (s.gpsKmh ?? 0) >= gpsFallbackKmh : true }
        guard let since = s.sinceStep else { return false }
        return since < stillAfterSec
    }

    /// The pace band and speed while on the move: GPS speed outdoors (backed by the footsteps), otherwise the cadence.
    static func band(_ s: Sensors) -> (PaceBand, Double) {
        // Indoors with no step counting there's nothing to tell the pace by: a stroll.
        if !s.stepsAvailable && !s.outdoor { return (.stroll, PaceBand.stroll.minKmh + 0.4) }
        if s.outdoor, let g = s.gpsKmh, g >= 1 || (s.cadence ?? 0) >= 20 { return (PaceBand.from(kmh: g), g) }
        if let c = s.cadence, c >= 20 { return (PaceBand.from(cadence: c), Double(c) * s.strideM * 60 / 1000) }
        return (.stroll, s.gpsKmh ?? PaceBand.stroll.minKmh + 0.4)
    }

    /// Counts one second into [st]. Manually paused: nothing changes.
    @discardableResult
    static func advance(_ st: inout State, _ s: Sensors, manualPause: Bool, kg: Double) -> Out {
        if manualPause { return Out(motion: .paused, band: nil, kmh: nil) }
        guard moving(s) else {
            st.stillSec += 1
            return Out(motion: .still, band: nil, kmh: nil)
        }
        let (b, kmh) = band(s)
        st.activeSec += 1
        st.bandSec[b.rawValue] += 1
        st.kcal += WalkEnergy.activeKcal(met: WalkEnergy.met(kmh: kmh, treadmill: !s.outdoor), kg: kg, seconds: 1)
        return Out(motion: .moving, band: b, kmh: kmh)
    }
}

/// A point on the route. [seg] changes after a pause so no line is drawn across the gap. [band] is a PaceBand, or -1.
/// Walks recorded since the training analytics also carry [tSec] (active seconds into the walk), [dM] (the walk's
/// distance so far, in meters) and [altM] (GPS altitude), for splits and elevation (WalkAnalytics.swift). Older routes
/// have -1 / nil there, and read exactly as before; the new fields are written only when they're known.
struct RoutePoint: Codable, Hashable {
    let lat: Double
    let lon: Double
    let band: Int
    let seg: Int
    let tSec: Int
    let dM: Int
    let altM: Double?

    init(lat: Double, lon: Double, band: Int = -1, seg: Int = 0, tSec: Int = -1, dM: Int = -1, altM: Double? = nil) {
        self.lat = lat; self.lon = lon; self.band = band; self.seg = seg; self.tSec = tSec; self.dM = dM
        self.altM = altM.flatMap { $0.isFinite && (-500...9000).contains($0) ? $0 : nil }
    }

    /// The same point in another segment (the share picture numbers its visible pieces).
    func with(seg s: Int) -> RoutePoint { RoutePoint(lat: lat, lon: lon, band: band, seg: s, tSec: tSec, dM: dM, altM: altM) }

    private enum CodingKeys: String, CodingKey { case lat, lon, band, seg, tSec = "t", dM = "d", altM = "alt" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(lat: try c.decode(Double.self, forKey: .lat), lon: try c.decode(Double.self, forKey: .lon),
                  band: try c.decode(Int.self, forKey: .band), seg: try c.decode(Int.self, forKey: .seg),
                  tSec: (try? c.decodeIfPresent(Int.self, forKey: .tSec)) ?? -1, dM: (try? c.decodeIfPresent(Int.self, forKey: .dM)) ?? -1,
                  altM: (try? c.decodeIfPresent(Double.self, forKey: .altM)) ?? nil)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(lat, forKey: .lat); try c.encode(lon, forKey: .lon)
        try c.encode(band, forKey: .band); try c.encode(seg, forKey: .seg)
        if tSec >= 0 { try c.encode(tSec, forKey: .tSec) }
        if dM >= 0 { try c.encode(dM, forKey: .dM) }
        if let a = altM, a.isFinite { try c.encode(a, forKey: .altM) }
    }
}

struct WalkRecord: Codable, Identifiable, Hashable {
    let id: String
    let start: Date, end: Date
    let outdoor: Bool
    let planId: String
    let activeSec: Int, stillSec: Int
    let distanceM: Int, steps: Int
    let bandSec: [Int]
    let avgKmh: Double
    let kcal: Int
    let route: [RoutePoint]
    /// Started as a Prayer Walk (from the Prayer Walk screen's "record your route"). Nil on older walks.
    var prayer: Bool? = nil
    /// Recorded with the auto-pause (WalkTick): [activeSec] is only time on the move, [stillSec] is the time standing
    /// still, apart from it, and every active second is in [bandSec]. Nil on older walks, where [stillSec] was part of
    /// [activeSec].
    var autoPause: Bool? = nil
    var activeMinutes: Int { (bandSec.enumerated().reduce(0) { $0 + ($1.offset >= 2 ? $1.element * ($1.offset == 4 ? 2 : 1) : 0) }) / 60 }
}

final class WalkStore: ObservableObject {
    static let shared = WalkStore()
    @Published private(set) var walks: [WalkRecord] = []
    private var url: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("walks.json") }
    private init() {
        if let d = SealedFile.read(url, migrateAs: .fg), let w = try? JSONDecoder().decode([WalkRecord].self, from: d) { walks = w }
    }
    func add(_ r: WalkRecord) {
        walks.insert(r, at: 0)
        walks = Array(walks.prefix(300))
        save()
        // The third prayer walk is a good moment to ask for a rating (ReviewPrompt keeps it to once in 90 days).
        if walks.count == 3 { Task { @MainActor in ReviewPrompt.positiveMoment() } }
        // A walk of 1,000+ steps in one go: the weekly creativity note (StepMilestones, ADDENDUM 1).
        let steps = r.steps
        Task { @MainActor in StepMilestones.walkFinished(steps: steps) }
    }
    func remove(_ id: String) { walks.removeAll { $0.id == id }; save() }
    func erase() { walks = []; save() }
    private func save() {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let d = try? JSONEncoder().encode(walks) { try? SealedFile.write(d, to: url, .fg) }
    }
    /// Moderate-or-harder minutes this week (Monday to today); power minutes count double.
    var weekActiveMinutes: Int {
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: Date())
        let monday = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: today) + 5) % 7), to: today) ?? today
        return walks.filter { $0.start >= monday }.reduce(0) { $0 + $1.activeMinutes }
    }
}

/// Records one walk: the route and distance outdoors, steps and pace from the phone, time in each pace band.
@MainActor
final class WalkRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WalkRecorder()

    @Published private(set) var started = false
    @Published var paused = false
    @Published private(set) var outdoor = true
    @Published private(set) var plan = WalkPlan.free
    /// This walk was started from the Prayer Walk screen (its share card can say "Prayer walk" at Full).
    @Published private(set) var prayer = false
    @Published private(set) var activeSec = 0
    @Published private(set) var distanceM = 0.0
    @Published private(set) var steps = 0
    @Published private(set) var gait: String?
    @Published private(set) var speedKmh: Double?
    @Published private(set) var band: PaceBand?
    @Published private(set) var route: [RoutePoint] = []
    @Published private(set) var kcal = 0.0
    @Published private(set) var bandSec = [0, 0, 0, 0, 0]
    @Published private(set) var stillSec = 0
    @Published private(set) var weakSignal = false
    /// Paused by itself: no footsteps for a few seconds, or riding in a vehicle (WalkTick). Not the Pause button.
    @Published private(set) var notMoving = false
    /// The phone counts steps for HolySteps (Motion & Fitness on). Off: the walk falls back to GPS, or the clock indoors.
    @Published private(set) var stepsAvailable = true
    @Published var finished: WalkRecord?

    private let location = CLLocationManager()
    private let pedometer = CMPedometer()
    private let motion = CMMotionActivityManager()
    private var inVehicle = false
    /// When the step count last went up (the start and a manual resume count too), for the auto-pause.
    private var lastStepAt: Date?
    private var lastStepTotal = 0
    private var pedometerStart = Date()
    private var lastPedometerAt = Date.distantPast
    private var querying = false
    private var timer: Timer?
    private var lastFix: CLLocation?
    private var samples: [(Date, Double)] = []       // (time, raw meters), for speed over the last 15 s
    /// Every GPS meter, standing drift included (for the speed only; [distanceM] leaves out the time not moving).
    private var rawM = 0.0
    private var segment = 0
    private var pedometerSteps = 0, pedometerBase = 0
    private var pedometerDistance = 0.0, pedometerBaseDistance = 0.0
    private var cadence: Int?
    private var startDate = Date()
    private var lastCue = ""

    override init() {
        super.init()
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = 3
    }

    var cursor: (Int, WalkPhase?, Int, Bool) { plan.cursor(activeSec) }

    func start(outdoor o: Bool, plan p: WalkPlan, prayer pr: Bool = false) {
        guard !started else { return }
        SermonPlayer.shared.stop(); BibleListening.shared.stop()
        outdoor = o; plan = p; prayer = pr; started = true; paused = false
        activeSec = 0; distanceM = 0; steps = 0; speedKmh = nil; band = nil; route = []; kcal = 0; bandSec = [0, 0, 0, 0, 0]; stillSec = 0
        samples = []; lastFix = nil; segment = 0; pedometerSteps = 0; pedometerBase = 0; pedometerDistance = 0; pedometerBaseDistance = 0
        startDate = Date(); finished = nil
        gait = nil; cadence = nil
        notMoving = false; inVehicle = false; lastStepAt = startDate; lastStepTotal = 0; rawM = 0
        stepsAvailable = CMPedometer.isStepCountingAvailable() && ![.denied, .restricted].contains(CMPedometer.authorizationStatus())
        pedometerStart = startDate; lastPedometerAt = startDate; querying = false
        if o {
            location.requestWhenInUseAuthorization()
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = true
            location.startUpdatingLocation()
        }
        if stepsAvailable {
            pedometer.startUpdates(from: pedometerStart) { [weak self] data, error in
                // Motion & Fitness turned down at the prompt (or later): fall back to GPS, or the clock indoors.
                if data == nil, let e = error as NSError?, e.domain == CMErrorDomain,
                   [Int(CMErrorMotionActivityNotAuthorized.rawValue), Int(CMErrorMotionActivityNotAvailable.rawValue)].contains(e.code) {
                    Task { @MainActor in self?.stepsAvailable = false }
                    return
                }
                guard let data else { return }
                Task { @MainActor in self?.onPedometer(data, live: true) }
            }
        }
        // In a car, bus or train the walk pauses itself, whatever the pedometer or GPS say.
        if CMMotionActivityManager.isActivityAvailable() {
            motion.startActivityUpdates(to: .main) { [weak self] a in
                guard let a else { return }
                let riding = a.automotive && a.confidence != .low
                Task { @MainActor in self?.inVehicle = riding }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        UIApplication.shared.isIdleTimerDisabled = true
        if AccountStore.shared.canUse(.walkPlus) {
            LiveActivities.start(.walk, title: tr(p.isFree ? "Walk" : p.title), liveState())
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .mixWithOthers])
    }

    /// A pedometer reading: live updates, or a query when the live ones go quiet (they can stop with the screen locked).
    private func onPedometer(_ d: CMPedometerData, live: Bool) {
        guard started, live || !paused else { return }
        let total = d.numberOfSteps.intValue
        lastPedometerAt = Date()
        // A query can answer after a newer live update: never go back.
        guard total >= lastStepTotal else { return }
        let newSteps = total > lastStepTotal
        lastStepTotal = total
        let dist = d.distance?.doubleValue ?? 0
        if paused { pedometerBase = total - pedometerSteps; pedometerBaseDistance = dist - pedometerDistance; return }
        if newSteps { lastStepAt = Date() }
        pedometerSteps = total - pedometerBase
        pedometerDistance = max(pedometerDistance, dist - pedometerBaseDistance)
        steps = pedometerSteps
        if live { cadence = d.currentCadence.map { Int(($0.doubleValue * 60).rounded()) } }
        if !outdoor { distanceM = pedometerDistance > 0 ? pedometerDistance : Double(steps) * WalkBody.current.strideM }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in locations.forEach { self.onFix($0) } }
    }

    private func onFix(_ f: CLLocation) {
        guard started, outdoor, !paused else { return }
        weakSignal = f.horizontalAccuracy > 35
        guard f.horizontalAccuracy >= 0, f.horizontalAccuracy <= 35 else { return }
        if let prev = lastFix {
            let d = f.distance(from: prev)
            let dt = f.timestamp.timeIntervalSince(prev.timestamp)
            if dt > 0, d / dt > 7 { lastFix = f; return }      // faster than any walk: a GPS jump
            rawM += d
            // Standing still, GPS drifts a few meters: no distance or route until the walk goes on.
            if !notMoving { distanceM += d }
        }
        lastFix = f
        // The speed keeps being worked out (with no step counting, it's what tells the walk goes on).
        samples.append((f.timestamp, rawM))
        samples.removeAll { f.timestamp.timeIntervalSince($0.0) > 15 }
        if let first = samples.first, f.timestamp.timeIntervalSince(first.0) >= 5 {
            speedKmh = (rawM - first.1) / f.timestamp.timeIntervalSince(first.0) * 3.6
        }
        if notMoving { return }
        if let last = route.last, CLLocation(latitude: last.lat, longitude: last.lon).distance(from: f) < 4, last.seg == segment { return }
        // Timing, distance so far and altitude for splits and elevation (altitude unless the phone is unsure by more than 25 m).
        let alt: Double? = f.verticalAccuracy >= 0 && f.verticalAccuracy <= 25 ? (f.altitude * 10).rounded() / 10 : nil
        route.append(RoutePoint(lat: f.coordinate.latitude, lon: f.coordinate.longitude, band: band?.rawValue ?? -1, seg: segment,
                                tSec: activeSec, dM: Int(distanceM.rounded()), altM: alt))
    }

    private func tick() {
        guard started, !paused else { return }
        let now = Date()
        // Live pedometer updates can go quiet (screen locked): ask for the count so far instead.
        if stepsAvailable, now.timeIntervalSince(lastPedometerAt) >= 4 { refreshSteps() }
        let gpsFresh = outdoor && lastFix.map { now.timeIntervalSince($0.timestamp) < 10 } == true
        let sensors = WalkTick.Sensors(sinceStep: lastStepAt.map { now.timeIntervalSince($0) }, inVehicle: inVehicle, outdoor: outdoor,
                                       gpsKmh: gpsFresh ? speedKmh : nil, cadence: cadence, strideM: WalkBody.current.strideM,
                                       stepsAvailable: stepsAvailable)
        var st = WalkTick.State(activeSec: activeSec, stillSec: stillSec, bandSec: bandSec, kcal: kcal)
        let out = WalkTick.advance(&st, sensors, manualPause: false, kg: WalkBody.current.kg)
        activeSec = st.activeSec; stillSec = st.stillSec; bandSec = st.bandSec; kcal = st.kcal
        band = out.band
        gait = out.motion == .moving ? WalkTick.gait(sensors) : nil
        let still = out.motion != .moving
        if still != notMoving {
            notMoving = still
            LiveActivities.update(liveState())
        }
        guard !still else { return }
        if !outdoor { speedKmh = out.kmh }
        if activeSec % 15 == 0 { LiveActivities.update(liveState()) }
        // Speak the coach line when it changes (the plan's phases, and gentle pace nudges), at most every 20 seconds.
        let line = walkCoachLine(cursor.1, band)
        if line != lastCue && (activeSec % 20 == 0 || cursor.2 == (cursor.1?.seconds ?? -1) - 1) {
            lastCue = line
            Task { await GraceVoice.sayOrTone(line, pack: "coach_cues") }
        }
    }

    /// The step count since the start, when the live updates have gone quiet.
    private func refreshSteps() {
        guard !querying, CMPedometer.isStepCountingAvailable() else { return }
        querying = true
        lastPedometerAt = Date()
        pedometer.queryPedometerData(from: pedometerStart, to: Date()) { [weak self] data, _ in
            Task { @MainActor in
                guard let self else { return }
                self.querying = false
                if let data { self.onPedometer(data, live: false) }
            }
        }
    }

    func togglePause() {
        paused.toggle()
        // Resume counts as a step, so the clock starts again at once (and pauses itself again if nobody walks).
        if !paused { segment += 1; lastFix = nil; samples = []; lastStepAt = Date(); notMoving = false }
        LiveActivities.update(liveState())
    }

    /// The Lock Screen card: time walking (counts up), distance and steps, the plan's phase.
    private func liveState() -> HolyStepsActivityAttributes.ContentState {
        let detail = "\(milesText(distanceM)) \(distanceUnitShort) · " + tr("\(steps.formatted()) steps")
        let phase = cursor.1.map { tr($0.kind.rawValue) } ?? tr("Walking")
        let total = plan.phases.reduce(0) { $0 + $1.seconds }
        // Paused either way, the card's clock stops (no counting-up timer) and shows the pause sign.
        let stopped = paused || notMoving
        return .init(headline: !paused && notMoving ? tr("Paused · not moving") : phase, detail: detail, endsAt: nil,
                     since: stopped ? nil : Date().addingTimeInterval(-TimeInterval(activeSec)),
                     progress: total > 0 ? min(1, Double(activeSec) / Double(total)) : 0, paused: stopped)
    }

    func finish() {
        guard started else { return }
        stop()
        let avg = activeSec > 0 ? distanceM / Double(activeSec) * 3.6 : 0
        let r = WalkRecord(id: UUID().uuidString, start: startDate, end: Date(), outdoor: outdoor, planId: plan.id, activeSec: activeSec,
                           stillSec: stillSec, distanceM: Int(distanceM.rounded()), steps: steps, bandSec: bandSec, avgKmh: avg,
                           kcal: Int(kcal.rounded()), route: route, prayer: prayer ? true : nil, autoPause: true)
        if activeSec >= 60 { WalkStore.shared.add(r); ActivityLog.shared.add(.walk); Task { @MainActor in await SharedCounts.shared.send("walk_finish") } }
        finished = r
        LiveActivities.end(.init(headline: tr("Walk complete"), detail: "\(milesText(Double(r.distanceM))) \(distanceUnitShort) · " + tr("\(r.steps.formatted()) steps"),
                                 endsAt: nil, since: nil, progress: 1, paused: false))
    }

    func discard() { stop(); finished = nil; LiveActivities.end() }

    private func stop() {
        // A walk that ends or is cancelled takes any ambient sound (rain, white noise) with it.
        AmbientAudio.shared.sessionEnded()
        started = false
        timer?.invalidate(); timer = nil
        location.stopUpdatingLocation()
        location.allowsBackgroundLocationUpdates = false
        pedometer.stopUpdates()
        motion.stopActivityUpdates()
        notMoving = false
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

// MARK: - Screens

/// Profile › Distance Units (Android's DistanceUnit): miles unless kilometers were chosen.
var usesKm: Bool { UserDefaults.hs.string(forKey: "distanceUnit") == "km" }
var distanceUnitShort: String { usesKm ? "km" : "mi" }
/// The distance in the chosen unit, two decimals (the name is kept from when it was miles only).
func milesText(_ m: Double) -> String { String(format: "%.2f", m / (usesKm ? 1000 : 1609.344)) }
func clock(_ s: Int) -> String { s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60) }
func paceText(_ kmh: Double?) -> String {
    guard let kmh, kmh > 0.5 else { return "—" }
    let minPer = 60 / (usesKm ? kmh : kmh / 1.609344)
    return String(format: "%d:%02d", Int(minPer), Int((minPer - floor(minPer)) * 60))
}

/// Start a Walk: outdoor or indoor, a plan, warm-up and cool-down, then the live screen.
struct WalkSetupView: View {
    /// Opened from the Prayer Walk screen ("record your route for a map card").
    var prayer = false
    @ObservedObject private var rec = WalkRecorder.shared
    @Environment(\.dismiss) private var dismiss
    @State private var outdoor = true
    @State private var planId = "free"
    @State private var warmCool = true
    @State private var paywall = false
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var media = TrainerMedia.shared
    /// Faith in Fitness (read so the screen follows the Scripture cues switch).
    @SealedStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue

    var body: some View {
        ZStack {
            HSBackground()
            if rec.started { WalkRecordingView() }
            else if let done = rec.finished { WalkSummaryView(record: done) { rec.finished = nil; dismiss() } }
            else { setup }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(rec.started ? .hidden : .automatic, for: .navigationBar)
    }

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                T("Start a Walk").font(.hs(26)).foregroundStyle(HS.text)
                ItalicAccent(text: FitnessWords.live(FitnessFaith.effective(ContentMode.current, FitnessFaith.fromName(fitnessFaith)), faith: "Every step strengthens body and spirit", neutral: "Every step counts"), size: 17)
                SubTabs(tabs: ["Outdoor", "Indoor"], selected: Binding(get: { outdoor ? 0 : 1 }, set: { outdoor = $0 == 0 })).padding(.horizontal, -20)
                T(outdoor ? "Your route is drawn on the map as you go." : "For a treadmill or walking indoors: steps and pace, no map.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                if !outdoor {
                    T("Indoor walks use your steps and stride to estimate speed and distance (\(String(format: "%.2f", usesKm ? WalkBody.current.strideM : WalkBody.current.strideM * 3.28084)) \(usesKm ? "m" : "ft") a step).")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                // On a treadmill: connect it (Bluetooth or Wi-Fi), bring its app's workout in, or type it in. Not in Teen Mode.
                if !outdoor && !TeenProfile.isTeen { TreadmillEntryRow() }
                WalkBodyCard()
                // Faith in Fitness, in context: scripture cues during the walk on or off (off keeps a verse for the finish).
                if ContentMode.isFaith { ScriptureCuesToggle() }
                SectionHeader(title: "Plan").padding(.horizontal, -20)
                ForEach(WalkPlan.all) { p in
                    let on = planId == p.id
                    let locked = p.plus && !account.canUse(.walkPlus)
                    Button { if locked { paywall = true } else { planId = p.id } } label: {
                        HStack(spacing: 12) {
                            T(p.emoji).font(.scaled(18)).frame(width: 36, height: 36).background(Circle().fill(HS.overlay(0.06)))
                            VStack(alignment: .leading, spacing: 2) {
                                T(p.isFree ? p.title : "\(p.title) · \(p.minutes) min").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                T(p.about).font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            Spacer()
                            if locked { T(Feature.walkPlus.lockLabel).font(.hs(10, .semibold)).foregroundStyle(HS.textMuted) }
                            if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(HS.goldButton) }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(on ? HS.goldButton.opacity(0.16) : HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.2), lineWidth: 1))
                    }
                    // No .lockedLook here: that disables hit-testing on the whole row, which would silently
                    // swallow the tap instead of showing the paywall — the row already shows its own lock
                    // label when locked.
                    .buttonStyle(.plain)
                }
                if let demo = media.clip(planId) { TrainerCard(clip: demo) }
                if !WalkPlan.byId(planId).isFree {
                    Toggle(isOn: $warmCool) { T("Warm-up and cool-down").font(.hs(14)).foregroundStyle(HS.text) }.tint(HS.goldButton)
                }
                if outdoor { OutdoorForecastView() }
                GoldButton(title: "Start walking") {
                    let p = WalkPlan.byId(planId)
                    rec.start(outdoor: outdoor, plan: warmCool ? p : p.withoutWarmCool(), prayer: prayer)
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
        .sheet(isPresented: $paywall) { PlansView(feature: .walkPlus) }
        .task { await media.refresh() }
    }
}

private struct PaceGuide: View {
    @State private var seconds = 0
    let speed: Double?
    var body: some View {
        let value = speed.flatMap { $0.isFinite && $0 >= 1 ? Int((3600 * (usesKm ? 1 : 1.609344) / $0).rounded()) : nil }
        VStack(spacing: 4) {
            if seconds > 0 {
                HStack {
                    Button { seconds = max(60,seconds-5) } label: { Image(systemName:"minus.circle") }.accessibilityLabel(tr("Five seconds faster"))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60) + "/" + distanceUnitShort).monospacedDigit()
                    Button { seconds = min(6000,seconds+5) } label: { Image(systemName:"plus.circle") }.accessibilityLabel(tr("Five seconds slower"))
                    Button { seconds = 0 } label: { T("Clear") }
                }
                if let value {
                    let gap = value - seconds
                    HStack {
                        T(abs(gap) <= 10 ? "On pace" : gap > 0 ? "Slower" : "Faster")
                        if abs(gap) > 10 { Text(String(abs(gap)) + "s") }
                    }
                } else { T("Waiting for pace") }
            } else {
                if let value {
                    Button { seconds = value } label: { T("Use current pace as target") }
                }
                Button { seconds = usesKm ? 360 : 579 } label: { T("Set a pace target") }
            }
        }.font(.hs(13))
    }
}

struct WalkRecordingView: View {
    @ObservedObject private var rec = WalkRecorder.shared
    @State private var confirmEnd = false

    var body: some View {
        let cur = rec.cursor
        VStack(spacing: 0) {
            if rec.outdoor {
                WalkMapView(route: rec.route, follow: true).frame(maxHeight: .infinity).ignoresSafeArea(edges: .top)
            } else {
                Spacer()
                Image(systemName: "figure.walk.treadmill").font(.scaled(80)).foregroundStyle(HS.body)
                Spacer()
            }
            VStack(spacing: 12) {
                if rec.outdoor { OutdoorForecastView() }
                if let p = cur.1 {
                    HStack {
                        T(p.kind.rawValue).font(.hs(12, .semibold)).foregroundStyle(p.target.color)
                        Spacer()
                        D(clock(cur.2)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
                // Paused by the button, or by itself while standing still (no steps): two different chips, no animation.
                if rec.paused { pausedChip("Paused", symbol: "pause.fill") }
                else if rec.notMoving { pausedChip("Paused · not moving", symbol: "figure.stand") }
                else if let gait = rec.gait { pausedChip(gait, symbol: gait == "Walking" ? "figure.walk" : "figure.run") }
                T(walkCoachLine(cur.1, rec.band)).font(.hs(14)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                HStack {
                    tile("Time", clock(rec.activeSec), "")
                    tile("Distance", milesText(rec.distanceM), distanceUnitShort)
                    tile("Pace", paceText(rec.notMoving ? nil : rec.speedKmh), "min/\(distanceUnitShort)")
                }
                HStack {
                    tile("Steps", rec.steps.formatted(), "")
                    if !TeenProfile.isTeen { tile("Calories", "\(Int(rec.kcal))", "kcal") }
                    tile("Pace band", rec.band?.label ?? "Still", "")
                }
                PaceGuide(speed: rec.paused || rec.notMoving || (rec.outdoor && rec.weakSignal) ? nil : rec.speedKmh)
                if !rec.stepsAvailable {
                    T("Turn on Motion & Fitness for HolySteps so it can tell when you stop.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                }
                if rec.weakSignal && rec.outdoor { T("Finding your location…").font(.hs(11)).foregroundStyle(HS.textMuted) }
                HStack(spacing: 14) {
                    Button { rec.togglePause() } label: {
                        T(rec.paused ? "Resume" : "Pause").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).background(Capsule().fill(HS.overlay(0.1)))
                    }
                    Button { confirmEnd = true } label: {
                        T("Finish").font(.hs(15, .semibold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).background(GoldSatin(shape: Capsule()))
                    }
                }
            }
            .padding(20)
            .background(HS.solidSurface.opacity(0.96), in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
            .overlay(alignment:.top) { Capsule().fill(HS.overlay(0.22)).frame(width:44,height:4).padding(.top,7) }
        }
        .confirmationDialog(tr("Finish this walk?"), isPresented: $confirmEnd, titleVisibility: .visible) {
            Button(tr("Finish and save")) { rec.finish() }
            Button(tr("Discard"), role: .destructive) { rec.discard() }
        }
    }

    private func pausedChip(_ label: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.hs(11, .semibold)).accessibilityHidden(true)
            T(label).font(.hs(12, .semibold))
        }
        .foregroundStyle(HS.text)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Capsule().fill(HS.overlay(0.1)))
        .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private func tile(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 2) {
            D(value).font(.hs(20, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6)
            T(unit.isEmpty ? label : "\(label) (\(unit))").font(.hs(10)).foregroundStyle(HS.textMuted)
        }
        .frame(maxWidth: .infinity)
    }
}

struct WalkSummaryView: View {
    let record: WalkRecord
    var onDone: (() -> Void)? = nil
    @ObservedObject private var privacy = MapPrivacyStore.shared
    @SealedStorage("walkShowPace") private var showPace = false
    @State private var secret: WalkShareSecret?

    var body: some View {
        // Owner's view: the parts never shown on shared pictures (map privacy) are drawn gray.
        let shareTrim = secret.map { WalkPrivacy.trim(record.route, privacy.state.settings, $0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                T(record.activeSec >= 60 ? "Walk saved" : "Walk").font(.hs(26)).foregroundStyle(HS.text)
                D(record.start.formatted(.dateTime.weekday(.wide).month().day().hour().minute().locale(I18n.shared.locale)))
                    .font(.hs(13)).foregroundStyle(HS.textMuted)
                if record.route.count >= 2 {
                    WalkMapView(route: record.route, follow: false, shownToOthers: shareTrim?.visible).frame(height: 260).clipShape(RoundedRectangle(cornerRadius: 18))
                    if shareTrim != nil { T("Gray parts are hidden on pictures you share.").font(.hs(11)).foregroundStyle(HS.textSubtle) }
                }
                // Steps and time first; pace only for those who turned "Show pace" on (walkers can feel judged by pace).
                HStack(spacing: 10) {
                    stat(clock(record.activeSec), "time")
                    stat(record.steps.formatted(), "steps")
                    stat(milesText(Double(record.distanceM)), distanceUnitShort)
                }
                HStack(spacing: 10) {
                    if showPace { stat(paceText(record.avgKmh), "avg pace") }
                    if !TeenProfile.isTeen { stat("\(record.kcal)", "kcal") }
                    stat("\(record.activeMinutes)", "active minutes")
                }
                // Walks recorded with the auto-pause count active calories only (older walks counted the total).
                if !TeenProfile.isTeen && record.autoPause == true {
                    T("Calories are active calories, counted while you move.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        T("Time at each pace").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        ForEach(PaceBand.allCases, id: \.self) { b in
                            let s = record.bandSec[b.rawValue]
                            if s > 0 {
                                HStack {
                                    Circle().fill(b.color).frame(width: 8, height: 8)
                                    T(b.label).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                    Spacer()
                                    D(clock(s)).font(.hs(13)).foregroundStyle(HS.text)
                                }
                            }
                        }
                        T("\(record.activeMinutes) active minutes toward your 150 this week").font(.hs(12)).foregroundStyle(HS.body)
                    }
                }
                if record.outdoor { NatureWalkTip() }
                if record.activeSec >= 60 {
                    if record.route.count >= 2 {
                        // A walk with a route opens the privacy-safe share sheet (trimmed route on the label-free map,
                        // numbers from the visible part only).
                        WalkShareButton(record: record)
                    } else {
                        // No route (indoors): the same branded card with the emblem where the map would be.
                        WalkStatsShareButton {
                            WalkSharePicture.noRoute(sec: record.activeSec, steps: record.steps, km: Double(record.distanceM) / 1000,
                                                     unit: DistanceUnit.current, showPace: showPace, level: FitnessFaith.current,
                                                     prayed: record.prayer == true, start: record.start)
                        }
                    }
                }
                // Training analytics: moving vs elapsed, Effort, splits, elevation, heart-rate zones, PR badges, the finish line.
                WalkTrainingSection(record: record)
                if let onDone { GoldButton(title: "Done", action: onDone) }
            }
            .padding(20)
        }
        .task(id: record.id) { if record.route.count >= 2 { secret = privacy.secretFor(record.id) } }
    }

    private func stat(_ v: String, _ unit: String) -> some View {
        GlassCard(padding: 10) {
            VStack(spacing: 2) {
                D(v).font(.hs(16, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6)
                T(unit).font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

/// The route on Apple Maps, with no line across a pause. For the owner it can also show the parts never shown on
/// shared pictures in gray (map privacy), the private zones as soft circles, and take a long-press to pick a place.
struct WalkMapView: View {
    let route: [RoutePoint]
    let follow: Bool
    /// One entry per route point: false where others never see the route (drawn gray, for the owner only).
    var shownToOthers: [Bool]? = nil
    /// Private zones, drawn as soft circles (owner only).
    var zones: [PrivateZone] = []
    /// Long-press on the map: the place pressed (used to add a private zone). Nothing is looked up.
    var onLongPress: ((CLLocationCoordinate2D) -> Void)? = nil
    var showStart = true
    /// Where to center when there's no route to frame (the zone picker).
    var focus: CLLocationCoordinate2D? = nil
    /// A pressed place, marked with a dot.
    var marker: CLLocationCoordinate2D? = nil


    private struct Line { let coords: [CLLocationCoordinate2D]; let shown: Bool }

    var body: some View {
        if #available(iOS 17, *) {
            modernMap
        } else {
            LegacyWalkMap(paths: lines.map { ($0.coords, $0.shown) }, zones: zones,
                pins: (showStart && !follow ? route.first.map { [(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon), "Start")] } ?? [] : []) + (marker.map { [($0, "Selected")] } ?? []),
                follow: follow, focus: focus, onHold: onLongPress)
                .accessibilityLabel(tr("Map of your walk"))
        }
    }

    @available(iOS 17, *)
    private var modernMap: some View {
        let lines = self.lines
        return ModernWalkCamera { camera in
        MapReader { proxy in
            Map(position: camera) {
                if follow { UserAnnotation() }
                ForEach(zones) { z in
                    MapCircle(center: CLLocationCoordinate2D(latitude: z.lat, longitude: z.lon), radius: CLLocationDistance(z.radiusM))
                        .foregroundStyle(Color(hex: 0x7C3AED).opacity(0.12))
                        .stroke(Color(hex: 0x7C3AED).opacity(0.55), lineWidth: 2)
                }
                ForEach(lines.indices, id: \.self) { i in
                    MapPolyline(coordinates: lines[i].coords)
                        .stroke(lines[i].shown ? HS.goldButton : Color(hex: 0x9CA3AF), lineWidth: 5)
                }
                if showStart, let first = route.first, !follow {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon)) {
                        Circle().fill(Color(hex: 0x56B892)).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
                if let marker {
                    Annotation("", coordinate: marker) {
                        Circle().fill(HS.goldButton).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onEnded { value in
                        guard let onLongPress, case .second(true, let drag?) = value,
                              let c = proxy.convert(drag.location, from: .local) else { return }
                        onLongPress(c)
                    },
                including: onLongPress == nil ? .subviews : .all)
        }
        .onAppear {
            guard !follow else { return }
            if route.count < 2, let focus {
                camera.wrappedValue = .region(MKCoordinateRegion(center: focus, latitudinalMeters: 3000, longitudinalMeters: 3000))
            } else {
                camera.wrappedValue = .automatic
            }
        }
        .accessibilityLabel(tr("Map of your walk"))
        }
    }

    /// The route as lines: one per run of points in the same segment that others either see or don't.
    private var lines: [Line] {
        var out: [Line] = []
        var cur: [CLLocationCoordinate2D] = []
        var curShown = true
        func c(_ p: RoutePoint) -> CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon) }
        func shown(_ i: Int) -> Bool {
            guard let m = shownToOthers else { return true }
            return (i < m.count ? m[i] : true) && (i - 1 < m.count ? m[i - 1] : true)
        }
        if route.count >= 2 {
            for i in 1..<route.count {
                let a = route[i - 1], b = route[i]
                if a.seg != b.seg {
                    if cur.count >= 2 { out.append(Line(coords: cur, shown: curShown)) }
                    cur = []
                    continue
                }
                let sh = shown(i)
                if cur.isEmpty { cur = [c(a), c(b)]; curShown = sh }
                else if sh == curShown { cur.append(c(b)) }
                else { out.append(Line(coords: cur, shown: curShown)); cur = [c(a), c(b)]; curShown = sh }
            }
        }
        if cur.count >= 2 { out.append(Line(coords: cur, shown: curShown)) }
        return out
    }
}

/// Progress › your walks, newest first.
struct WalkHistoryView: View {
    @ObservedObject private var store = WalkStore.shared
    var body: some View {
        ZStack {
            HSBackground()
            if store.walks.isEmpty {
                T("Your walks will show here. Start one from Today.").font(.hs(14)).foregroundStyle(HS.textMuted).padding(30)
            } else {
                List {
                    ForEach(store.walks) { w in
                        NavigationLink { ZStack { HSBackground(); WalkSummaryView(record: w) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                D(w.start.formatted(.dateTime.weekday(.abbreviated).month().day().hour().minute().locale(I18n.shared.locale)))
                                    .font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                D("\(milesText(Double(w.distanceM))) \(distanceUnitShort) · \(clock(w.activeSec)) · \(w.steps.formatted()) \(tr("steps"))")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .listRowBackground(HS.cardFill)
                    }
                    .onDelete { idx in idx.map { store.walks[$0].id }.forEach(store.remove) }
                }
                .scrollContentBackground(.hidden)
            }
        }
        .navigationTitle(D(tr("Your walks")))
    }
}
