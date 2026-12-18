import Foundation

// The "Today" card (TODAY-SPEC.md, owner-approved Dec 18, 2026): one card at the top of Home with three linked steps for
// the day (Word or Thought, Walk, Care). Everything is worked out on this phone from what is already on it: no new
// permission, nothing sent anywhere, no AI call. This file is the pure part, shared word for word with Android and the
// web app (same rules, same order, same test vectors V1 to V11 in Tests/Unit/TodayPlanTests.swift). Foundation only.

enum TodayMode: String, Equatable { case faith, wellness }

/// The four plans, by the names the spec uses (the same raw values as `Plan`).
enum TodayAccess: String, CaseIterable, Hashable { case faith, fitness, cycle, wellness }

enum TodayCyclePhase: String, Equatable { case menstrual, follicular, ovulation, luteal }

enum TodaySeason: String, Equatable { case advent, lent }

struct TodayReading: Equatable {
    enum Kind: String, Equatable { case plan, devotional }
    var kind: Kind
    var id: String
    var nextDay: Int
}

struct TodayInput: Equatable {
    /// The local calendar day, "yyyy-MM-dd".
    var date: String
    /// 1...366.
    var dayOfYear: Int
    var mode: TodayMode = .faith
    var teen = false
    /// A Kids Profile is open: no card at all.
    var kids = false
    /// The plans open now (a running free week opens all four).
    var access: Set<TodayAccess> = []
    /// A free week is running now.
    var freeWeek = false
    /// This account has had a free week and it has ended.
    var freeWeekEnded = false
    /// Minutes walked on each of the last 7 days, oldest first. Missing data is all zeros.
    var walkMinutesLast7: [Double] = []
    var readingInProgress: TodayReading? = nil
    /// nil when Cycle isn't used (or a teen hasn't set it). Only ever worked out from dates the person logged, and used
    /// only to pick a Care text tip.
    var cyclePhase: TodayCyclePhase? = nil
    /// Last night, only when a watch or Health source already gives it.
    var sleepHours: Double? = nil
    var season: TodaySeason? = nil
    /// The person's sex, when it is saved as female (only the upsell rule reads it).
    var female = false
}

struct TodayWord: Equatable {
    enum Kind: String, Equatable { case reading, verse, thought }
    enum Audio: String, Equatable { case full, sample, none }
    var kind: Kind
    var refId: String
    var audio: Audio
}

struct TodayWalk: Equatable {
    enum Pace: String, Equatable { case easy, steady }
    var minutes: Int
    var pace: Pace
    var adaptive: Bool
}

struct TodayCare: Equatable {
    enum Matched: String, Equatable { case cycle, sleep, general }
    var tipId: String
    var matched: Matched
}

struct TodayUpsell: Equatable {
    enum Plan: String, Equatable { case faith, fitness, cycle, complete }
    var plan: Plan
    var lineId: String
}

struct TodayPlan: Equatable {
    var word: TodayWord
    var walk: TodayWalk
    var care: TodayCare
    var upsell: TodayUpsell?
}

/// The day's plan, or nil in a Kids Profile (no card). Pure: the same input always gives the same plan.
func buildToday(_ input: TodayInput) -> TodayPlan? {
    if input.kids { return nil }
    let access = input.access
    let doy = input.dayOfYear
    let sunday = TodayDates.isSunday(input.date)

    // 1. Word.
    let kind: TodayWord.Kind
    let refId: String
    if input.mode == .wellness {
        kind = .thought
        refId = "thought-\(TodayDates.mod(doy, 30))"
    } else if let r = input.readingInProgress {
        kind = .reading
        refId = "\(r.id):\(r.nextDay)"
    } else {
        kind = .verse
        refId = "votd-\(doy)"
    }
    let hasAudioPlan = input.mode == .wellness ? !access.isEmpty : access.contains(.faith)
    let audio: TodayWord.Audio = hasAudioPlan ? .full : (sunday ? .sample : .none)

    // 2. Walk.
    var minutes = 10
    let adaptive = access.contains(.fitness)
    if adaptive { minutes = TodayWalkRule.minutes(input.walkMinutesLast7) }
    let shortNight = (input.sleepHours.map { $0 < 6 } ?? false) && (access.contains(.fitness) || access.contains(.wellness))
    var pace = TodayWalk.Pace.steady
    if shortNight {
        minutes = min(minutes, 15)
        pace = .easy
    }
    // The cycle phase never changes the walk (patent and legal check, Dec 18): it only picks a Care text tip below.

    // 3. Care.
    let care: TodayCare
    if access.contains(.cycle), let p = input.cyclePhase {
        // Teens get their own list (nothing about fertility in it).
        care = TodayCare(tipId: "\(input.teen ? "teen-cycle" : "cycle")-\(p.rawValue)-\(TodayDates.mod(doy, 3))", matched: .cycle)
    } else if shortNight {
        care = TodayCare(tipId: "sleep-\(TodayDates.mod(doy, 3))", matched: .sleep)
    } else {
        care = TodayCare(tipId: "general-\(TodayDates.mod(doy, 14))", matched: .general)
    }

    // 4. Upsell: only after a free week has ended, never while one runs, never in Teen Mode, never with all four plans.
    var upsell: TodayUpsell? = nil
    if !input.teen, !input.freeWeek, input.freeWeekEnded, !access.isSuperset(of: TodayAccess.allCases) {
        let missing = [TodayAccess.faith, .fitness, .cycle].filter { !access.contains($0) }.count
        if !access.contains(.fitness) {
            upsell = TodayUpsell(plan: .fitness, lineId: "walk-adapts")
        } else if !access.contains(.faith), input.mode == .faith {
            upsell = TodayUpsell(plan: .faith, lineId: "word-audio")
        } else if input.female, !access.contains(.cycle) {
            upsell = TodayUpsell(plan: .cycle, lineId: "care-matches")
        } else if missing >= 2 {
            upsell = TodayUpsell(plan: .complete, lineId: "all-three")
        }
    }

    return TodayPlan(word: TodayWord(kind: kind, refId: refId, audio: audio),
                     walk: TodayWalk(minutes: minutes, pace: pace, adaptive: adaptive),
                     care: care, upsell: upsell)
}

enum TodayWalkRule {
    /// The adaptive target: the 7-day mean times 1.1, to the nearest 5, kept within 10...45. All zeros give 10.
    static func minutes(_ last7: [Double]) -> Int {
        var days = Array(last7.suffix(7)).map { $0.isFinite && $0 > 0 ? $0 : 0 }
        while days.count < 7 { days.insert(0, at: 0) }
        let avg = days.reduce(0, +) / 7.0
        let target = avg * 1.1
        let rounded = Int((target / 5.0).rounded(.toNearestOrAwayFromZero)) * 5
        return min(45, max(10, rounded))
    }
}

/// Calendar days as plain "yyyy-MM-dd" text (no time zone: every day here is already the phone's local day).
enum TodayDates {
    static func mod(_ a: Int, _ n: Int) -> Int { ((a % n) + n) % n }

    /// Days since 1970-01-01, or nil when the text isn't a day.
    static func ordinal(_ day: String) -> Int? {
        let p = day.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard p.count == 3, let y0 = p[0], let m0 = p[1], let d = p[2], (1...12).contains(m0), (1...31).contains(d) else { return nil }
        var y = y0, m = m0
        if m <= 2 { y -= 1; m += 12 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m - 3) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    /// The day `ordinal` days after 1970-01-01, as "yyyy-MM-dd".
    static func day(_ ordinal: Int) -> String {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        let year = y < 10 ? "000\(y)" : y < 100 ? "00\(y)" : y < 1000 ? "0\(y)" : "\(y)"
        return "\(year)-\(two(m))-\(two(d))"
    }

    /// The day `days` after (or before) `day`; the same text back when it isn't a day.
    static func shift(_ day: String, _ days: Int) -> String {
        guard let o = ordinal(day) else { return day }
        return self.day(o + days)
    }

    /// 1970-01-01 was a Thursday, so Sunday is every ordinal that is 3 more than a multiple of 7.
    static func isSunday(_ day: String) -> Bool {
        guard let o = ordinal(day) else { return false }
        return mod(o, 7) == 3
    }

    /// 1...366 for a day, or nil when the text isn't a day.
    static func dayOfYear(_ day: String) -> Int? {
        guard let o = ordinal(day), let first = ordinal(String(day.prefix(while: { $0 != "-" })) + "-01-01") else { return nil }
        return o - first + 1
    }
}

// MARK: Ticks and the streak (kept on this phone only)

enum TodayStep: String, CaseIterable, Equatable { case word, walk, care }

/// One day's ticks. `completedAt` (ms) is set at the moment the third step is ticked.
struct TodayDay: Codable, Equatable {
    var wordDone = false
    var walkDone = false
    var careDone = false
    var completedAt: Int64? = nil
    /// The minutes the person chose for today's walk, when they changed the suggestion.
    var walkMinutes: Int? = nil

    var complete: Bool { wordDone && walkDone && careDone }
    func done(_ s: TodayStep) -> Bool {
        switch s { case .word: wordDone; case .walk: walkDone; case .care: careDone }
    }
}

enum TodayProgress {
    /// How many days of ticks are kept (enough for a year's streak).
    static let keepDays = 400

    struct Change: Equatable {
        /// The step went from not done to done.
        var ticked = false
        /// This tick was the day's third: the day is complete now.
        var completed = false
    }

    /// Ticks one step for `day`. Ticking a step that is already done changes nothing (so nothing is counted twice).
    @discardableResult
    static func tick(_ days: inout [String: TodayDay], day: String, step: TodayStep, nowMs: Int64) -> Change {
        var d = days[day] ?? TodayDay()
        guard !d.done(step) else { return Change() }
        switch step {
        case .word: d.wordDone = true
        case .walk: d.walkDone = true
        case .care: d.careDone = true
        }
        var change = Change(ticked: true, completed: false)
        if d.complete, d.completedAt == nil {
            d.completedAt = nowMs
            change.completed = true
        }
        days[day] = d
        return change
    }

    /// The walk's minutes can be changed by the person for the day: 5 to 60, in steps of 5.
    static let walkRange = 5...60
    static let walkStep = 5

    /// The minutes today's walk asks for: the person's own choice when they made one, else the suggestion.
    static func walkMinutes(_ day: TodayDay?, suggested: Int) -> Int { day?.walkMinutes ?? suggested }

    /// One step up or down from `current` (`steps` is +1 or -1), on the 5-minute grid and inside 5...60.
    static func adjusted(_ current: Int, steps: Int) -> Int {
        let onGrid = Int((Double(current) / Double(walkStep)).rounded()) * walkStep
        return min(walkRange.upperBound, max(walkRange.lowerBound, onGrid + steps * walkStep))
    }

    /// Saves the person's choice for `day`. Returns false when nothing changed.
    @discardableResult
    static func setWalkMinutes(_ days: inout [String: TodayDay], day: String, minutes: Int) -> Bool {
        let m = min(walkRange.upperBound, max(walkRange.lowerBound, minutes))
        var d = days[day] ?? TodayDay()
        guard d.walkMinutes != m else { return false }
        d.walkMinutes = m
        days[day] = d
        return true
    }

    /// The walk ticks itself once today's recorded walking reaches the day's target.
    static func walkReached(minutesToday: Double, target: Int) -> Bool { target > 0 && minutesToday >= Double(target) }

    /// Days in a row with all three steps done. Today counts once it is done; until then the run that ended
    /// yesterday still shows. A skipped day ends the run.
    static func streak(_ days: [String: TodayDay], today: String) -> Int {
        guard let start = TodayDates.ordinal(today) else { return 0 }
        var o = start
        if days[today]?.complete != true { o -= 1 }
        var n = 0
        while days[TodayDates.day(o)]?.complete == true {
            n += 1
            o -= 1
        }
        return n
    }

    /// Drops days older than `keepDays` before `today` (and anything that isn't a day).
    static func pruned(_ days: [String: TodayDay], today: String) -> [String: TodayDay] {
        guard let t = TodayDates.ordinal(today) else { return days }
        return days.filter { k, _ in
            guard let o = TodayDates.ordinal(k) else { return false }
            return o > t - keepDays && o <= t + 1
        }
    }
}

/// The usage events' fixed ids (TODAY-SPEC "Usage events"): a name and nothing else, never any content.
enum TodayEvent: String, CaseIterable {
    case open = "today_open"
    case wordDone = "today_word_done"
    case walkDone = "today_walk_done"
    case careDone = "today_care_done"
    case complete = "today_complete"
    case upsellShown = "today_upsell_shown"
    case upsellTap = "today_upsell_tap"

    static func done(_ step: TodayStep) -> TodayEvent {
        switch step { case .word: .wordDone; case .walk: .walkDone; case .care: .careDone }
    }
}
