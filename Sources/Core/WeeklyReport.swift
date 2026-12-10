import Foundation

/// The weekly whole-person report (Android's data/WeeklyReport.kt): body, sleep, mind and faith side by side, and, the
/// part no single tracker can do, what actually helps this person, found by comparing their own days (mood on days
/// with a walk vs without, energy after a bedtime story, sleep after morning light). Everything is worked out on this
/// phone from the person's own logs; nothing is stored or sent.
enum WeeklyReport {
    /// The US activity guidelines: about 150 active minutes a week and strength work on 2 days.
    static let activeTargetMin = 150
    static let strengthTargetDays = 2

    struct Input {
        var today: String
        var faith: Bool
        var stepGoal: Int
        var stepHistory: [String: Int]
        var checkIns: [CheckIn]
        var coachDays: Set<String>
        var sleepByDay: [String: Int] = [:]
        var soundNights: [SleepSounds.Night] = []
        /// Mornings after a bedtime story or night prayer (the day the person woke up).
        var storyWakeDays: Set<String> = []
        var lightDays: Set<String> = []
        var calm: [CalmReading] = []
        var breath: [BreathPace.Reading] = []
        var prayerStreak = 0
        var now = Date()
        /// Last 7 days: active minutes from walks plus workouts, and days with strength work (nil = not known).
        var activeMinutes: Int? = nil
        var strengthDays: Int? = nil
    }

    /// A section of the report. `symbol` is an SF Symbol (Android draws its emoji as a line icon).
    struct Section: Equatable { let symbol: String; let title: String; let lines: [String] }
    struct Report: Equatable { let sections: [Section]; let helps: [String]; let focus: String; let hasEnough: Bool }

    // MARK: Day keys ("yyyy-MM-dd", counted in whole calendar days)

    private static let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private static let keyFormat: DateFormatter = {
        let f = DateFormatter(); f.calendar = cal; f.timeZone = cal.timeZone; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func plusDays(_ day: String, _ n: Int) -> String {
        guard let d = keyFormat.date(from: day), let r = cal.date(byAdding: .day, value: n, to: d) else { return day }
        return keyFormat.string(from: r)
    }
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = keyFormat.date(from: a), let y = keyFormat.date(from: b) else { return 0 }
        return cal.dateComponents([.day], from: x, to: y).day ?? 0
    }
    private static func days(_ today: String, _ from: Int, _ to: Int) -> [String] { (from...to).map { plusDays(today, -$0) } }

    static func f1(_ x: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US"), x) }
    static func grouped(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
    /// "7h 05m".
    static func hm(_ min: Int) -> String { "\(min / 60)h " + String(format: "%02d", min % 60) + "m" }
    private static func avg(_ xs: [Double]) -> Double { xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count) }
    private static func avg(_ xs: [Int]) -> Double { avg(xs.map(Double.init)) }
    private static func s(_ n: Int) -> String { n == 1 ? "" : "s" }

    /// One comparison: the average of `value` on days in `set` against days not in it, when each side has 3+ days.
    static func compare(_ days: [String], _ set: Set<String>, _ value: (String) -> Double?) -> (with: Double, without: Double)? {
        let with = days.filter { set.contains($0) }.compactMap(value)
        let without = days.filter { !set.contains($0) }.compactMap(value)
        return with.count < 3 || without.count < 3 ? nil : (avg(with), avg(without))
    }

    static func build(_ i: Input) -> Report {
        let week = days(i.today, 0, 6), prev = days(i.today, 7, 13), month = days(i.today, 0, 27)
        let weekSet = Set(week), prevSet = Set(prev)
        var sections: [Section] = []

        // Body
        let steps = week.compactMap { i.stepHistory[$0] }, stepsPrev = prev.compactMap { i.stepHistory[$0] }
        var body: [String] = []
        if !steps.isEmpty {
            let a = Int(avg(steps).rounded())
            var line = "Steps: about \(grouped(a)) a day"
            if !stepsPrev.isEmpty {
                let d = a - Int(avg(stepsPrev).rounded())
                line += d >= 500 ? ", up \(grouped(d)) on last week" : d <= -500 ? ", down \(grouped(-d)) on last week" : ", about the same as last week"
            }
            body.append(line + ".")
            let hit = steps.filter { $0 >= i.stepGoal }.count
            body.append(steps.count == 1 ? "Goal reached on \(hit) of 1 day." : "Goal reached on \(hit) of \(steps.count) days.")
        }
        let workouts = week.filter { i.coachDays.contains($0) }.count
        if workouts > 0 { body.append("Workouts: \(workouts) this week.") }
        if let m = i.activeMinutes, m > 0 {
            body.append(m >= activeTargetMin ? "Active minutes: \(m), past the \(activeTargetMin) a week guidelines recommend."
                                             : "Active minutes: \(m) of \(activeTargetMin), from walks and workouts.")
        }
        if let d = i.strengthDays, d > 0 || (i.activeMinutes ?? 0) > 0 {
            body.append(d >= strengthTargetDays ? "Strength days: \(d), the \(strengthTargetDays) a week guidelines recommend." : "Strength days: \(d) of \(strengthTargetDays).")
        }
        if !body.isEmpty { sections.append(Section(symbol: "figure.walk", title: "Body", lines: body)) }

        // Sleep
        var sleep: [String] = []
        let mins = week.compactMap { i.sleepByDay[$0] }.filter { (120...960).contains($0) }
        if !mins.isEmpty {
            sleep.append("Sleep: \(hm(Int(avg(mins).rounded()))) a night on average (\(mins.filter { $0 >= 420 }.count) nights of 7 hours or more).")
        }
        let nights = i.soundNights.filter { weekSet.contains(AppStore.dayKey(Date(timeIntervalSince1970: Double($0.endMs) / 1000))) }
        if !nights.isEmpty {
            // Only what was counted: a night with coughing or snoring switched off adds nothing to that total.
            var parts: [String] = []
            let c = nights.filter(\.countedCoughs), sn = nights.filter(\.countedSnoring)
            if !c.isEmpty { parts.append("\(c.reduce(0) { $0 + $1.coughs }) coughs") }
            if !sn.isEmpty { parts.append("about \(sn.reduce(0) { $0 + $1.snoreMinutes }) minutes of snoring") }
            if !parts.isEmpty { sleep.append("Sleep sounds, \(nights.count) night\(s(nights.count)): \(parts.joined(separator: ", ")).") }
        }
        let stories = week.filter { i.storyWakeDays.contains($0) }.count
        if stories > 0 { sleep.append("\(i.faith ? "Bible bedtime stories or night prayers" : "Bedtime stories or wind-downs") on \(stories) night\(s(stories)).") }
        if !sleep.isEmpty { sections.append(Section(symbol: "moon", title: "Sleep", lines: sleep)) }

        // Mind
        var mind: [String] = []
        let ci = i.checkIns.filter { weekSet.contains($0.date) }
        if !ci.isEmpty {
            mind.append("Mood \(f1(avg(ci.map(\.mood))))/5 · energy \(f1(avg(ci.map(\.energy))))/5 · clarity \(f1(avg(ci.map(\.clarity))))/5, over \(ci.count) check-in\(s(ci.count)).")
            let prevCi = i.checkIns.filter { prevSet.contains($0.date) }
            if prevCi.count >= 2 {
                let d = avg(ci.map(\.mood)) - avg(prevCi.map(\.mood))
                if d >= 0.5 { mind.append("Your mood is brighter than last week.") }
                else if d <= -0.5 { mind.append("Your mood is lower than last week. Be gentle with yourself.") }
            }
        }
        let weekSec = 7 * 86_400.0
        let calmWeek = i.calm.filter { (0...weekSec).contains(i.now.timeIntervalSince($0.at)) }
        if !calmWeek.isEmpty { mind.append("Calm checks: \(calmWeek.count), resting heart about \(Int(avg(calmWeek.map(\.bpm)).rounded())) bpm.") }
        let br = i.breath.filter { (0...weekSec).contains(i.now.timeIntervalSince($0.at)) }
        if !br.isEmpty { mind.append("Breathing pace about \(Int(avg(br.map(\.perMinute)).rounded())) breaths a minute at rest.") }
        let light = week.filter { i.lightDays.contains($0) }.count
        if light > 0 { mind.append("Morning light on \(light) day\(s(light)).") }
        if !mind.isEmpty { sections.append(Section(symbol: "figure.mind.and.body", title: "Mind", lines: mind)) }

        // Faith (or peace)
        var soul: [String] = []
        let peace = ci.filter { $0.peace > 0 }
        if !peace.isEmpty { soul.append("\(i.faith ? "Peace with God" : "Inner peace"): \(f1(avg(peace.map(\.peace))))/5.") }
        if i.faith && i.prayerStreak > 0 { soul.append("Prayer streak: \(i.prayerStreak) day\(s(i.prayerStreak)).") }
        if !soul.isEmpty { sections.append(Section(symbol: i.faith ? "heart" : "leaf", title: i.faith ? "Faith" : "Peace", lines: soul)) }

        // What helps you: the person's own days, compared.
        let mood: (String) -> Double? = { d in i.checkIns.last { $0.date == d }.map { Double($0.mood) } }
        let energy: (String) -> Double? = { d in i.checkIns.last { $0.date == d }.map { Double($0.energy) } }
        let sleepMin: (String) -> Double? = { d in i.sleepByDay[d].flatMap { (120...960).contains($0) ? Double($0) : nil } }
        let moved = Set(month.filter { i.coachDays.contains($0) || (i.stepHistory[$0] ?? 0) >= i.stepGoal })
        var helps: [String] = []
        if let r = compare(month, moved, mood), r.with - r.without >= 0.4 { helps.append("On days you move, your mood averages \(f1(r.with)) vs \(f1(r.without)).") }
        if let r = compare(month, i.lightDays, mood), r.with - r.without >= 0.4 { helps.append("Morning light lifts you: mood \(f1(r.with)) on those days vs \(f1(r.without)).") }
        if let r = compare(month, i.storyWakeDays, energy), r.with - r.without >= 0.4 {
            helps.append("After a \(i.faith ? "Bible bedtime story" : "bedtime story"), your energy the next day averages \(f1(r.with)) vs \(f1(r.without)).")
        }
        if let r = compare(month, Set(i.lightDays.map { plusDays($0, 1) }), sleepMin), r.with - r.without >= 15 {
            helps.append("You sleep about \(Int((r.with - r.without).rounded())) minutes longer after mornings with light.")
        }
        let rested = Set(month.filter { (i.sleepByDay[$0] ?? 0) >= 420 })
        if let r = compare(month, rested, energy), r.with - r.without >= 0.4 { helps.append("After 7+ hours of sleep your energy averages \(f1(r.with)) vs \(f1(r.without)).") }

        let avgSleep = mins.count >= 3 ? avg(mins) : nil
        let moodAvg = ci.count >= 3 ? avg(ci.map(\.mood)) : nil
        let stepAvg = steps.count >= 3 ? avg(steps) : nil
        let focus: String
        if let a = avgSleep, a < 390 {
            focus = "This week: protect your sleep. Same bedtime each night, screens down 30 minutes before, and a \(i.faith ? "night prayer" : "wind-down") to help you settle."
        } else if let m = moodAvg, m < 2.8 {
            focus = "This week: be kind to yourself. A short walk in daylight, a calm session, and one person you talk to each day. If low mood lasts more than two weeks, talking to a doctor or counselor can really help."
        } else if let st = stepAvg, st < Double(i.stepGoal) * 0.6 {
            focus = "This week: a little more movement. Add one 10-minute walk a day, ideally in the morning light."
        } else if let first = helps.first {
            focus = "This week: do more of what works for you. " + first
        } else {
            focus = "This week: keep your rhythm, and check in each day so the report can show what helps you most."
        }
        let enough = sections.reduce(0) { $0 + $1.lines.count } >= 3
        return Report(sections: sections, helps: helps, focus: focus, hasEnough: enough)
    }

    /// The last 7 days as Apple Health gave them, over the days kept on the phone before them (the recent value wins).
    static func withKept(_ recent: [String: Int], kept: [String: Int]) -> [String: Int] {
        var out = kept
        for (day, value) in recent { out[day] = value }
        return out
    }

    /// Mornings after a bedtime story or night prayer, from the activity log's evenings.
    static func wakeDays(listenedEvenings: [String]) -> Set<String> { Set(listenedEvenings.map { plusDays($0, 1) }) }

    /// The last 7 days of workouts (CoachLog sessions "KIND:minutes") and walks: active minutes and strength days.
    static func activity(sessions: [String: [String]], walkMinutesByDay: [String: Int], today: String) -> (minutes: Int, strengthDays: Int) {
        let keys = Set(days(today, 0, 6))
        var minutes = 0, strength = Set<String>()
        for (day, list) in sessions where keys.contains(day) {
            for entry in list {
                let parts = entry.split(separator: ":"), kind = String(parts.first ?? ""), m = Int(parts.last ?? "") ?? 0
                if kind == "STRENGTH" { strength.insert(day) }
                if ["CARDIO", "WALK", "HIIT", "STRENGTH"].contains(kind) { minutes += m }
            }
        }
        for (day, m) in walkMinutesByDay where keys.contains(day) { minutes += m }
        return (minutes, strength.count)
    }
}
