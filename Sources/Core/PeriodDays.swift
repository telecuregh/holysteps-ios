import Foundation

/// Period logging by day, the way Flo, Clue, Natural Cycles and Apple Health keep it. Each day she bled is stored with
/// its flow ("spotting", "light", "medium", "heavy" or "very heavy", by "yyyy-MM-dd"), and the periods are worked out from those days:
/// - A period starts on the first day of light, medium or heavy bleeding. Spotting never starts or lengthens a period
///   (spotting before a period belongs to the cycle before it).
/// - A run of bleeding days ends after at least one full day without light or heavier bleeding.
/// - Bleeding that starts fewer than [CycleLogic.samePeriodDays] (10) days after a period's first day is part of that
///   period, never a new one (Clue's rule), so logging day 2 or 3 never starts the cycle over.
/// Period starts logged before days were kept (start only) stay as they are: no bleeding days are made up for them.
/// The Android app follows the same rules and numbers.
enum PeriodDays {
    /// The flows, lightest first: the stored values.
    static let flows = ["spotting", "light", "medium", "heavy", "very heavy"]
    static let defaultFlow = "medium"

    /// Light, medium, heavy or very heavy: bleeding that counts as a period day. Spotting doesn't.
    static func isBleeding(_ flow: String?) -> Bool { flow == "light" || flow == "medium" || flow == "heavy" || flow == "very heavy" }

    struct Period: Equatable {
        /// The first light-or-heavier day.
        let start: Date
        /// The last light-or-heavier day that belongs to it.
        let lastDay: Date
        /// Days from start to lastDay, both counted.
        let length: Int
        /// How many of those days were logged as light or heavier.
        let loggedDays: Int
    }

    // MARK: Day keys

    private static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    private static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return String(repeating: "0", count: max(0, width - s.count)) + s
    }

    /// The same "yyyy-MM-dd" key as AppStore.dayKey, made without a DateFormatter (the calendar draws hundreds of days).
    static func key(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return pad(p.year ?? 0, 4) + "-" + pad(p.month ?? 0, 2) + "-" + pad(p.day ?? 0, 2)
    }

    /// The start of the day a key names, in the phone's time zone.
    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            .map { Calendar.current.startOfDay(for: $0) }
    }

    private static func day(_ d: Date) -> Date { Calendar.current.startOfDay(for: d) }

    /// The light-or-heavier days, oldest first.
    static func bleedingDays(_ days: [String: String]) -> [Date] {
        Array(Set(days.compactMap { isBleeding($0.value) ? date($0.key) : nil })).sorted()
    }

    /// Only real days and known flows, nothing after today.
    static func cleaned(_ days: [String: String], today: Date = Date()) -> [String: String] {
        let last = key(today)
        return days.filter { flows.contains($0.value) && $0.key <= last && date($0.key).map(key) == $0.key }
    }

    // MARK: Periods

    /// The periods in the logged days, oldest first. A run that begins on a start she confirmed as a new period
    /// ([confirmed], day keys) is never folded into the one before it, however soon it came.
    static func periods(_ days: [String: String], confirmed: Set<String> = []) -> [Period] {
        // Runs of light-or-heavier days: one full day without such bleeding ends a run.
        var runs: [(start: Date, last: Date, count: Int)] = []
        for d in bleedingDays(days) {
            if let r = runs.last, CycleLogic.days(r.last, d) == 1 {
                runs[runs.count - 1] = (r.start, d, r.count + 1)
            } else {
                runs.append((d, d, 1))
            }
        }
        // A run that starts fewer than 10 days after the period before it started is still that period.
        var out: [Period] = []
        for r in runs {
            if let p = out.last, CycleLogic.days(p.start, r.start) < CycleLogic.samePeriodDays, !confirmed.contains(key(r.start)) {
                let last = max(p.lastDay, r.last)
                out[out.count - 1] = Period(start: p.start, lastDay: last, length: CycleLogic.days(p.start, last) + 1,
                                            loggedDays: p.loggedDays + r.count)
            } else {
                out.append(Period(start: r.start, lastDay: r.last, length: CycleLogic.days(r.start, r.last) + 1, loggedDays: r.count))
            }
        }
        return out
    }

    /// Whether a light-or-heavier day is less than 10 days from [start], before or after it.
    private static func near(_ start: Date, _ bleeding: [Date]) -> Bool {
        bleeding.contains { abs(CycleLogic.days(start, $0)) < CycleLogic.samePeriodDays }
    }

    /// Period starts: the ones the logged days give, and every start logged the old way (start only) that no logged
    /// bleeding day is near, merged the usual way (CycleLogic.mergeStarts). Sorted.
    static func starts(_ days: [String: String], legacyStarts: [Date], confirmed: Set<String> = []) -> [Date] {
        let bleeding = bleedingDays(days)
        let kept = legacyStarts.filter { !near(day($0), bleeding) && !beforeConfirmed(day($0), confirmed) }
        return merge(periods(days, confirmed: confirmed).map(\.start) + kept, confirmed: confirmed)
    }

    /// Whether a confirmed new start comes 1–9 days after [start]: a start logged the old way that close before a
    /// confirmed one was a guess (onboarding, or the old start-only log) and gives way to it.
    static func beforeConfirmed(_ start: Date, _ confirmed: Set<String>) -> Bool {
        confirmed.compactMap(date).contains { (1..<CycleLogic.samePeriodDays).contains(CycleLogic.days(start, $0)) }
    }

    /// CycleLogic.mergeStarts, except a confirmed start is always kept.
    static func merge(_ starts: [Date], confirmed: Set<String>) -> [Date] {
        var out: [Date] = []
        for s in Set(starts.map(day)).sorted() {
            if let prev = out.last, CycleLogic.days(prev, s) < CycleLogic.samePeriodDays, !confirmed.contains(key(s)) { continue }
            out.append(s)
        }
        return out
    }

    /// When marking [d] with real flow would quietly fold it into a period that started 2–9 days before it (and it
    /// isn't next to a bleeding day), the app asks "Is this a new period?". Returns how many days after that start it
    /// is, and the start; nil when there's nothing to ask.
    static func newPeriodQuestion(_ d: Date, days: [String: String], starts: [Date], confirmed: Set<String> = []) -> (daysAfter: Int, start: Date)? {
        let t = day(d)
        if confirmed.contains(key(t)) { return nil }
        if isBleeding(days[key(t)]) || isBleeding(days[key(CycleLogic.plus(t, -1))]) || isBleeding(days[key(CycleLogic.plus(t, 1))]) { return nil }
        guard let s = starts.map(day).filter({ $0 < t }).max() else { return nil }
        let n = CycleLogic.days(s, t)
        return (2..<CycleLogic.samePeriodDays).contains(n) ? (n, s) : nil
    }

    /// The starts in [starts] that were logged the old way (start only): no logged bleeding day is near them.
    static func legacyStarts(days: [String: String], starts: [Date], confirmed: Set<String> = []) -> [Date] {
        let bleeding = bleedingDays(days)
        return merge(starts, confirmed: confirmed).filter { !near($0, bleeding) && !beforeConfirmed($0, confirmed) }
    }

    /// Her usual period length: the average of her last 6 finished periods with at least 2 logged days, rounded, 2…10.
    /// A period still going (bleeding today or yesterday) isn't finished. With none, [fallback].
    static func learnedPeriodLength(_ periods: [Period], fallback: Int, today: Date = Date()) -> Int {
        let finished = periods.filter { $0.loggedDays >= 2 && CycleLogic.days($0.lastDay, today) >= 2 }
        let last = finished.sorted { $0.start < $1.start }.suffix(6)
        guard !last.isEmpty else { return fallback }
        let average = Double(last.map(\.length).reduce(0, +)) / Double(last.count)
        return min(10, max(2, Int(average.rounded())))
    }

    /// The days to mark for a period starting on [start]: start through start + periodLength - 1, never after today.
    static func prefill(start: Date, periodLength: Int, today: Date = Date()) -> [Date] {
        let s = day(start), t = day(today)
        guard s <= t else { return [] }
        return (0..<max(1, periodLength)).map { CycleLogic.plus(s, $0) }.filter { $0 <= t }
    }

    /// Starts logged the old way that a light-or-heavier day now falls near become that period's days (start through
    /// her period length, never after today, without changing a day already logged), so the period keeps its first day.
    /// Returns the days and the old-way starts still left.
    static func absorbLegacy(_ days: [String: String], legacy: [Date], periodLength: Int, today: Date = Date(),
                             confirmed: Set<String> = []) -> (days: [String: String], legacy: [Date]) {
        var out = days
        var kept: [Date] = []
        let bleeding = bleedingDays(days)
        for s in legacy {
            if beforeConfirmed(day(s), confirmed) { continue }   // gives way to the new period she confirmed
            guard near(day(s), bleeding) else { kept.append(s); continue }
            for d in prefill(start: s, periodLength: periodLength, today: today) where out[key(d)] == nil { out[key(d)] = defaultFlow }
        }
        return (out, kept)
    }

    /// Whether she is on her period today: a logged period whose last bleeding day is today or yesterday (it may go on),
    /// or, for a start logged the old way, fewer than her period length days ago.
    static func isOnPeriod(days: [String: String], starts: [Date], periodLength: Int, today: Date = Date(), confirmed: Set<String> = []) -> Bool {
        let t = day(today)
        guard let last = starts.map(day).filter({ $0 <= t }).max() else { return false }
        if let p = periods(days, confirmed: confirmed).last(where: { CycleLogic.days($0.start, last) == 0 }) {
            return CycleLogic.days(p.lastDay, t) <= 1
        }
        return CycleLogic.days(last, t) < max(1, periodLength)
    }

    // MARK: The editor's working copy

    /// What the Period days editor changes before Save: the days, and the old-way starts not yet turned into days.
    struct Draft: Equatable {
        var days: [String: String]
        var legacy: [Date]
        var periodLength: Int
        var today: Date
        /// Starts she confirmed as a new period (day keys).
        var confirmed: Set<String>
        /// What the last tap that marked a day changed, so tapping that day off again returns exactly to before it
        /// (the days it filled in and the old-way period it turned into days come back off too).
        struct Snapshot: Equatable { let key: String; let days: [String: String]; let legacy: [Date]; let confirmed: Set<String> }
        private(set) var lastMark: Snapshot?

        init(days: [String: String], legacy: [Date], periodLength: Int, today: Date = Date(), confirmed: Set<String> = []) {
            self.confirmed = confirmed
            self.days = days
            self.legacy = legacy.map { Calendar.current.startOfDay(for: $0) }
            self.periodLength = max(1, periodLength)
            self.today = Calendar.current.startOfDay(for: today)
        }

        /// The days shown for each start logged the old way (start + period length, never after today), by key.
        var legacyShown: [String: Date] {
            var out: [String: Date] = [:]
            for s in legacy {
                for d in PeriodDays.prefill(start: s, periodLength: periodLength, today: today) { out[PeriodDays.key(d)] = s }
            }
            return out
        }

        /// Turns a start logged the old way into its days, as shown.
        mutating func convert(_ start: Date) {
            for d in PeriodDays.prefill(start: start, periodLength: periodLength, today: today) where days[PeriodDays.key(d)] == nil {
                days[PeriodDays.key(d)] = PeriodDays.defaultFlow
            }
            legacy.removeAll { CycleLogic.days($0, start) == 0 }
        }

        /// Old-way starts a light-or-heavier day now falls near become their days (as Save would do).
        private mutating func absorb() {
            let r = PeriodDays.absorbLegacy(days, legacy: legacy, periodLength: periodLength, today: today, confirmed: confirmed)
            days = r.days
            legacy = r.legacy
        }

        /// Whether a light-or-heavier [d] begins a period of its own: no other such day within 9 days before or after it.
        func startsNewPeriod(_ d: Date) -> Bool {
            let k = PeriodDays.key(d)
            return !PeriodDays.bleedingDays(days.filter { $0.key != k }).contains { abs(CycleLogic.days(d, $0)) < CycleLogic.samePeriodDays }
        }

        /// A tap on a day: marks it with [flow], or clears it if it was marked. A day shown from an old-way start turns
        /// that period into its days first. Marking the first day of a new period also marks the days after it, up to
        /// her period length and never after today (Flo-style); each can be tapped off again. No future days.
        /// [newPeriod]: she said yes to "Is this a new period?", so this day starts one of its own.
        mutating func tap(_ date: Date, flow: String, newPeriod: Bool = false) {
            let d = Calendar.current.startOfDay(for: date)
            guard d <= today, PeriodDays.flows.contains(flow) else { return }
            let k = PeriodDays.key(d)
            if days[k] != nil, let m = lastMark, m.key == k {
                days = m.days; legacy = m.legacy; confirmed = m.confirmed; lastMark = nil
                return
            }
            let before = Snapshot(key: k, days: days, legacy: legacy, confirmed: confirmed)
            if let s = legacyShown[k] { convert(s) }
            if days[k] != nil { days[k] = nil; confirmed.remove(k); lastMark = nil; return }
            lastMark = before
            days[k] = flow
            guard PeriodDays.isBleeding(flow) else { return }
            if newPeriod { confirmed.insert(k) }
            absorb()
            if newPeriod || startsNewPeriod(d) {
                for x in PeriodDays.prefill(start: d, periodLength: periodLength, today: today).dropFirst() where days[PeriodDays.key(x)] == nil {
                    days[PeriodDays.key(x)] = PeriodDays.defaultFlow
                }
            }
        }

        /// The question to ask before marking [date] (see PeriodDays.newPeriodQuestion).
        func newPeriodQuestion(_ date: Date) -> (daysAfter: Int, start: Date)? {
            PeriodDays.newPeriodQuestion(date, days: days, starts: starts, confirmed: confirmed)
        }

        /// Long-press "Remove this period" on a period logged earlier by its first day.
        mutating func removeLegacy(_ start: Date) { legacy.removeAll { CycleLogic.days($0, start) == 0 } }

        /// The flow chooser: sets [date]'s flow (marking it if it wasn't). No future days.
        mutating func setFlow(_ flow: String, on date: Date) {
            let d = Calendar.current.startOfDay(for: date)
            guard d <= today, PeriodDays.flows.contains(flow) else { return }
            let k = PeriodDays.key(d)
            if let s = legacyShown[k] { convert(s) }
            days[k] = flow
            if PeriodDays.isBleeding(flow) { absorb() }
        }

        /// The period starts these days and old-way starts give.
        var starts: [Date] { PeriodDays.starts(days, legacyStarts: legacy, confirmed: confirmed) }
    }
}

// MARK: - One source of truth

/// Everything about her periods, worked out in one step from three things she logged: the days she bled (`days`),
/// the starts she confirmed as a new period (`confirmed`) and the starts logged the old way, start only (`legacy`).
/// `starts`, `cycleLength` and `periodLength` are never set on their own: `apply` derives them, so a mistake and its
/// correction always land on the same state, saving twice changes nothing, and nothing in the future is kept.
struct CycleState: Equatable {
    var days: [String: String] = [:]
    var confirmed: Set<String> = []
    var legacy: [Date] = []
    private(set) var starts: [Date] = []
    private(set) var cycleLength = 28
    private(set) var periodLength = 5

    init(days: [String: String] = [:], confirmed: Set<String> = [], legacy: [Date] = [], starts: [Date] = [],
         cycleLength: Int = 28, periodLength: Int = 5) {
        self.days = days; self.confirmed = confirmed; self.legacy = legacy; self.starts = starts
        self.cycleLength = min(90, max(15, cycleLength)); self.periodLength = min(10, max(2, periodLength))
    }

    /// What was saved, read back safely: unknown days and flows, future days and dates, and confirmations without a
    /// bleeding day are dropped, and the starts are worked out again. [savedStarts] are the starts saved before the
    /// legacy list existed: with no [legacy] saved, the ones no logged day explains become it.
    static func load(days: [String: String], confirmed: [String], legacy: [String]?, savedStarts: [Date],
                     cycleLength: Int, periodLength: Int, today: Date = Date()) -> CycleState {
        let t = Calendar.current.startOfDay(for: today)
        let clean = PeriodDays.cleaned(days, today: t)
        let conf = Set(confirmed).filter { PeriodDays.isBleeding(clean[$0]) }
        let legacyDates = legacy.map { $0.compactMap(PeriodDays.date) }
            ?? PeriodDays.legacyStarts(days: clean, starts: savedStarts.filter { $0 <= today }, confirmed: conf)
        var s = CycleState(days: clean, confirmed: conf, legacy: [], starts: [], cycleLength: cycleLength, periodLength: periodLength)
        s.legacy = legacyDates
        s.derive(today: t, keepCycleLength: true)
        return s
    }

    /// The one step. Saves [days] (and the legacy starts and confirmations given, or the ones already here), turns an
    /// old-way start that new bleeding falls near into its days, and works out the starts (the last 24), the cycle
    /// length (only when the starts changed) and her period length. Returns the starts of periods that are new.
    @discardableResult
    mutating func apply(days newDays: [String: String], legacy newLegacy: [Date]? = nil, confirmed newConfirmed: Set<String>? = nil,
                        today: Date = Date()) -> [Date] {
        let t = Calendar.current.startOfDay(for: today)
        let old = starts
        let clean = PeriodDays.cleaned(newDays, today: t)
        let conf = (newConfirmed ?? confirmed).filter { PeriodDays.isBleeding(clean[$0]) }
        let r = PeriodDays.absorbLegacy(clean, legacy: (newLegacy ?? legacy).filter { $0 <= t }, periodLength: periodLength, today: t, confirmed: conf)
        days = r.days
        confirmed = conf
        legacy = r.legacy
        derive(today: t, keepCycleLength: false)
        return starts.filter { s in
            conf.contains(PeriodDays.key(s)) ? !old.contains { CycleLogic.days($0, s) == 0 }
                : !old.contains { abs(CycleLogic.days($0, s)) < CycleLogic.samePeriodDays }
        }
    }

    private mutating func derive(today t: Date, keepCycleLength: Bool) {
        // Old-way starts that are explained by logged days, give way to a confirmed start, or repeat each other go.
        let bleeding = PeriodDays.bleedingDays(days)
        legacy = PeriodDays.merge(legacy.map { Calendar.current.startOfDay(for: $0) }.filter { $0 <= t }, confirmed: [])
            .filter { s in !bleeding.contains { abs(CycleLogic.days(s, $0)) < CycleLogic.samePeriodDays } && !PeriodDays.beforeConfirmed(s, confirmed) }
        let next = Array(PeriodDays.starts(days, legacyStarts: legacy, confirmed: confirmed).filter { $0 <= t }.suffix(24))
        if next != starts {
            if !keepCycleLength { cycleLength = CycleLogic.predictedLength(next, fallback: cycleLength) }
            starts = next
        }
        cycleLength = min(90, max(15, cycleLength))
        periodLength = min(10, max(2, PeriodDays.learnedPeriodLength(PeriodDays.periods(days, confirmed: confirmed), fallback: periodLength, today: t)))
    }

    /// The Flow today slider: one day's flow (nil clears it). [newPeriod]: she said yes to "Is this a new period?".
    @discardableResult
    mutating func setFlow(_ flow: String?, on date: Date, newPeriod: Bool = false, today: Date = Date()) -> [Date] {
        guard Calendar.current.startOfDay(for: date) <= Calendar.current.startOfDay(for: today) else { return [] }
        var d = days, c = confirmed
        let k = PeriodDays.key(date)
        d[k] = flow?.lowercased()
        if newPeriod && PeriodDays.isBleeding(d[k]) { c.insert(k) } else if d[k] == nil { c.remove(k) }
        return apply(days: d, confirmed: c, today: today)
    }

    /// A period that started on [date] (Apple Health, a Flo or Clue file): its days marked, [length] or her usual
    /// period length, never after today. A day of a period already logged only marks itself.
    @discardableResult
    mutating func logPeriodStart(_ date: Date, length: Int? = nil, today: Date = Date()) -> [Date] {
        let day = Calendar.current.startOfDay(for: date)
        guard day <= Calendar.current.startOfDay(for: today) else { return [] }
        var d = days
        if starts.contains(where: { (0..<CycleLogic.samePeriodDays).contains(CycleLogic.days($0, day)) }) {
            if !PeriodDays.isBleeding(d[PeriodDays.key(day)]) { d[PeriodDays.key(day)] = PeriodDays.defaultFlow }
        } else {
            for (i, x) in PeriodDays.prefill(start: day, periodLength: length ?? periodLength, today: today).enumerated() {
                let k = PeriodDays.key(x)
                if d[k] == nil || (i == 0 && !PeriodDays.isBleeding(d[k])) { d[k] = PeriodDays.defaultFlow }
            }
        }
        return apply(days: d, today: today)
    }

    /// Removes the period that started on [start]: every day logged from its first to its last, its confirmation, or the
    /// old-way start.
    mutating func removePeriod(_ start: Date, today: Date = Date()) {
        let s = Calendar.current.startOfDay(for: start)
        var d = days
        if let p = PeriodDays.periods(days, confirmed: confirmed).first(where: { CycleLogic.days($0.start, s) == 0 }) {
            for k in d.keys { if let x = PeriodDays.date(k), x >= p.start, x <= p.lastDay { d[k] = nil } }
        }
        apply(days: d, legacy: legacy.filter { CycleLogic.days($0, s) != 0 }, confirmed: confirmed.subtracting([PeriodDays.key(s)]), today: today)
    }

    /// A start logged the old way (setup's "When did your last period start?").
    mutating func setLegacyStart(_ date: Date, today: Date = Date()) {
        apply(days: days, legacy: legacy + [Calendar.current.startOfDay(for: date)], today: today)
    }

    /// Delete my cycle data. The cycle and period lengths she entered stay as settings.
    mutating func eraseAll() {
        days = [:]; confirmed = []; legacy = []; starts = []
    }

    /// The next period's prediction, or nil with nothing logged.
    func prediction(today: Date = Date()) -> CycleLogic.Prediction? {
        guard let last = starts.last, !CycleLogic.isStale(lastStart: last, length: cycleLength, today: today) else { return nil }
        return CycleLogic.predict(lastStart: last, length: cycleLength, periodLength: periodLength, today: today)
    }

    func newPeriodQuestion(on date: Date) -> (daysAfter: Int, start: Date)? {
        PeriodDays.newPeriodQuestion(date, days: days, starts: starts, confirmed: confirmed)
    }

    func isOnPeriod(today: Date = Date()) -> Bool {
        PeriodDays.isOnPeriod(days: days, starts: starts, periodLength: periodLength, today: today, confirmed: confirmed)
    }
}
