import Foundation

// ═════════════════════════════════════════════════════════════════════════════
// Training analytics for walks (Android's data/WalkAnalytics.kt, same math): splits, elevation, heart-rate zones,
// Effort, best efforts, Fitness & Freshness, goals and the Year in Steps recap. The things Strava charges for, free in
// HolySteps. Pure (unit tested); everything is worked out on the phone from the walks and steps already stored there.
// Health data never leaves the phone.
// ═════════════════════════════════════════════════════════════════════════════

extension WalkRecord {
    /// Time actually on the move. Walks recorded with the auto-pause count only moving time as active (standing still
    /// is kept apart); on older walks it's the active time less the time standing still.
    var movingSec: Int { autoPause == true ? activeSec : max(0, activeSec - stillSec) }
    var distanceKm: Double { Double(distanceM) / 1000 }
    /// Start to finish, pauses included (never less than the active time).
    var elapsedSec: Int { max(activeSec, Int(end.timeIntervalSince(start))) }
}

/// One mile or kilometer of a walk. The last one can be shorter ([partial]). Elevation in meters.
struct WalkSplit: Equatable {
    let index: Int
    let meters: Double
    let seconds: Int
    let gainM: Double
    let lossM: Double
    let partial: Bool
    /// Average speed over the split, for the pace column (shown only when the person wants pace).
    var kmh: Double { seconds > 0 ? meters / Double(seconds) * 3.6 : 0 }
}

/// Gain and loss in meters, and the profile as (meters along, altitude) for the chart.
struct WalkElevation {
    let gainM: Double
    let lossM: Double
    let profile: [(along: Double, alt: Double)]
    var hasData: Bool { profile.count >= 2 }
    var minM: Double { profile.map(\.alt).min() ?? 0 }
    var maxM: Double { profile.map(\.alt).max() ?? 0 }
}

/// Effort: TRIMP when heart rate is there, otherwise the MET estimate. [fromHeart] says which.
struct WalkEffort: Equatable {
    let score: Int
    let fromHeart: Bool
    var label: String {
        score < 10 ? "Easy" : score < 25 ? "Moderate" : score < 50 ? "Solid" : score < 90 ? "Hard" : "Very hard"
    }
}

enum BestDistance: String, CaseIterable {
    case mile = "MILE", fiveK = "FIVE_K", tenK = "TEN_K"
    var label: String { self == .mile ? "Fastest mile" : self == .fiveK ? "Fastest 5K" : "Fastest 10K" }
    var meters: Double { self == .mile ? WalkAnalytics.metersPerMile : self == .fiveK ? 5000 : 10000 }
}

/// A personal best: what it is, its value (seconds, meters or steps), and the walk (or day) it belongs to.
struct BestEffort: Equatable, Identifiable {
    let key: String
    let label: String
    let value: Int64
    let walkId: String?
    let day: String?
    var id: String { key }
}

/// One day's Fitness (CTL, 42-day), Fatigue (ATL, 7-day) and Form (TSB = Fitness − Fatigue).
struct FitnessDay: Equatable {
    let day: String
    let load: Double
    let fitness: Double
    let fatigue: Double
    var form: Double { fitness - fatigue }
}

/// Targets for a period. 0 means no target for that measure.
struct GoalSet: Equatable {
    var distanceKm: Double = 0
    var minutes: Int = 0
    var walks: Int = 0
    var steps: Int = 0
    var isEmpty: Bool { distanceKm <= 0 && minutes <= 0 && walks <= 0 && steps <= 0 }
}

enum GoalPeriod: String, CaseIterable, Identifiable {
    case week, month, year
    var id: String { rawValue }
    var label: String { self == .week ? "This week" : self == .month ? "This month" : "This year" }
}

struct WalkGoals: Equatable {
    var week = GoalSet()
    var month = GoalSet()
    var year = GoalSet()

    func of(_ p: GoalPeriod) -> GoalSet { p == .week ? week : p == .month ? month : year }
    func with(_ p: GoalPeriod, _ g: GoalSet) -> WalkGoals {
        var c = self
        switch p { case .week: c.week = g; case .month: c.month = g; case .year: c.year = g }
        return c
    }

    /// The same text Android stores: "km|min|walks|steps" for week, month and year, joined by ";".
    func serialize() -> String {
        [week, month, year].map { String(format: "%.2f|%d|%d|%d", $0.distanceKm, $0.minutes, $0.walks, $0.steps) }.joined(separator: ";")
    }

    static func parse(_ raw: String?) -> WalkGoals {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return WalkGoals() }
        let sets = raw.components(separatedBy: ";").map { part -> GoalSet in
            let p = part.components(separatedBy: "|")
            func int(_ i: Int) -> Int { i < p.count ? max(0, Int(p[i]) ?? 0) : 0 }
            let d = p.first.flatMap { Double($0) }.flatMap { $0 >= 0 && $0.isFinite ? $0 : nil } ?? 0
            return GoalSet(distanceKm: d, minutes: int(1), walks: int(2), steps: int(3))
        }
        return WalkGoals(week: sets.count > 0 ? sets[0] : GoalSet(), month: sets.count > 1 ? sets[1] : GoalSet(),
                         year: sets.count > 2 ? sets[2] : GoalSet())
    }

    static let key = "walkGoals"
    static var stored: WalkGoals {
        get { parse(UserDefaults.standard.string(forKey: key)) }
        set { UserDefaults.standard.set(newValue.serialize(), forKey: key) }
    }
}

/// What's been done so far in a period.
struct GoalProgress: Equatable {
    let distanceKm: Double
    let minutes: Int
    let walks: Int
    let steps: Int

    /// Share of each set target reached (0...1), in the order steps, time, walks, distance; unset targets skipped.
    func fractions(_ g: GoalSet) -> [(key: String, fraction: Double)] {
        var out: [(key: String, fraction: Double)] = []
        func f(_ v: Double) -> Double { min(max(v, 0), 1) }
        if g.steps > 0 { out.append(("steps", f(Double(steps) / Double(g.steps)))) }
        if g.minutes > 0 { out.append(("time", f(Double(minutes) / Double(g.minutes)))) }
        if g.walks > 0 { out.append(("walks", f(Double(walks) / Double(g.walks)))) }
        if g.distanceKm > 0 { out.append(("distance", f(distanceKm / g.distanceKm))) }
        return out
    }
}

struct YearRecap {
    let year: Int
    let steps: Int64
    let distanceKm: Double
    let walks: Int
    let activeSec: Int64
    let longestWalk: WalkRecord?
    let longestStreak: Int
    let topMonth: Int?
    let topMonthSteps: Int64
    let goalDays: Int
}

enum WalkAnalytics {
    static let metersPerMile = 1609.344
    /// GPS altitude wobbles by a few meters: changes smaller than this are not counted as climbing (hysteresis).
    static let climbThresholdM = 3.0
    /// A heart-rate sample counts until the next one, but never for more than this (a watch that stopped sending).
    static let hrSampleMaxSec: Int64 = 60
    static let hrZoneLabels = ["Zone 1 · Easy", "Zone 2 · Steady", "Zone 3 · Moderate", "Zone 4 · Hard", "Zone 5 · Max"]
    /// MET-minutes above rest scaled to sit on the same scale as TRIMP for walking (a 30-minute brisk walk comes out
    /// about 20 either way). Used when no ring or watch recorded heart rate.
    static let metEffortScale = 0.2
    /// Typical speed in each pace band, for METs when there's no heart rate.
    static let bandKmh = [2.5, 3.6, 4.8, 6.3, 7.5]
    static let fitnessDays = 42.0
    static let fatigueDays = 7.0
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    // MARK: Days (yyyy-MM-dd text; arithmetic in UTC so it never shifts with the phone's zone)

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
        return c
    }()

    private static func formatter(_ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    private static let utcFormatter = formatter(TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!)

    static func day(_ ymd: String) -> Date? { utcFormatter.date(from: ymd) }
    static func addDays(_ ymd: String, _ n: Int) -> String {
        guard let d = day(ymd), let m = utc.date(byAdding: .day, value: n, to: d) else { return ymd }
        return utcFormatter.string(from: m)
    }

    /// The day a walk started, in [tz] (the phone's zone unless a test says otherwise).
    static func recordDate(_ r: WalkRecord, tz: TimeZone = .current) -> String { formatter(tz).string(from: r.start) }

    /// Each walk's day, with one formatter for the whole list.
    private static func byDay(_ records: [WalkRecord], tz: TimeZone) -> [String: [WalkRecord]] {
        let f = formatter(tz)
        return Dictionary(grouping: records) { f.string(from: $0.start) }
    }

    // MARK: Splits

    /// The route points that carry timing (walks recorded since the analytics came in), in walking order.
    static func timedPoints(_ route: [RoutePoint]) -> [RoutePoint] {
        var out: [RoutePoint] = []
        out.reserveCapacity(route.count)
        for p in route {
            if p.tSec < 0 || p.dM < 0 { continue }
            if let last = out.last, p.dM < last.dM || p.tSec < last.tSec { continue }   // never go backwards
            out.append(p)
        }
        return out
    }

    /// Active seconds when the walk had covered [m] meters, read between the two points around it.
    static func timeAt(_ pts: [RoutePoint], _ m: Double) -> Double {
        guard let first = pts.first, let lastP = pts.last else { return 0 }
        if m <= Double(first.dM) { return Double(first.tSec) }
        if m >= Double(lastP.dM) { return Double(lastP.tSec) }
        var lo = 0, hi = pts.count - 1
        while hi - lo > 1 { let mid = (lo + hi) / 2; if Double(pts[mid].dM) <= m { lo = mid } else { hi = mid } }
        let a = pts[lo], b = pts[hi]
        let span = Double(b.dM - a.dM)
        return span <= 0 ? Double(a.tSec) : Double(a.tSec) + Double(b.tSec - a.tSec) * ((m - Double(a.dM)) / span)
    }

    /// Altitude at [m] meters along, or nil when the points around it have none.
    static func altAt(_ pts: [RoutePoint], _ m: Double) -> Double? {
        let withAlt = pts.filter { $0.altM != nil }
        guard let first = withAlt.first, let last = withAlt.last, let fa = first.altM, let la = last.altM else { return nil }
        if m <= Double(first.dM) { return fa }
        if m >= Double(last.dM) { return la }
        guard let i = withAlt.firstIndex(where: { Double($0.dM) >= m }), i > 0 else { return fa }
        let a = withAlt[i - 1], b = withAlt[i]
        guard let aa = a.altM, let ba = b.altM else { return nil }
        let span = Double(b.dM - a.dM)
        return span <= 0 ? aa : aa + (ba - aa) * ((m - Double(a.dM)) / span)
    }

    /// The walk cut into [splitM]-meter splits (a mile or a kilometer), each with its time and climb. A last piece
    /// shorter than a tenth of a split is left off. Empty for routes recorded before timing was stored.
    static func splits(_ route: [RoutePoint], splitM: Double) -> [WalkSplit] {
        let pts = timedPoints(route)
        guard pts.count >= 2, splitM > 0, let f = pts.first, let l = pts.last else { return [] }
        let start = Double(f.dM), end = Double(l.dM)
        if end - start < splitM * 0.1 { return [] }
        var out: [WalkSplit] = []
        var from = start, i = 0
        while from < end - 1e-6 {
            let to = min(from + splitM, end)
            let len = to - from
            if len < splitM * 0.1 && !out.isEmpty { break }
            let secs = max(0, Int((timeAt(pts, to) - timeAt(pts, from)).rounded()))
            // The altitude series inside this split, with the edges read in between points.
            var alts: [Double] = []
            if let a = altAt(pts, from) { alts.append(a) }
            for p in pts where Double(p.dM) > from && Double(p.dM) < to { if let a = p.altM { alts.append(a) } }
            if let a = altAt(pts, to) { alts.append(a) }
            let c = climb(alts)
            out.append(WalkSplit(index: i + 1, meters: len, seconds: secs, gainM: c.gain, lossM: c.loss, partial: len < splitM - 0.5))
            from = to; i += 1
        }
        return out
    }

    // MARK: Elevation

    /// Gain and loss along [alts], counting a change only once it passes [threshold] meters from the last counted level.
    static func climb(_ alts: [Double], threshold: Double = climbThresholdM) -> (gain: Double, loss: Double) {
        guard alts.count >= 2 else { return (0, 0) }
        var ref = alts[0], gain = 0.0, loss = 0.0
        for a in alts.dropFirst() {
            if a - ref >= threshold { gain += a - ref; ref = a }
            else if ref - a >= threshold { loss += ref - a; ref = a }
        }
        return (gain, loss)
    }

    /// Moving average over [window] points, to steady GPS altitude before counting the climb.
    static func smooth(_ xs: [Double], window: Int = 5) -> [Double] {
        if xs.count < 3 || window < 2 { return xs }
        let h = window / 2
        return xs.indices.map { i in
            let lo = max(0, i - h), hi = min(xs.count, i + h + 1)
            return xs[lo..<hi].reduce(0, +) / Double(hi - lo)
        }
    }

    static func elevation(_ route: [RoutePoint]) -> WalkElevation {
        let pts = timedPoints(route).filter { $0.altM != nil }
        guard pts.count >= 2 else { return WalkElevation(gainM: 0, lossM: 0, profile: []) }
        let alts = smooth(pts.map { $0.altM ?? 0 })
        let c = climb(alts)
        let base = Double(pts[0].dM)
        return WalkElevation(gainM: c.gain, lossM: c.loss, profile: pts.indices.map { i -> (along: Double, alt: Double) in (along: Double(pts[i].dM) - base, alt: alts[i]) })
    }

    // MARK: Heart rate and Effort

    /// Highest heart rate for an age (Tanaka 2001: 208 − 0.7 × age). 40 years old when the birth year isn't known.
    static func maxHeartRate(birthYear: Int, thisYear: Int = Calendar(identifier: .gregorian).component(.year, from: Date())) -> Int {
        let age = (1900...max(1900, thisYear)).contains(birthYear) ? thisYear - birthYear : 40
        return Int((208 - 0.7 * Double(age)).rounded())
    }

    /// The five zones as shares of max heart rate: under 60%, 60–70, 70–80, 80–90, 90% and up.
    static func hrZone(_ bpm: Int, maxHr: Int) -> Int {
        let pct = Double(bpm) / Double(max(maxHr, 100))
        return pct < 0.6 ? 0 : pct < 0.7 ? 1 : pct < 0.8 ? 2 : pct < 0.9 ? 3 : 4
    }

    /// Seconds in each zone from (epoch ms, bpm) samples, oldest first.
    static func hrZoneSeconds(_ samples: [(ms: Int64, bpm: Int)], maxHr: Int) -> [Int] {
        var out = [0, 0, 0, 0, 0]
        for (i, s) in samples.enumerated() {
            let dt = i + 1 < samples.count ? Int(min(max((samples[i + 1].ms - s.ms) / 1000, 0), hrSampleMaxSec)) : 5
            out[hrZone(s.bpm, maxHr: maxHr)] += dt
        }
        return out
    }

    /// Banister's training impulse (TRIMP) from heart-rate samples: each minute weighted by how far the heart rate sat
    /// between resting and max, rising steeply toward max (k = 1.92 for men, 1.67 for women).
    static func trimp(_ samples: [(ms: Int64, bpm: Int)], restHr: Int, maxHr: Int, female: Bool) -> Double {
        guard samples.count >= 2, maxHr > restHr else { return 0 }
        let k = female ? 1.67 : 1.92
        var sum = 0.0
        for i in 0..<(samples.count - 1) {
            let s = samples[i]
            let minutes = Double(min(max((samples[i + 1].ms - s.ms) / 1000, 0), hrSampleMaxSec)) / 60
            let r = min(max(Double(s.bpm - restHr) / Double(maxHr - restHr), 0), 1)
            sum += minutes * r * 0.64 * exp(k * r)
        }
        return sum
    }

    /// The walk's MET-minutes above resting (1 MET), from the time spent in each pace band and standing.
    static func metMinutesAboveRest(_ r: WalkRecord) -> Double {
        var sum = 0.0
        for i in 0..<PaceBand.allCases.count {
            let sec = i < r.bandSec.count ? r.bandSec[i] : 0
            sum += (WalkEnergy.met(kmh: bandKmh[i], treadmill: !r.outdoor) - 1) * Double(sec) / 60
        }
        // Standing still adds nothing on walks recorded with the auto-pause; older walks keep the score they had.
        if r.autoPause != true { sum += (WalkEnergy.stillMet - 1) * Double(r.stillSec) / 60 }
        return sum
    }

    static func metEffort(_ r: WalkRecord) -> Int { Int((metMinutesAboveRest(r) * metEffortScale).rounded()) }

    static func effort(_ r: WalkRecord, hr: [(ms: Int64, bpm: Int)], restHr: Int?, maxHr: Int, female: Bool) -> WalkEffort {
        if hr.count >= 10 {
            let t = trimp(hr, restHr: restHr ?? 60, maxHr: maxHr, female: female)
            if t > 0 { return WalkEffort(score: Int(t.rounded()), fromHeart: true) }
        }
        return WalkEffort(score: metEffort(r), fromHeart: false)
    }

    // MARK: Best efforts

    /// The fastest time in this walk to cover [meters], in seconds, or nil when the walk was shorter. From the timed
    /// route when there is one (the best stretch anywhere in the walk); otherwise the walk's average moving pace.
    static func fastestWithin(_ r: WalkRecord, route: [RoutePoint], meters: Double) -> Int? {
        if Double(r.distanceM) < meters - 1 { return nil }
        let pts = timedPoints(route)
        if pts.count >= 2, let first = pts.first, let last = pts.last, Double(last.dM - first.dM) >= meters - 1 {
            var best = Double.greatestFiniteMagnitude
            for p in pts {
                let endM = Double(p.dM) + meters
                if endM > Double(last.dM) + 0.5 { break }
                best = min(best, timeAt(pts, endM) - Double(p.tSec))
            }
            if best < Double.greatestFiniteMagnitude && best > 0 { return Int(best.rounded()) }
        }
        let moving = r.movingSec
        return moving > 0 && r.distanceM > 0 ? Int((Double(moving) * meters / Double(r.distanceM)).rounded()) : nil
    }

    /// Fastest mile, 5K and 10K, longest walk and most steps in a day. [routes] gives a walk's route (may be empty).
    static func bestEfforts(_ records: [WalkRecord], routes: (String) -> [RoutePoint], stepHistory: [String: Int]) -> [BestEffort] {
        let ok = records.filter { $0.distanceM > 0 }
        var out: [BestEffort] = []
        for d in BestDistance.allCases {
            var best: (sec: Int, r: WalkRecord)? = nil
            for r in ok where Double(r.distanceM) >= d.meters - 1 {
                guard let s = fastestWithin(r, route: routes(r.id), meters: d.meters) else { continue }
                if best == nil || s < best!.sec { best = (s, r) }
            }
            if let b = best { out.append(BestEffort(key: d.rawValue, label: d.label, value: Int64(b.sec), walkId: b.r.id, day: nil)) }
        }
        if let l = ok.max(by: { $0.distanceM < $1.distanceM }) {
            out.append(BestEffort(key: "LONGEST", label: "Longest walk", value: Int64(l.distanceM), walkId: l.id, day: nil))
        }
        if let s = stepHistory.filter({ $0.value > 0 }).sorted(by: { $0.key < $1.key }).max(by: { $0.value < $1.value }) {
            out.append(BestEffort(key: "STEPS_DAY", label: "Most steps in a day", value: Int64(s.value), walkId: nil, day: s.key))
        }
        return out
    }

    /// The bests this walk holds (for the PR badges on its summary).
    static func bestsHeld(by walkId: String, _ bests: [BestEffort]) -> [BestEffort] { bests.filter { $0.walkId == walkId } }

    // MARK: Fitness & Freshness

    /// Exponentially weighted averages of daily effort, as training-load models do: each day the average moves toward
    /// that day's load by 1 − e^(−1/T). [loads] maps yyyy-MM-dd to the day's effort; [days] are the days to report,
    /// oldest first. Averages start from zero [warmUp] days before the first reported day.
    static func fitnessFreshness(_ loads: [String: Double], days: [String], warmUp: Int = 84) -> [FitnessDay] {
        guard let first = days.first else { return [] }
        let kF = 1 - exp(-1 / fitnessDays), kA = 1 - exp(-1 / fatigueDays)
        var ctl = 0.0, atl = 0.0
        if warmUp > 0 {
            for i in stride(from: warmUp, through: 1, by: -1) {
                let l = loads[addDays(first, -i)] ?? 0
                ctl += (l - ctl) * kF; atl += (l - atl) * kA
            }
        }
        return days.map { d -> FitnessDay in
            let l = loads[d] ?? 0
            ctl += (l - ctl) * kF; atl += (l - atl) * kA
            return FitnessDay(day: d, load: l, fitness: ctl, fatigue: atl)
        }
    }

    /// Each day's total Effort from its walks (the MET estimate, so every walk counts the same way).
    static func dailyLoads(_ records: [WalkRecord], tz: TimeZone = .current) -> [String: Double] {
        byDay(records, tz: tz).mapValues { rs in rs.reduce(0) { $0 + Double(metEffort($1)) } }
    }

    /// A plain-English reading of Form.
    static func formSentence(_ f: FitnessDay?) -> String {
        guard let f, !(f.fitness < 1 && f.fatigue < 1) else { return "Walk a few times this week and your trend will start to show here." }
        if f.form > 5 { return "Fresh: you've rested more than you've trained lately. A good day for a longer walk." }
        if f.form >= -10 { return "Balanced: your recent walks match your usual load. Keep it steady." }
        if f.form >= -30 { return "Building: you've done more than usual this week. That's how fitness grows; plan an easier day soon." }
        return "Tired: much more than usual lately. An easy day or rest will let your body catch up."
    }

    /// The last [n] days ending with [today], oldest first.
    static func lastDays(_ today: String, _ n: Int) -> [String] { (0..<max(0, n)).reversed().map { addDays(today, -$0) } }

    // MARK: Goals

    /// The first day of [p] that contains [today] (weeks start on Monday).
    static func periodStart(_ p: GoalPeriod, today: String) -> String {
        guard let d = day(today) else { return today }
        let c = utc.dateComponents([.year, .month, .weekday], from: d)
        switch p {
        case .week: return addDays(today, -(((c.weekday ?? 2) + 5) % 7))
        case .month: return String(format: "%04d-%02d-01", c.year ?? 1970, c.month ?? 1)
        case .year: return String(format: "%04d-01-01", c.year ?? 1970)
        }
    }

    /// Progress from periodStart through [today]: recorded walks for distance, time and count; daily steps for steps.
    static func goalProgress(_ p: GoalPeriod, today: String, records: [WalkRecord], stepHistory: [String: Int], todaySteps: Int,
                             tz: TimeZone = .current) -> GoalProgress {
        let from = periodStart(p, today: today)
        let f = formatter(tz)
        let rs = records.filter { r -> Bool in let d = f.string(from: r.start); return d >= from && d <= today }
        let past = stepHistory.filter { $0.key >= from && $0.key < today }.values.reduce(0, +)
        let steps = past + max(todaySteps, stepHistory[today] ?? 0)
        return GoalProgress(distanceKm: rs.reduce(0) { $0 + $1.distanceKm }, minutes: rs.reduce(0) { $0 + $1.activeSec } / 60,
                            walks: rs.count, steps: steps)
    }

    // MARK: Training log

    /// [weeks] weeks of days (Monday first, oldest week first), each day's walked meters; days after [today] are -1.
    static func trainingLog(_ records: [WalkRecord], today: String, weeks: Int, tz: TimeZone = .current) -> [[(day: String, meters: Int)]] {
        let meters = byDay(records, tz: tz).mapValues { $0.reduce(0) { $0 + $1.distanceM } }
        let monday = periodStart(.week, today: today)
        guard weeks > 0 else { return [] }
        return stride(from: weeks - 1, through: 0, by: -1).map { w -> [(day: String, meters: Int)] in
            let start = addDays(monday, -7 * w)
            return (0..<7).map { i -> (day: String, meters: Int) in
                let d = addDays(start, i)
                return (day: d, meters: d > today ? -1 : (meters[d] ?? 0))
            }
        }
    }

    // MARK: Year in Steps

    /// The longest run of consecutive days in [days] (yyyy-MM-dd).
    static func longestRun(_ days: [String]) -> Int {
        let sorted = Array(Set(days.filter { day($0) != nil })).sorted()
        var best = 0, run = 0
        var prev: String? = nil
        for d in sorted {
            run = (prev.map { addDays($0, 1) == d } ?? false) ? run + 1 : 1
            best = max(best, run); prev = d
        }
        return best
    }

    /// The year's totals: steps from the daily history, walks from the recordings. Streak = days in a row at the step goal.
    static func yearRecap(_ year: Int, records: [WalkRecord], stepHistory: [String: Int], stepGoal: Int, tz: TimeZone = .current) -> YearRecap {
        let y = String(format: "%04d-", year)
        let days = stepHistory.filter { $0.key.hasPrefix(y) }
        let f = formatter(tz)
        let rs = records.filter { f.string(from: $0.start).hasPrefix(y) }
        var months: [Int: Int64] = [:]
        for (k, v) in days {
            let m = Int(k.dropFirst(5).prefix(2)) ?? 0
            months[m, default: 0] += Int64(v)
        }
        let top = months.filter { $0.value > 0 }.sorted { $0.key < $1.key }.max { $0.value < $1.value }
        let goalDays = days.filter { stepGoal > 0 && $0.value >= stepGoal }.map(\.key)
        return YearRecap(year: year, steps: days.values.reduce(0) { $0 + Int64($1) }, distanceKm: rs.reduce(0) { $0 + $1.distanceKm },
                         walks: rs.count, activeSec: rs.reduce(0) { $0 + Int64($1.activeSec) },
                         longestWalk: rs.max { $0.distanceM < $1.distanceM }, longestStreak: longestRun(goalDays),
                         topMonth: top?.key, topMonthSteps: top?.value ?? 0, goalDays: goalDays.count)
    }
}
