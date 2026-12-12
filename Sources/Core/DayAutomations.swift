import Foundation
import CoreMotion
import UserNotifications
import BackgroundTasks

/// Two quiet daytime nudges, each at most once a day (Android's data/DayNudges.kt): a step catch-up in the
/// afternoon when well behind pace, and a streak-saver about an hour before bedtime if today's prayer streak
/// would break tonight. Silent on a rest day.
///
/// Android's version is a WorkManager job that wakes in the background at the exact nudge time and checks
/// live. iOS has no equivalent — a plain local notification's content and even whether it fires at all can't
/// be decided at the moment it's due, only when the app itself runs. So both nudges are recomputed and
/// (re)scheduled as one-shot notifications for later that same day, each time the app comes to the
/// foreground (this needs `AppStore`, which isn't available to the opportunistic background task below —
/// see `DailyCheck`). A person who doesn't open the app for several days in a row will stop getting these
/// until they do — a real, documented trade-off of iOS's stricter background-execution model, not a bug.
/// Per-user "usual time" isn't learned here either, since the windowed Habits engine Android reads that from
/// isn't ported (see #543) — the two fixed fallback times Android itself falls back to are used instead.
enum DayNudges {
    static let stepsId = "dayNudge.steps"
    static let streakId = "dayNudge.streak"
    /// Behind = under this share of today's target by nudge time.
    static let behindShare = 0.45
    static let stepsPerMinute = 100
    /// Android's stepsMinute(null)/streakMinute(null) fallbacks: 3:30 PM and 9:00 PM.
    static let stepsTime = (hour: 15, minute: 30)
    static let streakTime = (hour: 21, minute: 0)

    static var enabled: Bool { UserDefaults.standard.object(forKey: "dayNudgesOn") as? Bool ?? true }

    static func setEnabled(_ on: Bool, store: AppStore, steps: StepsModel) {
        UserDefaults.standard.set(on, forKey: "dayNudgesOn")
        Task { await refresh(store: store, steps: steps) }
    }

    // ---- pure logic (ported from Android's DayNudges.kt) ----

    /// The walk to suggest, or nil when not behind: (minutes, steps it would reach, reaches the target).
    static func catchUp(stepsToday: Int, target: Int, restDay: Bool) -> (minutes: Int, reach: Int, full: Bool)? {
        guard !restDay, target > 0, Double(stepsToday) < Double(target) * behindShare else { return nil }
        let remaining = target - stepsToday
        let minutes = min(30, max(10, ((remaining + stepsPerMinute - 1) / stepsPerMinute + 4) / 5 * 5))
        let reach = min(stepsToday + minutes * stepsPerMinute, target)
        return (minutes, reach, stepsToday + minutes * stepsPerMinute >= target)
    }

    static func catchUpText(minutes: Int, reach: Int, full: Bool) -> (title: String, body: String) {
        (full ? tr("A {0}-minute walk now gets you to {1}").replacingOccurrences(of: "{0}", with: "\(minutes)").replacingOccurrences(of: "{1}", with: reach.formatted())
              : tr("A {0}-minute walk now puts you at {1}").replacingOccurrences(of: "{0}", with: "\(minutes)").replacingOccurrences(of: "{1}", with: reach.formatted()),
         tr("You usually walk around this time. Tap to start."))
    }

    /// A nudge time learned from when she usually does it (Android's Habits windows): with 4+ of the last 30 days and a
    /// steady time, that time moved by [shift] and kept inside [range]; otherwise [fallback]. Minutes after midnight.
    static func learnedMinute(_ minutes: [Int], fallback: Int, shift: Int, range: ClosedRange<Int>) -> Int {
        guard minutes.count >= 4 else { return fallback }
        let (m, steadiness) = RhythmsLogic.circularMean(minutes)
        guard steadiness >= 0.5 else { return fallback }
        return min(range.upperBound, max(range.lowerBound, m + shift))
    }

    /// The minutes of day on the last 30 days that [match] a learned event (one per day, the first).
    @MainActor static func usualMinutes(_ match: (String) -> Bool) -> [Int] {
        let cal = Calendar.current
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        var firsts: [String: Int] = [:]
        for e in Learning.shared.events where match(e.key) {
            let d = Date(timeIntervalSince1970: Double(e.ms) / 1000)
            guard d >= cutoff else { continue }
            let c = cal.dateComponents([.hour, .minute], from: d)
            let k = AppStore.dayKey(d), m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            firsts[k] = min(firsts[k] ?? .max, m)
        }
        return Array(firsts.values)
    }

    static func streakAtRisk(streak: Int, prayedToday: Bool, restDay: Bool) -> Bool { streak > 0 && !prayedToday && !restDay }

    static func streakText(streak: Int) -> (title: String, body: String) {
        (tr("Your {0}-day prayer streak ends tonight").replacingOccurrences(of: "{0}", with: "\(streak)"),
         tr("A 1-minute prayer keeps it going. Tap to pray."))
    }

    // ---- wiring ----

    /// Recomputes today's two nudges and reschedules (or cancels) each. Called at app launch/foreground and
    /// when the toggle changes.
    @MainActor static func refresh(store: AppStore, steps: StepsModel) async {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: [stepsId, streakId])
        guard enabled else { return }
        let restDay = BodyEnergy.todayAdjust.rest
        let cal = Calendar.current
        let now = Date()
        // When she usually walks (the nudge comes then), and an hour after she usually prays (at 6 PM at the earliest).
        let stepsMin = learnedMinute(usualMinutes { $0 == "move:walk" }, fallback: stepsTime.hour * 60 + stepsTime.minute, shift: 0, range: 600...1200)
        let streakMin = learnedMinute(usualMinutes { $0.contains("Prayer") }, fallback: streakTime.hour * 60 + streakTime.minute, shift: 60, range: 1080...1290)

        if let (minutes, reach, full) = catchUp(stepsToday: steps.today, target: store.stepGoal, restDay: restDay),
           let at = cal.date(bySettingHour: stepsMin / 60, minute: stepsMin % 60, second: 0, of: now), at > now,
           await Notify.authorized() {
            let (t, b) = catchUpText(minutes: minutes, reach: reach, full: full)
            await schedule(id: stepsId, title: t, body: b, route: "walk", at: at, cal: cal)
        }

        let streak = store.prayerStreak
        // A prayer-streak nudge is faith wording: never in Wellness mode.
        if ContentMode.isFaith, streakAtRisk(streak: streak, prayedToday: store.prayerDoneToday.contains(true), restDay: restDay),
           let at = cal.date(bySettingHour: streakMin / 60, minute: streakMin % 60, second: 0, of: now), at > now,
           await Notify.authorized() {
            let (t, b) = streakText(streak: streak)
            await schedule(id: streakId, title: t, body: b, route: "tab:1", at: at, cal: cal)
        }
    }

    private static func schedule(id: String, title: String, body: String, route: String, at: Date, cal: Calendar) async {
        let n = UNMutableNotificationContent()
        n.title = title; n.body = body; n.sound = .default
        n.userInfo = ["route": route]
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }
}

/// A 3-minute wake-up stretch offered the first time someone starts moving in the morning (Android's
/// data/MorningStretch.kt, driven there by Activity Recognition transitions that wake the app in the
/// background even if it isn't running). `CMMotionActivityManager` delivers no updates while iOS has the app
/// suspended — Apple's own documented answer for "what happened while I was away" is
/// `queryActivityStarting(from:to:)`, a historical lookback (it keeps about 7 days) run once the app gets
/// execution time again. So this checks on app foreground/launch and from `DailyCheck`'s background task,
/// not the instant someone starts walking with the app closed — the morning's first movement still triggers
/// it, just noticed a little later than Android notices it.
enum MorningStretch {
    static let routineId = "wake_stretch"
    static let notifyId = "morningStretch"
    static let fromHour = 4, untilHour = 11
    /// Still for at least this long before = a night's sleep, not a walk to the kitchen at noon.
    static let stillInterval: TimeInterval = 4 * 3600
    static let maxIgnored = 3
    static let restDays = 7

    struct Memory: Codable {
        var lastMoveMs: Double = 0
        var lastShownDay: String?
        var lastOpenedDay: String?
        var ignoredInARow: Int = 0
        var restUntilDay: String?
        var lastCheckedMs: Double = 0
    }

    static var enabled: Bool { UserDefaults.standard.object(forKey: "morningStretchOn") as? Bool ?? true }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "morningStretchOn")
        var m = read(); m.ignoredInARow = 0; m.restUntilDay = nil; save(m)
    }

    private static func read() -> Memory {
        guard let d = UserDefaults.standard.data(forKey: "morningStretchMemory"), let m = try? JSONDecoder().decode(Memory.self, from: d) else { return Memory() }
        return m
    }
    private static func save(_ m: Memory) { if let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: "morningStretchMemory") } }

    // ---- pure logic (ported from Android's MorningStretch.kt) ----

    /// Whether starting to move at `at` should bring the stretch: in the morning, after a long still stretch
    /// (or the first movement ever seen), not already offered today, and not resting after being ignored.
    static func shouldOffer(at: Date, m: Memory, cal: Calendar = .current) -> Bool {
        let hour = cal.component(.hour, from: at)
        guard hour >= fromHour, hour < untilHour else { return false }
        let day = AppStore.dayKey(at)
        if m.lastShownDay == day || m.lastOpenedDay == day { return false }
        if let rest = m.restUntilDay, day < rest { return false }
        let atMs = at.timeIntervalSince1970 * 1000
        return m.lastMoveMs == 0 || atMs - m.lastMoveMs >= stillInterval * 1000
    }

    /// How the memory changes when the stretch is offered on `day`: an offer from an earlier day never opened
    /// counts as ignored; three in a row rests the nudge for a week.
    static func afterOffer(_ m: Memory, day: String) -> Memory {
        var next = m
        let prevIgnored = m.lastShownDay != nil && m.lastShownDay != m.lastOpenedDay
        let ignored = prevIgnored ? m.ignoredInARow + 1 : 0
        if ignored >= maxIgnored, let dayDate = AppStore.date(fromKey: day),
           let restUntil = Calendar.current.date(byAdding: .day, value: restDays, to: dayDate) {
            next.lastShownDay = nil; next.ignoredInARow = 0; next.restUntilDay = AppStore.dayKey(restUntil)
        } else {
            next.lastShownDay = day; next.ignoredInARow = ignored
        }
        return next
    }

    // ---- wiring ----

    /// The stretch was opened: counts as taken up (Android's `opened`), clearing today's ignore streak.
    static func opened() {
        var m = read()
        m.lastOpenedDay = AppStore.dayKey(Date())
        m.ignoredInARow = 0
        save(m)
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: [notifyId])
        c.removeDeliveredNotifications(withIdentifiers: [notifyId])
    }

    /// Looks back over whatever Core Motion recorded since the last check for a walking transition after a
    /// long still stretch, and posts the stretch invite immediately if one morning qualifies.
    @MainActor static func check() async {
        guard enabled, CMMotionActivityManager.isActivityAvailable() else { return }
        let now = Date()
        var m = read()
        let since = m.lastCheckedMs > 0 ? Date(timeIntervalSince1970: m.lastCheckedMs / 1000) : now.addingTimeInterval(-6 * 3600)
        // Core Motion only keeps about 7 days of history; never ask further back than that.
        let from = max(since, now.addingTimeInterval(-6.9 * 86400))
        let manager = CMMotionActivityManager()
        let activities: [CMMotionActivity] = await withCheckedContinuation { cont in
            manager.queryActivityStarting(from: from, to: now, to: .main) { acts, _ in cont.resume(returning: acts ?? []) }
        }
        var offer = false
        for a in activities.sorted(by: { $0.startDate < $1.startDate }) {
            let moving = a.walking || a.running || a.cycling || a.automotive
            if moving, a.confidence != .low, !WalkRecorder.shared.started, shouldOffer(at: a.startDate, m: m) {
                let day = AppStore.dayKey(a.startDate)
                let next = afterOffer(m, day: day)
                offer = next.restUntilDay == m.restUntilDay || next.restUntilDay == nil
                m = next
            }
            if moving { m.lastMoveMs = max(m.lastMoveMs, a.startDate.timeIntervalSince1970 * 1000) }
        }
        m.lastCheckedMs = now.timeIntervalSince1970 * 1000
        save(m)
        if offer { await post() }
    }

    private static func post() async {
        let c = UNUserNotificationCenter.current()
        guard (try? await c.requestAuthorization(options: [.alert, .sound])) == true else { return }
        let n = UNMutableNotificationContent()
        n.title = tr("Good morning")
        n.body = tr("A 3-minute wake-up stretch? Tap to begin.")
        n.userInfo = ["route": "routine:\(routineId)"]
        n.sound = .default
        try? await c.add(UNNotificationRequest(identifier: notifyId, content: n, trigger: nil))   // fire right away
    }
}

/// A once-a-day opportunistic background pass for MorningStretch, so it has some chance of noticing the
/// morning's first movement on a day the app never comes to the foreground — not a guarantee (iOS schedules
/// BGAppRefreshTask opportunistically, by its own judgment of battery and usage, never on an exact clock),
/// but the standard, documented way an iOS app gets any background time at all for this kind of check.
/// DayNudges and the Weekly recap reminder need `AppStore`, which SwiftUI only hands out once the view
/// hierarchy is up, so those two stay on the simpler app-foreground refresh instead of this task.
enum DailyCheck {
    static let identifier = "com.holysteps.app.daily-check"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            let work = Task {
                await MorningStretch.check()
                // Today's steps read again, so a step milestone can be noticed on a day the app isn't opened.
                await StepsModel.shared.refresh()
                // Freedom: the accountability partner's new messages, and the coming evenings' check-in reminders.
                await PartnerModel.shared.pollForNotification()
                await DuelAlertsLocal.check()   // "Tell me when someone wants a duel" (Duels.swift)
                await MainActor.run { FreedomReminder.schedule(FreedomStore.shared.state) }
                // The rolling reminders (today's and tomorrow's) rolled on, then trimmed to what iOS keeps.
                if !Task.isCancelled { await NotificationBudget.rebuild(store: nil) }
                guard !Task.isCancelled else { return }
                schedule()
                task.setTaskCompleted(success: true)
            }
            // Out of time: stop the work, ask for the next run, and say this one didn't finish.
            task.expirationHandler = {
                work.cancel()
                schedule()
                task.setTaskCompleted(success: false)
            }
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
