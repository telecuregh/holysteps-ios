import Foundation

// Living Home: nothing on Home is static. Each part says something true about today, worked out on this phone from the
// person's own days (check-in, sleep and heart readings, steps, cycle, routines, findings). Nothing is sent anywhere.
//
// Design frame: just-in-time adaptive interventions (Nahum-Shani et al., Ann Behav Med 2018). Every time Home opens is a
// decision point; the person's own data are the tailoring variables; each part below has written decision rules, and
// "show nothing special" is always allowed. Adaptive screens must stay predictable (Gajos et al. 2008): sections never
// move or reorder, only what they say adapts, and the feelings' order is decided once when Home opens.
//
// Plain US English, short, warm; never "caused", never a diagnosis. Wellness mode uses no prayer or God words.

enum LivingHome {

    // MARK: Today's tailoring variables

    /// Everything Home's rules look at, gathered once per decision point. Pure data, so the rules can be tested.
    struct Today {
        var now = Date()
        var faith = true
        var male = false
        /// Minutes slept last night (Apple Health), when known.
        var sleepMin: Int? = nil
        var restingHR: Int? = nil, restingHRUsual: Int? = nil
        var hrvLow = false
        /// Today's check-in (1...5), when there is one.
        var mood: Int? = nil, peace: Int? = nil, energy: Int? = nil
        var yesterdayMood: Int? = nil
        /// Body & energy says today is a rest day (a flare, severe pain or no energy).
        var bodyRest = false
        /// A flare or bad pain logged today.
        var flareOrPain = false
        var perfectYesterday = false
        var prayerStreak = 0
        var prayedToday = false
        var walkStreak = 0
        var walkGoalMetYesterday = false
        /// The strongest "What your days show" finding that is a lever, by its id.
        var findingID: String? = nil
        /// Days until the next period, when it is estimated.
        var daysToPeriod: Int? = nil
        /// The day of the period, while it lasts.
        var periodDay: Int? = nil
        /// MensPhase's raw value for men.
        var mensPhase: String? = nil
        var postMeno = false
        /// Her own "My periods are changing" answer (perimenopause).
        var periMeno = false
        var sabbath = false
        var doneCount = 0
        var stepsToday = 0
        var workedOutToday = false

        var shortNight: Bool { (sleepMin ?? 999) < 360 }
        var heartUp: Bool { if let r = restingHR, let u = restingHRUsual { return r - u >= 5 }; return false }
        var lowCheckIn: Bool { (mood ?? 5) <= 2 || (peace ?? 5) <= 2 }
        /// Readiness says take it easy (short night, resting heart rate up, or HRV down).
        var takeItEasy: Bool { shortNight || heartUp || hrvLow }
    }

    /// Prayer (or practice) streak lengths worth a word on Home. Never used for the walking streak (P2).
    static let milestones: Set<Int> = [3, 7, 14, 21, 30, 40, 50, 100]
    static let heroMax = 44

    // MARK: 1. The hero's live line

    /// One plain line about today; the first rule that matches wins.
    static func heroLine(_ t: Today) -> String {
        // 1. Care today.
        if t.shortNight { return "Short night. Today's goal is gentler." }
        if t.heartUp { return "Your heart is working harder today. Go easy." }
        if t.lowCheckIn { return "A heavy start. Be gentle with yourself." }
        if t.bodyRest { return "A rest day. Your streak is safe." }
        // 2. A win.
        if t.perfectYesterday { return "Perfect Day yesterday. Keep it going." }
        if t.faith && milestones.contains(t.prayerStreak) { return "\(t.prayerStreak) days of prayer in a row." }
        // No line for walking-streak milestones (patent design-around P2, Nike US 9,375,608 family): the walking streak
        // is a plain counter, and yesterday's goal is said as a daily fact.
        if t.walkGoalMetYesterday { return "You hit your step goal yesterday." }
        // 3. A pattern from their own days.
        if let id = t.findingID, let line = patternLine(id, faith: t.faith) { return line }
        // 4. Cycle or season.
        if let n = t.daysToPeriod, (1...3).contains(n) {
            return n == 1 ? "Your period may start tomorrow." : "Your period is about \(n) days away."
        }
        if let n = t.periodDay { return "Period day \(n). Go gently." }
        if t.sabbath { return t.faith ? "Sabbath rest today." : "Your rest day today." }
        if t.male, let p = t.mensPhase, let line = mensLine[p] { return line }
        // 5. Progress.
        let hour = Calendar.current.component(.hour, from: t.now)
        if t.doneCount == 0 && hour < 12 { return t.faith ? "Start with a short prayer." : "Start with a morning intention." }
        // Nothing done yet: a welcoming next step, never a line of zeros.
        if t.doneCount == 0 { return t.faith ? "Begin today with one short prayer" : "Your first walk starts here" }
        if t.stepsToday <= 0 { return "\(t.doneCount) of 4 done today" }
        return "\(t.doneCount) of 4 done · \(t.stepsToday.formatted()) steps so far"
    }

    static let mensLine: [String: String] = [
        "peak": "Peak Drive: a day to push.", "build": "Build Mode: steady and consistent.",
        "rest": "Active Rest: gentle moves today.", "reset": "Reset Day: rest and plan the week.",
    ]

    /// A finding as one short plain line (only patterns worth acting on; never "caused").
    static func patternLine(_ id: String, faith: Bool) -> String? {
        let base = id.replacingOccurrences(of: "_rated", with: "")
        let faithOnly: Set<String> = ["prayed_mood", "prayed_peace", "bible_mood", "bible_peace", "devo_mood", "devo_peace", "listen_mood", "listen_peace"]
        if !faith && faithOnly.contains(base) { return nil }
        let lines: [String: String] = [
            "active_mood": "Your mood is higher on more active days.",
            "active_energy_next": "You have more energy after active days.",
            "active_sleep": "You sleep longer after more active days.",
            "morning_sleep": "You sleep better after morning walks.",
            "workout_energy": "Your energy is higher after workout days.",
            "workout_mood": "Your mood is higher on workout days.",
            "prayed_mood": "Your mood is higher on days you pray.",
            "prayed_peace": "You feel more peace on days you pray.",
            "calm_mood": "Stillness sessions go with better moods.",
            "journal_mood_next": "Journaling goes with a better next day.",
            "sleep_mood": "Good sleep goes with a better mood.",
            "sleep_energy": "Good sleep goes with more energy.",
            "sleep_steps": "You move more after a good night.",
            "bible_mood": "Your mood is higher on Bible days.",
            "bible_peace": "You feel more peace on Bible days.",
            "devo_mood": "Your mood is higher on devotional days.",
            "devo_peace": "You feel more peace on devotional days.",
            "listen_mood": "Your mood is higher on listening days.",
            "listen_peace": "Listening goes with more peace.",
            "light_energy": "Morning light goes with more energy.",
            "light_sleep": "You sleep better after morning light.",
            "story_sleep": "You sleep better with a sleep story.",
            "grateful_mood": "Gratitude goes with a better mood.",
            "grateful_peace": "Gratitude goes with more peace.",
        ]
        return lines[base]
    }

    // MARK: 2. "How are you feeling?" orders itself

    enum PartOfDay: String { case morning, midday, evening, night }
    static func partOfDay(_ d: Date) -> PartOfDay {
        let h = Calendar.current.component(.hour, from: d)
        switch h {
        case 5..<11: return .morning
        case 11..<17: return .midday
        case 17..<21: return .evening
        default: return .night
        }
    }

    struct FeelingContext {
        var lowCheckIn = false
        var workedOut = false
        /// Period days, or 1-3 days before.
        var periodNear = false
        var menopause = false
    }

    struct Tap: Codable, Equatable { let label: String; let ms: Int64 }

    /// Today's order for the feelings: context boost + personal habit, ties keep the default order.
    static func feelingOrder(_ labels: [String], context c: FeelingContext, taps: [Tap], now: Date = Date()) -> [String] {
        let part = partOfDay(now)
        let from = Int64((now.timeIntervalSince1970 - 28 * 86_400) * 1000)
        var tapCount: [String: Int] = [:]
        for t in taps where t.ms >= from && partOfDay(Date(timeIntervalSince1970: Double(t.ms) / 1000)) == part {
            tapCount[t.label, default: 0] += 1
        }
        func score(_ l: String) -> Int {
            var s = 0
            if c.lowCheckIn { if l == "Anxious" { s += 3 }; if l == "Overwhelmed" { s += 2 } }
            if c.workedOut && l == "Just worked out" { s += 3 }
            if c.periodNear && l == "Period days" { s += 3 }
            if c.menopause && l == "Menopause symptoms" { s += 2 }
            if part == .night && l == "Overwhelmed" { s += 1 }
            s += min(3, (tapCount[l] ?? 0) / 2)
            return s
        }
        return labels.enumerated()
            .map { (i: $0.offset, l: $0.element, s: score($0.element)) }
            .sorted { $0.s != $1.s ? $0.s > $1.s : $0.i < $1.i }
            .map { $0.l }
    }

    // MARK: 3. Today's four steps

    static func encouragement(_ plan: [Step], count: Int, faith: Bool) -> String {
        let done = plan.filter { $0.done }.map { $0.kind }
        let practice = faith ? "prayer" : "your practice"
        let reflected = done.contains { kind in
            switch kind {
            case .journal, .devotional, .bible: return true
            default: return false
            }
        }
        let care = done.contains(.checkIn) || done.contains(.cycleLog)
        if done.count == 4 { return "You made time for every part of your day. Which moment would you like to repeat tomorrow?" }
        if done.contains(.pray) && count > 0 { return "You made time for \(practice) and took \(count.formatted()) steps. What stayed with you?" }
        if reflected && care { return "You paused to reflect and checked in with yourself. What did you notice?" }
        if done.contains(.pray) { return "You made time for \(practice). Carry that quiet moment into the rest of your day." }
        if reflected { return "You took time to reflect. What’s one idea you want to keep?" }
        if care { return "You checked in with yourself. Let how you feel guide what comes next." }
        if done.contains(.workout) { return "You made time to move today. How do you feel afterward?" }
        if count > 0 { return "You’ve taken \(count.formatted()) steps today. Where did they take you?" }
        return "What would feel good to make time for today? Pick any activity below."
    }

    enum StepKind: Equatable { case pray, devotional, bible(String, Int), journal, walk, workout, checkIn, cycleLog }

    struct Step: Equatable {
        let kind: StepKind
        let emoji: String, title: String, subtitle: String
        let done: Bool
    }

    struct StepsInput {
        var faith = true
        var male = false
        // Faith
        var prayedToday = false
        var prayerStreak = 0
        /// The minute of the day they usually pray, when a routine is known.
        var prayerRoutineMinute: Int? = nil
        // Learn
        var devoDays14 = 0, bibleDays14 = 0, journalDays14 = 0
        var devoDoneToday = false
        var devoDay = 1
        var bibleReadToday = false
        var bibleStreak = 0
        var lastBook = "John", lastCh = 1
        var journaledToday = false
        var journalDays7 = 0
        // Move
        var sabbath = false
        var restDay = false
        var stepsToday = 0
        var target = 8000
        var targetReason: String? = nil
        var walkStreak = 0
        var stepsYesterday: Int? = nil
        /// Today's day of an active workout program, when it isn't finished yet.
        var programDay: Int? = nil
        var workedOutToday = false
        // Care
        var checkedIn = false
        var mood: Int? = nil, yesterdayMood: Int? = nil
        var periodDay: Int? = nil
        var cycleLoggedToday = false
    }

    /// Four rows in a fixed order (faith, learn, move, care), each chosen from the person's own data.
    static func steps(_ s: StepsInput) -> [Step] {
        [faithStep(s), learnStep(s), moveStep(s), careStep(s)]
    }

    /// One stable next action from today's real four-step plan. Care comes first on a hard day; otherwise the
    /// recommendation follows the person's day. Completed steps are never recommended.
    static func holyStep(_ steps: [Step], hour: Int, careFirst: Bool, routines: [String] = []) -> Step? {
        enum Role { case faith, learn, move, care }
        func role(_ kind: StepKind) -> Role {
            switch kind {
            case .pray: return .faith
            case .devotional, .bible(_, _), .journal: return .learn
            case .walk, .workout: return .move
            case .checkIn, .cycleLog: return .care
            }
        }

        let open = steps.filter { !$0.done }
        guard !open.isEmpty else { return nil }
        if !careFirst {
            for key in routines {
                if let match = open.first(where: { step in
                    switch step.kind {
                    case .pray: return ["open:Prayer Log", "open:Prayer List", "open:Pray"].contains(key)
                    case .walk: return ["move:walk", "open:Walk"].contains(key)
                    case .bible: return key == "open:Bible"
                    case .workout: return key == "open:Programs"
                    case .journal: return key == "open:Journal"
                    case .devotional: return key == "open:Devotional"
                    case .checkIn: return key == "open:Check In"
                    case .cycleLog: return key == "open:Cycle"
                    }
                }) { return match }
            }
            if hour < 17, let resume = open.first(where: {
                switch $0.kind {
                case .workout, .bible: return true
                default: return false
                }
            }) { return resume }
        }
        let order: [Role]
        if careFirst {
            order = [.care, .faith, .move, .learn]
        } else if hour < 11 {
            order = [.faith, .move, .learn, .care]
        } else if hour < 17 {
            order = [.move, .care, .learn, .faith]
        } else {
            order = [.care, .learn, .faith, .move]
        }
        for wanted in order {
            if let step = open.first(where: { role($0.kind) == wanted }) { return step }
        }
        return open.first
    }

    static func faithStep(_ s: StepsInput) -> Step {
        let title = s.faith ? "Pray" : "Practice"
        if s.prayedToday {
            let logged = s.faith ? "Prayer logged" : "Practice logged"
            return Step(kind: .pray, emoji: s.faith ? "🙏" : "🧘", title: title,
                        subtitle: s.prayerStreak >= 2 ? "\(logged) · \(s.prayerStreak) days in a row" : logged, done: true)
        }
        let sub: String
        if let m = s.prayerRoutineMinute {
            sub = (s.faith ? "You usually pray around " : "You usually practice around ") + RhythmsLogic.clock(m)
        } else {
            sub = s.faith ? "Start with a short prayer" : "Start with a morning intention"
        }
        return Step(kind: .pray, emoji: s.faith ? "🙏" : "🧘", title: title, subtitle: sub, done: false)
    }

    /// Which reading habit they actually keep: the devotional (3+ of the last 14 days, or nothing else), then Bible
    /// reading, then the journal. Wellness mode keeps the journal.
    enum Learn: Equatable { case devotional, bible, journal }
    static func learnChoice(_ s: StepsInput) -> Learn {
        if !s.faith { return .journal }
        if s.devoDays14 >= 3 { return .devotional }
        if s.bibleDays14 >= 3 { return .bible }
        if s.journalDays14 >= 3 { return .journal }
        return .devotional
    }

    static func learnStep(_ s: StepsInput) -> Step {
        switch learnChoice(s) {
        case .devotional:
            return Step(kind: .devotional, emoji: "📖", title: "Devotional",
                        subtitle: s.devoDoneToday
                            ? (s.devoDays14 >= 2 ? "Day \(max(1, s.devoDay - 1)) · done today · \(s.devoDays14) days in two weeks" : "Day \(max(1, s.devoDay - 1)) · done today")
                            : "Day \(s.devoDay) of your plan",
                        done: s.devoDoneToday)
        case .bible:
            return Step(kind: .bible(s.lastBook, s.lastCh), emoji: "📖", title: "Bible reading",
                        subtitle: s.bibleReadToday
                            ? (s.bibleStreak >= 2 ? "Read today · \(s.bibleStreak) days in a row" : "Read today")
                            : "Continue \(s.lastBook) \(s.lastCh)",
                        done: s.bibleReadToday)
        case .journal:
            return Step(kind: .journal, emoji: "✍️", title: "Journal",
                        subtitle: s.journaledToday
                            ? (s.journalDays7 >= 2 ? "Written today · \(s.journalDays7) days this week" : "Written today")
                            : "A few lines about today",
                        done: s.journaledToday)
        }
    }

    static func moveStep(_ s: StepsInput) -> Step {
        if let day = s.programDay {
            // A program day counts once a workout or walk is logged today (completing a day moves the program on).
            return Step(kind: .workout, emoji: "💪", title: "Workout",
                        subtitle: s.workedOutToday ? "Done today · Day \(day) is next" : "Day \(day) of your program",
                        done: s.workedOutToday)
        }
        if s.sabbath {
            return Step(kind: .walk, emoji: "🕊️", title: "Walk", subtitle: s.faith ? "Sabbath rest: no step goal today" : "Rest day: no step goal today", done: true)
        }
        if s.restDay {
            return Step(kind: .walk, emoji: "👣", title: "Walk", subtitle: "Rest day: your streak is safe", done: true)
        }
        let target = max(1, s.target)
        if s.stepsToday >= target {
            let sub: String
            if s.walkStreak >= 2 { sub = "Goal reached · \(s.walkStreak) days in a row" }
            else if let y = s.stepsYesterday, s.stepsToday > y, y > 0 { sub = "Goal reached · \((s.stepsToday - y).formatted()) more than yesterday" }
            else { sub = "Goal reached · \(s.stepsToday.formatted()) steps" }
            return Step(kind: .walk, emoji: "👣", title: "Walk", subtitle: sub, done: true)
        }
        let sub = s.targetReason.map { "\((target - s.stepsToday).formatted()) to go · \($0)" }
            ?? "\(s.stepsToday.formatted()) / \(target.formatted()) steps"
        return Step(kind: .walk, emoji: "👣", title: "Walk", subtitle: sub, done: false)
    }

    /// A short, true reason for today's step target (nil when it is the usual goal).
    static func targetReason(goal: Int, target: Int, reasons: [String]) -> String? {
        guard target != goal, target > 0 else { return nil }
        if target > goal { return "a stretch goal for a strong day" }
        let r = reasons.joined(separator: " ").lowercased()
        if r.contains("sleep") || r.contains("night") { return "a gentler goal after a short night" }
        if r.contains("energy") { return "a gentler goal for a low-energy day" }
        if ["pain", "cramp", "ache", "flare", "sore"].contains(where: { r.contains($0) }) { return "a gentler goal for a sore day" }
        return "a gentler goal for your rhythm today"
    }

    static func careStep(_ s: StepsInput) -> Step {
        if !s.male, let n = s.periodDay {
            let done = s.cycleLoggedToday || s.checkedIn
            return Step(kind: .cycleLog, emoji: "🌸", title: "Check in",
                        subtitle: done ? "Logged · period day \(n)" : "Log today's flow and how you feel", done: done)
        }
        let emoji = s.male ? "⚡" : "🌸"
        guard s.checkedIn else { return Step(kind: .checkIn, emoji: emoji, title: "Check in", subtitle: "10 seconds: mood, energy, peace", done: false) }
        let sub: String
        if let m = s.mood, let y = s.yesterdayMood {
            sub = m > y ? "Logged · mood up from yesterday" : (m < y ? "Logged · mood lower than yesterday, go gently" : "Logged · same mood as yesterday")
        } else {
            sub = "Logged — see your trends"
        }
        return Step(kind: .checkIn, emoji: emoji, title: "Check in", subtitle: sub, done: true)
    }

    // MARK: 4. Today's verse, chosen for the day

    enum Need: String, CaseIterable { case comfort, peace, rest, strength, gentleness, worship, joy }

    struct TaggedVerse: Equatable { let ref: String; let text: String }

    /// What today asks of the verse; nil keeps the usual rotation.
    static func verseNeed(_ t: Today) -> Need? {
        if (t.mood ?? 5) <= 2 { return .comfort }
        if (t.peace ?? 5) <= 2 { return .peace }
        if t.takeItEasy { return .rest }
        if t.flareOrPain || t.bodyRest { return .strength }
        if t.periodDay != nil { return .gentleness }
        if t.sabbath { return .worship }
        if t.perfectYesterday || milestones.contains(t.prayerStreak) { return .joy }   // not walking-streak milestones (P2)
        return nil
    }

    /// The small gold line above the verse.
    static func reasonLine(_ n: Need) -> String {
        switch n {
        case .comfort: "For a heavy heart"
        case .peace: "For a restless heart"
        case .rest: "For a tired day"
        case .strength: "For a hard day in your body"
        case .gentleness: "For a gentle day"
        case .worship: "For your Sabbath"
        case .joy: "For a day to give thanks"
        }
    }

    /// The same verse all day for a need: chosen by the day of the year.
    static func verse(for n: Need, date: Date = Date()) -> TaggedVerse {
        let list = verses[n] ?? []
        let day = Calendar.current.ordinality(of: .day, in: .year, for: date) ?? 1
        return list[day % max(1, list.count)]
    }

    /// King James Version (public domain), tagged by need.
    static let verses: [Need: [TaggedVerse]] = [
        .comfort: [
            TaggedVerse(ref: "Psalm 34:18", text: "The LORD is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit."),
            TaggedVerse(ref: "Matthew 5:4", text: "Blessed are they that mourn: for they shall be comforted."),
            TaggedVerse(ref: "Psalm 147:3", text: "He healeth the broken in heart, and bindeth up their wounds."),
            TaggedVerse(ref: "John 14:18", text: "I will not leave you comfortless: I will come to you."),
            TaggedVerse(ref: "Psalm 23:4", text: "Yea, though I walk through the valley of the shadow of death, I will fear no evil: for thou art with me; thy rod and thy staff they comfort me."),
            TaggedVerse(ref: "Psalm 46:1", text: "God is our refuge and strength, a very present help in trouble."),
            TaggedVerse(ref: "1 Peter 5:7", text: "Casting all your care upon him; for he careth for you."),
            TaggedVerse(ref: "Isaiah 41:10", text: "Fear thou not; for I am with thee: be not dismayed; for I am thy God: I will strengthen thee; yea, I will help thee; yea, I will uphold thee with the right hand of my righteousness."),
        ],
        .peace: [
            TaggedVerse(ref: "John 14:27", text: "Peace I leave with you, my peace I give unto you: not as the world giveth, give I unto you. Let not your heart be troubled, neither let it be afraid."),
            TaggedVerse(ref: "Philippians 4:7", text: "And the peace of God, which passeth all understanding, shall keep your hearts and minds through Christ Jesus."),
            TaggedVerse(ref: "Isaiah 26:3", text: "Thou wilt keep him in perfect peace, whose mind is stayed on thee: because he trusteth in thee."),
            TaggedVerse(ref: "Psalm 29:11", text: "The LORD will give strength unto his people; the LORD will bless his people with peace."),
            TaggedVerse(ref: "Colossians 3:15", text: "And let the peace of God rule in your hearts, to the which also ye are called in one body; and be ye thankful."),
            TaggedVerse(ref: "2 Thessalonians 3:16", text: "Now the Lord of peace himself give you peace always by all means. The Lord be with you all."),
            TaggedVerse(ref: "Romans 15:13", text: "Now the God of hope fill you with all joy and peace in believing, that ye may abound in hope, through the power of the Holy Ghost."),
            TaggedVerse(ref: "John 16:33", text: "These things I have spoken unto you, that in me ye might have peace. In the world ye shall have tribulation: but be of good cheer; I have overcome the world."),
        ],
        .rest: [
            TaggedVerse(ref: "Matthew 11:28", text: "Come unto me, all ye that labour and are heavy laden, and I will give you rest."),
            TaggedVerse(ref: "Psalm 4:8", text: "I will both lay me down in peace, and sleep: for thou, LORD, only makest me dwell in safety."),
            TaggedVerse(ref: "Psalm 127:2", text: "It is vain for you to rise up early, to sit up late, to eat the bread of sorrows: for so he giveth his beloved sleep."),
            TaggedVerse(ref: "Psalm 23:2", text: "He maketh me to lie down in green pastures: he leadeth me beside the still waters."),
            TaggedVerse(ref: "Exodus 33:14", text: "And he said, My presence shall go with thee, and I will give thee rest."),
            TaggedVerse(ref: "Matthew 11:29", text: "Take my yoke upon you, and learn of me; for I am meek and lowly in heart: and ye shall find rest unto your souls."),
            TaggedVerse(ref: "Psalm 62:1", text: "Truly my soul waiteth upon God: from him cometh my salvation."),
            TaggedVerse(ref: "Proverbs 3:24", text: "When thou liest down, thou shalt not be afraid: yea, thou shalt lie down, and thy sleep shall be sweet."),
        ],
        .strength: [
            TaggedVerse(ref: "2 Corinthians 12:9", text: "And he said unto me, My grace is sufficient for thee: for my strength is made perfect in weakness. Most gladly therefore will I rather glory in my infirmities, that the power of Christ may rest upon me."),
            TaggedVerse(ref: "Isaiah 40:29", text: "He giveth power to the faint; and to them that have no might he increaseth strength."),
            TaggedVerse(ref: "Isaiah 40:31", text: "But they that wait upon the LORD shall renew their strength; they shall mount up with wings as eagles; they shall run, and not be weary; and they shall walk, and not faint."),
            TaggedVerse(ref: "Philippians 4:13", text: "I can do all things through Christ which strengtheneth me."),
            TaggedVerse(ref: "Psalm 73:26", text: "My flesh and my heart faileth: but God is the strength of my heart, and my portion for ever."),
            TaggedVerse(ref: "Psalm 28:7", text: "The LORD is my strength and my shield; my heart trusted in him, and I am helped: therefore my heart greatly rejoiceth; and with my song will I praise him."),
            TaggedVerse(ref: "Deuteronomy 31:6", text: "Be strong and of a good courage, fear not, nor be afraid of them: for the LORD thy God, he it is that doth go with thee; he will not fail thee, nor forsake thee."),
            TaggedVerse(ref: "Joshua 1:9", text: "Have not I commanded thee? Be strong and of a good courage; be not afraid, neither be thou dismayed: for the LORD thy God is with thee whithersoever thou goest."),
        ],
        .gentleness: [
            TaggedVerse(ref: "Isaiah 40:11", text: "He shall feed his flock like a shepherd: he shall gather the lambs with his arm, and carry them in his bosom, and shall gently lead those that are with young."),
            TaggedVerse(ref: "Psalm 18:35", text: "Thou hast also given me the shield of thy salvation: and thy right hand hath holden me up, and thy gentleness hath made me great."),
            TaggedVerse(ref: "Isaiah 42:3", text: "A bruised reed shall he not break, and the smoking flax shall he not quench: he shall bring forth judgment unto truth."),
            TaggedVerse(ref: "Psalm 103:13", text: "Like as a father pitieth his children, so the LORD pitieth them that fear him."),
            TaggedVerse(ref: "Psalm 103:14", text: "For he knoweth our frame; he remembereth that we are dust."),
            TaggedVerse(ref: "Zephaniah 3:17", text: "The LORD thy God in the midst of thee is mighty; he will save, he will rejoice over thee with joy; he will rest in his love, he will joy over thee with singing."),
            TaggedVerse(ref: "Isaiah 66:13", text: "As one whom his mother comforteth, so will I comfort you; and ye shall be comforted in Jerusalem."),
            TaggedVerse(ref: "Psalm 139:14", text: "I will praise thee; for I am fearfully and wonderfully made: marvellous are thy works; and that my soul knoweth right well."),
        ],
        .worship: [
            TaggedVerse(ref: "Psalm 95:6", text: "O come, let us worship and bow down: let us kneel before the LORD our maker."),
            TaggedVerse(ref: "Psalm 46:10", text: "Be still, and know that I am God: I will be exalted among the heathen, I will be exalted in the earth."),
            TaggedVerse(ref: "Exodus 20:8", text: "Remember the sabbath day, to keep it holy."),
            TaggedVerse(ref: "Psalm 100:1-2", text: "Make a joyful noise unto the LORD, all ye lands. Serve the LORD with gladness: come before his presence with singing."),
            TaggedVerse(ref: "Psalm 96:9", text: "O worship the LORD in the beauty of holiness: fear before him, all the earth."),
            TaggedVerse(ref: "John 4:24", text: "God is a Spirit: and they that worship him must worship him in spirit and in truth."),
            TaggedVerse(ref: "Psalm 122:1", text: "I was glad when they said unto me, Let us go into the house of the LORD."),
            TaggedVerse(ref: "Hebrews 4:9", text: "There remaineth therefore a rest to the people of God."),
        ],
        .joy: [
            TaggedVerse(ref: "Psalm 118:24", text: "This is the day which the LORD hath made; we will rejoice and be glad in it."),
            TaggedVerse(ref: "1 Thessalonians 5:18", text: "In every thing give thanks: for this is the will of God in Christ Jesus concerning you."),
            TaggedVerse(ref: "Psalm 100:4", text: "Enter into his gates with thanksgiving, and into his courts with praise: be thankful unto him, and bless his name."),
            TaggedVerse(ref: "Philippians 4:4", text: "Rejoice in the Lord alway: and again I say, Rejoice."),
            TaggedVerse(ref: "Psalm 16:11", text: "Thou wilt shew me the path of life: in thy presence is fulness of joy; at thy right hand there are pleasures for evermore."),
            TaggedVerse(ref: "James 1:17", text: "Every good gift and every perfect gift is from above, and cometh down from the Father of lights, with whom is no variableness, neither shadow of turning."),
            TaggedVerse(ref: "Psalm 107:1", text: "O give thanks unto the LORD, for he is good: for his mercy endureth for ever."),
            TaggedVerse(ref: "Lamentations 3:22-23", text: "It is of the LORD's mercies that we are not consumed, because his compassions fail not. They are new every morning: great is thy faithfulness."),
        ],
    ]

    // MARK: 5. "This week" shows the week

    /// The last 7 days against the 7 before, in one line; only the parts with data.
    static func weekSummary(faith: Bool, prayedDays: Int, stepsByDay: [String: Int], today: String) -> String {
        var parts: [String] = []
        if faith && prayedDays > 0 { parts.append("Prayed \(prayedDays) of 7 days") }
        // Steps from the 7 full days before today, against the 7 before those.
        let this = (1...7).map { shift(today, -$0) }, prev = (8...14).map { shift(today, -$0) }
        let thisSum = this.reduce(0) { $0 + max(0, stepsByDay[$1] ?? 0) }, prevSum = prev.reduce(0) { $0 + max(0, stepsByDay[$1] ?? 0) }
        if thisSum > 0 {
            var s = "\(thisSum.formatted()) steps"
            if prevSum > 0 {
                let pct = Int((Double(thisSum - prevSum) / Double(prevSum) * 100).rounded())
                if pct >= 1 { s += ", up \(pct)%" } else if pct <= -1 { s += ", down \(-pct)%" }
            }
            parts.append(s)
            let withSteps = this.filter { (stepsByDay[$0] ?? 0) > 0 }
            if withSteps.count >= 2, let best = withSteps.max(by: { (stepsByDay[$0] ?? 0) < (stepsByDay[$1] ?? 0) }) {
                parts.append("best day " + weekdayName(best))
            }
        }
        return parts.isEmpty ? "Your first week is filling in" : parts.joined(separator: " · ")
    }

    static func shift(_ key: String, _ days: Int) -> String {
        guard let d = AppStore.date(fromKey: key), let n = Calendar.current.date(byAdding: .day, value: days, to: d) else { return key }
        return AppStore.dayKey(n)
    }

    static func weekdayName(_ key: String) -> String {
        guard let d = AppStore.date(fromKey: key) else { return "" }
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[(Calendar.current.component(.weekday, from: d) - 1 + 7) % 7]
    }

    /// How many of the `days` days ending today (inclusive) are in `set`.
    static func count(_ set: Set<String>, days: Int, today: String) -> Int {
        (0..<days).filter { set.contains(shift(today, -$0)) }.count
    }

    /// Days in a row in `set`, ending today (or yesterday while today is still open).
    static func streak(_ set: Set<String>, today: String) -> Int {
        var d = set.contains(today) ? today : shift(today, -1), n = 0
        while set.contains(d) && n < 400 { n += 1; d = shift(d, -1) }
        return n
    }

    // MARK: Small local stores (this phone only)

    private static let dayLogKey = "livingHomeDays", tapsKey = "livingHomeFeelingTaps", verseKey = "livingHomeVerse"

    /// Days on which something happened that no other store keeps by date (the devotional, a Perfect Day).
    static func mark(_ kind: String, on date: Date = Date()) {
        let d = UserDefaults.hs
        var all = d.dictionary(forKey: dayLogKey) as? [String: [String]] ?? [:]
        let k = AppStore.dayKey(date), cut = AppStore.dayKey(date.addingTimeInterval(-120 * 86_400))
        var list = (all[kind] ?? []).filter { $0 >= cut }
        if !list.contains(k) { list.append(k) }
        all[kind] = list
        d.set(all, forKey: dayLogKey)
    }

    /// Takes a day back off (a devotional marked done by mistake).
    static func unmark(_ kind: String, on date: Date = Date()) {
        let d = UserDefaults.hs
        var all = d.dictionary(forKey: dayLogKey) as? [String: [String]] ?? [:]
        all[kind] = (all[kind] ?? []).filter { $0 != AppStore.dayKey(date) }
        d.set(all, forKey: dayLogKey)
    }

    static func days(_ kind: String) -> Set<String> {
        Set((UserDefaults.hs.dictionary(forKey: dayLogKey) as? [String: [String]] ?? [:])[kind] ?? [])
    }

    /// A tap on a feeling, kept 28 days, for the order of the feelings.
    static func recordFeeling(_ label: String, at date: Date = Date()) {
        let ms = Int64(date.timeIntervalSince1970 * 1000), cut = ms - 28 * 86_400_000
        let list = (feelingTaps() + [Tap(label: label, ms: ms)]).filter { $0.ms >= cut }.suffix(400)
        if let data = try? JSONEncoder().encode(Array(list)) { UserDefaults.hs.set(data, forKey: tapsKey) }
    }

    static func feelingTaps() -> [Tap] {
        (UserDefaults.hs.data(forKey: tapsKey)).flatMap { try? JSONDecoder().decode([Tap].self, from: $0) } ?? []
    }

    /// Today's verse: once chosen it stays all day. nil need = the usual rotation (no reason line).
    static func chosenVerse(need: Need?, date: Date = Date()) -> (verse: TaggedVerse, need: Need)? {
        let d = UserDefaults.hs, today = AppStore.dayKey(date)
        if let saved = d.string(forKey: verseKey)?.split(separator: "|").map(String.init), saved.count == 2, saved[0] == today {
            guard let n = Need(rawValue: saved[1]) else { return nil }
            return (verse: verse(for: n, date: date), need: n)
        }
        d.set("\(today)|\(need?.rawValue ?? "rotation")", forKey: verseKey)
        guard let need else { return nil }
        return (verse: verse(for: need, date: date), need: need)
    }
}

// MARK: Gathering today's data (reads the app's stores; the rules above stay pure)

extension LivingHome {
    /// Withdrawing consent can leave saved logs on the phone. Check access before
    /// consulting either the retained store or a cached interpretation of its entries.
    static func checkIns(allowed: Bool = Consents.allowed(.mind),
                         read: () -> [CheckIn] = { CheckInStore.shared.all }) -> [CheckIn] {
        allowed ? read() : []
    }

    static var todayCheckIn: CheckIn? {
        let key = AppStore.dayKey()
        return checkIns().last { $0.date == key }
    }

    static func bodyDay(allowed: Bool = Consents.allowed(.body),
                        read: () -> BodyEnergy.Day? = { BodyEnergy.chosen.isEmpty ? nil : BodyEnergy.today() }) -> BodyEnergy.Day? {
        allowed ? read() : nil
    }

    /// The step target Fitness shows for today (Android's todayStepTarget), with its reasons: the goal scaled to today's
    /// energy and Body & energy, none on the Sabbath, the pacing plan's level when pacing is on.
    @MainActor static func dayTarget(store: AppStore, sabbath: Bool) -> (target: Int, reasons: [String]) {
        let goal = store.stepGoal
        if sabbath { return (0, []) }
        let plan = Coach.plan(store: store, checkIn: todayCheckIn)
        let adjust = BodyEnergy.adjust(bodyDay())
        let coach = max(1, Int((Double(goal) * plan.stepMultiplier * max(0.0001, adjust.multiplier)).rounded()))
        let reasons = plan.reasons + adjust.reasons
        let pacing = PacingStore.shared
        guard pacing.on else { return (coach, reasons) }
        let p = pacing.plan(goal: goal)
        return (p.rest ? 0 : min(coach, p.target), reasons)
    }

    /// Steps per day: what Health gave this week, plus what WholeYou keeps for 120 days.
    @MainActor static func stepHistory() -> [String: Int] {
        var h = UserDefaults.hs.dictionary(forKey: "wyStepHistory") as? [String: Int] ?? [:]
        for (k, v) in StepsModel.shared.stepsByDay { h[k] = max(h[k] ?? 0, v) }
        h[AppStore.dayKey()] = StepsModel.shared.today
        return h
    }

    @MainActor static func sabbathToday(_ date: Date = Date()) -> Bool {
        let d = UserDefaults.hs.integer(forKey: "sabbathDay")
        return d != 0 && Calendar.current.component(.weekday, from: date) == d
    }

    /// The walking streak as Fitness counts it (rest days and the Sabbath keep it).
    @MainActor static func walkStreak(history: [String: Int], goal: Int) -> Int {
        var rest = PacingStore.shared.restDays
        let sd = UserDefaults.hs.integer(forKey: "sabbathDay")
        if sd != 0 {
            for back in 0..<120 {
                if let d = Calendar.current.date(byAdding: .day, value: -back, to: Date()), Calendar.current.component(.weekday, from: d) == sd { rest.insert(AppStore.dayKey(d)) }
            }
        }
        return StreakComeback.info(history: history, goal: goal, rest: rest).streak
    }

    @MainActor static func today(store: AppStore, findings: [WholeYou.Finding], doneCount: Int) -> Today {
        var t = Today()
        let todayKey = AppStore.dayKey(), yKey = shift(todayKey, -1)
        let steps = StepsModel.shared, wear = WearableModel.shared
        t.faith = ContentMode.isFaith
        t.male = store.gender == "male"
        t.sleepMin = steps.sleepLastNight.flatMap { $0 > 0 ? $0 : nil }
        t.restingHR = wear.restingHR; t.restingHRUsual = wear.restingHRUsual
        t.hrvLow = wear.hrv.flatMap { h in wear.hrvUsual.map { $0 > 0 && Double($0 - h) / Double($0) >= 0.15 } } ?? false
        let checks = checkIns()
        if let c = checks.last(where: { $0.date == todayKey }) { t.mood = c.mood; t.peace = c.peace; t.energy = c.energy }
        t.yesterdayMood = checks.last(where: { $0.date == yKey })?.mood
        let body = bodyDay()
        t.bodyRest = BodyEnergy.isRest(body)
        t.flareOrPain = body.map { $0.flare || $0.pain >= 4 } ?? false
        t.perfectYesterday = days("perfect").contains(yKey)
        t.prayerStreak = store.prayerStreak
        t.prayedToday = store.prayerDoneToday.contains(true)
        let history = stepHistory()
        t.walkStreak = walkStreak(history: history, goal: store.stepGoal)
        t.walkGoalMetYesterday = (history[yKey] ?? 0) >= store.stepGoal
        t.findingID = findings.first?.id
        let rhythm = Rhythm(store: store)
        if !t.male && !rhythm.postMeno && !CycleMode.pausesPredictions {
            if let day = rhythm.cycleDay, day <= store.periodLength { t.periodDay = day }
            if let next = store.nextPeriodEstimate {
                let n = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: next)).day ?? 0
                if n >= 1 { t.daysToPeriod = n }
            }
        }
        t.mensPhase = t.male ? rhythm.mens.rawValue : nil
        t.postMeno = rhythm.postMeno
        t.periMeno = !t.male && store.gender == "female" && Profile.lifeStage == "PERIMENOPAUSE"
        t.sabbath = sabbathToday()
        t.doneCount = doneCount
        t.stepsToday = steps.today
        t.workedOutToday = CoachLog.shared.days[todayKey] != nil || ActivityLog.shared.did(.workoutSet, on: todayKey)
        return t
    }

    @MainActor static func stepsInput(store: AppStore, today t: Today, routines: [RhythmsLogic.Routine]) -> StepsInput {
        var s = StepsInput()
        let todayKey = AppStore.dayKey(), yKey = shift(todayKey, -1)
        s.faith = t.faith; s.male = t.male
        s.prayedToday = t.prayedToday; s.prayerStreak = t.prayerStreak
        let prayerKeys: Set<String> = ["open:Prayer Log", "open:Prayer List", "open:Pray", "open:Guided prayer"]
        s.prayerRoutineMinute = routines.first { prayerKeys.contains($0.key) }?.minute
        let devo = DevotionalState.shared, bible = BibleState.shared
        var devoDays = days("devotional")
        if devo.readToday { devoDays.insert(todayKey) }
        s.devoDays14 = count(devoDays, days: 14, today: todayKey)
        s.bibleDays14 = count(store.readDays, days: 14, today: todayKey)
        let journalDays = Set(store.journal.map { AppStore.dayKey($0.created) })
        s.journalDays14 = count(journalDays, days: 14, today: todayKey)
        s.journalDays7 = count(journalDays, days: 7, today: todayKey)
        s.devoDoneToday = devo.readToday; s.devoDay = devo.day
        s.bibleReadToday = store.readDays.contains(todayKey); s.bibleStreak = store.readStreak
        s.lastBook = bible.lastBook; s.lastCh = bible.lastCh
        s.journaledToday = store.journaledToday
        s.sabbath = t.sabbath
        let (target, reasons) = dayTarget(store: store, sabbath: t.sabbath)
        s.restDay = !t.sabbath && target == 0
        s.target = target
        s.targetReason = targetReason(goal: store.stepGoal, target: target, reasons: reasons)
        s.stepsToday = t.stepsToday
        s.walkStreak = t.walkStreak
        s.stepsYesterday = stepHistory()[yKey]
        let programs = ProgramStore.shared
        if let id = programs.active, let p = Programs.byId(id) {
            let next = Programs.nextDay(p, programs.done)
            if next <= p.dayCount { s.programDay = next }
        }
        s.workedOutToday = t.workedOutToday || (s.programDay != nil && ActivityLog.shared.did(.walk, on: todayKey))
        s.checkedIn = todayCheckIn != nil || store.journaledToday
        s.mood = t.mood; s.yesterdayMood = t.yesterdayMood
        s.periodDay = t.periodDay
        s.cycleLoggedToday = CycleLog.shared.flow[todayKey] != nil || !(CycleLog.shared.symptoms[todayKey] ?? []).isEmpty
        return s
    }

    @MainActor static func feelingContext(_ t: Today) -> FeelingContext {
        FeelingContext(lowCheckIn: t.lowCheckIn, workedOut: t.workedOutToday,
                       periodNear: t.periodDay != nil || (t.daysToPeriod.map { (1...3).contains($0) } ?? false),
                       menopause: t.postMeno || t.periMeno)
    }
}
