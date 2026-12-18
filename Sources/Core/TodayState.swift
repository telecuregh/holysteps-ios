import Foundation

// The Today card's state and inputs (TODAY-SPEC.md). Everything is on this phone: the ticks and the streak are kept in
// the app's own sealed settings (UserDefaults.hs, which the person's own backup includes), and the inputs are read from
// what the app already has (recorded walks, the devotional in progress, the cycle log, last night's sleep from Apple
// Health when it is already connected, the plans open now). No new permission, nothing sent anywhere.

/// The free week, as the Today card needs it: running now, or over. The App Store only lists the free week while it
/// runs, so the card keeps its end (this phone only, with the other plan state that backups leave out) to know later
/// that it has ended.
enum TodayFreeWeek {
    /// Starts with "trial", so backups leave it out like the rest of this phone's plan state (Backup.skipKey).
    static let endKey = "trial.todayFreeWeekEnd"

    /// Pure (tested): the end to keep, and whether a free week has ended. `liveEndMs` is the end the plan gate reports
    /// now (nil when it reports none); `savedEndMs` is the one kept earlier (0 when none).
    static func resolve(savedEndMs: Int64, liveEndMs: Int64?, nowMs: Int64) -> (keep: Int64, ended: Bool) {
        let keep = max(savedEndMs, liveEndMs ?? 0)
        return (keep, keep > 0 && nowMs >= keep)
    }
}

enum TodayWalkMinutes {
    /// Pure (tested): minutes walked on each of the 7 days before `today` (oldest first), and today's own minutes,
    /// from recorded walks as (local day, seconds on the move).
    static func last7(_ walks: [(day: String, seconds: Int)], today: String) -> (last7: [Double], today: Double) {
        var byDay: [String: Int] = [:]
        for w in walks where w.seconds > 0 { byDay[w.day, default: 0] += w.seconds }
        let days = (1...7).reversed().map { TodayDates.shift(today, -$0) }
        return (days.map { Double(byDay[$0] ?? 0) / 60.0 }, Double(byDay[today] ?? 0) / 60.0)
    }
}

/// The ticks for each day and the streak, kept on this phone. Changed only on the main actor.
@MainActor
final class TodayStore: ObservableObject {
    static let shared = TodayStore()

    static let daysKey = "todayCard.days"
    static let openDayKey = "todayCard.openDay"
    static let upsellDayKey = "todayCard.upsellDay"

    @Published private(set) var days: [String: TodayDay] = [:]
    private let d: UserDefaults

    init(defaults: UserDefaults = .hs) {
        d = defaults
        days = Self.load(defaults)
    }

    private static func load(_ d: UserDefaults) -> [String: TodayDay] {
        guard let data = d.data(forKey: daysKey), let all = try? JSONDecoder().decode([String: TodayDay].self, from: data) else { return [:] }
        return all
    }

    /// Reads the ticks again (after a restore from the person's backup, or a sealed store that just opened).
    func reload() {
        let fresh = Self.load(d)
        if fresh != days { days = fresh }
    }

    func day(_ key: String) -> TodayDay { days[key] ?? TodayDay() }
    func streak(today: String) -> Int { TodayProgress.streak(days, today: today) }

    /// Ticks a step for `day` and counts it (once: a step already done changes nothing).
    @discardableResult
    func tick(_ step: TodayStep, day: String, now: Date = Date()) -> TodayProgress.Change {
        var all = days
        let change = TodayProgress.tick(&all, day: day, step: step, nowMs: Int64(now.timeIntervalSince1970 * 1000))
        guard change.ticked else { return change }
        all = TodayProgress.pruned(all, today: day)
        days = all
        if let data = try? JSONEncoder().encode(all) { d.set(data, forKey: Self.daysKey) }
        TodayUsage.send(TodayEvent.done(step))
        if change.completed { TodayUsage.send(.complete) }
        return change
    }

    /// The person changed today's walk minutes (5 to 60). Kept for the day only; nothing is counted or sent.
    func setWalkMinutes(_ minutes: Int, day: String) {
        var all = days
        guard TodayProgress.setWalkMinutes(&all, day: day, minutes: minutes) else { return }
        days = all
        if let data = try? JSONEncoder().encode(all) { d.set(data, forKey: Self.daysKey) }
    }

    /// The card was seen today (counted once a day).
    func noteOpen(day: String) { once(Self.openDayKey, day: day, event: .open) }
    /// The plan line was shown today (counted once a day).
    func noteUpsellShown(day: String) { once(Self.upsellDayKey, day: day, event: .upsellShown) }

    private func once(_ key: String, day: String, event: TodayEvent) {
        guard d.string(forKey: key) != day else { return }
        d.set(day, forKey: key)
        TodayUsage.send(event)
    }
}

/// Teen Mode's rule for the card beyond `buildToday` (which already picks the teen tips and leaves the plan line out).
enum TodayTeen {
    /// Pure (tested): the days-in-a-row count the card may show. Teen Mode never shows one ("Day complete" only),
    /// the same as Android.
    static func shownStreak(_ streak: Int, teen: Bool) -> Int { teen ? 0 : max(0, streak) }
}

/// The card's usage events: a fixed id and nothing else, through the two systems the app already has. Both check the
/// person's own switches, and neither counts anything in Teen Mode or a Kids Profile.
enum TodayUsage {
    static func send(_ e: TodayEvent) {
        UsageCounts.shared.count(e.rawValue)
        LinkedUsage.shared.named(e.rawValue)
    }
}

/// Gathers the card's inputs from what the app already holds.
@MainActor
enum TodayInputs {
    struct Gathered {
        var input: TodayInput
        /// Minutes of recorded walking today (for the walk step's own tick).
        var walkMinutesToday: Double
    }

    /// Keeps the free week's end while the plan gate still reports it (called when the card appears, never while a
    /// view is being drawn), so the card knows later that the week has ended.
    static func rememberFreeWeek(now: Date = Date()) {
        let d = UserDefaults.hs
        let saved = Int64(d.double(forKey: TodayFreeWeek.endKey))
        let live = AccountStore.shared.trialEnds.map { Int64($0.timeIntervalSince1970 * 1000) }
        let keep = TodayFreeWeek.resolve(savedEndMs: saved, liveEndMs: live, nowMs: Int64(now.timeIntervalSince1970 * 1000)).keep
        if keep != saved { d.set(Double(keep), forKey: TodayFreeWeek.endKey) }
    }

    /// Reads only: safe to call while Home is drawn.
    static func gather(store: AppStore, now: Date = Date()) -> Gathered {
        let today = AppStore.dayKey(now)
        let account = AccountStore.shared
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)

        // Plans open now, through the one gate (a running free week opens all four there).
        let access = Set(account.runningPlans.compactMap { TodayAccess(rawValue: $0.rawValue) })
        let week = TodayFreeWeek.resolve(savedEndMs: Int64(UserDefaults.hs.double(forKey: TodayFreeWeek.endKey)),
                                         liveEndMs: account.trialEnds.map { Int64($0.timeIntervalSince1970 * 1000) }, nowMs: nowMs)

        // Recorded walks (this phone's own walk history): time on the move, by local day.
        let walked = TodayWalkMinutes.last7(WalkStore.shared.walks.map { (AppStore.dayKey($0.start), $0.activeSec) }, today: today)

        // The devotional plan in progress, when one was picked or started.
        var reading: TodayReading? = nil
        let devo = DevotionalState.shared
        if ContentMode.isFaith, devo.hasActivePlan, let plan = devo.plan(for: store.gender), !plan.days.isEmpty {
            reading = TodayReading(kind: .devotional, id: plan.id, nextDay: devo.currentDay(plan))
        }

        // The cycle phase only when Cycle is in use: a woman with a recent period logged and predictions not paused.
        var phase: TodayCyclePhase? = nil
        if store.gender == "female", !CycleMode.pausesPredictions, let last = store.periodStarts.max(),
           now.timeIntervalSince(last) < 60 * 86_400, now >= last {
            phase = Rhythm(store: store, date: now).phase.flatMap { TodayCyclePhase(rawValue: $0.rawValue) }
        }

        // Last night's sleep only when Apple Health already gives it (StepsModel reads it for Home's rings).
        let sleep = StepsModel.shared.sleepLastNight.map { Double($0) / 60.0 }

        let input = TodayInput(date: today,
                               dayOfYear: Calendar.current.ordinality(of: .day, in: .year, for: now) ?? 1,
                               mode: ContentMode.isFaith ? .faith : .wellness,
                               teen: TeenProfile.isTeen,
                               kids: KidsMode.active,
                               access: access,
                               freeWeek: account.trialRunning,
                               freeWeekEnded: week.ended && !account.trialRunning,
                               walkMinutesLast7: walked.last7,
                               readingInProgress: reading,
                               cyclePhase: phase,
                               sleepHours: sleep,
                               season: nil,
                               female: store.gender == "female")
        return Gathered(input: input, walkMinutesToday: walked.today)
    }
}
