import Foundation

/// Safety by age and pregnancy for every workout HolySteps plans (Android DailyCoach.kt, same rules):
/// - CDC / US Physical Activity Guidelines and WHO 2020: adults 65+ should do balance training with strength
///   (multicomponent activity) on 3 or more days a week, and falls are the biggest risk, so at 65+ the plan leaves out
///   jumping and sprints and adds balance on 3 days a week.
/// - ACOG Committee Opinion 804: about 150 minutes a week of moderate activity in pregnancy, no contact or fall-risk
///   activity, no long stretches lying flat on the back after the first trimester, and the warning signs to stop.
/// - Everyone: about 150 minutes of moderate activity a week and muscle-strengthening on 2 days.
enum WorkoutSafety {
    /// Jumping, running intervals and hill or stair sprints.
    static let highImpactRoutines: Set<String> = ["hiit_power", "tempo_intervals", "hill_stair_intervals"]
    /// The week after which long stretches lying flat on the back are left out (end of the first trimester).
    static let supineAfterWeek = 13
    private static let supineLimitSeconds = 60
    private static let supineMoves: Set<String> = ["Glute bridges", "Dead bug", "Bridge with march", "Modified hundred", "Single-leg stretch"]
    /// Program moves that jump or land hard, with a low-impact swap.
    static let noJumps: [String: String] = [
        "JUMP_JACK": "MARCH", "HIGH_KNEES": "MARCH", "SQUAT_JUMP": "SQUAT", "BURPEE_DOWN": "SQUAT", "SKATER": "SIDE_LUNGE_LEFT",
        "BUTT_KICK": "MARCH", "MOUNTAIN_CLIMBER": "BIRD_DOG", "BEAR_CRAWL": "BIRD_DOG", "LATERAL_SHUFFLE": "SIDE_LUNGE_LEFT",
    ]
    /// Program moves done flat on the back, with a swap on hands and knees or standing (pregnancy after week 13).
    static let offTheBack: [String: String] = [
        "GLUTE_BRIDGE": "SQUAT", "HIP_THRUST": "SUMO_SQUAT", "DEAD_BUG": "BIRD_DOG", "BICYCLE_CRUNCH": "BIRD_DOG",
        "RUSSIAN_TWIST": "BIRD_DOG",
    ]

    static let weeklyMinutes = 150
    static let strengthDays = 2
    static let balanceDays = 3

    /// ACOG's signs to stop exercising and call the doctor or midwife.
    static let pregnancyStopSigns = "Pregnant? Stop and call your doctor or midwife if you have vaginal bleeding, fluid leaking, regular painful contractions, dizziness or feeling faint, shortness of breath before you start, chest pain, a headache, muscle weakness that affects your balance, or calf pain or swelling. After week 13, do floor moves on your side or on hands and knees instead of flat on your back."
    static let olderNote = "At 65 and over, your plan leaves out jumping and sprints and adds balance work 3 days a week."
    static let balanceDayNote = "🦩 Balance day: at 65 and over, balance and strength work 3 days a week helps prevent falls."
    static let pregnancyEnergyNote = "Lots of energy today: keep it moderate, at a pace where you can still talk."

    /// Age from the optional birth year (Profile's Birth Year, or the AI age question).
    static var age: Int? {
        let y = UserDefaults.standard.integer(forKey: "checkupBirthYear")
        let year = y > 1900 ? y : AIAge.birthYear
        return year.map { Calendar(identifier: .gregorian).component(.year, from: Date()) - $0 }
    }
    static var olderAdult: Bool { (age ?? 0) >= 65 }

    /// Week of pregnancy while pregnancy mode is on or the Cycle goal is "I'm pregnant" (week 1 when no due date).
    static var pregnancyWeek: Int? {
        if let w = PregnancyMode.shared.week { return w }
        return UserDefaults.standard.string(forKey: "cycleGoal") == "PREGNANT" ? 1 : nil
    }

    /// At 65+: three balance days a week (Mon/Wed/Fri; Tue/Wed/Sat after menopause so the Vitality strength days stay).
    static func isBalanceDay(postMeno: Bool, date: Date = Date()) -> Bool {
        guard olderAdult, pregnancyWeek == nil else { return false }
        let wd = Calendar.current.component(.weekday, from: date)
        return postMeno ? [3, 4, 7].contains(wd) : [2, 4, 6].contains(wd)
    }

    /// Seconds of a routine spent lying flat on the back.
    static func supineSeconds(_ r: GuidedRoutine) -> Int {
        r.steps.filter { s in
            let name = s.name.components(separatedBy: " · round").first ?? s.name
            return !s.rest && (supineMoves.contains(name) || s.cue.range(of: "on your back", options: .caseInsensitive) != nil || s.cue.hasPrefix("Lie still"))
        }
        .reduce(0) { $0 + $1.seconds }
    }

    /// Safe for week [week] of pregnancy: no high-impact or fall-risk session, and after week 13 at most a minute on the back.
    static func pregnancySafe(_ r: GuidedRoutine, week: Int) -> Bool {
        !highImpactRoutines.contains(r.id) && r.id != "park_bench_circuit"
            && (week <= supineAfterWeek || supineSeconds(r) <= supineLimitSeconds)
    }

    /// A routine with ACOG's signs to stop as its caution (shown before the first move).
    static func withStopSigns(_ r: GuidedRoutine) -> GuidedRoutine {
        GuidedRoutine(id: r.id, title: r.title, kind: r.kind, summary: r.summary, equipment: r.equipment, caution: pregnancyStopSigns,
                      venue: r.venue, zones: r.zones, externalRoute: r.externalRoute, nominalMinutes: r.nominalMinutes, steps: r.steps)
    }

    /// A program move made safe for this person: no jumps at 65+ or in pregnancy, nothing flat on the back after week 13.
    static func programMove(_ m: String) -> String {
        var out = m
        if olderAdult || pregnancyWeek != nil { out = noJumps[out] ?? out }
        if let w = pregnancyWeek, w > supineAfterWeek { out = offTheBack[out] ?? out }
        return out
    }
}
