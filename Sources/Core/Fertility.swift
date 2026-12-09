import Foundation

/// Android's Fertility.kt: day-by-day fertility around the predicted ovulation, for planning a pregnancy or
/// understanding the cycle. The chances are the per-day pregnancy rates from intercourse on a single day in the classic
/// study of 221 couples trying to conceive (Wilcox, Weinberg and Baird, NEJM 1995). Not a method of birth control.
enum Fertility {
    /// Chance of pregnancy from intercourse on a day, by days from ovulation (−5 to +1).
    private static let chance: [Int: Double] = [-5: 0.10, -4: 0.16, -3: 0.14, -2: 0.27, -1: 0.31, 0: 0.33, 1: 0.05]

    enum Level: String {
        case low = "Lower chance", medium = "Fertile", high = "High", peak = "Peak"
        var label: String { rawValue }
    }
    struct Day { let date: Date; let offset: Int; let chance: Double; let level: Level }

    static func chanceAt(_ offset: Int) -> Double { chance[offset] ?? 0 }
    static func levelAt(_ offset: Int) -> Level {
        switch offset {
        case -2, -1, 0: return .peak
        case -3: return .high
        case -5, -4, 1: return .medium
        default: return .low
        }
    }

    /// The week around ovulation, day by day.
    static func window(_ ovulation: Date) -> [Day] {
        (-5...1).map { o in Day(date: CycleLogic.plus(ovulation, o), offset: o, chance: chanceAt(o), level: levelAt(o)) }
    }
    static func today(_ ovulation: Date, _ today: Date = Date()) -> Day {
        let o = CycleLogic.days(ovulation, today)
        return Day(date: today, offset: o, chance: chanceAt(o), level: levelAt(o))
    }

    /// The plain truth about "safe days", shown wherever the lower-chance days are.
    static let notContraception = "Not a method of birth control. Cycles shift, sperm can live up to 5 days, and with typical use up to about 1 in 4 people relying on fertility awareness alone get pregnant within a year. If you don't want to get pregnant, use contraception every time."
    /// Shown instead of any "avoiding pregnancy" mode: telling someone which days are safe is contraception, which the
    /// FDA regulates as a medical device.
    static let avoidingNote = "Avoiding pregnancy? HolySteps can't tell you which days are safe, and no app's calendar should be your only method. Talk with a doctor about birth control, or, if you prefer natural family planning, learn it from a certified instructor (for example Creighton, Marquette, Billings or FEMM) and chart with their method."
    /// The question people ask most; the honest answer.
    static let boyOrGirl = "Can timing choose a boy or a girl? No. Large studies found the timing of sex around ovulation doesn't change the odds; it stays about 50/50."
}

/// Android's CycleSigns.normals: "Is this normal?", her numbers beside the ranges doctors use (ACOG, NIH).
enum CycleNormals {
    struct Row { let label: String; let value: String; let typical: String; let ok: Bool; let note: String }

    static func rows(starts: [Date], periodLength: Int, cycleLength: Int) -> [Row] {
        let lens = CycleLogic.cycleLengths(starts)
        var out: [Row] = []
        let avg = lens.isEmpty ? cycleLength : Int((Double(lens.reduce(0, +)) / Double(lens.count)).rounded())
        let okCycle = (21...35).contains(avg)
        out.append(Row(label: "Cycle length", value: tr("\(avg) days") + (lens.isEmpty ? "" : " " + tr("(from \(lens.count) cycles)")), typical: "21–35 days",
                       ok: okCycle, note: okCycle ? "Right in the typical range." : "Outside the usual 21–35 days. Worth mentioning to a doctor, especially if it's new."))
        let okPeriod = (2...7).contains(periodLength)
        out.append(Row(label: "Period length", value: tr("\(periodLength) days"), typical: "2–7 days", ok: okPeriod,
                       note: okPeriod ? "Typical." : "Periods longer than 7 days are worth checking with a doctor."))
        if lens.count >= 3, let mx = lens.max(), let mn = lens.min() {
            let spread = mx - mn
            out.append(Row(label: "How much it varies", value: tr("\(spread) days"), typical: "Up to 7–9 days", ok: spread <= 9,
                           note: spread <= 9 ? "Your cycle is fairly regular." : "Your cycle length varies a lot. Stress, sleep and health conditions such as PCOS can cause this; a doctor can help."))
        }
        // Every gap counts here, cycles over 90 days too (for example with PCOS): they're kept, not dropped, with a note.
        if let longest = CycleModel.longestCycle(starts), longest > 35 {
            let long = longest > CycleModel.longCycleDays
            out.append(Row(label: "Longest cycle", value: tr("\(longest) days"), typical: "21–35 days", ok: false,
                           note: long ? CycleModel.longCycleNote : "A cycle longer than 35 days now and then can happen. If it's often, tell your doctor."))
        }
        return out
    }
}

/// Android's LifeStage.kt PERIMENOPAUSE_SYMPTOMS and menopauseSymptomCare.
enum Perimenopause {
    static let symptoms = ["🔥 Hot flashes", "💦 Night sweats", "🌫️ Brain fog", "🦴 Joint aches",
                           "🩸 Heavier or longer period", "🔵 Skipped or late period"]

    /// Practical, non-diagnostic care for a logged menopause or perimenopause symptom.
    static func care(_ s: String, faith: Bool = ContentMode.isFaith) -> String? {
        if s.contains("Bleeding") { return "Any bleeding after menopause should be checked by a doctor — it's usually something simple, but it always needs a look. Please call your doctor's office this week." }
        if s.contains("Hot flashes") { return "Dress in layers, keep cold water nearby, and notice triggers (alcohol, caffeine, spicy food, hot drinks, stress). Slow breathing — about 6 breaths a minute — can take the edge off. If they're disrupting life, ask your doctor about treatment options." }
        if s.contains("Night sweats") { return "Keep the bedroom cool, use breathable sheets, and have a change of nightclothes ready. Skipping alcohol in the evening often helps." }
        if s.contains("Poor sleep") { return "Same wake time every day, daylight early, caffeine before noon only, and a cool dark room. Try the Night Sweats Sleep Reset in \(faith ? "Sanctuary" : "Stillness sessions") tonight." }
        if s.contains("Joint aches") { return "Gentle movement usually helps more than rest — try today's mobility or a warm shower first. See your doctor if a joint is swollen, red, or hot." }
        if s.contains("Brain fog") { return "Very common in this transition and often improves. Sleep, movement, and writing things down help. Talk to your doctor if it's getting steadily worse." }
        if s.contains("Racing heart") { return "Palpitations can come with hot flashes, but get new or frequent ones checked. Chest pain, fainting, or shortness of breath means call your local emergency number." }
        if s.contains("Bladder leaks") { return "Very common and very treatable: daily pelvic floor exercises help most women within a few months. A pelvic floor physical therapist can make a big difference." }
        if s.contains("Dryness") { return "Common, and nothing to be embarrassed about — over-the-counter moisturizers help, and your doctor has effective treatments." }
        if s.contains("Low mood") || s.contains("Anxious") { return "Hormone shifts can affect mood. Reach out to someone you trust and get outside today. If it lasts two weeks or more, talk to your doctor — and if you ever feel unsafe, call your local emergency number or reach out to a crisis line where you live." }
        if s.contains("Fatigue") { return "Short daylight walks and protein at breakfast help steady energy. Fatigue that doesn't lift with rest is worth a check-up (thyroid and iron are easy tests)." }
        if s.contains("Weight changes") { return "Muscle loss slows metabolism in this season — strength training twice a week and protein at every meal are the two biggest levers." }
        return nil
    }
}
