import Foundation

/// Resolves pregnancy/recent-birth blood-pressure safety from private facts already stored on this iPhone.
enum PerinatalSafety {
    enum Source: Equatable { case pregnancy, recentBirth, postpartumCheck, undatedPostpartum, none }
    struct Status { let active: Bool; let source: Source; let dated: Bool }

    /// [pregnancyMode]: PregnancyMode.shared.on (a due date is saved), the same flag Body Basics' numbers use. A due
    /// date means pregnant whatever the Cycle goal says, so blood pressure follows the pregnancy thresholds.
    static func resolve(goal: String, pregnancyMode: Bool = false, babyBirths: [String], checks: [Postpartum.Check],
                        today: String = AppStore.dayKey()) -> Status {
        if goal == "PREGNANT" || pregnancyMode { return Status(active: true, source: .pregnancy, dated: false) }
        if babyBirths.contains(where: { withinPastYear($0, today) }) { return Status(active: true, source: .recentBirth, dated: true) }
        if checks.contains(where: { $0.role == .MOM && withinPastYear($0.date, today) }) {
            return Status(active: true, source: .postpartumCheck, dated: true)
        }
        if goal == "POSTPARTUM" { return Status(active: true, source: .undatedPostpartum, dated: false) }
        return Status(active: false, source: .none, dated: false)
    }

    static func withinPastYear(_ date: String, _ today: String) -> Bool {
        guard AppStore.date(fromKey: date) != nil, AppStore.date(fromKey: today) != nil else { return false }
        return (0...365).contains(SeasonDates.daysBetween(date, today))
    }
}
