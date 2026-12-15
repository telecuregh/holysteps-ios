import Foundation
import SwiftUI
import UIKit
import UserNotifications

// ═══════════════════════════════════════════════════════════════════════════════
// Reminder plumbing shared by every feature that schedules local notifications:
// - Notify: asks for permission before the first reminder is added, and DST-safe times.
// - NotificationBudget: iOS keeps only 64 pending notifications per app and silently drops the rest (the far-out
//   ones, which included weekday wake alarms). Everything is re-armed at launch, on every return to the app, in the
//   background refresh and after a settings change, then trimmed to 60 by priority (wake first, plan notices last),
//   so nothing important is the one that falls off.
// - NotificationsOffNote: what a reminder screen shows when notifications are off for HolySteps.
// ═══════════════════════════════════════════════════════════════════════════════

enum Notify {
    /// Whether reminders can show; asks the first time (never again once she has answered).
    static func authorized() async -> Bool {
        let c = UNUserNotificationCenter.current()
        switch await c.notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .notDetermined: return (try? await c.requestAuthorization(options: [.alert, .sound])) ?? false
        default: return false
        }
    }

    /// Runs [add] on the main thread once reminders are allowed (asking first if needed); never without permission.
    static func whenAuthorized(_ add: @escaping () -> Void) {
        Task { if await authorized() { await MainActor.run { add() } } }
    }

    /// The calendar date of [day] at [minute] after midnight, as wall-clock components (right across daylight saving
    /// changes, unlike start of day + minutes).
    static func components(_ day: Date, minute: Int) -> DateComponents {
        var c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        c.hour = min(23, max(0, minute / 60)); c.minute = min(59, max(0, minute % 60))
        return c
    }

    /// The moment those components name today-or-later, for comparing with now.
    static func date(_ day: Date, minute: Int) -> Date? {
        Calendar.current.date(bySettingHour: min(23, max(0, minute / 60)), minute: min(59, max(0, minute % 60)), second: 0, of: day)
    }
}

enum NotificationBudget {
    /// iOS keeps 64; a few stay free for the ones that fire right away (an SOS, a duel, a partner message).
    static let cap = 60

    /// Most important first, by identifier prefix.
    static let order: [String] = [
        "wake", "med-", "body-dose", "bc.", "pp-", "baby-feed", "fast.", "safety", "daily", "dayNudge", "bedtime", "selfcare.",
        "cycle.", "bp.", "checkup.", "freedom", "listen.", "declare.", "breath.", "rhythm.", "sermon", "weeklyRecap", "mealWalk.", "plan",
    ]

    /// The pending reminders a teen doesn't get (pure, tested): engagement ones, and any set for quiet hours.
    static func teenDrops(_ pending: [(id: String, next: Date?)], calendar: Calendar = .current) -> [String] {
        pending.filter { !TeenQuiet.keeps(id: $0.id, fireDate: $0.next, calendar: calendar) }.map(\.id)
    }

    static func rank(_ id: String) -> Int { order.firstIndex { id.hasPrefix($0) } ?? order.count }

    /// Which pending identifiers to remove so at most [cap] stay: the least important, and among equals the furthest off.
    static func overflow(_ pending: [(id: String, next: Date?)], cap: Int = cap) -> [String] {
        guard pending.count > cap else { return [] }
        let sorted = pending.sorted { a, b in
            let ra = rank(a.id), rb = rank(b.id)
            if ra != rb { return ra < rb }
            return (a.next ?? .distantFuture) < (b.next ?? .distantFuture)
        }
        return sorted.dropFirst(cap).map(\.id)
    }

    static func trim() async {
        let c = UNUserNotificationCenter.current()
        let pending = await c.pendingNotificationRequests().map { r -> (id: String, next: Date?) in
            let next = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate()
            return (r.identifier, next)
        }
        var drop = overflow(pending)
        // Teen Mode: nothing from 10 pm to 6 am, and no engagement reminders at any hour (TeenQuiet).
        if TeenProfile.isTeen { drop += teenDrops(pending) }
        if !drop.isEmpty { c.removePendingNotificationRequests(withIdentifiers: Array(Set(drop))) }
    }

    private static let lock = NSLock()
    private static var trimTask: Task<Void, Never>?

    /// After a setting changes (each scheduler adds its notifications a moment later): trim once they're in.
    static func trimSoon() {
        lock.lock(); defer { lock.unlock() }
        trimTask?.cancel()
        trimTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled { await trim() }
        }
    }

    /// Everything re-armed from the saved settings, then trimmed: at launch, on every return to the app, in the
    /// background refresh and after a restore.
    @MainActor static func rebuild(store: AppStore?) async {
        await Reminders.rearmAll(store: store)
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        await trim()
    }
}

@MainActor
enum Reminders {
    /// Every reminder that comes from a setting or a logged moment, scheduled again (each clears its own first).
    static func rearmAll(store: AppStore?) async {
        await Profile.scheduleDaily(Profile.reminderTime)
        if BedtimeReminder.on { _ = await BedtimeReminder.set(on: true, minutes: BedtimeReminder.minutes) }
        _ = await WakeAlarm.schedule()
        for k in SelfCare.Kind.allCases { SelfCare.schedule(k, SelfCare.setting(k)) }
        ListenPlanner.schedule()
        DeclarationPlanner.schedule()
        BreathAdvisor.schedule()
        SermonReminder.schedule()
        BloodPressureStore.shared.schedule()
        Medicines.shared.reschedule()
        BirthControl.shared.reschedule()
        PeriodProducts.shared.rearm(onPeriod: store?.cycle.isOnPeriod() ?? true)
        BodyDose.schedule()
        MealWalk.schedule()
        BabyFeedReminder.rearm()
        Learning.shared.scheduleRhythms()
        MonthlyCheck.rearm()
        MensReminders.rearmMonthly()
        // Not from a Freedom state read while the phone was locked (empty): that would drop its reminders.
        if let freedom = FreedomStore.shared.readableState { FreedomReminder.schedule(freedom) }
        AccountStore.shared.scheduleEndingNotice()
        if let store {
            CycleNotice.schedule(store: store)
            await DayNudges.refresh(store: store, steps: StepsModel.shared)
            await RecapReminder.refresh(store: store, steps: StepsModel.shared)
        }
    }
}

/// Shown on a reminder screen when notifications are off for HolySteps (they were turned off in Settings, or the first
/// question was answered No): reminders can't show, and here's the way back.
struct NotificationsOffNote: View {
    @State private var off = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if off {
                VStack(alignment: .leading, spacing: 6) {
                    T("Notifications are off for HolySteps, so reminders can't show.").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    } label: { T("Turn them on in Settings").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(HS.gold.opacity(0.10)))
            }
        }
        .task { await refresh() }
        .onChange(of: phase) { _, p in if p == .active { Task { await refresh() } } }
    }

    private func refresh() async {
        let s = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        off = s == .denied
    }
}

// MARK: - The daily cycle notice (period due or late, migraine heads-up)

/// Android's cycle notices: a quiet 9 AM note when her period is due tomorrow or today, when it's a few days late, or
/// when her migraine window is close. Only for women still cycling, never while predictions are paused or after a
/// long gap, and nothing with no period logged. Today's and tomorrow's, worked out again at every start.
enum CycleNotice {
    static let minute = 9 * 60

    /// The note for [day], or nil. Pure, for tests.
    static func text(state: CycleState, on day: Date, migraine: String?) -> String? {
        guard let p = state.prediction(today: day) else { return nil }
        if p.daysUntil == 1 { return "Your period may start tomorrow." }
        if p.daysUntil == 0 && p.daysLate == 0 { return "Your period may start today." }
        if [3, 7].contains(p.daysLate) { return "Your period is \(p.daysLate) days late. Log it when it starts." }
        return migraine
    }

    @MainActor static func schedule(store: AppStore) {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: (0...1).map { "cycle.\(AppStore.dayKey(Date().addingTimeInterval(Double($0) * 86_400)))" })
        let d = UserDefaults.hs
        guard store.gender == "female", d.string(forKey: "lifeStage") ?? "CYCLING" == "CYCLING", !CycleMode.pausesPredictions,
              d.object(forKey: "cycleNoticesOn") as? Bool ?? true else { return }
        let state = store.cycle
        let logs = Headache.entries
        let summary = MenstrualMigraine.summarize(logs, starts: store.periodStarts, cycleLength: store.cycleLength)
        let predicted = state.prediction()?.nextPeriod
        var notes: [(String, Date)] = []
        for off in 0...1 {
            let day = CycleLogic.plus(Date(), off)
            guard let at = Notify.date(day, minute: minute), at > Date() else { continue }
            let mig = MenstrualMigraine.headsUp(MenstrualMigraine.daysToWindow(summary, starts: store.periodStarts, cycleLength: store.cycleLength,
                                                                                predicted: predicted, today: AppStore.dayKey(day)), faith: ContentMode.isFaith)
            if let t = text(state: state, on: day, migraine: mig) { notes.append((t, day)) }
        }
        guard !notes.isEmpty else { return }
        let due = notes
        Notify.whenAuthorized {
            for (t, day) in due {
                let n = UNMutableNotificationContent()
                n.title = tr("HolySteps reminder")
                n.body = tr(t)
                n.sound = .default
                n.threadIdentifier = "cycle"
                n.userInfo = ["route": "cycle"]
                c.add(UNNotificationRequest(identifier: "cycle.\(AppStore.dayKey(day))", content: n,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: Notify.components(day, minute: CycleNotice.minute), repeats: false)))
            }
            NotificationBudget.trimSoon()
        }
    }
}

// MARK: - Monthly self-check reminder (men's and women's)

/// "Remind me each month" for the monthly self-checks (men's and women's): the 1st of every month at 10 AM, until it's
/// turned off. Replaces the men's one-off reminder a day later that couldn't be cancelled.
enum MonthlyCheck {
    static let id = "checkup.monthly"
    static var on: Bool {
        get { UserDefaults.hs.bool(forKey: "monthlyCheckOn") }
        set { UserDefaults.hs.set(newValue, forKey: "monthlyCheckOn"); rearm() }
    }

    static func rearm() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: [id])
        guard on else { return }
        Notify.whenAuthorized {
            let n = UNMutableNotificationContent()
            n.title = tr("HolySteps reminder")
            n.body = tr("Time for your monthly self-check.")
            n.sound = .default
            n.userInfo = ["route": "feature:Checkups & self-checks"]
            c.add(UNNotificationRequest(identifier: MonthlyCheck.id, content: n,
                                        trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 10, minute: 0), repeats: true)))
            NotificationBudget.trimSoon()
        }
    }
}
