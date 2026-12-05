import Foundation

/// Android's cycle math (AppViewModel.computeCycleDay / computeCyclePrediction, CycleSigns.predictedCycleLength and
/// daysLate). Dates are the phone's local days.
enum CycleLogic {
    static let lateMaxDays = 60

    static func days(_ a: Date, _ b: Date) -> Int {
        let c = Calendar.current
        return c.dateComponents([.day], from: c.startOfDay(for: a), to: c.startOfDay(for: b)).day ?? 0
    }
    static func plus(_ d: Date, _ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: d)) ?? d }

    /// A late period keeps counting (day 31 of 28), and so does a long gap: the day is never rolled over into a made-up
    /// cycle. Far past due (isStale) the screens say "Day N since your last period" and stop predicting.
    static func cycleDay(lastStart: Date, length: Int, today: Date = Date()) -> Int {
        max(1, days(lastStart, today) + 1)
    }

    /// More than the cycle length plus 60 days since the last start: predictions, the fertile window and the late notice
    /// are hidden, and she's asked to log her last period or pause predictions.
    static func isStale(lastStart: Date, length: Int, today: Date = Date()) -> Bool {
        days(lastStart, today) > max(1, length) + lateMaxDays
    }

    static func daysLate(lastStart: Date, length: Int, today: Date = Date()) -> Int {
        let late = days(plus(lastStart, length), today)
        return (1...lateMaxDays).contains(late) ? late : 0
    }

    /// Bleeding logged this soon after a period started is that period's day 2, 3 and so on, never a new period (as
    /// Flo, Clue and Apple Health keep a period's days together). Without this, logging "period start" again on day 2
    /// started the cycle over at Day 1 and taught the app a one-day cycle. Android: CycleSigns.SAME_PERIOD_DAYS.
    static let samePeriodDays = 10

    /// Period starts with any start less than [samePeriodDays] after the one before it folded into that period (its
    /// earliest day stays the start). Sorted, no repeats. Android: CycleSigns.mergeStarts.
    static func mergeStarts(_ starts: [Date]) -> [Date] {
        var out: [Date] = []
        for s in Set(starts.map { Calendar.current.startOfDay(for: $0) }).sorted() {
            if let prev = out.last, days(prev, s) < samePeriodDays { continue }
            out.append(s)
        }
        return out
    }

    /// The day of the period already logged that [day] falls on (2…samePeriodDays), or nil when it would be a new one.
    static func dayOfLoggedPeriod(_ day: Date, starts: [Date]) -> Int? {
        guard let start = mergeStarts(starts).last(where: { days($0, day) >= 0 }) else { return nil }
        let d = days(start, day)
        return (1..<samePeriodDays).contains(d) ? d + 1 : nil
    }

    static func cycleLengths(_ starts: [Date]) -> [Int] {
        let s = starts.sorted()
        return zip(s, s.dropFirst()).map { days($0, $1) }.filter { (15...90).contains($0) }
    }

    /// The average of the last 6 typical cycles out of the last 12; with fewer than 3, the entered length counts too.
    static func predictedLength(_ starts: [Date], fallback: Int) -> Int {
        let base = min(90, max(15, fallback))
        let lens = Array(cycleLengths(starts).suffix(12))
        if lens.isEmpty { return base }
        if lens.count < 3 { return Int((Double(lens.reduce(0, +) + base) / Double(lens.count + 1)).rounded()) }
        let median = lens.sorted()[lens.count / 2]
        var typical = lens.filter { abs($0 - median) <= 9 }
        if typical.isEmpty { typical = lens }
        return min(90, max(15, weightedAverage(Array(typical.suffix(6)))))
    }

    /// The most recent cycle counts 3 times, the one before it twice, every other once (oldest first in [lens]).
    static func weightedAverage(_ lens: [Int]) -> Int {
        guard !lens.isEmpty else { return 28 }
        var sum = 0.0, weights = 0.0
        for (i, l) in lens.reversed().enumerated() {
            let w: Double = i == 0 ? 3 : i == 1 ? 2 : 1
            sum += w * Double(l); weights += w
        }
        return Int((sum / weights).rounded())
    }

    struct Prediction {
        let nextPeriod: Date, fertileStart: Date, fertileEnd: Date, ovulation: Date
        let daysUntil: Int, daysLate: Int
    }

    /// [luteal]: her learned luteal length (CycleModel, 13 days by default), so ovulation is one answer everywhere.
    static func predict(lastStart: Date, length: Int, periodLength: Int, today: Date = Date(), luteal: Int = CycleModel.luteal) -> Prediction {
        let late = daysLate(lastStart: lastStart, length: length, today: today)
        var start = Calendar.current.startOfDay(for: lastStart)
        var guardN = 0
        while late == 0 && guardN < 24 {
            let probe = plus(start, length)
            if probe > today { break }
            start = probe; guardN += 1
        }
        let next = plus(start, length)
        let ov = CycleModel.ovulationDay(cycleLength: length, periodLength: periodLength, luteal: luteal) - 1
        return Prediction(nextPeriod: next, fertileStart: plus(start, max(0, ov - 5)), fertileEnd: plus(start, ov + 1),
                          ovulation: plus(start, ov), daysUntil: days(today, next), daysLate: late)
    }

    /// One day's logged symptoms, tagged with which cycle day it fell on — Android's SymptomLog (AppState.kt),
    /// except Android freezes cycleDay at log time while this recomputes it from the period history, since the
    /// day-keyed symptom dictionary here doesn't carry its own cycle day.
    struct SymptomLogEntry { let date: String; let cycleDay: Int; let symptoms: Set<String> }

    /// Turns the day-keyed symptom log into dated, cycle-day-tagged entries for the insight engine below.
    /// Days before the earliest logged period start have no cycle day to anchor to, so they're left out.
    static func symptomHistory(_ symptoms: [String: [String]], periodStarts: [Date]) -> [SymptomLogEntry] {
        let starts = periodStarts.sorted()
        guard !starts.isEmpty else { return [] }
        return symptoms.compactMap { key, list in
            guard !list.isEmpty, let d = AppStore.date(fromKey: key), let start = starts.last(where: { $0 <= d }) else { return nil }
            return SymptomLogEntry(date: key, cycleDay: days(start, d) + 1, symptoms: Set(list))
        }
    }

    /// Android's buildInsights (CycleScreen.kt): which symptoms show up in which part of the cycle, from the
    /// person's own logged history — observational, never diagnostic. Needs at least 3 logged days.
    static func buildInsights(_ history: [SymptomLogEntry], conditions: Set<String>, periodLength: Int) -> [String] {
        guard history.count >= 3 else { return [] }
        var bySymptom: [String: [Int]] = [:]
        for log in history { for s in log.symptoms { bySymptom[s, default: []].append(log.cycleDay) } }
        let general = bySymptom
            .filter { $0.value.count >= 2 }
            .sorted { $0.value.count > $1.value.count }
            .map { pair -> String in
                let sorted = pair.value.sorted()
                let lo = sorted[sorted.count / 4]
                let hi = sorted[(sorted.count * 3) / 4]
                let range = lo == hi ? "day \(lo)" : "days \(lo)–\(hi)"
                return "\(pair.key) shows up most around cycle \(range) (logged \(pair.value.count)×)."
            }

        // Condition-aware pattern flags — observational only, never diagnostic, and always pointed at "worth
        // discussing with a doctor" rather than a verdict.
        var conditionInsights: [String] = []
        if conditions.contains("ENDOMETRIOSIS") {
            let painOutsidePeriod = history.filter { log in
                log.cycleDay > periodLength + 2 &&
                log.symptoms.contains { $0.contains("Pelvic pain") || $0.contains("intimacy") || $0.contains("bowel movements") || $0.contains("Cramps") }
            }.count
            if painOutsidePeriod >= 3 {
                conditionInsights.append("Pelvic pain has shown up outside your period in \(painOutsidePeriod) of your logs — a pattern worth raising with your doctor.")
            }
        }
        if conditions.contains("PCOS") {
            let pcosSet = Set(CycleLog.pcosSymptoms)
            let pcosSignals = history.filter { !$0.symptoms.isDisjoint(with: pcosSet) }.count
            if pcosSignals >= 3 {
                conditionInsights.append("PCOS-related symptoms have appeared in \(pcosSignals) of your logs — worth bringing up at your next doctor visit.")
            }
        }
        return conditionInsights + general
    }
}

/// Android's phase plans (data/AppState.kt phasePool), extracted to Resources/cycle_plans.json, with the same daily
/// rotation (dailyRotation / dailyPick on the local epoch day).
struct PhasePlan {
    let whyFeel, move, nourish, mind, mealIdea, mindsetTip: String
    let moveIdeas, eatMore, limitFoods, journalPrompts: [String]

    private static let pools: [String: [String: Any]] = {
        guard let url = Bundle.main.url(forResource: "cycle_plans", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return [:] }
        return obj
    }()

    static var epochDay: Int {
        let now = Date()
        return Int((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86_400)
    }

    static func rotation(_ pool: [String], _ count: Int, _ seed: Int) -> [String] {
        guard !pool.isEmpty else { return [] }
        let n = pool.count, start = ((seed % n) + n) % n
        return (0..<min(count, n)).map { pool[(start + $0) % n] }
    }

    static func forPhase(_ phase: CyclePhase, seed: Int = epochDay) -> PhasePlan? {
        guard let p = pools[phase.rawValue] else { return nil }
        func list(_ k: String) -> [String] { p[k] as? [String] ?? [] }
        func str(_ k: String) -> String { p[k] as? String ?? "" }
        return PhasePlan(whyFeel: rotation(list("whyFeelPool"), 1, seed).first ?? "", move: str("move"), nourish: str("nourish"), mind: str("mind"),
                         mealIdea: rotation(list("mealIdeaPool"), 1, seed).first ?? "", mindsetTip: rotation(list("mindsetTipPool"), 1, seed).first ?? "",
                         moveIdeas: rotation(list("moveIdeasPool"), 4, seed), eatMore: rotation(list("eatMorePool"), 4, seed),
                         limitFoods: rotation(list("limitPool"), 2, seed), journalPrompts: rotation(list("journalPool"), 4, seed))
    }
}

/// Flow and symptoms by day, kept only on this phone.
final class CycleLog: ObservableObject {
    static let shared = CycleLog()
    @Published private(set) var symptoms: [String: [String]] { didSet { SecureStore.set(symptoms, forKey: "cycleSymptoms") } }
    @Published private(set) var flow: [String: String] { didSet { SecureStore.set(flow, forKey: "cycleFlow") } }

    private init() {
        if let s = SecureStore.get([String: [String]].self, forKey: "cycleSymptoms") {
            symptoms = s
        } else {
            // Symptoms and flow by day are health data; migrate an older plaintext save once.
            let legacy = UserDefaults.standard.dictionary(forKey: "cycleSymptoms") as? [String: [String]] ?? [:]
            symptoms = legacy
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "cycleSymptoms") }
        }
        if let f = SecureStore.get([String: String].self, forKey: "cycleFlow") {
            flow = f
        } else {
            let legacy = UserDefaults.standard.dictionary(forKey: "cycleFlow") as? [String: String] ?? [:]
            flow = legacy
            if !legacy.isEmpty { SecureStore.set(legacy, forKey: "cycleFlow") }
        }
    }

    var today: Set<String> { Set(symptoms[AppStore.dayKey()] ?? []) }

    func toggle(_ s: String) {
        let k = AppStore.dayKey()
        var list = symptoms[k] ?? []
        if let i = list.firstIndex(of: s) { list.remove(at: i) } else { list.append(s) }
        symptoms[k] = list.isEmpty ? nil : list
        ActivityLog.shared.add(.tracker)
    }

    func setFlow(_ f: String) { flow[AppStore.dayKey()] = f; ActivityLog.shared.add(.tracker) }
    /// "None": takes today's flow off (or puts back an earlier value, for Undo).
    func restoreFlow(_ f: String?) { flow[AppStore.dayKey()] = f }
    func erase() { symptoms = [:]; flow = [:] }

    static let common = ["😣 Cramps", "😴 Tired", "🌊 Bloating", "🤕 Headache", "😤 Irritable", "😢 Low mood",
                         "😰 Anxious", "🍫 Cravings", "💧 Acne", "🌸 Tender breasts", "🔙 Back pain", "😵 Nausea",
                         "🌙 Poor sleep", "✨ Energetic", "😊 Happy", "💗 High libido"]
    static let flows = ["Spotting", "Light", "Medium", "Heavy", "Very heavy"]
    /// The Flow today slider: None (takes today's mark off) to Very heavy.
    static let sliderFlows = ["None"] + flows

    /// Android's MORE_SYMPTOMS: extra symptoms grouped by kind, behind a "More symptoms" expand toggle
    /// (CycleScreen.kt). With the common list above, 70+ symptoms in all.
    static let more: [(String, [String])] = [
        ("Pain", ["🦵 Leg aches", "🤕 Migraine", "💢 Joint pain", "🫄 Lower belly pain", "🦴 Hip pain", "🌡️ Ovulation pain"]),
        ("Mood", ["😐 Mood swings", "😠 Angry", "🥹 Sensitive", "😶 Numb", "😌 Calm", "🤩 Confident", "😟 Worried", "😔 Lonely"]),
        ("Mind", ["🌫️ Brain fog", "🎯 Focused", "🌀 Can't concentrate", "💭 Forgetful", "🧠 Creative"]),
        ("Body", ["🌡️ Hot flashes", "🥶 Chills", "💦 Night sweats", "🫀 Racing heart", "😵‍💫 Dizzy", "💧 Water retention", "⚖️ Weight up", "🦶 Swollen feet", "👐 Swollen hands"]),
        ("Skin & hair", ["🧴 Dry skin", "✨ Glowing skin", "🌋 Breakout", "🔴 Redness", "💇 Oily hair", "🪮 Hair shedding"]),
        ("Digestion", ["🚽 Constipation", "💩 Diarrhea", "🔥 Heartburn", "🫃 Gas", "🍽️ Big appetite", "🙅 No appetite", "🧂 Salt cravings", "🍬 Sweet cravings"]),
        ("Sleep & energy", ["😪 Trouble falling asleep", "🌜 Woke up at night", "😴 Slept well", "🔋 Low energy", "⚡ High energy", "🥱 Sleepy all day"]),
        ("Discharge & sex", ["💧 Light spotting", "🩸 Heavy flow", "🧊 Clots", "🤍 Discharge", "💔 Low libido", "💞 Felt close"]),
        ("Breasts", ["🌸 Breast swelling", "⚡ Breast pain", "💗 Sensitive nipples"]),
        ("Other", ["🤧 Cold or flu", "😷 Sore throat", "🤒 Fever", "🏃 Worked out", "🍷 Had alcohol", "✈️ Travel", "💊 Took pain relief"]),
    ]
    /// Extra, opt-in chips for people tracking PCOS or endometriosis (Profile → Health Profile). Self-reported only.
    static let pcosSymptoms = ["💇 Hair thinning", "🌾 Extra hair growth", "⚖️ Weight shift", "🍬 Sugar cravings", "🔵 Skipped cycle", "💧 Oily skin/cystic acne"]
    static let endoSymptoms = ["🔥 Pelvic pain (non-period)", "💥 Pain during intimacy", "🚽 Pain with bowel movements", "🩸 Heavy clotting", "🦵 Pain down the leg", "🤢 Period-time GI upset"]

    /// Android's symptomRelief: a short, safe care tip for the common symptoms.
    static func relief(_ s: String) -> String? {
        let tips: [(String, String)] = [
            ("Cramps", "Heat on your lower belly and a gentle walk can ease cramps. An over-the-counter pain reliever like ibuprofen, taken as the label says, helps many people."),
            ("Tired", "Prioritize an earlier bedtime and short daylight walks. Iron and hydration help."),
            ("Bloating", "Drink more water, go easy on salt, and try peppermint or ginger tea."),
            ("Headache", "Hydrate, rest your eyes from screens, and try a cool cloth on your forehead."),
            ("Irritable", "Give yourself extra margin today. A slow walk and deep breaths reset the nervous system."),
            ("Low mood", "Reach out to someone you trust and get some sunlight. If low mood lasts for weeks, talk to a doctor."),
            ("Anxious", "Try box breathing: in 4, hold 4, out 4, hold 4. Repeat 4 times."),
            ("Cravings", "Pair sweets with protein or fiber, like dark chocolate with nuts or fruit with yogurt, to keep energy steadier."),
            ("Acne", "Gentle cleansing, no picking, and plenty of water. Hormonal breakouts usually pass with the phase."),
            ("Tender", "A supportive bra and less caffeine can help."),
            ("Back pain", "Heat, gentle stretching (child's pose, cat-cow), and an easy walk."),
            ("Nausea", "Small, plain meals, ginger, and fresh air. Sip water slowly."),
            ("Poor sleep", "Keep your room cool and dark and put the phone away 30 minutes before bed."),
            // Condition-specific extras (PCOS / endometriosis): always steer toward a doctor for anything persistent.
            ("Pelvic pain", "A heating pad, slow movement, and resting in a position that eases pressure can help. If it's severe or new, check with your doctor."),
            ("intimacy", "A warm bath beforehand and open communication with your partner can help. Pain here is worth discussing with your doctor."),
            ("bowel movements", "Gentle movement, hydration, and a fiber-rich meal may ease this. If it keeps happening, mention it to your doctor."),
            ("clotting", "Track how often this happens — heavy clotting most cycles is worth discussing with your doctor."),
            ("down the leg", "Rest and gentle stretching may help short-term. Pain radiating down the leg is worth raising with your doctor."),
            ("GI upset", "Bland, small meals and ginger tea may settle this. Let your doctor know if it happens most cycles."),
            ("Hair thinning", "Gentle hair care and a balanced diet support hair health. If it continues, it's worth a conversation with your doctor."),
            ("hair growth", "This is common and manageable — your doctor can talk through options if it bothers you."),
            ("Weight shift", "Focus on consistent movement and whole foods over quick fixes. A doctor can help if changes feel outside your control."),
            ("Skipped cycle", "One skipped cycle usually isn't urgent, but a pattern of skipped cycles is worth bringing to your doctor."),
        ]
        return tips.first { s.contains($0.0) }?.1
    }
}
