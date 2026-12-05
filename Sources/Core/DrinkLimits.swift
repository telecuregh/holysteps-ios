import Foundation

/// Alcohol limits by sex, from NIAAA's low-risk drinking levels (the 2025–2030 Dietary Guidelines dropped numbers):
/// women no more than 3 drinks on any day and 7 a week; men no more than 4 on any day and 14 a week. Unknown sex gets
/// the women's (lower) limits. In pregnancy no amount is known to be safe (CDC, ACOG). Same as Android's DrinkLimits.
enum DrinkLimits {
    static var male: Bool { UserDefaults.standard.string(forKey: "gender") == "male" }
    static func weekly(male: Bool) -> Int { male ? 14 : 7 }
    static func daily(male: Bool) -> Int { male ? 4 : 3 }

    /// What to say about the last 7 days of drinks ([perDay], one number a day), or nil when it's within the limits.
    static func warning(perDay: [Int], male: Bool, pregnant: Bool = false) -> String? {
        let week = perDay.reduce(0, +)
        let heavyDays = perDay.filter { $0 > daily(male: male) }.count
        if pregnant && week > 0 { return "No amount of alcohol is known to be safe in pregnancy. If it's hard to stop, your doctor or midwife can help, without judgment." }
        if week > weekly(male: male) {
            return male ? "That's more than 14 drinks in a week, above the low-risk limit for men. Cutting back usually helps sleep, mood and weight within days."
                : "That's more than 7 drinks in a week, above the low-risk limit for women. Cutting back usually helps sleep, mood and weight within days."
        }
        if heavyDays == 1 { return tr("More than {0} drinks on one day this week, above the low-risk daily limit. Spreading drinks out or cutting back lowers the risk.").replacingOccurrences(of: "{0}", with: "\(daily(male: male))") }
        if heavyDays > 1 {
            return tr("More than {0} drinks on {1} days this week, above the low-risk daily limit. Spreading drinks out or cutting back lowers the risk.")
                .replacingOccurrences(of: "{0}", with: "\(daily(male: male))").replacingOccurrences(of: "{1}", with: "\(heavyDays)")
        }
        return nil
    }

    /// Daily drinks goal in 8 oz glasses (all drinks count, not only water): National Academies adequate intake for
    /// total beverages, about 3.0 L for men and 2.2 L for women, 2.3 L in pregnancy. Unknown sex gets the lower goal.
    static func waterGoal(male: Bool = DrinkLimits.male, pregnant: Bool = PregnancyMode.shared.on) -> Int {
        male ? 13 : pregnant ? 10 : 9
    }

    /// The last 7 days of drinks from the habits log (BodyStore), oldest first.
    static func lastWeek(_ habits: [String: [Int]], today: Date = Date()) -> [Int] {
        (0..<7).reversed().map { back in habits[AppStore.dayKey(CycleLogic.plus(today, -back))]?.first ?? 0 }
    }
}
