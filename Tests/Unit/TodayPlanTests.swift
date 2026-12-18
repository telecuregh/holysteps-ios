import XCTest
@testable import HolySteps

/// The Today card's pure parts (Sources/Core/TodayPlan.swift, TodayContent.swift, TodayState.swift): the shared test
/// vectors V1 to V11 from TODAY-SPEC.md (with the Dec 18 patent and legal changes: the cycle phase never changes the
/// walk), the ticks and the streak across midnight and a skipped day, the person's own walk minutes, and the usage
/// events carrying only their fixed id.
final class TodayPlanTests: XCTestCase {
    /// Wednesday, day 352 of the year (Dec 18, 2030).
    private let wednesday = "2030-12-18"
    /// Sunday, day 352 of the year (Dec 18, 2022).
    private let sunday = "2022-12-18"
    private let v3Walks: [Double] = [20, 0, 30, 25, 0, 40, 20]

    private func input(_ date: String? = nil, mode: TodayMode = .faith, access: Set<TodayAccess> = []) -> TodayInput {
        TodayInput(date: date ?? wednesday, dayOfYear: 352, mode: mode, access: access)
    }
    private func plan(_ i: TodayInput, file: StaticString = #filePath, line: UInt = #line) -> TodayPlan {
        guard let p = buildToday(i) else {
            XCTFail("no plan", file: file, line: line)
            return TodayPlan(word: TodayWord(kind: .verse, refId: "", audio: .none), walk: TodayWalk(minutes: 0, pace: .steady, adaptive: false),
                             care: TodayCare(tipId: "", matched: .general), upsell: nil)
        }
        return p
    }

    // MARK: The dates the vectors use

    func testTheVectorDates() {
        XCTAssertFalse(TodayDates.isSunday(wednesday))
        XCTAssertTrue(TodayDates.isSunday(sunday))
        XCTAssertEqual(TodayDates.dayOfYear(wednesday), 352)
        XCTAssertEqual(TodayDates.dayOfYear(sunday), 352)
        XCTAssertTrue(TodayDates.isSunday("1970-01-04"))
        XCTAssertTrue(TodayDates.isSunday("2026-12-20"))
        XCTAssertFalse(TodayDates.isSunday("2026-12-18"))
        XCTAssertFalse(TodayDates.isSunday("not a day"))
        XCTAssertEqual(TodayDates.ordinal("1970-01-01"), 0)
        XCTAssertEqual(TodayDates.day(0), "1970-01-01")
        XCTAssertEqual(TodayDates.shift("2026-12-31", 1), "2027-01-01")
        XCTAssertEqual(TodayDates.shift("2024-03-01", -1), "2024-02-29")
        XCTAssertEqual(TodayDates.shift("2026-03-01", -1), "2026-02-28")
        XCTAssertEqual(TodayDates.dayOfYear("2024-12-31"), 366)
        for o in stride(from: -800, through: 30_000, by: 37) { XCTAssertEqual(TodayDates.ordinal(TodayDates.day(o)), o) }
    }

    // MARK: V1 to V11

    func testV1FreeUserFaithModeWednesday() {
        let p = plan(input())
        XCTAssertEqual(p.word, TodayWord(kind: .verse, refId: "votd-352", audio: .none))
        XCTAssertEqual(p.walk, TodayWalk(minutes: 10, pace: .steady, adaptive: false))
        XCTAssertEqual(p.care, TodayCare(tipId: "general-2", matched: .general))
        XCTAssertNil(p.upsell)
    }

    func testV2SundayGivesTheSample() {
        let p = plan(input(sunday))
        XCTAssertEqual(p.word, TodayWord(kind: .verse, refId: "votd-352", audio: .sample))
        XCTAssertEqual(p.walk, TodayWalk(minutes: 10, pace: .steady, adaptive: false))
        XCTAssertEqual(p.care, TodayCare(tipId: "general-2", matched: .general))
        XCTAssertNil(p.upsell)
    }

    func testV3FitnessWalkFollowsTheWeek() {
        var i = input(access: [.fitness])
        i.walkMinutesLast7 = v3Walks
        XCTAssertEqual(plan(i).walk, TodayWalk(minutes: 20, pace: .steady, adaptive: true))
    }

    func testV4FitnessAllZeros() {
        var i = input(access: [.fitness])
        i.walkMinutesLast7 = [0, 0, 0, 0, 0, 0, 0]
        XCTAssertEqual(plan(i).walk, TodayWalk(minutes: 10, pace: .steady, adaptive: true))
        i.walkMinutesLast7 = []
        XCTAssertEqual(plan(i).walk, TodayWalk(minutes: 10, pace: .steady, adaptive: true))
    }

    func testV5FitnessIsKeptTo45() {
        var i = input(access: [.fitness])
        i.walkMinutesLast7 = [60, 60, 60, 60, 60, 60, 60]
        XCTAssertEqual(plan(i).walk, TodayWalk(minutes: 45, pace: .steady, adaptive: true))
    }

    func testV6ShortNightWithFitness() {
        var i = input(access: [.fitness])
        i.walkMinutesLast7 = v3Walks
        i.sleepHours = 5
        let p = plan(i)
        XCTAssertEqual(p.walk, TodayWalk(minutes: 15, pace: .easy, adaptive: true))
        XCTAssertEqual(p.care, TodayCare(tipId: "sleep-1", matched: .sleep))
        // Without Fitness or Wellness the night changes nothing.
        var free = input()
        free.sleepHours = 5
        XCTAssertEqual(plan(free).walk, TodayWalk(minutes: 10, pace: .steady, adaptive: false))
        XCTAssertEqual(plan(free).care.matched, .general)
        // Six hours or more changes nothing either.
        i.sleepHours = 6
        XCTAssertEqual(plan(i).walk, TodayWalk(minutes: 20, pace: .steady, adaptive: true))
    }

    /// V7 after the patent and legal check: the cycle phase picks the Care tip and leaves the walk alone.
    func testV7CyclePhasePicksOnlyTheCareTip() {
        var i = input(access: [.cycle])
        i.cyclePhase = .luteal
        let p = plan(i)
        XCTAssertEqual(p.walk, TodayWalk(minutes: 10, pace: .steady, adaptive: false))
        XCTAssertEqual(p.care, TodayCare(tipId: "cycle-luteal-1", matched: .cycle))
    }

    func testTheCyclePhaseNeverChangesTheWalk() {
        let phases: [TodayCyclePhase?] = [nil, .menstrual, .follicular, .ovulation, .luteal]
        let accesses: [Set<TodayAccess>] = [[], [.cycle], [.cycle, .fitness], [.cycle, .wellness], Set(TodayAccess.allCases)]
        for access in accesses {
            for sleep in [nil, 5.0, 8.0] as [Double?] {
                for teen in [false, true] {
                    var base = input(access: access)
                    base.walkMinutesLast7 = v3Walks
                    base.sleepHours = sleep
                    base.teen = teen
                    let without = plan(base).walk
                    for phase in phases {
                        var i = base
                        i.cyclePhase = phase
                        XCTAssertEqual(plan(i).walk, without, "\(access) \(String(describing: phase))")
                    }
                }
            }
        }
        // Without the Cycle plan the phase isn't used for the tip either.
        var free = input()
        free.cyclePhase = .menstrual
        XCTAssertEqual(plan(free).care, TodayCare(tipId: "general-2", matched: .general))
    }

    func testV8WellnessModeHasNoFaithWording() {
        let p = plan(input(mode: .wellness))
        XCTAssertEqual(p.word, TodayWord(kind: .thought, refId: "thought-22", audio: .none))
        XCTAssertNotNil(TodayContent.thought(p.word.refId))
        // A reading in progress is never shown in Wellness mode.
        var i = input(mode: .wellness)
        i.readingInProgress = TodayReading(kind: .plan, id: "john21", nextDay: 5)
        XCTAssertEqual(plan(i).word.kind, .thought)
        // Any plan opens listening in Wellness mode; none follows the Sunday rule.
        XCTAssertEqual(plan(input(mode: .wellness, access: [.fitness])).word.audio, .full)
        XCTAssertEqual(plan(input(sunday, mode: .wellness)).word.audio, .sample)
    }

    func testV9ReadingInProgressWithFaith() {
        var i = input(access: [.faith])
        i.readingInProgress = TodayReading(kind: .plan, id: "john21", nextDay: 5)
        XCTAssertEqual(plan(i).word, TodayWord(kind: .reading, refId: "john21:5", audio: .full))
    }

    func testV10PlanLineOnlyAfterAFreeWeekEndedAndNeverInTeenMode() {
        var i = input()
        i.freeWeekEnded = true
        XCTAssertEqual(plan(i).upsell, TodayUpsell(plan: .fitness, lineId: "walk-adapts"))
        i.teen = true
        XCTAssertNil(plan(i).upsell)
        i.teen = false
        // Never while a free week runs, and never with all four plans.
        i.freeWeek = true
        XCTAssertNil(plan(i).upsell)
        i.freeWeek = false
        i.access = Set(TodayAccess.allCases)
        XCTAssertNil(plan(i).upsell)
        // The order: Fitness, then Faith (Faith mode), then Cycle (women), then Complete.
        i.access = [.fitness]
        XCTAssertEqual(plan(i).upsell, TodayUpsell(plan: .faith, lineId: "word-audio"))
        i.access = [.fitness, .faith]
        XCTAssertNil(plan(i).upsell)
        i.female = true
        XCTAssertEqual(plan(i).upsell, TodayUpsell(plan: .cycle, lineId: "care-matches"))
        i.female = false
        i.mode = .wellness
        i.access = [.fitness]
        XCTAssertEqual(plan(i).upsell, TodayUpsell(plan: .complete, lineId: "all-three"))
        for id in ["walk-adapts", "word-audio", "care-matches", "all-three"] { XCTAssertNotNil(TodayContent.upsell[id], id) }
        XCTAssertTrue(TodayContent.upsell["care-matches"]?.contains("phase-matched care") == true)
    }

    func testV11KidsProfileHasNoCard() {
        var i = input(access: Set(TodayAccess.allCases))
        i.kids = true
        XCTAssertNil(buildToday(i))
    }

    func testTeenCycleTipsComeFromTheTeenList() {
        var i = input(access: [.cycle])
        i.teen = true
        i.cyclePhase = .ovulation
        XCTAssertEqual(plan(i).care, TodayCare(tipId: "teen-cycle-ovulation-1", matched: .cycle))
        XCTAssertNotNil(TodayContent.tip("teen-cycle-ovulation-1"))
        // Every teen phase has a tip that points to a trusted adult.
        for (phase, tips) in TodayContent.teenCycle {
            XCTAssertTrue(tips.contains { $0.contains("adult you trust") }, phase)
        }
    }

    func testWalkRounding() {
        XCTAssertEqual(TodayWalkRule.minutes([20, 0, 30, 25, 0, 40, 20]), 20)
        XCTAssertEqual(TodayWalkRule.minutes([]), 10)
        XCTAssertEqual(TodayWalkRule.minutes([5, 5, 5, 5, 5, 5, 5]), 10)
        XCTAssertEqual(TodayWalkRule.minutes([30, 30, 30, 30, 30, 30, 30]), 35)
        XCTAssertEqual(TodayWalkRule.minutes([100, 100, 100, 100, 100, 100, 100]), 45)
        XCTAssertEqual(TodayWalkRule.minutes([.nan, -5, 0, 0, 0, 0, 0]), 10)
    }

    // MARK: The person's own walk minutes

    func testWalkMinutesCanBeChangedFrom5To60InStepsOf5() {
        XCTAssertEqual(TodayProgress.adjusted(10, steps: 1), 15)
        XCTAssertEqual(TodayProgress.adjusted(10, steps: -1), 5)
        XCTAssertEqual(TodayProgress.adjusted(5, steps: -1), 5)
        XCTAssertEqual(TodayProgress.adjusted(60, steps: 1), 60)
        XCTAssertEqual(TodayProgress.adjusted(45, steps: 1), 50)
        XCTAssertEqual(TodayProgress.adjusted(12, steps: 1), 15)
        var m = 10
        for _ in 0..<40 { m = TodayProgress.adjusted(m, steps: 1); XCTAssertTrue(TodayProgress.walkRange.contains(m)); XCTAssertEqual(m % 5, 0) }
        XCTAssertEqual(m, 60)
        for _ in 0..<40 { m = TodayProgress.adjusted(m, steps: -1) }
        XCTAssertEqual(m, 5)

        var days: [String: TodayDay] = [:]
        XCTAssertEqual(TodayProgress.walkMinutes(days["2026-12-18"], suggested: 20), 20)
        XCTAssertTrue(TodayProgress.setWalkMinutes(&days, day: "2026-12-18", minutes: 30))
        XCTAssertFalse(TodayProgress.setWalkMinutes(&days, day: "2026-12-18", minutes: 30))
        XCTAssertEqual(TodayProgress.walkMinutes(days["2026-12-18"], suggested: 20), 30)
        XCTAssertTrue(TodayProgress.setWalkMinutes(&days, day: "2026-12-18", minutes: 500))
        XCTAssertEqual(days["2026-12-18"]?.walkMinutes, 60)
        // The choice is for that day only, and changing it ticks nothing.
        XCTAssertEqual(TodayProgress.walkMinutes(days["2026-12-19"], suggested: 20), 20)
        XCTAssertEqual(days["2026-12-18"]?.walkDone, false)
        // The walk ticks itself against the person's minutes.
        XCTAssertFalse(TodayProgress.walkReached(minutesToday: 29.9, target: 30))
        XCTAssertTrue(TodayProgress.walkReached(minutesToday: 30, target: 30))
        XCTAssertFalse(TodayProgress.walkReached(minutesToday: 0, target: 0))
    }

    // MARK: Ticks and the streak

    func testTicksCompleteTheDayOnce() {
        var days: [String: TodayDay] = [:]
        let day = "2026-12-18"
        XCTAssertEqual(TodayProgress.tick(&days, day: day, step: .word, nowMs: 1), .init(ticked: true, completed: false))
        XCTAssertEqual(TodayProgress.tick(&days, day: day, step: .word, nowMs: 2), .init(ticked: false, completed: false))
        XCTAssertEqual(TodayProgress.tick(&days, day: day, step: .walk, nowMs: 3), .init(ticked: true, completed: false))
        XCTAssertEqual(TodayProgress.streak(days, today: day), 0)
        XCTAssertEqual(TodayProgress.tick(&days, day: day, step: .care, nowMs: 4), .init(ticked: true, completed: true))
        XCTAssertEqual(days[day]?.completedAt, 4)
        XCTAssertEqual(TodayProgress.tick(&days, day: day, step: .care, nowMs: 5), .init(ticked: false, completed: false))
        XCTAssertEqual(days[day]?.completedAt, 4)
        XCTAssertEqual(TodayProgress.streak(days, today: day), 1)
    }

    func testStreakAcrossMidnightAndASkippedDay() {
        var days: [String: TodayDay] = [:]
        func finish(_ day: String) { for s in TodayStep.allCases { TodayProgress.tick(&days, day: day, step: s, nowMs: 1) } }
        // Across a month's end and the year's end.
        finish("2026-12-30"); finish("2026-12-31")
        XCTAssertEqual(TodayProgress.streak(days, today: "2026-12-31"), 2)
        // Just after midnight nothing is ticked yet: yesterday's run still shows, and today isn't counted.
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-01"), 2)
        XCTAssertFalse(days["2027-01-01"]?.complete ?? false)
        // A step ticked after midnight belongs to the new day only.
        TodayProgress.tick(&days, day: "2027-01-01", step: .word, nowMs: 1)
        XCTAssertEqual(days["2026-12-31"]?.complete, true)
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-01"), 2)
        finish("2027-01-01")
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-01"), 3)
        // Jan 2 is skipped: on Jan 3 the run is over, and finishing Jan 3 starts again at 1.
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-02"), 3)
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-03"), 0)
        finish("2027-01-03")
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-03"), 1)
        // A day with only two steps done doesn't count.
        TodayProgress.tick(&days, day: "2027-01-04", step: .word, nowMs: 1)
        TodayProgress.tick(&days, day: "2027-01-04", step: .care, nowMs: 1)
        XCTAssertEqual(TodayProgress.streak(days, today: "2027-01-05"), 0)
        XCTAssertEqual(TodayProgress.streak([:], today: "2027-01-05"), 0)
    }

    func testOldDaysAreDroppedAndTheStateRoundTrips() throws {
        var days: [String: TodayDay] = ["2020-01-01": TodayDay(wordDone: true), "junk": TodayDay(), "2026-12-17": TodayDay(wordDone: true, walkDone: true, careDone: true, completedAt: 9)]
        days["2026-12-18"] = TodayDay(walkMinutes: 25)
        let kept = TodayProgress.pruned(days, today: "2026-12-18")
        XCTAssertEqual(Set(kept.keys), ["2026-12-17", "2026-12-18"])
        let back = try JSONDecoder().decode([String: TodayDay].self, from: JSONEncoder().encode(kept))
        XCTAssertEqual(back, kept)
    }

    // MARK: Inputs

    func testWalkMinutesByDay() {
        let walks: [(day: String, seconds: Int)] = [("2026-12-18", 600), ("2026-12-18", 300), ("2026-12-17", 1200), ("2026-12-11", 1800), ("2026-12-10", 3600), ("2026-12-15", -5)]
        let r = TodayWalkMinutes.last7(walks, today: "2026-12-18")
        XCTAssertEqual(r.last7, [30, 0, 0, 0, 0, 0, 20])
        XCTAssertEqual(r.today, 15)
        XCTAssertEqual(TodayWalkMinutes.last7([], today: "2026-12-18").last7, [0, 0, 0, 0, 0, 0, 0])
    }

    func testFreeWeekEnd() {
        // None ever seen: not ended.
        XCTAssertFalse(TodayFreeWeek.resolve(savedEndMs: 0, liveEndMs: nil, nowMs: 1000).ended)
        // Running: its end is kept, and it hasn't ended.
        let running = TodayFreeWeek.resolve(savedEndMs: 0, liveEndMs: 5000, nowMs: 1000)
        XCTAssertEqual(running.keep, 5000)
        XCTAssertFalse(running.ended)
        // Later the plan gate reports nothing: the kept end says it has ended.
        XCTAssertTrue(TodayFreeWeek.resolve(savedEndMs: 5000, liveEndMs: nil, nowMs: 5000).ended)
        XCTAssertFalse(TodayFreeWeek.resolve(savedEndMs: 5000, liveEndMs: nil, nowMs: 4999).ended)
        XCTAssertTrue(TodayFreeWeek.endKey.hasPrefix("trial"), "plan state stays out of backups")
    }

    // MARK: Words

    private static let faithWords = try! NSRegularExpression(
        pattern: "\\b(god|gods|lord|jesus|christ|christian|christians|holy|pray|prayer|prayers|praying|prayed|psalm|psalms|proverbs|"
            + "scripture|scriptures|bible|biblical|amen|spirit|gospel|church|churches|sermon|worship|bless|blessed|blessing|blessings|"
            + "heaven|heavenly|faith|faithful|savior|saviour|salvation|sin|sins|sinful|repent|repentance|temple|angel|angels|"
            + "devotional|devotion|verse|verses|hallelujah|praise|grace)\\b", options: [.caseInsensitive])

    func testTheListsAreCompleteAndEveryIdHasATip() {
        XCTAssertEqual(TodayContent.general.count, 14)
        XCTAssertEqual(TodayContent.sleep.count, 3)
        XCTAssertEqual(TodayContent.thoughts.count, 30)
        XCTAssertEqual(Set(TodayContent.thoughts).count, 30)
        for phase in ["menstrual", "follicular", "ovulation", "luteal"] {
            XCTAssertEqual(TodayContent.cycle[phase]?.count, 3, phase)
            XCTAssertEqual(TodayContent.teenCycle[phase]?.count, 3, phase)
            for n in 0..<3 {
                XCTAssertNotNil(TodayContent.tip("cycle-\(phase)-\(n)"))
                XCTAssertNotNil(TodayContent.tip("teen-cycle-\(phase)-\(n)"))
            }
        }
        for n in 0..<14 { XCTAssertNotNil(TodayContent.tip("general-\(n)")) }
        for n in 0..<3 { XCTAssertNotNil(TodayContent.tip("sleep-\(n)")) }
        for n in 0..<30 { XCTAssertNotNil(TodayContent.thought("thought-\(n)")) }
        for bad in ["general-14", "sleep-3", "cycle-luteal-3", "cycle-none-0", "thought-30", "", "general", "teen-cycle-luteal"] {
            XCTAssertNil(TodayContent.tip(bad), bad)
        }
        XCTAssertNil(TodayContent.thought("thought-30"))
        // Every plan a year can give has its words.
        for doy in 1...366 {
            for mode in [TodayMode.faith, .wellness] {
                var i = TodayInput(date: wednesday, dayOfYear: doy, mode: mode, access: Set(TodayAccess.allCases))
                XCTAssertNotNil(TodayContent.tip(plan(i).care.tipId))
                i.sleepHours = 4
                XCTAssertNotNil(TodayContent.tip(plan(i).care.tipId))
                i.cyclePhase = .follicular
                XCTAssertNotNil(TodayContent.tip(plan(i).care.tipId))
                if mode == .wellness { XCTAssertNotNil(TodayContent.thought(plan(i).word.refId)) }
            }
        }
    }

    func testNoFaithWordsNoNumbersAndNoneOfTheWordsTheCardNeverUses() {
        let visible = TodayContent.allLines + Array(TodayContent.upsell.values) + [TodayContent.careNote]
        XCTAssertEqual(TodayContent.allLines.count, 14 + 3 + 12 + 12 + 30)
        for line in visible {
            let low = line.lowercased()
            for w in TodayContent.neverWords + ["trial", "tracking", "health app", "bedtime of", "hormone", "boost"] {
                XCTAssertFalse(low.contains(w), "'\(w)' in: \(line)")
            }
            // No phone numbers or measurements of any kind.
            XCTAssertNil(line.range(of: "[0-9]", options: .regularExpression), line)
        }
        // Wellness mode shows the tips and the thoughts: no faith word in any of them.
        for line in TodayContent.allLines + [TodayContent.careNote] {
            let ns = line as NSString
            XCTAssertNil(Self.faithWords.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)), line)
        }
        XCTAssertEqual(TodayContent.careNote, "General wellness tips, not medical advice. Check with a doctor about health concerns.")
    }

    func testEveryLineHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_more.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for line in TodayContent.allLines + Array(TodayContent.upsell.values) {
            XCTAssertFalse((table[line] ?? "").isEmpty, line)
        }
        XCTAssertEqual(table[TodayContent.careNote], "Consejos generales de bienestar, no consejo médico. Consulta a un médico sobre tus dudas de salud.")
        XCTAssertEqual(table["Suggested: {0} min"], "Sugerido: {0} min")
        XCTAssertEqual(table["Day complete"], "Día completo")
        XCTAssertEqual(table["Word"], "Palabra")
        XCTAssertEqual(table["Thought"], "Pensamiento")
        XCTAssertEqual(table["Care"], "Cuidado")
    }

    // MARK: Usage events: the fixed id and nothing else

    func testUsageEventsAreTheSevenFixedIds() {
        let ids = ["today_open", "today_word_done", "today_walk_done", "today_care_done", "today_complete", "today_upsell_shown", "today_upsell_tap"]
        XCTAssertEqual(TodayEvent.allCases.map(\.rawValue), ids)
        XCTAssertEqual(TodayStep.allCases.map { TodayEvent.done($0).rawValue }, ["today_word_done", "today_walk_done", "today_care_done"])
        for id in ids {
            XCTAssertTrue(LinkedLogic.eventNames.contains(id), id)
            XCTAssertTrue(LinkedLogic.isSlug(id), id)
            // The anonymous counts keep the id as it is (it never turns into a wellness-area flag).
            XCTAssertEqual(UsageCounts.countedName(id), id)
        }
    }

    func testAUsageEventCarriesOnlyItsId() throws {
        var s = LinkedState(id: String(repeating: "a1b2c3d4", count: 4), noticeSeen: true)
        for e in TodayEvent.allCases { XCTAssertTrue(LinkedLogic.record(&s, e.rawValue, nowMs: 1_790_000_000_000)) }
        let sent = s.q.filter { $0.n.hasPrefix("today_") }
        XCTAssertEqual(sent.map(\.n), TodayEvent.allCases.map(\.rawValue))
        for e in sent {
            XCTAssertNil(e.p, "\(e.n) carries no properties")
            let json = String(data: try JSONEncoder().encode(e), encoding: .utf8) ?? ""
            for secret in ["general", "sleep", "cycle", "luteal", "menstrual", "tip", "fitness", "faith", "complete\"", "walk-adapts", "min"] {
                XCTAssertFalse(json.replacingOccurrences(of: e.n, with: "").contains(secret), "\(secret) in \(json)")
            }
        }
        // The event type has a name and nothing else to carry: no tip id, match, phase, sleep value or plan.
        XCTAssertEqual(Mirror(reflecting: TodayEvent.open).children.count, 0)
    }
}
