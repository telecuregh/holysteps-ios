import Foundation

// ═══════════════════════════════════════════════════════════════════════════════
// Freedom — life insights (Android's data/FreedomLifeInsights.kt).
//
// Looks across everything the person has chosen to log — urges, check-ins, slips, and (optionally) the sleep, mood
// and steps they already track in the rest of the app — and says, in plain words, what lines up with their hard
// moments and what is going well. Everything is computed on the phone from data that never leaves it, and every
// statement needs a minimum amount of evidence behind it: with too little data it says nothing rather than guessing.
// These are patterns in what was logged, never causes.
// ═══════════════════════════════════════════════════════════════════════════════

enum InsightTone { case headsUp, pattern, strength
    var label: String { switch self { case .headsUp: "Heads-up"; case .pattern: "Pattern"; case .strength: "Going well" } }
}

struct LifeInsight: Identifiable, Equatable { let id: String; let tone: InsightTone; let title: String; let body: String }

/// Day-keyed (yyyy-MM-dd) signals from the rest of the app. All optional.
struct LifeSignals {
    var moodByDate: [String: Int] = [:]      // 1…5 from the daily check-in
    var sleepByDate: [String: String] = [:]  // "poor" | "okay" | "great"
    var stepsByDate: [String: Int] = [:]
}

/// Hard moments by weekday (Sunday first) and time window (morning, afternoon, evening, late night).
struct RiskMap: Equatable {
    let cells: [[Int]]
    let total: Int
    var peak: Int { cells.map { $0.max() ?? 0 }.max() ?? 0 }
}

struct WeekBucket: Equatable { let hard: Int; let slips: Int }

struct LifeInsightReport {
    let insights: [LifeInsight]
    /// nil until there are enough hard moments for a map to mean anything.
    let riskMap: RiskMap?
    /// The last eight weeks, oldest first.
    let weeks: [WeekBucket]
    let hardMoments: Int
    let checkInDays: Int
    /// False while there's too little logged for patterns; the screen then explains what to log.
    var enoughData: Bool { hardMoments >= LifeInsights.minMoments || checkInDays >= 10 }
}

enum LifeInsights {
    static let minMoments = 5
    static let windowStart = [5, 12, 17, 21]
    static let windowShort = ["Morning", "Afternoon", "Evening", "Late night"]
    private static let windowPhrase = ["in the morning", "in the afternoon", "in the evening", "late at night"]

    static func windowOf(_ hour: Int) -> Int {
        switch hour { case 5...11: 0; case 12...16: 1; case 17...20: 2; default: 3 }
    }

    private static let triggerWord: [UrgeTrigger: String] = [
        .TIRED: "tired", .LONELY: "lonely", .STRESSED: "stressed", .ANGRY: "angry",
        .BORED: "bored", .DOWN: "down", .ANXIOUS: "anxious", .CELEBRATING: "celebrating",
    ]
    private static let triggerOrder: [UrgeTrigger] = [.TIRED, .LONELY, .STRESSED, .ANGRY, .BORED, .DOWN, .ANXIOUS, .CELEBRATING]

    private struct Moment { let atMs: Int64; let slip: Bool }

    /// Every urge, plus every slip that has no urge logged beside it (a slip is one moment, however it was recorded).
    private static func moments(_ s: FreedomStruggle, _ urges: [UrgeLog]) -> [Moment] {
        let mine = urges.filter { $0.struggleId == s.id }
        var out = mine.map { Moment(atMs: $0.atMs, slip: $0.outcome == .SLIPPED) }
        let slippedAt = mine.filter { $0.outcome == .SLIPPED }.map(\.atMs)
        for r in s.pastRuns where !slippedAt.contains(where: { abs($0 - r.endMs) <= 6 * 3_600_000 }) { out.append(Moment(atMs: r.endMs, slip: true)) }
        return out.sorted { $0.atMs < $1.atMs }
    }

    private static func median(_ values: [Int]) -> Int {
        let v = values.sorted()
        return v.count % 2 == 1 ? v[v.count / 2] : (v[v.count / 2 - 1] + v[v.count / 2]) / 2
    }
    private static func pct(_ n: Int, _ d: Int) -> Int { d == 0 ? 0 : Int((Double(n) * 100 / Double(d)).rounded()) }
    private static func avg(_ a: ArraySlice<Int>) -> Double { a.isEmpty ? 0 : Double(a.reduce(0, +)) / Double(a.count) }

    static func report(_ fs: FreedomState, _ struggleId: String, now: Int64, signals: LifeSignals = LifeSignals(),
                       calendar: Calendar = .current) -> LifeInsightReport {
        guard let s = fs.struggles.first(where: { $0.id == struggleId }) else {
            return LifeInsightReport(insights: [], riskMap: nil, weeks: Array(repeating: WeekBucket(hard: 0, slips: 0), count: 8), hardMoments: 0, checkInDays: 0)
        }
        let dayMs = Freedom.dayMs
        let moments = moments(s, fs.urges)
        let mineCheckIns = fs.checkIns.filter { $0.struggleId == s.id }
        let fmt = DateFormatter(); fmt.calendar = Calendar(identifier: .gregorian); fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = calendar.timeZone; fmt.dateFormat = "yyyy-MM-dd"
        func dateOf(_ ms: Int64) -> String { fmt.string(from: Freedom.date(ms)) }
        func hourOf(_ ms: Int64) -> Int { calendar.component(.hour, from: Freedom.date(ms)) }
        func weekdayOf(_ ms: Int64) -> Int { calendar.component(.weekday, from: Freedom.date(ms)) - 1 }

        // ── Heat map and weekly trend ──
        var cells = Array(repeating: Array(repeating: 0, count: 4), count: 7)
        for m in moments { cells[weekdayOf(m.atMs)][windowOf(hourOf(m.atMs))] += 1 }
        let riskMap = moments.count >= minMoments ? RiskMap(cells: cells, total: moments.count) : nil
        let weeks: [WeekBucket] = (0...7).reversed().map { i in
            let start = now - Int64(i + 1) * 7 * dayMs, end = now - Int64(i) * 7 * dayMs
            let inWeek = moments.filter { $0.atMs > start && $0.atMs <= end }
            return WeekBucket(hard: inWeek.count, slips: inWeek.filter(\.slip).count)
        }

        var headsUps: [LifeInsight] = [], patterns: [LifeInsight] = [], strengths: [LifeInsight] = []
        var byWindow = [0, 0, 0, 0], byDay = Array(repeating: 0, count: 7)
        for m in moments { byWindow[windowOf(hourOf(m.atMs))] += 1; byDay[weekdayOf(m.atMs)] += 1 }

        // ── Heads-up for right now ──
        if moments.count >= minMoments, let w = byWindow.indices.max(by: { byWindow[$0] < byWindow[$1] || (byWindow[$0] == byWindow[$1] && $0 > $1) }),
           byWindow[w] >= 3, byWindow[w] * 100 >= moments.count * 40 {
            let hour = hourOf(now)
            let inIt = windowOf(hour) == w
            let soon = !inIt && (1...3).contains((windowStart[w] - hour + 24) % 24)
            if inIt || soon {
                let day = weekdayOf(now)
                let dayHard = byDay[day] >= 3 && byDay[day] * 100 >= moments.count * 30
                headsUps.append(LifeInsight(id: "heads_up", tone: .headsUp,
                    title: inIt ? "You're in one of your harder stretches" : "A harder stretch is coming up",
                    body: "\(byWindow[w]) of your \(moments.count) hard moments happened \(windowPhrase[w])." +
                        (dayHard ? " \(Freedom.weekdays[day]) are also a harder day for you." : "") +
                        " Decide now what you'll do instead: leave the room, call someone, or tap “I need help now” before it builds."))
            }
        }

        // ── When slips happen ──
        let slips = moments.filter(\.slip)
        if slips.count >= 3 {
            var sw = [0, 0, 0, 0]
            for m in slips { sw[windowOf(hourOf(m.atMs))] += 1 }
            if let top = sw.indices.max(by: { sw[$0] < sw[$1] || (sw[$0] == sw[$1] && $0 > $1) }), sw[top] * 2 >= slips.count {
                patterns.append(LifeInsight(id: "slip_window", tone: .pattern, title: "Your slips cluster \(windowPhrase[top])",
                    body: "\(sw[top]) of your \(slips.count) slips happened \(windowPhrase[top]). That's the stretch to plan for first: change where your phone sleeps, who you're with, or what's within reach."))
            }
        }

        // ── How long runs last ──
        let runs = s.pastRuns.map { Int(max(0, $0.endMs - $0.startMs) / dayMs) }
        if runs.count >= 3 {
            let med = median(runs)
            let cur = s.currentDays(now)
            if med >= 2 && cur >= 1 && (med - 1...med + 1).contains(cur) {
                headsUps.append(LifeInsight(id: "near_wall", tone: .headsUp, title: "You're near where past runs ended",
                    body: "Your earlier clean runs usually lasted about \(med) days, and you're on day \(cur). That stretch has been harder for you, so add support now: check in every day and tell someone you trust."))
            } else if cur >= 3 && cur > med + 1 {
                strengths.append(LifeInsight(id: "past_wall", tone: .strength, title: "You're past where your runs usually ended",
                    body: "Your earlier clean runs usually lasted about \(med) days. You're on day \(cur), further than you've usually gone."))
            }
            if runs.count >= 6 {
                let last = avg(runs.suffix(3)), before = avg(runs.dropLast(3).suffix(3))
                if last >= before * 1.3 && last - before >= 2 {
                    strengths.append(LifeInsight(id: "longer_runs", tone: .strength, title: "Your clean runs are getting longer",
                        body: "Your last three runs averaged \(Int(last.rounded())) days, up from \(Int(before.rounded())) before. That's real progress, even with the slips in between."))
                }
            }
        }

        // ── Triggers ──
        let mineUrges = fs.urges.filter { $0.struggleId == s.id }
        let slippedUrges = mineUrges.filter { $0.outcome == .SLIPPED }.count
        let overallSlipRate = mineUrges.isEmpty ? 0 : Double(slippedUrges) / Double(mineUrges.count)
        let byTrigger: [(UrgeTrigger, [UrgeLog])] = triggerOrder.map { t in (t, mineUrges.filter { $0.triggers.contains(t) }) }.filter { $0.1.count >= 3 }
        // Split up with explicit types: as one chained expression Swift's type checker timed out on it.
        let triggerCounts: [(UrgeTrigger, Int, Int)] = byTrigger.map { (pair: (UrgeTrigger, [UrgeLog])) -> (UrgeTrigger, Int, Int) in
            let slipped: Int = pair.1.filter { $0.outcome == .SLIPPED }.count
            return (pair.0, pair.1.count, slipped)
        }
        let hard: [(UrgeTrigger, Int, Int)] = triggerCounts.filter { (x: (UrgeTrigger, Int, Int)) -> Bool in
            let rate: Double = Double(x.2) / Double(x.1)
            return x.2 >= 2 && rate >= 0.4 && rate >= overallSlipRate + 0.2
        }
        if let best = hard.reduce(nil as (UrgeTrigger, Int, Int)?, { best, x in
            guard let b = best else { return x }
            return Double(x.2) / Double(x.1) > Double(b.2) / Double(b.1) ? x : b
        }) {
            let (t, n, sl) = best
            patterns.append(LifeInsight(id: "trigger_hard", tone: .pattern, title: "Feeling \(triggerWord[t] ?? "") is your hardest trigger",
                body: "You slipped on \(sl) of \(n) urges that came when you were \(triggerWord[t] ?? ""), against \(pct(slippedUrges, mineUrges.count))% of urges overall. Have a plan ready for exactly that feeling."))
        }
        let strong: [(UrgeTrigger, Int, Int)] = byTrigger.map { (pair: (UrgeTrigger, [UrgeLog])) -> (UrgeTrigger, Int, Int) in
            let held: Int = pair.1.filter { $0.outcome != .SLIPPED }.count
            return (pair.0, pair.1.count, held)
        }.filter { (x: (UrgeTrigger, Int, Int)) -> Bool in x.1 >= 4 && x.2 == x.1 }
        if let best = strong.reduce(nil as (UrgeTrigger, Int, Int)?, { best, x in
            guard let b = best else { return x }
            return x.1 > b.1 ? x : b
        }) {
            let (t, n) = (best.0, best.1)
            strengths.append(LifeInsight(id: "trigger_strong", tone: .strength, title: "You hold up well when you're \(triggerWord[t] ?? "")",
                body: "You rode out or reached out on all \(n) urges that came when you were \(triggerWord[t] ?? ""). Whatever you do then is working."))
        }

        // ── Direction of travel (two weeks against the two before) ──
        if s.createdMs <= now - 28 * dayMs {
            let recent = moments.filter { $0.atMs > now - 14 * dayMs && $0.atMs <= now }.count
            let prior = moments.filter { $0.atMs > now - 28 * dayMs && $0.atMs <= now - 14 * dayMs }.count
            if prior >= 3 && recent * 10 <= prior * 7 {
                strengths.append(LifeInsight(id: "fewer", tone: .strength, title: "Fewer hard moments lately",
                    body: "You logged \(recent) in the last two weeks, down from \(prior) in the two weeks before."))
            } else if recent >= 3 && recent * 10 >= prior * 14 && recent - prior >= 2 {
                patterns.append(LifeInsight(id: "more", tone: .pattern, title: "More hard moments lately",
                    body: "You logged \(recent) in the last two weeks, up from \(prior) in the two before. That's information, not failure. Ask what changed — sleep, stress, a new routine — and lean on someone this week."))
            }
        }

        // ── Going quiet ──
        if let firstCheckIn = mineCheckIns.map(\.date).min(), slips.count >= 3 {
            let have = Set(mineCheckIns.map(\.date))
            func dayBefore(_ d: String, _ back: Int) -> String {
                guard let date = fmt.date(from: d), let b = calendar.date(byAdding: .day, value: -back, to: date) else { return d }
                return fmt.string(from: b)
            }
            let judged = slips.map { dateOf($0.atMs) }.filter { dayBefore($0, 2) >= firstCheckIn }
            let quiet = judged.filter { !have.contains(dayBefore($0, 1)) && !have.contains(dayBefore($0, 2)) }.count
            if judged.count >= 3 && quiet * 3 >= judged.count * 2 {
                patterns.append(LifeInsight(id: "quiet", tone: .pattern, title: "Going quiet is a warning sign",
                    body: "\(quiet) of \(judged.count) slips came after two days without a check-in. A thirty-second check-in on a hard day keeps you honest and keeps help close."))
            }
        }

        // ── Sleep, mood and steps ──
        let engaged = Set(mineCheckIns.map(\.date) + moments.map { dateOf($0.atMs) })
        let hardDays = Set(moments.map { dateOf($0.atMs) } + mineCheckIns.filter { $0.status != .FREE }.map(\.date))
        let today = dateOf(now)
        let days = engaged.filter { $0 < today }.sorted()
        func compare(_ flagged: [String], _ others: [String]) -> (Int, Int)? {
            guard flagged.count >= 4, others.count >= 4 else { return nil }
            let a = Double(flagged.filter(hardDays.contains).count) / Double(flagged.count)
            let b = Double(others.filter(hardDays.contains).count) / Double(others.count)
            guard a >= 0.4, a - b >= 0.25 else { return nil }
            return (Int((a * 100).rounded()), Int((b * 100).rounded()))
        }
        let sleepDays = days.filter { signals.sleepByDate[$0] != nil }
        if let ab = compare(sleepDays.filter { signals.sleepByDate[$0] == "poor" }, sleepDays.filter { signals.sleepByDate[$0] != "poor" }) {
            patterns.append(LifeInsight(id: "sleep", tone: .pattern, title: "Rough nights, harder days",
                body: "Hard moments showed up on \(ab.0)% of the days you logged poor sleep, against \(ab.1)% of other days. Sleep is part of this fight. A steady bedtime and the phone out of reach help."))
        }
        let moodDays = days.filter { signals.moodByDate[$0] != nil }
        if let ab = compare(moodDays.filter { (signals.moodByDate[$0] ?? 3) <= 2 }, moodDays.filter { (signals.moodByDate[$0] ?? 3) >= 3 }) {
            patterns.append(LifeInsight(id: "mood", tone: .pattern, title: "Low days, harder days",
                body: "Hard moments showed up on \(ab.0)% of the days you logged a low mood, against \(ab.1)% of other days. When you're low, treat the whole day as higher risk and stay near people."))
        }
        let stepDays = days.filter { (signals.stepsByDate[$0] ?? -1) >= 0 }
        if stepDays.count >= 10 {
            let med = median(stepDays.map { signals.stepsByDate[$0] ?? 0 })
            let low = stepDays.filter { (signals.stepsByDate[$0] ?? 0) < med }
            let high = stepDays.filter { (signals.stepsByDate[$0] ?? 0) >= med }
            if let ab = compare(low, high) {
                let nf = NumberFormatter(); nf.numberStyle = .decimal; nf.locale = Locale(identifier: "en_US")
                patterns.append(LifeInsight(id: "steps", tone: .pattern, title: "Still days, harder days",
                    body: "On days you walked under about \(nf.string(from: NSNumber(value: med)) ?? "\(med)") steps, hard moments showed up on \(ab.0)% of days, against \(ab.1)% on more active days. A walk is one of the quickest ways to break an urge."))
            }
        }

        // ── Other things going right ──
        let reached = mineUrges.filter { $0.outcome == .REACHED_OUT }.count
        if reached >= 2 {
            strengths.append(LifeInsight(id: "reached_out", tone: .strength, title: "You've reached out \(reached) times",
                body: "Telling someone is the hardest step and one of the most effective. Every time counts."))
        }
        let intense = mineUrges.filter { $0.intensity >= 4 }
        let intenseHeld = intense.filter { $0.outcome != .SLIPPED }.count
        if intense.count >= 3 && intenseHeld >= 2 {
            strengths.append(LifeInsight(id: "intense_held", tone: .strength, title: "You've held through the intense ones",
                body: "You rode out or reached out on \(intenseHeld) of \(intense.count) urges you rated 4 or 5 out of 5."))
        }
        let fortnightAgo = dateOf(now - 13 * dayMs)
        let recentCheckIns = mineCheckIns.filter { $0.date >= fortnightAgo && $0.date <= today }.count
        if recentCheckIns >= 7 {
            strengths.append(LifeInsight(id: "steady", tone: .strength, title: "Steady check-ins",
                body: "You've checked in on \(recentCheckIns) of the last 14 days. Showing up honestly is most of the work."))
        }

        let insights = headsUps + patterns.prefix(4) + strengths.prefix(3)
        return LifeInsightReport(insights: insights, riskMap: riskMap, weeks: weeks, hardMoments: moments.count, checkInDays: mineCheckIns.count)
    }
}
