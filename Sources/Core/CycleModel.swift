import Foundation

/// Android's CycleModel.kt: the one place for birth-control gating and the ovulation day the Cycle tab uses.
/// - Hormonal methods (pill, patch, ring, shot, implant, hormonal IUD) stop or change ovulation: no ovulation dates,
///   fertile window or fertility percentages, and no ovulation or luteal phase (ACOG, NHS, CDC).
/// - Copper IUD: predictions and the window stay, but never fertility chances.
/// - Fertility chances show only to someone trying to conceive, with no method.
/// - One ovulation answer: the next period minus her learned luteal phase (from positive ovulation tests), 13 days by
///   default (Bull et al. 2019 found a mean of 12.4 days; Apple uses 13), not a fixed day 14.
enum CycleModel {
    static let defaultLuteal = 13

    static var method: BcMethod { BirthControl.shared.method }
    static var hormonal: Bool { method.hormonal }
    static var showsOvulation: Bool { !hormonal }
    static var showsFertilityChances: Bool { CycleMode.ttc && method == .none }

    /// The luteal length (days from ovulation to the next period) from cycles with a positive ovulation test (ovulation
    /// is the day after it). Needs 2 such cycles; the median, kept to 9–17 days. Otherwise 13.
    static func learnedLuteal(starts: [Date], ovulations: [Date]) -> Int {
        let s = starts.sorted()
        guard s.count >= 2 else { return defaultLuteal }
        var values: [Int] = []
        for i in 0..<(s.count - 1) {
            let a = s[i], b = s[i + 1]
            if let ov = ovulations.filter({ $0 > a && $0 < b }).max() {
                let l = CycleLogic.days(ov, b)
                if (9...17).contains(l) { values.append(l) }
            }
        }
        guard values.count >= 2 else { return defaultLuteal }
        return values.sorted()[values.count / 2]
    }

    /// This phone's learned luteal length.
    static var luteal: Int {
        let starts = SecureStore.load([Date].self, forKey: "periodStarts") ?? []
        let ovs = FertilitySigns.shared.lhPositive.compactMap { AppStore.date(fromKey: $0) }.map { CycleLogic.plus($0, 1) }
        return learnedLuteal(starts: starts, ovulations: ovs)
    }

    /// The ovulation cycle day (1-based) for a cycle of [cycleLength] days.
    static func ovulationDay(cycleLength: Int, periodLength: Int, luteal: Int) -> Int {
        max(cycleLength - luteal, periodLength + 2)
    }

    /// Cycles over 90 days (for example with PCOS) are kept, not dropped as outliers, and get a doctor note.
    static let longCycleDays = 90
    static let longCycleNote = "A cycle longer than 90 days is worth a visit to your doctor, even if you feel well. It can be a sign of PCOS, a thyroid problem or something else that's treatable."

    /// What the bleed is called on her method: "Next bleed" on the pill, patch and ring (a withdrawal bleed).
    static var nextBleedLabel: String { method.withdrawalBleed ? "Next bleed" : "Next period" }

    /// Days between period starts, every gap counted (cycles over 90 days kept).
    static func allCycleLengths(_ starts: [Date]) -> [Int] {
        let s = starts.sorted()
        guard s.count >= 2 else { return [] }
        return (1..<s.count).map { CycleLogic.days(s[$0 - 1], s[$0]) }.filter { $0 > 0 }
    }
    static func longestCycle(_ starts: [Date]) -> Int? { allCycleLengths(starts).max() }
}
