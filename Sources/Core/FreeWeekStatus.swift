import Foundation

/// The free week, told plainly to the person who already has it (owner decision, Dec 10 2026: disclosure, never an
/// offer). Nothing offers it or has a button for it, and the app always calls it the "free week" ("semana gratis"). While it
/// is all the person has, the plan row in Profile, Plan and account and the plans screen show "Free week · ends Dec 17",
/// and one local reminder comes three days before it ends, at 10 AM, as "Our promises to you" says.
enum FreeWeekStatus {
    /// The reminder's hour on the phone's clock: daytime, outside every quiet-hours window (Teen Mode's 10 PM to 6 AM).
    static let reminderHour = 10
    /// Starts with "plan", so it ranks with the plan notices (NotificationBudget) and Teen Mode leaves it out (TeenQuiet).
    static let reminderId = "planFreeWeekEnding"
    /// The free week lasts seven days from trialUsedAt (the server gives all four plans for that long).
    static let lengthMs: Int64 = 7 * 86_400_000

    private static let monthsShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let monthsLong = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                                     "October", "November", "December"]
    private static let mesesLargos = ["enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto", "septiembre",
                                      "octubre", "noviembre", "diciembre"]

    private static func parts(_ d: Date, _ calendar: Calendar) -> (month: Int, day: Int) {
        let c = calendar.dateComponents([.month, .day], from: d)
        return (min(12, max(1, c.month ?? 1)) - 1, c.day ?? 1)
    }

    /// "Dec 17" in English, "17 de diciembre" in Spanish.
    static func shortDate(_ d: Date, spanish: Bool, calendar: Calendar = .current) -> String {
        let p = parts(d, calendar)
        return spanish ? "\(p.day) de \(mesesLargos[p.month])" : "\(monthsShort[p.month]) \(p.day)"
    }

    /// "December 17" in English, "17 de diciembre" in Spanish.
    static func longDate(_ d: Date, spanish: Bool, calendar: Calendar = .current) -> String {
        let p = parts(d, calendar)
        return spanish ? "\(p.day) de \(mesesLargos[p.month])" : "\(monthsLong[p.month]) \(p.day)"
    }

    /// "Free week · ends Dec 17" / "Semana gratis · termina el 17 de diciembre".
    static func badge(end: Date, spanish: Bool, calendar: Calendar = .current) -> String {
        spanish ? "Semana gratis · termina el " + shortDate(end, spanish: true, calendar: calendar)
                : "Free week · ends " + shortDate(end, spanish: false, calendar: calendar)
    }

    /// The line under the badge on Plan and account and the plans screen.
    static func note(spanish: Bool) -> String {
        spanish ? "Los cuatro planes están abiertos hasta entonces, y todo lo que guardes sigue siendo tuyo, pase lo que pase."
                : "All four plans are open until then, and everything you save stays yours either way."
    }

    /// When the reminder comes: 10 AM on the phone's clock, three calendar days before the day the free week ends (right
    /// across daylight saving changes). nil when that moment has passed (it's never sent late).
    static func reminderDate(end: Date, now: Date, calendar: Calendar = .current) -> Date? {
        let endDay = calendar.startOfDay(for: end)
        guard let day = calendar.date(byAdding: .day, value: -3, to: endDay),
              let at = calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: day), at > now else { return nil }
        return at
    }

    /// The reminder's words.
    static func reminder(end: Date, spanish: Bool, calendar: Calendar = .current) -> (title: String, body: String) {
        let date = longDate(end, spanish: spanish, calendar: calendar)
        return spanish
            ? ("Tu semana gratis termina en 3 días", "Termina el \(date). Todo lo que guardes sigue siendo tuyo, pase lo que pase.")
            : ("Your free week ends in 3 days", "It ends on \(date). Everything you save stays yours either way.")
    }

    /// "Your free week has ended", just after it ends when it doesn't turn into a paid plan (plan-lapse L8, Android's words).
    static let endedId = "planFreeWeekEnded"
    static func ended(spanish: Bool) -> (title: String, body: String) {
        spanish
            ? ("Tu semana gratis terminó", "Ahora usas la app gratis, y todo lo que guardaste sigue aquí.")
            : ("Your free week has ended", "You're on the free app now, and everything you saved is still here.")
    }

    /// Whether what this account has right now is only its free week: started, not over, and nothing bought (no older tier,
    /// no App Store subscription on this Apple ID, and no plan that runs past the free week's end).
    static func onlyFreeWeek(doc: AccountDoc, now: Int64, ownsStoreItems: Bool) -> Bool {
        guard doc.trialUsedAt > 0 else { return false }
        let endMs = doc.trialUsedAt + lengthMs
        guard endMs > now, !doc.running(now: now).isEmpty else { return false }
        if ownsStoreItems || doc.runningTier(now: now) > 0 { return false }
        // Five minutes of slack: the server writes each plan's end a moment after trialUsedAt.
        return !Plan.allCases.contains { doc.endsAt($0) > endMs + 300_000 }
    }
}
