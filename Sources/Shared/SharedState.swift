import Foundation

/// The few things the widgets show from the app: today's steps, whether you prayed, your prayer streak, and
/// whether the Faith plan is on (StandBy's Night Watch comes with Faith). Kept in the app group on this phone only.
enum SharedState {
    static let group = "group.com.holysteps.app"
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static var steps: Int { defaults.integer(forKey: "w.steps") }
    static var stepGoal: Int { max(1, defaults.integer(forKey: "w.goal")) }
    static var prayedToday: Bool { defaults.string(forKey: "w.prayedDay") == dayKey(Date()) }
    static var streak: Int { defaults.integer(forKey: "w.streak") }
    /// Whether the Faith plan is on now: the plan's end time (ms) is compared with the clock here, so the widget closes
    /// Night Watch when the plan ends even if the app isn't opened (plan-lapse M2). Older saves kept only a flag.
    static var faith: Bool { faith(at: Date()) }
    static func faith(at date: Date) -> Bool { faithOpen(untilMs: (defaults.object(forKey: "w.faithUntil") as? NSNumber)?.int64Value, now: date) }
    static var faithUntil: Date? {
        guard let ms = (defaults.object(forKey: "w.faithUntil") as? NSNumber)?.int64Value, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }
    static func faithOpen(untilMs: Int64?, now: Date) -> Bool {
        guard let ms = untilMs, ms > 0 else { return false }
        return Double(ms) / 1000 > now.timeIntervalSince1970
    }
    /// Wellness mode: no verse, prayer or other faith content in the widgets either.
    static var wellness: Bool { defaults.bool(forKey: "w.wellness") }
    /// Teen Mode: the verse widget uses the teen pool (only the band's yes/no is here, nothing else).
    static var teen: Bool { defaults.bool(forKey: "w.teen") }

    /// Called from the app. Only what the widgets show is written here (the app's own settings are sealed and the widget
    /// can't open them): steps, goal, prayed today, the streak (none in Teen Mode), when the Faith plan ends (ms, 0 = none),
    /// Wellness mode and whether this is Teen Mode.
    static func save(steps: Int, goal: Int, prayedToday: Bool, streak: Int, faithUntilMs: Int64, wellness: Bool, teen: Bool) {
        let d = defaults
        d.set(steps, forKey: "w.steps"); d.set(goal, forKey: "w.goal"); d.set(streak, forKey: "w.streak")
        d.set(NSNumber(value: wellness ? 0 : faithUntilMs), forKey: "w.faithUntil")
        d.removeObject(forKey: "w.faith")
        d.set(wellness, forKey: "w.wellness")
        d.set(teen, forKey: "w.teen")
        if prayedToday { d.set(dayKey(Date()), forKey: "w.prayedDay") }
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
