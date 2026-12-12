import Foundation
import UserNotifications

// ═══════════════════════════════════════════════════════════════════════════════
// Step milestones with research references (STEP-MILESTONES-CONTRACT.md, owner approved Dec 12 2026).
// - At most one notification a day: the highest milestone the person qualifies for, the first time it's reached
//   that day. Off switch in Settings; nothing at night (10 PM to 6 AM, the app's quiet hours); never asks for
//   notification permission by itself.
// - Every number and study here is from the contract. Wording describes studies of groups, never the person.
// - Teen Mode: 3,000 / 6,000 / 9,000 / 12,000 with encouraging lines, no figures and no study card, on the ladder
//   only: teens never get app-initiated notifications (Android's Teen Mode rule), so no milestone, weekly or
//   creativity push. The creativity line has no teen notification to ride on, so teens don't get it either.
// - ADDENDUM 1 ("not only about death"): each milestone has several messages (mortality, mood, brain, body) that rotate:
//   never the same message two days running, at most one mortality message every 3 days. New: 5,000 (mood), a weekly
//   8,200-a-day average (Sunday evening, once a week), and a creativity note after a recorded walk of 1,000+ steps
//   (once a week, Teen Mode too). The weekly 150 brisk minutes is left out: the app has no per-minute cadence outside
//   recorded walks (and those measure pace by speed outdoors), and the contract says to skip it then.
// - On-device step counts only (Apple Health and walks logged by hand). Nothing is sent or backed up (Backup.isDeviceKey).
// ═══════════════════════════════════════════════════════════════════════════════

enum StepMilestones {
    /// What a message is about. At most one mortality message every 3 days.
    enum Kind: String, Codable { case mortality, mood, brain, body, cheer }

    /// One message a milestone can send: its finding, short reference and citation.
    struct Message: Equatable {
        /// "<milestone id>.<variant>", e.g. "m4000.mood"; the route opens its study card.
        let key: String
        let kind: Kind
        let finding: String
        let ref: String?
        let citation: String?
        let link: String?
    }

    struct Milestone: Equatable, Identifiable {
        let id: String
        let steps: Int
        /// The kind of the main message (finding/ref/citation below).
        var kind: Kind = .mortality
        /// The finding, in English (the notification's body and the card's first line). mAge's has {0} for its range.
        let finding: String
        /// The short reference, the notification's last line. Nil for teen milestones.
        let ref: String?
        /// The full citation on the study card (not translated: authors and journal).
        let citation: String?
        /// "Read the study".
        let link: String?
        /// More lines the study card may add (only figures from the contract).
        let extras: [String]
        /// The other messages it may send instead (ADDENDUM 1), rotated with the main one.
        var alts: [Message] = []

        /// Every message, the main one first.
        var messages: [Message] {
            [Message(key: id + ".main", kind: kind, finding: finding, ref: ref, citation: citation, link: link)] + alts
        }
    }

    /// Who the person is, as far as this phone knows.
    struct Person: Equatable {
        var teen: Bool
        var age: Int?
        var female: Bool?
    }

    // MARK: Copy (English; Spanish in Resources/ios_es_milestones.json)

    static let titleTemplate = "{0} steps today"
    static let cardTitleTemplate = "{0} steps"
    static let rangeOlder = "6,000–8,000"
    static let rangeYounger = "8,000–10,000"
    static let unknownAgeRange = "6,000–8,000 if 60 or older, 8,000–10,000 if younger"
    static let ageFinding = "The range where studies of people your age saw the benefit to lifespan level off: {0} steps a day."
    static let rangeForAge = "Range for your age: {0}"
    static let researchHeader = "What the research found"
    static let m7000ListHeader = "Compared with people walking about 2,000 steps a day, people walking about 7,000 had:"
    static let m7000List = [
        "47% lower risk of early death",
        "38% lower risk of dementia",
        "28% fewer falls",
        "25% lower risk of heart disease",
        "22% fewer depression symptoms",
        "47% lower risk of heart-related death",
        "37% lower risk of cancer death",
    ]
    static let footer = "These come from studies of large groups. They show a link, not a promise for you. Talk to your doctor about your own health."
    static let readStudy = "Read the study"
    static let reachedAt = "Reached at {0}"
    static let notReached = "Not reached yet today"
    static let ladderTitle = "Step milestones"
    static let turnOff = "Turn off milestones"
    static let settingsAbout = "Get a note when you pass a step milestone, with what studies of large groups found. At most one a day."
    static let settingsAboutTeen = "See a cheer on the Fitness tab when you pass 3,000, 6,000, 9,000 and 12,000 steps."
    static let settingsOn = "On · at most one a day"

    static let banachRef = "Banach et al., Eur J Prev Cardiol, 2023"
    static let bizzRef = "Bizzozero-Peroni et al., JAMA Netw Open, 2024"
    static let delPozoRef = "del Pozo Cruz et al., JAMA Neurol, 2022"
    static let delPozoCitation = "del Pozo Cruz B, et al. JAMA Neurol. 2022;79(10):1059-1063. doi:10.1001/jamaneurol.2022.2672"
    static let delPozoLink = "https://doi.org/10.1001/jamaneurol.2022.2672"
    static let dingRef = "Ding et al., Lancet Public Health, 2025"
    static let dingCitation = "Ding D, et al. Lancet Public Health. 2025. PubMed 40713949"
    static let dingLink = "https://pubmed.ncbi.nlm.nih.gov/40713949"
    /// The study-card line for mood messages (Xu 2024, 75 randomized trials). No percentage.
    static let xuLine = "Trials also show walking itself can ease symptoms of depression and anxiety."
    static let xuCitation = "Xu Z, et al. The Effect of Walking on Depressive and Anxiety Symptoms. JMIR Public Health Surveill. 2024;10:e48355. doi:10.2196/48355"
    static let xuLink = "https://doi.org/10.2196/48355"

    static let m2500 = Milestone(
        id: "m2500", steps: 2_500,
        finding: "A 2023 study of 226,000 people found heart-related deaths start falling from about 2,300 steps a day, and each extra 500 steps was linked to 7% fewer.",
        ref: banachRef,
        citation: "Banach M, et al. Eur J Prev Cardiol. 2023;30(18):1975-1985. doi:10.1093/eurjpc/zwad229",
        link: "https://doi.org/10.1093/eurjpc/zwad229", extras: [])
    static let m4000 = Milestone(
        id: "m4000", steps: 4_000,
        finding: "That's about where studies start to see a lower risk of death from any cause. Each extra 1,000 steps was linked to 15% lower risk.",
        ref: banachRef,
        citation: "Banach M, et al. Eur J Prev Cardiol. 2023;30(18):1975-1985. doi:10.1093/eurjpc/zwad229",
        link: "https://doi.org/10.1093/eurjpc/zwad229",
        extras: ["Each extra 1,000 steps a day was also linked to 9% lower risk of depression."],
        alts: [
            Message(key: "m4000.mood", kind: .mood,
                    finding: "In studies of nearly 100,000 adults, each extra 1,000 steps a day was linked to 9% lower risk of depression.",
                    ref: bizzRef, citation: bizzozeroCitation, link: bizzozeroLink),
            Message(key: "m4000.brain", kind: .brain,
                    finding: "In a study of 78,000 adults, about 3,800 steps a day was linked to 25% lower dementia risk.",
                    ref: delPozoRef, citation: delPozoCitation, link: delPozoLink),
        ])
    /// The depression line's own study (m4000's card).
    static let bizzozeroCitation = "Bizzozero-Peroni B, et al. JAMA Netw Open. 2024;7(12):e2451208. doi:10.1001/jamanetworkopen.2024.51208"
    static let bizzozeroLink = "https://doi.org/10.1001/jamanetworkopen.2024.51208"
    static let m4400 = Milestone(
        id: "m4400", steps: 4_400,
        finding: "In a study of women averaging 72 years old, about 4,400 steps a day was linked to 41% lower death rates than about 2,700.",
        ref: "Lee et al., JAMA Intern Med, 2019",
        citation: "Lee I-M, et al. JAMA Intern Med. 2019;179(8):1105-1112. doi:10.1001/jamainternmed.2019.0899",
        link: "https://doi.org/10.1001/jamainternmed.2019.0899", extras: [])
    static let m5000 = Milestone(
        id: "m5000", steps: 5_000, kind: .mood,
        finding: "Studies of adults found those walking 5,000 or more a day reported fewer symptoms of depression.",
        ref: bizzRef, citation: bizzozeroCitation, link: bizzozeroLink, extras: [])
    static let m7000 = Milestone(
        id: "m7000", steps: 7_000,
        finding: "A 2025 review of 57 studies found people walking about 7,000 a day had a 47% lower risk of early death than people walking 2,000.",
        ref: dingRef, citation: dingCitation, link: dingLink, extras: [],
        alts: [
            Message(key: "m7000.mood", kind: .mood,
                    finding: "Across 33 studies, adults walking 7,000 or more a day had a lower risk of depression over time.",
                    ref: bizzRef, citation: bizzozeroCitation, link: bizzozeroLink),
            Message(key: "m7000.body", kind: .body,
                    finding: "A 2025 review of 57 studies linked about 7,000 a day to 38% lower dementia risk and 28% fewer falls, compared with 2,000.",
                    ref: dingRef, citation: dingCitation, link: dingLink),
        ])
    static func mAge(olderThan60: Bool) -> Milestone {
        Milestone(id: "mAge", steps: olderThan60 ? 6_000 : 8_000, finding: ageFinding,
                  ref: "Paluch et al., Lancet Public Health, 2022",
                  citation: "Paluch AE, et al. Lancet Public Health. 2022;7(3):e219-e228. doi:10.1016/S2468-2667(21)00302-9",
                  link: "https://doi.org/10.1016/S2468-2667(21)00302-9", extras: [])
    }
    static let m9800 = Milestone(
        id: "m9800", steps: 9_800, kind: .brain,
        finding: "In a study of 78,000 adults, about 9,800 steps a day was linked to half the risk of dementia.",
        ref: delPozoRef, citation: delPozoCitation, link: delPozoLink,
        extras: ["People who spent 30 minutes a day walking briskly (about 112 steps a minute) had 62% lower dementia risk than people who strolled (about 30 steps a minute)."])

    static let teen: [Milestone] = [
        Milestone(id: "t3000", steps: 3_000, kind: .cheer, finding: "Great start!", ref: nil, citation: nil, link: nil, extras: []),
        Milestone(id: "t6000", steps: 6_000, kind: .cheer, finding: "Nice walking!", ref: nil, citation: nil, link: nil, extras: []),
        Milestone(id: "t9000", steps: 9_000, kind: .cheer, finding: "Keep it up!", ref: nil, citation: nil, link: nil, extras: []),
        Milestone(id: "t12000", steps: 12_000, kind: .cheer, finding: "What a walk!", ref: nil, citation: nil, link: nil, extras: []),
    ]

    // MARK: Choosing (pure, tested)

    /// The milestones this person qualifies for, fewest steps first.
    static func ladder(for p: Person) -> [Milestone] {
        if p.teen { return teen }
        var out = [m2500, m4000, m5000, m7000, m9800]
        if p.female == true, let a = p.age, a >= 65 { out.append(m4400) }
        if let a = p.age { out.append(mAge(olderThan60: a >= 60)) }
        return out.sorted { $0.steps < $1.steps }
    }

    /// The highest milestone reached at [steps], or nil.
    static func highest(steps: Int, person: Person) -> Milestone? {
        ladder(for: person).last { steps >= $0.steps }
    }

    // MARK: Rotation (ADDENDUM 1, pure, tested)

    /// A calendar day as a whole number, from its day key ("2026-12-12"), for "two days running" and "every 3 days".
    static func dayNumber(_ key: String) -> Int? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        return f.date(from: key).map { Int(($0.timeIntervalSince1970 / 86_400).rounded()) }
    }

    /// The last message sent, and the last day a mortality message was.
    struct Rotation: Codable, Equatable {
        var lastKey: String?
        var lastDay: Int?
        var lastMortalityDay: Int?
    }

    /// Never the same message two days running; at most one mortality message every 3 days.
    static func allowed(_ msg: Message, _ r: Rotation, day: Int) -> Bool {
        if msg.key == r.lastKey, let d = r.lastDay, day - d <= 1 { return false }
        if msg.kind == .mortality, let d = r.lastMortalityDay, day - d < 3 { return false }
        return true
    }

    /// One of the milestone's allowed messages, turning with the day; nil when all are resting.
    static func message(for m: Milestone, _ r: Rotation, day: Int) -> Message? {
        let ok = m.messages.filter { allowed($0, r, day: day) }
        guard !ok.isEmpty else { return nil }
        return ok[((day % ok.count) + ok.count) % ok.count]
    }

    static func after(_ r: Rotation, sent msg: Message, day: Int) -> Rotation {
        Rotation(lastKey: msg.key, lastDay: day, lastMortalityDay: msg.kind == .mortality ? day : r.lastMortalityDay)
    }

    struct Pick: Equatable {
        let milestone: Milestone
        let message: Message
    }

    /// What to send now: the highest milestone reached that has a message the rotation allows (the next one down when
    /// all of the highest's are resting); nil once one was sent today.
    static func toNotify(steps: Int, person: Person, notifiedToday: Bool, rotation: Rotation = Rotation(), day: Int = 0) -> Pick? {
        guard !notifiedToday else { return nil }
        for m in ladder(for: person).reversed() where steps >= m.steps {
            if let msg = message(for: m, rotation, day: day) { return Pick(milestone: m, message: msg) }
        }
        return nil
    }

    // MARK: Weekly and walk messages (ADDENDUM 1)

    static let weeklyAverage = 8_200
    static let weeklyTitle = "You averaged over 8,200 steps a day this week"
    static let m8200avg = Milestone(
        id: "m8200avg", steps: 8_200, kind: .body,
        finding: "In a study of 6,000+ adults tracked for about 4 years, walking more than 8,200 a day was linked to lower risk of obesity, sleep apnea, acid reflux and major depression.",
        ref: "Master et al., Nat Med, 2022",
        citation: "Master H, et al. Association of step counts over time with the risk of chronic disease in the All of Us Research Program. Nat Med. 2022;28(11):2301-2308. doi:10.1038/s41591-022-02012-w",
        link: "https://doi.org/10.1038/s41591-022-02012-w", extras: [])

    /// The weekly average: adults, Sunday from 5 PM, over 8,200 a day for the last 7 days, once a week at most.
    static func weeklyDue(average: Int, teen: Bool, weekday: Int, hour: Int, day: Int, lastWeeklyDay: Int?) -> Bool {
        guard !teen, average > weeklyAverage, weekday == 1, hour >= 17 else { return false }
        return lastWeeklyDay.map { day - $0 >= 7 } ?? true
    }

    static let creativityTitle = "Good walk"
    static let creativity = "In Stanford experiments, people came up with more creative ideas while walking than sitting, on average about 60% more."
    static let creativityRef = "Oppezzo and Schwartz, J Exp Psychol Learn Mem Cogn, 2014"
    static let creativityCitation = "Oppezzo M, Schwartz DL. Give your ideas some legs. J Exp Psychol Learn Mem Cogn. 2014;40(4):1142-1152. doi:10.1037/a0036577"
    static let creativityMinSteps = 1_000

    /// After a recorded walk of 1,000+ steps in one go, at most once a week. Everyone, Teen Mode included.
    static func creativityDue(walkSteps: Int, teen: Bool, day: Int, lastCreativityDay: Int?) -> Bool {
        guard !teen, walkSteps >= creativityMinSteps else { return false }
        return lastCreativityDay.map { day - $0 >= 7 } ?? true
    }

    /// The nature-walk tip (walk summary, never a push). Everyone.
    static let natureTip = "Walking in nature was found to lower anxiety and rumination (going over the same worries) compared with walking in the city."
    static let natureRef = "Bratman et al., Landscape and Urban Planning, 2015"
    static let natureCitation = "Bratman GN, et al. Landscape and Urban Planning. 2015;138:41-50. doi:10.1016/j.landurbplan.2015.02.005"

    static func milestone(id: String, person: Person) -> Milestone? {
        if id == "mAge" { return person.age.map { mAge(olderThan60: $0 >= 60) } }
        return (ladder(for: person) + [m2500, m4000, m4400, m5000, m7000, m9800, m8200avg]).first { $0.id == id }
    }

    /// A study card's milestone and message from its route: "m4000" (the main message) or "m4000.mood".
    static func card(_ route: String, person: Person) -> Pick? {
        let id = route.components(separatedBy: ".").first ?? route
        guard let m = milestone(id: id, person: person) else { return nil }
        let key = route.contains(".") ? route : id + ".main"
        guard let msg = m.messages.first(where: { $0.key == key }) else { return nil }
        return Pick(milestone: m, message: msg)
    }

    /// The age range text for mAge.
    static func range(age: Int?) -> String {
        guard let age else { return unknownAgeRange }
        return age >= 60 ? rangeOlder : rangeYounger
    }

    // MARK: Text (in the app's language)

    static func title(_ m: Milestone) -> String {
        tr(titleTemplate).replacingOccurrences(of: "{0}", with: m.steps.formatted(.number.locale(Locale(identifier: "en_US"))))
    }

    static func findingText(_ m: Milestone, age: Int?) -> String {
        tr(m.finding).replacingOccurrences(of: "{0}", with: range(age: age))
    }

    static func findingText(_ msg: Message, age: Int?) -> String {
        tr(msg.finding).replacingOccurrences(of: "{0}", with: range(age: age))
    }

    /// The notification: title "<n> steps today", the finding, and the short reference as the last line.
    static func notification(_ m: Milestone, _ message: Message? = nil, age: Int?) -> (title: String, body: String) {
        let msg = message ?? m.messages[0]
        let finding = findingText(msg, age: age)
        let head = m.id == m8200avg.id ? tr(weeklyTitle) : title(m)
        guard let ref = msg.ref else { return (head, finding) }
        return (head, finding + "\n" + tr(ref))
    }

    /// Every English line a person can see from this feature (for the Spanish and wording tests).
    static var allCopy: [String] {
        let ms = [m2500, m4000, m4400, m5000, m7000, mAge(olderThan60: true), m9800, m8200avg] + teen
        var out = [titleTemplate, cardTitleTemplate, unknownAgeRange, rangeForAge, researchHeader, m7000ListHeader, footer, readStudy,
                   reachedAt, notReached, ladderTitle, turnOff, settingsAbout, settingsAboutTeen, settingsOn] + m7000List
        for m in ms {
            out += m.extras
            for msg in m.messages { out.append(msg.finding); if let r = msg.ref { out.append(r) } }
        }
        out += [xuLine, weeklyTitle, creativityTitle, creativity, creativityRef, natureTip, natureRef]
        out += [MealWalk.title, MealWalk.tip, MealWalk.ref, MealWalk.addTime, MealWalk.timesHeader, MealWalk.about]
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: Settings and state (kept on this phone only: Backup.isDeviceKey)

    static let onKey = "stepMilestonesOn"
    static let stateKey = "stepMilestoneState"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    struct State: Codable, Equatable {
        var day: String = ""
        /// When each milestone was first seen reached today (seconds since 1970).
        var reached: [String: Double] = [:]
        var notified: Bool = false
        /// Kept across days: the rotation, and when the weekly and creativity messages last went.
        var rotation = Rotation()
        var lastWeeklyDay: Int?
        var lastCreativityDay: Int?
    }

    /// Today's state: a new day starts with nothing reached (the rotation and weekly memory stay).
    static func state(_ s: State, today: String) -> State {
        guard s.day != today else { return s }
        var n = State(day: today)
        n.rotation = s.rotation; n.lastWeeklyDay = s.lastWeeklyDay; n.lastCreativityDay = s.lastCreativityDay
        return n
    }

    /// What changes when [steps] are seen at [now]: newly reached milestones get their time, and the one to notify
    /// about (if any) marks the day as notified. Pure, tested.
    /// Whether this person gets milestone notifications at all: never in Teen Mode (ladder only).
    static func pushes(_ p: Person) -> Bool { !p.teen }

    static func observe(_ s0: State, steps: Int, person: Person, now: Date, today: String, canNotify: Bool) -> (State, Pick?) {
        let canNotify = canNotify && pushes(person)
        var s = state(s0, today: today)
        for m in ladder(for: person) where steps >= m.steps && s.reached[m.id] == nil { s.reached[m.id] = now.timeIntervalSince1970 }
        let day = dayNumber(today) ?? 0
        guard canNotify, let p = toNotify(steps: steps, person: person, notifiedToday: s.notified, rotation: s.rotation, day: day) else { return (s, nil) }
        s.notified = true
        s.rotation = after(s.rotation, sent: p.message, day: day)
        return (s, p)
    }

    static func load() -> State {
        guard let d = UserDefaults.standard.data(forKey: stateKey), let s = try? JSONDecoder().decode(State.self, from: d) else { return State() }
        return s
    }
    static func save(_ s: State) { if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: stateKey) } }

    /// The person as this phone knows them: Teen Mode, the optional birth year, and the sex chosen at setup.
    static var currentPerson: Person {
        let g = UserDefaults.standard.string(forKey: "gender") ?? ""
        return Person(teen: TeenProfile.isTeen, age: WorkoutSafety.age, female: g.isEmpty ? nil : g == "female")
    }

    /// Not in tests: unit tests host the app, and UI tests start with -uiTestReset.
    static let live: Bool = {
        let p = ProcessInfo.processInfo
        let unitTests = p.environment["XCTestConfigurationFilePath"] != nil || p.environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil
        return !unitTests && !p.arguments.contains("-uiTestReset")
    }()

    /// The app's quiet hours (TeenQuiet: 10 PM to 6 AM), for everyone.
    static func quiet(_ now: Date) -> Bool { TeenQuiet.isQuiet(now) }

    static let notifyPrefix = "stepMilestone."

    // MARK: Wiring

    /// Called whenever today's steps are read (StepsModel.refresh, a walk logged by hand, the background check).
    /// [week] is the last 7 days' steps (today included), for the Sunday weekly average.
    @MainActor static func seen(steps: Int, week: [Int] = [], now: Date = Date()) {
        guard live, !KidsMode.active else { return }
        let person = currentPerson
        let canNotify = enabled && !quiet(now) && pushes(person)
        let today = AppStore.dayKey(now)
        var (next, pick) = observe(load(), steps: steps, person: person, now: now, today: today, canNotify: canNotify)
        let day = dayNumber(today) ?? 0
        let cal = Calendar(identifier: .gregorian)
        let avg = week.count == 7 ? week.reduce(0, +) / 7 : 0
        let weekly = canNotify && pick == nil && weeklyDue(average: avg, teen: person.teen, weekday: cal.component(.weekday, from: now),
                                                           hour: Calendar.current.component(.hour, from: now), day: day, lastWeeklyDay: next.lastWeeklyDay)
        if weekly { next.lastWeeklyDay = day }
        let send: Pick? = pick ?? (weekly ? Pick(milestone: m8200avg, message: m8200avg.messages[0]) : nil)
        guard let send else { save(next); return }
        let before = load()
        let next0 = next
        // Only when notifications are already allowed: this never asks by itself. If it can't show, nothing is used up.
        Task {
            guard await notificationsAllowed() else {
                var s = next0
                s.notified = before.day == today ? before.notified : false
                s.rotation = before.rotation; s.lastWeeklyDay = before.lastWeeklyDay
                await MainActor.run { save(s) }
                return
            }
            await MainActor.run { save(next0) }
            let id = notifyPrefix + (send.milestone.id == m8200avg.id ? "week." : "") + today
            let (title, body) = await MainActor.run { notification(send.milestone, send.message, age: person.age) }
            await post(id: id, title: title, body: body, route: "milestone:\(send.message.key)", now: now)
        }
    }

    /// A recorded walk was saved: the creativity note, at most once a week (never in Teen Mode).
    @MainActor static func walkFinished(steps walkSteps: Int, now: Date = Date()) {
        guard live, !KidsMode.active, enabled, !quiet(now) else { return }
        let today = AppStore.dayKey(now)
        let s = state(load(), today: today)
        let day = dayNumber(today) ?? 0
        guard creativityDue(walkSteps: walkSteps, teen: TeenProfile.isTeen, day: day, lastCreativityDay: s.lastCreativityDay) else { return }
        Task {
            guard await notificationsAllowed() else { return }
            await MainActor.run { var cur = state(load(), today: today); cur.lastCreativityDay = day; save(cur) }
            let body = await MainActor.run { tr(creativity) + "\n" + tr(creativityRef) }
            let title = await MainActor.run { tr(creativityTitle) }
            await post(id: notifyPrefix + "walk." + today, title: title, body: body, route: "walk", now: now)
        }
    }

    private static func notificationsAllowed() async -> Bool {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    private static func post(id: String, title: String, body: String, route: String, now: Date) async {
        let c = UNUserNotificationCenter.current()
        // Merge with a step or streak nudge due at the same moment: the milestone wins.
        let soon = now.addingTimeInterval(15 * 60)
        let pending = await c.pendingNotificationRequests().filter { r in
            guard r.identifier.hasPrefix("dayNudge") else { return false }
            let next = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            return next.map { $0 <= soon } ?? true
        }
        if !pending.isEmpty { c.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier)) }
        let n = UNMutableNotificationContent()
        n.title = title
        n.body = body
        n.sound = .default
        n.threadIdentifier = "stepMilestone"
        n.userInfo = ["route": route]
        try? await c.add(UNNotificationRequest(identifier: id, content: n, trigger: nil))
    }
}

/// The optional "walk after meals" tip (off by default): a reminder at each time the person picks.
enum MealWalk {
    static let title = "Walk after meals"
    static let tip = "A short walk after eating, even 2 to 5 minutes, was shown to lower blood sugar and insulin compared with sitting."
    static let ref = "Buffey et al., Sports Med, 2022"
    static let citation = "Buffey AJ, et al. Sports Med. 2022;52(8):1765-1787."
    static let addTime = "Add a time"
    static let timesHeader = "Remind me at"
    static let about = "Off unless you turn it on. Reminders come at the times you pick."

    static let onKey = "mealWalkOn", timesKey = "mealWalkTimes"
    static let idPrefix = "mealWalk."
    static let maxTimes = 4

    static var on: Bool { UserDefaults.standard.bool(forKey: onKey) }
    /// Minutes after midnight, sorted.
    static var times: [Int] { (UserDefaults.standard.array(forKey: timesKey) as? [Int] ?? []).sorted() }

    static func set(on: Bool, times: [Int]) {
        UserDefaults.standard.set(on, forKey: onKey)
        UserDefaults.standard.set(Array(Set(times)).sorted().prefix(maxTimes).map { $0 }, forKey: timesKey)
        schedule()
    }

    static func schedule() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: (0..<maxTimes).map { idPrefix + "\($0)" })
        guard on, !times.isEmpty else { return }
        let ts = times
        Notify.whenAuthorized {
            for (i, m) in ts.prefix(maxTimes).enumerated() {
                let n = UNMutableNotificationContent()
                n.title = tr(title)
                n.body = tr(tip) + "\n" + tr(ref)
                n.sound = .default
                n.userInfo = ["route": "walk"]
                c.add(UNNotificationRequest(identifier: idPrefix + "\(i)", content: n,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: m / 60, minute: m % 60), repeats: true)))
            }
            NotificationBudget.trimSoon()
        }
    }
}
