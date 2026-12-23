import XCTest
@testable import HolySteps

/// Living Home's decision rules: the hero line, the feelings' order, the four steps, the verse for the day, the week
/// line and the new "What your days show" questions. All pure, all on the phone.
final class LivingHomeTests: XCTestCase {

    func testDailyFocus() {
        let care = LivingHome.Step(kind: .checkIn, emoji: "", title: "", subtitle: "", done: false)
        let walk = LivingHome.Step(kind: .walk, emoji: "", title: "", subtitle: "", done: false)
        let done = LivingHome.Step(kind: .pray, emoji: "", title: "", subtitle: "", done: true)
        let steps = [care, walk, done]
        XCTAssertTrue(LivingHome.encouragement(steps, count: 82, faith: true).contains("82"))
        XCTAssertFalse(LivingHome.encouragement(steps, count: 82, faith: false).contains("prayer"))
        XCTAssertNil(LivingHome.holyStep([done], hour: 8, careFirst: false))
        XCTAssertEqual(LivingHome.holyStep(steps, hour: 18, careFirst: false), care)
        XCTAssertEqual(LivingHome.holyStep(steps, hour: 18, careFirst: false, routines: ["open:Pray", "move:walk"]), walk)
        XCTAssertEqual(LivingHome.holyStep(steps, hour: 9, careFirst: true, routines: ["move:walk"]), care)
    }

    /// A fixed moment in the phone's own calendar.
    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func afternoon() -> LivingHome.Today {
        var t = LivingHome.Today()
        t.now = at(2026, 12, 4, 15)
        return t
    }

    // MARK: Hero line

    func testHeroCareComesFirst() {
        var t = afternoon()
        t.sleepMin = 300; t.mood = 1; t.perfectYesterday = true
        XCTAssertEqual(LivingHome.heroLine(t), "Short night. Today's goal is gentler.")
        t.sleepMin = 450
        t.restingHR = 68; t.restingHRUsual = 62
        XCTAssertEqual(LivingHome.heroLine(t), "Your heart is working harder today. Go easy.")
        t.restingHR = 63
        XCTAssertEqual(LivingHome.heroLine(t), "A heavy start. Be gentle with yourself.")
        t.mood = 4; t.peace = 2
        XCTAssertEqual(LivingHome.heroLine(t), "A heavy start. Be gentle with yourself.")
        t.peace = 4; t.bodyRest = true
        XCTAssertEqual(LivingHome.heroLine(t), "A rest day. Your streak is safe.")
    }

    func testHeroWins() {
        var t = afternoon()
        t.perfectYesterday = true; t.prayerStreak = 7
        XCTAssertEqual(LivingHome.heroLine(t), "Perfect Day yesterday. Keep it going.")
        t.perfectYesterday = false
        XCTAssertEqual(LivingHome.heroLine(t), "7 days of prayer in a row.")
        // A walking-streak "milestone" gets no line at all (patent design-around P2): the next rule speaks.
        t.prayerStreak = 8; t.walkStreak = 14; t.walkGoalMetYesterday = true
        XCTAssertEqual(LivingHome.heroLine(t), "You hit your step goal yesterday.")
        for n in LivingHome.milestones {
            var m = afternoon(); m.walkStreak = n
            XCTAssertFalse(LivingHome.heroLine(m).contains("walking in a row"), "walk streak \(n)")
        }
        // Wellness mode: no prayer milestones.
        var w = afternoon(); w.faith = false; w.prayerStreak = 7
        XCTAssertFalse(LivingHome.heroLine(w).lowercased().contains("pray"))
    }

    func testHeroPatternThenCycleThenProgress() {
        var t = afternoon()
        t.findingID = "morning_sleep_rated"
        XCTAssertEqual(LivingHome.heroLine(t), "You sleep better after morning walks.")
        t.findingID = "prayed_peace"; t.faith = false
        XCTAssertNotEqual(LivingHome.heroLine(t), "You feel more peace on days you pray.", "no prayer words in Wellness mode")
        t.faith = true; t.findingID = nil
        t.daysToPeriod = 2
        XCTAssertEqual(LivingHome.heroLine(t), "Your period is about 2 days away.")
        t.daysToPeriod = 1
        XCTAssertEqual(LivingHome.heroLine(t), "Your period may start tomorrow.")
        t.daysToPeriod = 20; t.periodDay = 2
        XCTAssertEqual(LivingHome.heroLine(t), "Period day 2. Go gently.")
        t.periodDay = nil; t.sabbath = true
        XCTAssertEqual(LivingHome.heroLine(t), "Sabbath rest today.")
        t.sabbath = false
        t.doneCount = 2; t.stepsToday = 4120
        XCTAssertEqual(LivingHome.heroLine(t), "2 of 4 done · \(4120.formatted()) steps so far")
        t.stepsToday = 0
        XCTAssertEqual(LivingHome.heroLine(t), "2 of 4 done today", "no zero counters")
        t.doneCount = 0
        XCTAssertEqual(LivingHome.heroLine(t), "Begin today with one short prayer", "a next step instead of zeros")
        t.faith = false
        XCTAssertEqual(LivingHome.heroLine(t), "Your first walk starts here")
        t.faith = true
        var m = afternoon(); m.male = true; m.mensPhase = "peak"
        XCTAssertEqual(LivingHome.heroLine(m), "Peak Drive: a day to push.")
    }

    func testHeroMorningStart() {
        var t = LivingHome.Today()
        t.now = at(2026, 12, 4, 8)
        XCTAssertEqual(LivingHome.heroLine(t), "Start with a short prayer.")
        t.faith = false
        XCTAssertEqual(LivingHome.heroLine(t), "Start with a morning intention.")
        t.doneCount = 1
        XCTAssertTrue(LivingHome.heroLine(t).hasPrefix("1 of 4 done"))
    }

    func testEveryHeroLineFitsOneLine() {
        var lines = ["Short night. Today's goal is gentler.", "Your heart is working harder today. Go easy.",
                     "A heavy start. Be gentle with yourself.", "A rest day. Your streak is safe.",
                     "Perfect Day yesterday. Keep it going.", "100 days of prayer in a row.",
                     "You hit your step goal yesterday.", "Your period is about 3 days away.", "Period day 10. Go gently.",
                     "Begin today with one short prayer", "Your first walk starts here", "4 of 4 done today"]
        lines += LivingHome.mensLine.values
        for id in ["active_mood", "active_energy_next", "active_sleep", "morning_sleep", "workout_energy", "workout_mood", "prayed_mood",
                   "prayed_peace", "calm_mood", "journal_mood_next", "sleep_mood", "sleep_energy", "sleep_steps", "bible_mood", "bible_peace",
                   "devo_mood", "devo_peace", "listen_mood", "listen_peace", "light_energy", "light_sleep", "story_sleep", "grateful_mood", "grateful_peace"] {
            let line = LivingHome.patternLine(id, faith: true)
            XCTAssertNotNil(line, id)
            lines.append(line ?? "")
            XCTAssertFalse((line ?? "").lowercased().contains("cause"), id)
        }
        for l in lines { XCTAssertLessThanOrEqual(l.count, LivingHome.heroMax, l) }
    }

    // MARK: Feelings

    private let labels = ["Anxious", "Overwhelmed", "Need strength", "Hurting in a relationship", "Just worked out", "Period days", "Menopause symptoms"]

    func testFeelingsKeepTheirOrderWithNothingToGoOn() {
        let now = at(2026, 12, 4, 15)
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(), taps: [], now: now), labels)
    }

    func testFeelingContextBoosts() {
        let now = at(2026, 12, 4, 15)
        let low = LivingHome.feelingOrder(labels, context: .init(lowCheckIn: true), taps: [], now: now)
        XCTAssertEqual(Array(low.prefix(2)), ["Anxious", "Overwhelmed"])
        let worked = LivingHome.feelingOrder(labels, context: .init(workedOut: true), taps: [], now: now)
        XCTAssertEqual(worked.first, "Just worked out")
        let period = LivingHome.feelingOrder(labels, context: .init(periodNear: true), taps: [], now: now)
        XCTAssertEqual(period.first, "Period days")
        let meno = LivingHome.feelingOrder(labels, context: .init(menopause: true), taps: [], now: now)
        XCTAssertEqual(meno.first, "Menopause symptoms")
        let night = LivingHome.feelingOrder(labels, context: .init(), taps: [], now: at(2026, 12, 4, 23))
        XCTAssertEqual(night.first, "Overwhelmed")
    }

    func testFeelingHabitsCountOnlyThisPartOfTheDayAndLastFourWeeks() {
        let now = at(2026, 12, 4, 15)
        func tap(_ l: String, daysAgo: Double, hour: Int) -> LivingHome.Tap {
            let d = Calendar.current.date(byAdding: .day, value: -Int(daysAgo), to: at(2026, 12, 4, hour))!
            return .init(label: l, ms: Int64(d.timeIntervalSince1970 * 1000))
        }
        // Four midday taps on "Need strength" (+2) put it ahead of everything without a boost.
        let taps = (1...4).map { tap("Need strength", daysAgo: Double($0), hour: 13) }
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(), taps: taps, now: now).first, "Need strength")
        // The same taps in the evening don't count at midday.
        let evening = (1...4).map { tap("Need strength", daysAgo: Double($0), hour: 19) }
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(), taps: evening, now: now), labels)
        // Nor do taps older than four weeks.
        let old = (30...33).map { tap("Need strength", daysAgo: Double($0), hour: 13) }
        XCTAssertEqual(LivingHome.feelingOrder(labels, context: .init(), taps: old, now: now), labels)
        // Habit is capped at +3: a low check-in (+3 Anxious) still wins the tie by default order.
        let many = (1...20).map { tap("Need strength", daysAgo: Double($0 % 27 + 1), hour: 13) }
        let order = LivingHome.feelingOrder(labels, context: .init(lowCheckIn: true), taps: many, now: now)
        XCTAssertEqual(Array(order.prefix(2)), ["Anxious", "Need strength"])
    }

    func testPartsOfTheDay() {
        XCTAssertEqual(LivingHome.partOfDay(at(2026, 12, 4, 5)), .morning)
        XCTAssertEqual(LivingHome.partOfDay(at(2026, 12, 4, 11)), .midday)
        XCTAssertEqual(LivingHome.partOfDay(at(2026, 12, 4, 17)), .evening)
        XCTAssertEqual(LivingHome.partOfDay(at(2026, 12, 4, 21)), .night)
        XCTAssertEqual(LivingHome.partOfDay(at(2026, 12, 4, 2)), .night)
    }

    // MARK: Four steps

    func testFaithStep() {
        var s = LivingHome.StepsInput()
        XCTAssertEqual(LivingHome.faithStep(s).subtitle, "Start with a short prayer")
        s.prayerRoutineMinute = 7 * 60 + 10
        XCTAssertEqual(LivingHome.faithStep(s).subtitle, "You usually pray around 7:10 AM")
        s.prayedToday = true; s.prayerStreak = 7
        let done = LivingHome.faithStep(s)
        XCTAssertTrue(done.done)
        XCTAssertEqual(done.subtitle, "Prayer logged · 7 days in a row")
        s.faith = false
        XCTAssertEqual(LivingHome.faithStep(s).title, "Practice")
    }

    func testLearnFollowsTheHabitTheyKeep() {
        var s = LivingHome.StepsInput()
        XCTAssertEqual(LivingHome.learnChoice(s), .devotional, "no habit yet: the devotional")
        s.journalDays14 = 3
        XCTAssertEqual(LivingHome.learnChoice(s), .journal)
        s.bibleDays14 = 4; s.lastBook = "Genesis"; s.lastCh = 5
        XCTAssertEqual(LivingHome.learnChoice(s), .bible)
        XCTAssertEqual(LivingHome.learnStep(s).subtitle, "Continue Genesis 5")
        XCTAssertEqual(LivingHome.learnStep(s).kind, .bible("Genesis", 5))
        s.devoDays14 = 3
        XCTAssertEqual(LivingHome.learnChoice(s), .devotional)
        s.faith = false
        XCTAssertEqual(LivingHome.learnChoice(s), .journal, "Wellness mode keeps the journal")
    }

    func testMoveStepTargetAndReason() {
        var s = LivingHome.StepsInput()
        s.stepsToday = 4800; s.target = 8000
        s.targetReason = LivingHome.targetReason(goal: 10000, target: 8000, reasons: ["Poor sleep logged, recovery beats intensity today."])
        XCTAssertEqual(LivingHome.moveStep(s).subtitle, "\(3200.formatted()) to go · a gentler goal after a short night")
        s.targetReason = nil
        XCTAssertEqual(LivingHome.moveStep(s).subtitle, "\(4800.formatted()) / \(8000.formatted()) steps")
        s.stepsToday = 9000; s.walkStreak = 5
        XCTAssertEqual(LivingHome.moveStep(s).subtitle, "Goal reached · 5 days in a row")
        s.walkStreak = 1; s.stepsYesterday = 6000
        XCTAssertEqual(LivingHome.moveStep(s).subtitle, "Goal reached · \(3000.formatted()) more than yesterday")
        s.sabbath = true
        XCTAssertTrue(LivingHome.moveStep(s).done)
        s.sabbath = false; s.programDay = 3; s.workedOutToday = false
        let w = LivingHome.moveStep(s)
        XCTAssertEqual(w.title, "Workout")
        XCTAssertEqual(w.subtitle, "Day 3 of your program")
    }

    func testTargetReasons() {
        XCTAssertNil(LivingHome.targetReason(goal: 8000, target: 8000, reasons: ["anything"]))
        XCTAssertEqual(LivingHome.targetReason(goal: 8000, target: 9200, reasons: []), "a stretch goal for a strong day")
        XCTAssertEqual(LivingHome.targetReason(goal: 8000, target: 4800, reasons: ["Low energy today: your goal is 40% lower."]), "a gentler goal for a low-energy day")
        XCTAssertEqual(LivingHome.targetReason(goal: 8000, target: 4800, reasons: ["Bad pain today: your goal is 40% lower."]), "a gentler goal for a sore day")
        XCTAssertEqual(LivingHome.targetReason(goal: 8000, target: 6400, reasons: []), "a gentler goal for your rhythm today")
    }

    func testCareStep() {
        var s = LivingHome.StepsInput()
        XCTAssertEqual(LivingHome.careStep(s).subtitle, "10 seconds: mood, energy, peace")
        s.periodDay = 2
        XCTAssertEqual(LivingHome.careStep(s).subtitle, "Log today's flow and how you feel")
        XCTAssertEqual(LivingHome.careStep(s).kind, .cycleLog)
        s.male = true
        XCTAssertEqual(LivingHome.careStep(s).kind, .checkIn, "men keep their check-in")
        s.male = false; s.periodDay = nil
        s.checkedIn = true; s.mood = 4; s.yesterdayMood = 3
        XCTAssertEqual(LivingHome.careStep(s).subtitle, "Logged · mood up from yesterday")
        s.yesterdayMood = nil
        XCTAssertEqual(LivingHome.careStep(s).subtitle, "Logged — see your trends")
    }

    func testFourStepsInFixedOrder() {
        let rows = LivingHome.steps(LivingHome.StepsInput())
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows.map(\.title), ["Pray", "Devotional", "Walk", "Check in"])
    }

    func testHolyStepFollowsTheDayAndSkipsCompletedSteps() {
        var input = LivingHome.StepsInput()
        var rows = LivingHome.steps(input)
        XCTAssertEqual(LivingHome.holyStep(rows, hour: 8, careFirst: false)?.title, "Pray")
        XCTAssertEqual(LivingHome.holyStep(rows, hour: 13, careFirst: false)?.title, "Walk")
        XCTAssertEqual(LivingHome.holyStep(rows, hour: 20, careFirst: false)?.title, "Check in")

        input.workedOutToday = true
        input.programDay = 2
        input.checkedIn = true
        rows = LivingHome.steps(input)
        XCTAssertEqual(LivingHome.holyStep(rows, hour: 13, careFirst: false)?.title, "Devotional")
    }

    func testHolyStepPrioritizesCareAndEndsWhenPlanIsComplete() {
        var input = LivingHome.StepsInput()
        var rows = LivingHome.steps(input)
        XCTAssertEqual(LivingHome.holyStep(rows, hour: 8, careFirst: true)?.title, "Check in")

        input.prayedToday = true
        input.devoDoneToday = true
        input.sabbath = true
        input.checkedIn = true
        rows = LivingHome.steps(input)
        XCTAssertNil(LivingHome.holyStep(rows, hour: 8, careFirst: true))
    }

    // MARK: Verse

    func testVerseNeeds() {
        var t = afternoon()
        XCTAssertNil(LivingHome.verseNeed(t), "a usual day keeps the rotation")
        t.mood = 2
        XCTAssertEqual(LivingHome.verseNeed(t), .comfort)
        t.mood = 4; t.peace = 1
        XCTAssertEqual(LivingHome.verseNeed(t), .peace)
        t.peace = 4; t.sleepMin = 320
        XCTAssertEqual(LivingHome.verseNeed(t), .rest)
        t.sleepMin = 450; t.flareOrPain = true
        XCTAssertEqual(LivingHome.verseNeed(t), .strength)
        t.flareOrPain = false; t.periodDay = 1
        XCTAssertEqual(LivingHome.verseNeed(t), .gentleness)
        t.periodDay = nil; t.sabbath = true
        XCTAssertEqual(LivingHome.verseNeed(t), .worship)
        t.sabbath = false; t.perfectYesterday = true
        XCTAssertEqual(LivingHome.verseNeed(t), .joy)
        XCTAssertEqual(LivingHome.reasonLine(.rest), "For a tired day")
        XCTAssertEqual(LivingHome.reasonLine(.comfort), "For a heavy heart")
        XCTAssertEqual(LivingHome.reasonLine(.worship), "For your Sabbath")
    }

    func testTaggedVerseList() {
        for n in LivingHome.Need.allCases {
            let list = LivingHome.verses[n] ?? []
            XCTAssertGreaterThanOrEqual(list.count, 8, n.rawValue)
            for v in list {
                XCTAssertFalse(v.text.isEmpty); XCTAssertTrue(v.ref.contains(":"), v.ref)
            }
        }
        XCTAssertTrue((LivingHome.verses[.strength] ?? []).contains { $0.ref == "2 Corinthians 12:9" })
        // The same verse all day; a different day may differ.
        let morning = at(2026, 12, 4, 7), night = at(2026, 12, 4, 22)
        XCTAssertEqual(LivingHome.verse(for: .rest, date: morning), LivingHome.verse(for: .rest, date: night))
    }

    // MARK: This week

    func testWeekSummary() {
        let today = "2026-12-04"   // a Friday
        var steps: [String: Int] = [:]
        // This week (Nov 27 - Dec 3): 5,000 a day, 9,000 on Tuesday Dec 1. The week before: 5,000 a day.
        for back in 1...7 { steps[LivingHome.shift(today, -back)] = 5000 }
        steps["2026-12-01"] = 9000
        for back in 8...14 { steps[LivingHome.shift(today, -back)] = 5000 }
        let line = LivingHome.weekSummary(faith: true, prayedDays: 6, stepsByDay: steps, today: today)
        XCTAssertEqual(line, "Prayed 6 of 7 days · \(39000.formatted()) steps, up 11% · best day Tuesday")
        XCTAssertEqual(LivingHome.weekSummary(faith: false, prayedDays: 6, stepsByDay: [:], today: today), "Your first week is filling in")
        XCTAssertEqual(LivingHome.weekSummary(faith: true, prayedDays: 3, stepsByDay: [:], today: today), "Prayed 3 of 7 days")
    }

    func testDayCountsAndStreaks() {
        let today = "2026-12-04"
        let set: Set<String> = ["2026-12-04", "2026-12-03", "2026-12-02", "2026-11-30"]
        XCTAssertEqual(LivingHome.count(set, days: 7, today: today), 4)
        XCTAssertEqual(LivingHome.streak(set, today: today), 3)
        XCTAssertEqual(LivingHome.streak(["2026-12-03", "2026-12-02"], today: today), 2, "today still open")
        XCTAssertEqual(LivingHome.weekdayName("2026-12-01"), "Tuesday")
    }

    // MARK: What your days show: the new activities

    private func rows(_ n: Int, _ fill: (Int, inout WholeYou.Row) -> Void) -> [WholeYou.Row] {
        let start = at(2026, 9, 1, 12)
        return (0..<n).map { i in
            var r = WholeYou.Row(date: AppStore.dayKey(Calendar.current.date(byAdding: .day, value: i, to: start)!))
            fill(i, &r)
            return r
        }
    }

    func testBibleDaysJoinTheFindings() {
        let r = rows(40) { i, r in
            r.bible = i % 2 == 0
            r.mood = r.bible ? 4 : 2
            r.peace = 3
        }
        let f = WholeYou.findings(r)
        let bible = f.first { $0.id == "bible_mood" }
        XCTAssertNotNil(bible)
        XCTAssertEqual(bible?.lever, true)
        XCTAssertNotNil(bible?.suggestion)
        XCTAssertNotNil(LivingHome.patternLine(bible?.id ?? "", faith: true))
    }

    func testMorningLightAndNextNightSleep() {
        let r = rows(40) { i, r in
            r.morningLight = i % 2 == 0
            // The night after a morning-light day (read on the next day's row) is an hour longer.
            r.sleepMin = i % 2 == 1 ? 480 : 420
        }
        XCTAssertTrue(WholeYou.findings(r).contains { $0.id.hasPrefix("light_sleep") })
    }

    func testGratitudeNeedsACheckInDay() {
        // Gratitude says nothing on days without a check-in, so too few days on one side means no finding.
        let r = rows(40) { i, r in
            r.grateful = i % 2 == 0
            if i < 6 { r.mood = r.grateful ? 5 : 2 }
        }
        XCTAssertFalse(WholeYou.findings(r).contains { $0.id == "grateful_mood" })
    }

    func testNoPatternWithoutADifference() {
        let r = rows(40) { i, r in r.devotional = i % 2 == 0; r.mood = 3; r.peace = 3 }
        XCTAssertFalse(WholeYou.findings(r).contains { $0.id.hasPrefix("devo_") })
    }
}
