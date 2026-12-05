import XCTest
@testable import HolySteps

/// Period days (PeriodDays.swift): periods come from the days she bled, the way Flo, Clue and Natural Cycles count them.
final class PeriodDaysTests: XCTestCase {
    private func d(_ s: String) -> Date {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return Calendar.current.startOfDay(for: f.date(from: s)!)
    }

    /// Marks [count] days in a row from [start].
    private func mark(_ days: inout [String: String], _ start: String, _ count: Int, _ flow: String = "medium") {
        for i in 0..<count { days[PeriodDays.key(CycleLogic.plus(d(start), i))] = flow }
    }

    // MARK: Periods

    func testDayTwoAndThreeStayOnePeriod() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 1)
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: []), [d("2026-11-01")])
        // Logging day 2 and day 3 later never starts the cycle over.
        days["2026-11-02"] = "heavy"
        days["2026-11-03"] = "light"
        let p = PeriodDays.periods(days)
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.start, d("2026-11-01"))
        XCTAssertEqual(p.first?.lastDay, d("2026-11-03"))
        XCTAssertEqual(p.first?.length, 3)
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: []), [d("2026-11-01")])
        XCTAssertEqual(CycleLogic.cycleDay(lastStart: d("2026-11-01"), length: 28, today: d("2026-11-03")), 3)
    }

    func testTappingDayTwoInTheEditorKeepsTheStart() {
        var draft = PeriodDays.Draft(days: ["2026-11-01": "medium"], legacy: [], periodLength: 5, today: d("2026-11-02"))
        draft.tap(d("2026-11-02"), flow: "medium")
        XCTAssertEqual(draft.days.count, 2)   // only the day tapped: day 2 isn't a new period
        XCTAssertEqual(draft.starts, [d("2026-11-01")])
    }

    func testSpottingBeforeFlowDoesNotStartThePeriod() {
        var days = ["2026-10-30": "spotting", "2026-10-31": "spotting", "2026-11-04": "spotting"]
        XCTAssertTrue(PeriodDays.periods(days).isEmpty)   // spotting alone is no period
        XCTAssertTrue(PeriodDays.starts(days, legacyStarts: []).isEmpty)
        mark(&days, "2026-11-01", 3)
        let p = PeriodDays.periods(days)
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.start, d("2026-11-01"))
        XCTAssertEqual(p.first?.lastDay, d("2026-11-03"))   // spotting after it doesn't lengthen it either
        XCTAssertEqual(p.first?.loggedDays, 3)
    }

    func testOneDayGapEndsAPeriodAndARunTwelveDaysLaterIsANewOne() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 3)
        mark(&days, "2026-11-13", 2)
        let p = PeriodDays.periods(days)
        XCTAssertEqual(p.count, 2)
        XCTAssertEqual(p[0].lastDay, d("2026-11-03"))
        XCTAssertEqual(p[0].length, 3)
        XCTAssertEqual(p[1].start, d("2026-11-13"))
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: []), [d("2026-11-01"), d("2026-11-13")])
    }

    func testARunSixDaysAfterAStartFoldsIntoIt() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 4)
        mark(&days, "2026-11-07", 2, "light")
        let p = PeriodDays.periods(days)
        XCTAssertEqual(p.count, 1)
        XCTAssertEqual(p.first?.start, d("2026-11-01"))
        XCTAssertEqual(p.first?.lastDay, d("2026-11-08"))
        XCTAssertEqual(p.first?.loggedDays, 6)
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: []), [d("2026-11-01")])
    }

    // MARK: Period length

    func testLearnedPeriodLengthIsTheAverageOfTheLastSix() {
        var days: [String: String] = [:]
        let lengths = [10, 3, 3, 4, 3, 3, 4]
        for (i, n) in lengths.enumerated() { mark(&days, PeriodDays.key(CycleLogic.plus(d("2026-01-01"), 28 * i)), n) }
        // A period with one logged day doesn't teach a length.
        days[PeriodDays.key(CycleLogic.plus(d("2026-01-01"), 28 * 7))] = "heavy"
        let p = PeriodDays.periods(days)
        XCTAssertEqual(p.count, 8)
        // The last six with 2+ days: 3, 3, 4, 3, 3, 4 → 3.33 → 3 (all seven would give 4).
        XCTAssertEqual(PeriodDays.learnedPeriodLength(p, fallback: 5, today: d("2026-12-05")), 3)
        XCTAssertEqual(PeriodDays.learnedPeriodLength([], fallback: 5, today: d("2026-12-05")), 5)
    }

    func testAPeriodStillGoingDoesNotTeachALength() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 6)
        mark(&days, "2026-12-04", 2)   // bleeding yesterday and today: not finished
        let p = PeriodDays.periods(days)
        XCTAssertEqual(PeriodDays.learnedPeriodLength(p, fallback: 5, today: d("2026-12-05")), 6)
        XCTAssertEqual(PeriodDays.learnedPeriodLength(p, fallback: 5, today: d("2026-12-08")), 4)   // (6 + 2) / 2
    }

    func testLearnedPeriodLengthStaysTwoToTen() {
        var days: [String: String] = [:]
        mark(&days, "2026-01-01", 4)
        mark(&days, "2026-01-08", 8)   // folds in: one period of 15 days
        XCTAssertEqual(PeriodDays.learnedPeriodLength(PeriodDays.periods(days), fallback: 5, today: d("2026-12-05")), 10)
    }

    // MARK: Prefill

    func testPrefillIsNeverPastToday() {
        XCTAssertEqual(PeriodDays.prefill(start: d("2026-12-03"), periodLength: 5, today: d("2026-12-05")),
                       [d("2026-12-03"), d("2026-12-04"), d("2026-12-05")])
        XCTAssertEqual(PeriodDays.prefill(start: d("2026-11-20"), periodLength: 5, today: d("2026-12-05")),
                       (0..<5).map { CycleLogic.plus(d("2026-11-20"), $0) })
        XCTAssertTrue(PeriodDays.prefill(start: d("2026-12-06"), periodLength: 5, today: d("2026-12-05")).isEmpty)
    }

    func testTappingTheFirstDayMarksHerUsualLengthButNotTheFuture() {
        var draft = PeriodDays.Draft(days: [:], legacy: [], periodLength: 5, today: d("2026-12-05"))
        draft.tap(d("2026-11-20"), flow: "heavy")
        XCTAssertEqual(draft.days["2026-11-20"], "heavy")
        XCTAssertEqual(Set(draft.days.keys), Set((0..<5).map { PeriodDays.key(CycleLogic.plus(d("2026-11-20"), $0)) }))
        // Any of them can be tapped off again.
        draft.tap(d("2026-11-24"), flow: "medium")
        XCTAssertNil(draft.days["2026-11-24"])
        // A period starting yesterday marks only yesterday and today.
        draft.tap(d("2026-12-04"), flow: "medium")
        XCTAssertNotNil(draft.days["2026-12-05"])
        XCTAssertNil(draft.days["2026-12-06"])
        // Future days can't be marked.
        draft.tap(d("2026-12-07"), flow: "medium")
        XCTAssertNil(draft.days["2026-12-07"])
        XCTAssertEqual(draft.starts, [d("2026-11-20"), d("2026-12-04")])
    }

    func testSpottingNeverFillsAPeriod() {
        var draft = PeriodDays.Draft(days: [:], legacy: [], periodLength: 5, today: d("2026-12-05"))
        draft.tap(d("2026-11-20"), flow: "spotting")
        XCTAssertEqual(draft.days, ["2026-11-20": "spotting"])
        XCTAssertTrue(draft.starts.isEmpty)
    }

    // MARK: Periods logged the old way (start only)

    func testLegacyStartsAreKept() {
        var days: [String: String] = [:]
        mark(&days, "2026-12-01", 3)
        // Oct 1 has no logged days near it: kept as it is. Nov 28 is three days before logged bleeding: that period.
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: [d("2026-10-01"), d("2026-11-28")]), [d("2026-10-01"), d("2026-12-01")])
        XCTAssertEqual(PeriodDays.legacyStarts(days: days, starts: [d("2026-10-01"), d("2026-12-01")]), [d("2026-10-01")])
        // No days logged yet: every start stays, merged as before.
        XCTAssertEqual(PeriodDays.starts([:], legacyStarts: [d("2026-10-01"), d("2026-10-03"), d("2026-11-01")]),
                       [d("2026-10-01"), d("2026-11-01")])
    }

    func testLoggingADayOfAnOldPeriodKeepsItsFirstDay() {
        // The flow slider on day 3 of a period logged the old way: the period becomes its days and keeps its start.
        let r = PeriodDays.absorbLegacy(["2026-11-22": "light"], legacy: [d("2026-11-20")], periodLength: 5, today: d("2026-12-05"))
        XCTAssertTrue(r.legacy.isEmpty)
        XCTAssertEqual(r.days["2026-11-22"], "light")
        XCTAssertEqual(r.days.count, 5)
        XCTAssertEqual(PeriodDays.starts(r.days, legacyStarts: r.legacy), [d("2026-11-20")])
        // Spotting near it changes nothing: the old start stays.
        let s = PeriodDays.absorbLegacy(["2026-11-22": "spotting"], legacy: [d("2026-11-20")], periodLength: 5, today: d("2026-12-05"))
        XCTAssertEqual(s.legacy, [d("2026-11-20")])
        XCTAssertEqual(PeriodDays.starts(s.days, legacyStarts: s.legacy), [d("2026-11-20")])
    }

    func testEditingAnOldPeriodTurnsItIntoDays() {
        var draft = PeriodDays.Draft(days: [:], legacy: [d("2026-11-20")], periodLength: 5, today: d("2026-12-05"))
        XCTAssertEqual(Set(draft.legacyShown.keys), Set((0..<5).map { PeriodDays.key(CycleLogic.plus(d("2026-11-20"), $0)) }))
        draft.tap(d("2026-11-24"), flow: "medium")   // she didn't bleed on its last shown day
        XCTAssertTrue(draft.legacy.isEmpty)
        XCTAssertEqual(draft.days.count, 4)
        XCTAssertNil(draft.days["2026-11-24"])
        XCTAssertEqual(draft.starts, [d("2026-11-20")])
    }

    // MARK: On her period, storage

    func testOnHerPeriod() {
        var days: [String: String] = [:]
        mark(&days, "2026-12-03", 2)
        XCTAssertTrue(PeriodDays.isOnPeriod(days: days, starts: [d("2026-12-03")], periodLength: 5, today: d("2026-12-05")))
        XCTAssertFalse(PeriodDays.isOnPeriod(days: days, starts: [d("2026-12-03")], periodLength: 5, today: d("2026-12-06")))
        // Logged the old way: her usual length from the start.
        XCTAssertTrue(PeriodDays.isOnPeriod(days: [:], starts: [d("2026-12-01")], periodLength: 5, today: d("2026-12-05")))
        XCTAssertFalse(PeriodDays.isOnPeriod(days: [:], starts: [d("2026-12-01")], periodLength: 5, today: d("2026-12-06")))
        XCTAssertFalse(PeriodDays.isOnPeriod(days: [:], starts: [], periodLength: 5, today: d("2026-12-06")))
    }

    func testDayKeysMatchTheAppsKeys() {
        for s in ["2026-01-01", "2026-03-08", "2026-11-01", "2026-12-31"] {
            XCTAssertEqual(PeriodDays.key(d(s)), AppStore.dayKey(d(s)))
            XCTAssertEqual(PeriodDays.date(s), AppStore.date(fromKey: s))
        }
        XCTAssertNil(PeriodDays.date("not a day"))
        XCTAssertEqual(PeriodDays.cleaned(["2026-12-01": "heavy", "2026-12-09": "light", "x": "light", "2026-12-02": "lots"], today: d("2026-12-05")),
                       ["2026-12-01": "heavy"])
    }

    func testPeriodDaysAreSealedAndBackedUp() {
        XCTAssertTrue(SecureStore.managedKeys.contains("periodDays"))
        XCTAssertFalse(Backup.isDeviceKey("periodDays"))
    }

    // MARK: Confirmed new periods ("stuck on Day 7")

    func testAConfirmedStartIsNeverFolded() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 3)
        mark(&days, "2026-11-07", 4)   // 6 days after: folds unless she confirmed it
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: []), [d("2026-11-01")])
        let confirmed: Set<String> = ["2026-11-07"]
        XCTAssertEqual(PeriodDays.periods(days, confirmed: confirmed).count, 2)
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: [], confirmed: confirmed), [d("2026-11-01"), d("2026-11-07")])
        XCTAssertEqual(CycleLogic.cycleDay(lastStart: PeriodDays.starts(days, legacyStarts: [], confirmed: confirmed).last!, length: 28, today: d("2026-11-09")), 3)
    }

    func testAGuessedStartBeforeAConfirmedOneIsDropped() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-08", 3)
        // Onboarding guessed Nov 1; her real period started Nov 8 and she said it's a new one.
        XCTAssertEqual(PeriodDays.starts(days, legacyStarts: [d("2026-11-01")], confirmed: ["2026-11-08"]), [d("2026-11-08")])
        XCTAssertTrue(PeriodDays.legacyStarts(days: days, starts: [d("2026-11-01"), d("2026-11-08")], confirmed: ["2026-11-08"]).isEmpty)
        let r = PeriodDays.absorbLegacy(days, legacy: [d("2026-11-01")], periodLength: 5, today: d("2026-12-05"), confirmed: ["2026-11-08"])
        XCTAssertTrue(r.legacy.isEmpty)
        XCTAssertEqual(r.days.count, 3)   // no days made up for the guess
    }

    func testTheNewPeriodQuestion() {
        var days: [String: String] = [:]
        mark(&days, "2026-11-01", 3)
        let starts = [d("2026-11-01")]
        XCTAssertNil(PeriodDays.newPeriodQuestion(d("2026-11-04"), days: days, starts: starts))   // next to a bleeding day
        let q = PeriodDays.newPeriodQuestion(d("2026-11-08"), days: days, starts: starts)
        XCTAssertEqual(q?.daysAfter, 7)
        XCTAssertEqual(q?.start, d("2026-11-01"))
        XCTAssertNil(PeriodDays.newPeriodQuestion(d("2026-11-12"), days: days, starts: starts))   // 11 days: plainly new
        XCTAssertNil(PeriodDays.newPeriodQuestion(d("2026-11-08"), days: days, starts: starts, confirmed: ["2026-11-08"]))
        // An old-way start (onboarding guess) asks too.
        XCTAssertEqual(PeriodDays.newPeriodQuestion(d("2026-12-07"), days: [:], starts: [d("2026-12-01")])?.daysAfter, 6)
    }

    func testYesANewPeriodInTheEditor() {
        var draft = PeriodDays.Draft(days: [:], legacy: [d("2026-11-25")], periodLength: 5, today: d("2026-12-05"))
        XCTAssertNotNil(draft.newPeriodQuestion(d("2026-12-03")))
        draft.tap(d("2026-12-03"), flow: "medium", newPeriod: true)
        XCTAssertTrue(draft.confirmed.contains("2026-12-03"))
        XCTAssertEqual(draft.starts, [d("2026-12-03")])   // the guess 8 days before gives way
        XCTAssertNotNil(draft.days["2026-12-05"])          // her usual days marked, never past today
        // Tapping the day off takes the confirmation back too.
        draft.tap(d("2026-12-03"), flow: "medium")
        XCTAssertFalse(draft.confirmed.contains("2026-12-03"))
    }

    func testRemovingAPeriodLoggedEarlier() {
        var draft = PeriodDays.Draft(days: [:], legacy: [d("2026-10-01"), d("2026-11-01")], periodLength: 5, today: d("2026-12-05"))
        draft.removeLegacy(d("2026-10-01"))
        XCTAssertEqual(draft.starts, [d("2026-11-01")])
    }
}
