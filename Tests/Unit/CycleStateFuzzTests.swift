import XCTest
@testable import HolySteps

/// Guardrails for period logging: random sequences of everything she can do (tap and untap days, flows, "Is this a new
/// period?" answered either way, remove a period, the Flow today slider, imports, setup's last period, delete all, future
/// days) must always leave a consistent state, and saving the same thing again must change nothing.
final class CycleStateFuzzTests: XCTestCase {
    private func d(_ s: String) -> Date {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return Calendar.current.startOfDay(for: f.date(from: s)!)
    }

    /// SplitMix64: the same seed always gives the same steps, so a failure can be replayed.
    private struct Rng {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
        mutating func bool() -> Bool { int(2) == 0 }
    }

    private func check(_ s: CycleState, _ prev: CycleState, today: Date, _ where_: String, file: StaticString = #filePath, line: UInt = #line) {
        let todayKey = PeriodDays.key(today)
        for (k, f) in s.days {
            XCTAssertTrue(k <= todayKey, "future day kept \(k) \(where_)", file: file, line: line)
            XCTAssertTrue(PeriodDays.flows.contains(f), "bad flow \(where_)", file: file, line: line)
        }
        for (i, st) in s.starts.enumerated() {
            XCTAssertTrue(st <= today, "start after today \(where_)", file: file, line: line)
            if i > 0 {
                let gap = CycleLogic.days(s.starts[i - 1], st)
                XCTAssertGreaterThan(gap, 0, "starts not sorted/unique \(where_)", file: file, line: line)
                if gap < CycleLogic.samePeriodDays {
                    XCTAssertTrue(s.confirmed.contains(PeriodDays.key(st)), "starts \(gap) days apart, not confirmed \(where_)", file: file, line: line)
                }
            }
        }
        for c in s.confirmed { XCTAssertTrue(PeriodDays.isBleeding(s.days[c]), "confirmed start without its day \(where_)", file: file, line: line) }
        for l in s.legacy { XCTAssertTrue(l <= today, "legacy start after today \(where_)", file: file, line: line) }
        XCTAssertTrue((15...90).contains(s.cycleLength), "cycle length \(s.cycleLength) \(where_)", file: file, line: line)
        XCTAssertTrue((2...10).contains(s.periodLength), "period length \(s.periodLength) \(where_)", file: file, line: line)
        if s.starts == prev.starts { XCTAssertEqual(s.cycleLength, prev.cycleLength, "cycle length changed without new starts \(where_)", file: file, line: line) }
        if let last = s.starts.last {
            XCTAssertEqual(last, s.starts.max())
            let day = CycleLogic.cycleDay(lastStart: last, length: s.cycleLength, today: today)
            XCTAssertGreaterThanOrEqual(day, 1, file: file, line: line)
            XCTAssertEqual(day, CycleLogic.days(last, today) + 1, "cycle day not from the latest start \(where_)", file: file, line: line)
        } else {
            XCTAssertNil(s.prediction(today: today), "prediction with nothing logged \(where_)", file: file, line: line)
            XCTAssertFalse(s.isOnPeriod(today: today), file: file, line: line)
        }
        // Saving the same thing again changes nothing.
        var again = s
        again.apply(days: s.days, today: today)
        XCTAssertEqual(again, s, "saving twice changed the state \(where_)", file: file, line: line)
    }

    func testRandomSequencesAlwaysLeaveAConsistentState() {
        let today = d("2026-12-05")
        let flowsOrNil: [String?] = [nil, "spotting", "light", "medium", "heavy"]
        for seed in 0..<300 {
            var rng = Rng(state: UInt64(seed) &* 7919 &+ 1)
            var s = CycleState(cycleLength: 21 + rng.int(20), periodLength: 3 + rng.int(5))
            for step in 0..<30 {
                let prev = s
                let at = "seed \(seed) step \(step)"
                let day = CycleLogic.plus(today, -rng.int(120))
                switch rng.int(10) {
                case 0, 1, 2:   // tap a day in the calendar, answering "Is this a new period?" either way, then Save
                    var draft = PeriodDays.Draft(days: s.days, legacy: s.legacy, periodLength: s.periodLength, today: today, confirmed: s.confirmed)
                    let k = PeriodDays.key(day)
                    let marking = draft.days[k] == nil && draft.legacyShown[k] == nil
                    let yes = marking && draft.newPeriodQuestion(day) != nil && rng.bool()
                    let before = draft
                    draft.tap(day, flow: PeriodDays.flows[rng.int(4)], newPeriod: yes)
                    if marking {
                        // Tapping the same day off again returns exactly to before.
                        var undo = draft
                        undo.tap(day, flow: "medium")
                        XCTAssertEqual(undo.days, before.days, "untap \(at)")
                        XCTAssertEqual(undo.legacy, before.legacy, "untap \(at)")
                        XCTAssertEqual(undo.confirmed, before.confirmed, "untap \(at)")
                    }
                    s.apply(days: draft.days, legacy: draft.legacy, confirmed: draft.confirmed, today: today)
                case 3:   // the flow chooser on a day
                    var draft = PeriodDays.Draft(days: s.days, legacy: s.legacy, periodLength: s.periodLength, today: today, confirmed: s.confirmed)
                    draft.setFlow(PeriodDays.flows[rng.int(4)], on: day)
                    s.apply(days: draft.days, legacy: draft.legacy, confirmed: draft.confirmed, today: today)
                case 4:   // remove a period
                    if !s.starts.isEmpty { s.removePeriod(s.starts[rng.int(s.starts.count)], today: today) }
                case 5:   // the Flow today slider
                    let f = flowsOrNil[rng.int(5)]
                    s.setFlow(f, on: today, newPeriod: f != nil && s.newPeriodQuestion(on: today) != nil && rng.bool(), today: today)
                case 6:   // an import
                    s.logPeriodStart(CycleLogic.plus(today, -rng.int(150)), length: rng.bool() ? nil : 2 + rng.int(9), today: today)
                case 7:   // setup's last period
                    s.setLegacyStart(day, today: today)
                case 8:   // future days are refused everywhere
                    let future = CycleLogic.plus(today, 1 + rng.int(10))
                    var draft = PeriodDays.Draft(days: s.days, legacy: s.legacy, periodLength: s.periodLength, today: today, confirmed: s.confirmed)
                    let was = draft
                    draft.tap(future, flow: "heavy")
                    XCTAssertEqual(draft, was, "future tap \(at)")
                    s.setFlow("heavy", on: future, today: today)
                    XCTAssertEqual(s, prev, "future flow \(at)")
                    s.logPeriodStart(future, today: today)
                    XCTAssertEqual(s, prev, "future import \(at)")
                default:
                    if rng.int(3) == 0 { s.eraseAll() }
                }
                check(s, prev, today: today, at)
                // A confirmed start whose days are all gone is forgotten.
                if s.starts.isEmpty { XCTAssertTrue(s.confirmed.isEmpty || s.confirmed.allSatisfy { PeriodDays.isBleeding(s.days[$0]) }) }
            }
        }
    }

    func testCorruptedSavedDataIsIgnoredSafely() {
        let today = d("2026-12-05")
        let s = CycleState.load(days: ["garbage": "heavy", "2026-12-01": "lots", "2026-13-40": "light", "2026-02-31": "heavy",
                                       "2027-01-01": "heavy", "2026-11-30": "medium"],
                                confirmed: ["x", "2026-11-30", "2027-01-01", "2026-12-01"],
                                legacy: ["bad", "2099-01-01", "2026-10-01"],
                                savedStarts: [d("2030-01-01")], cycleLength: 400, periodLength: -3, today: today)
        XCTAssertEqual(s.days, ["2026-11-30": "medium"])
        XCTAssertEqual(s.confirmed, ["2026-11-30"])
        XCTAssertEqual(s.legacy, [d("2026-10-01")])
        XCTAssertEqual(s.starts, [d("2026-10-01"), d("2026-11-30")])
        XCTAssertEqual(s.cycleLength, 90)
        XCTAssertEqual(s.periodLength, 2)
        check(s, s, today: today, "corrupted")
        let empty = CycleState.load(days: [:], confirmed: [], legacy: nil, savedStarts: [], cycleLength: 0, periodLength: 0, today: today)
        XCTAssertTrue(empty.starts.isEmpty)
        XCTAssertNil(empty.prediction(today: today))
    }

    func testOldStartsBecomeTheLegacyListOnce() {
        let today = d("2026-12-05")
        var days: [String: String] = [:]
        for i in 0..<4 { days[PeriodDays.key(CycleLogic.plus(d("2026-11-20"), i))] = "medium" }
        let s = CycleState.load(days: days, confirmed: [], legacy: nil, savedStarts: [d("2026-09-01"), d("2026-10-01"), d("2026-11-20")],
                                cycleLength: 30, periodLength: 5, today: today)
        XCTAssertEqual(s.legacy, [d("2026-09-01"), d("2026-10-01")])
        XCTAssertEqual(s.starts, [d("2026-09-01"), d("2026-10-01"), d("2026-11-20")])
        XCTAssertEqual(s.cycleLength, 30)   // loading never relearns it
    }

    // MARK: A long gap, and the weighted cycle length

    func testALongGapKeepsCountingAndStopsPredicting() {
        let start = d("2026-06-01")
        let today = d("2026-12-05")   // 187 days later, far past 28 + 60
        XCTAssertEqual(CycleLogic.cycleDay(lastStart: start, length: 28, today: today), 188)
        XCTAssertTrue(CycleLogic.isStale(lastStart: start, length: 28, today: today))
        XCTAssertFalse(CycleLogic.isStale(lastStart: d("2026-10-01"), length: 28, today: today))
        var s = CycleState(cycleLength: 28, periodLength: 5)
        s.setLegacyStart(start, today: today)
        XCTAssertNil(s.prediction(today: today))
    }

    func testPredictedLengthWeightsTheLatestCycles() {
        // Cycles 26, 26, 26, 30, 32, 34 (oldest first): weights 1,1,1,1,2,3 → (26*3 + 30 + 64 + 102) / 9 = 30.4 → 30.
        var starts = [d("2026-01-01")]
        for len in [26, 26, 26, 30, 32, 34] { starts.append(CycleLogic.plus(starts.last!, len)) }
        XCTAssertEqual(CycleLogic.predictedLength(starts, fallback: 28), 30)
        XCTAssertEqual(CycleLogic.weightedAverage([28, 30, 33]), 31)   // (28 + 60 + 99) / 6 = 31.2
        // Fewer than 3 cycles: still blended with the length she entered.
        XCTAssertEqual(CycleLogic.predictedLength([d("2026-01-01"), d("2026-01-31")], fallback: 28), 29)
        // An outlier is left out: 28, 29, 28, 70 → 70 dropped, 28/29/28 weighted 1,2,3 → 28.3 → 28.
        var o = [d("2025-01-01")]
        for len in [28, 29, 28, 70] { o.append(CycleLogic.plus(o.last!, len)) }
        XCTAssertEqual(CycleLogic.predictedLength(o, fallback: 28), 28)
    }
}
