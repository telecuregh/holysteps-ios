import XCTest
@testable import HolySteps

/// The reminder fixes: the 64-notification budget, birth control events, period products, wake follow-ups, routine
/// reminders, learned nudge times, cycle notices and daylight-saving-safe times.
final class RemindersTests: XCTestCase {
    private func at(_ s: String) -> Date {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: s)!
    }
    private func day(_ s: String) -> Date { Calendar.current.startOfDay(for: at(s + " 00:00")) }

    func testBudgetKeepsTheMostImportantAndSoonest() {
        var pending: [(id: String, next: Date?)] = []
        for i in 0..<30 { pending.append(("listen.morning.\(i)", at("2026-12-06 08:00").addingTimeInterval(Double(i) * 86_400))) }
        for d in 1...7 { pending.append(("wake\(d)", at("2026-12-20 06:30"))) }
        for i in 0..<30 { pending.append(("weeklyRecap\(i)", at("2026-12-06 18:00"))) }
        let drop = NotificationBudget.overflow(pending, cap: 60)
        XCTAssertEqual(drop.count, 7)
        XCTAssertFalse(drop.contains { $0.hasPrefix("wake") })               // wake alarms are never the ones dropped
        XCTAssertTrue(drop.allSatisfy { $0.hasPrefix("weeklyRecap") })        // the least important go first
        XCTAssertTrue(NotificationBudget.overflow(Array(pending.prefix(40))).isEmpty)
        XCTAssertLessThan(NotificationBudget.rank("med-x-540"), NotificationBudget.rank("listen.morning.2026-12-06"))
    }

    func testBirthControlEventsAreOneShotsPerMethod() {
        let now = at("2026-12-05 10:00")
        let pill = BirthControl.events(method: .combined, start: day("2026-11-20"), minute: 21 * 60, years: 8, takenToday: false, now: now)
        XCTAssertEqual(pill.count, 14)   // 7 days, each with a 2-hour follow-up
        XCTAssertTrue(pill.contains { $0.id == "bc.2026-12-05" && $0.minute == 21 * 60 })
        XCTAssertTrue(pill.contains { $0.id == "bc.f.2026-12-05" && $0.minute == 23 * 60 })
        let taken = BirthControl.events(method: .minipill, start: nil, minute: 21 * 60, years: 8, takenToday: true, now: now)
        XCTAssertFalse(taken.contains { $0.id.hasSuffix("2026-12-05") })   // marked taken: none left today
        let patch = BirthControl.events(method: .patch, start: day("2026-12-01"), minute: 9 * 60, years: 8, takenToday: false, now: now)
        XCTAssertEqual(Set(patch.map(\.id)), ["bc.2026-12-08", "bc.2026-12-15", "bc.2026-12-22", "bc.2026-12-29", "bc.2027-01-05"])
        let shot = BirthControl.events(method: .shot, start: day("2026-10-01"), minute: 9 * 60, years: 8, takenToday: false, now: now)
        XCTAssertEqual(shot.map(\.id), ["bc.2026-12-24", "bc.2026-12-31", "bc.2027-01-14"])
        let iud = BirthControl.events(method: .iud, start: day("2019-01-15"), minute: 9 * 60, years: 8, takenToday: false, now: now)
        XCTAssertEqual(iud.count, 2)
        XCTAssertTrue(BirthControl.events(method: .none, start: nil, minute: 0, years: 8, takenToday: false, now: now).isEmpty)
    }

    func testPeriodProductRemindersCountFromTheLastChange() {
        let now = at("2026-12-05 10:00")
        let last = ["tampon": at("2026-12-05 09:00"), "cup": at("2026-12-05 01:00")]
        let dues = PeriodProducts.dues(using: ["tampon", "pad"], last: { last[$0] }, hours: { $0 == "tampon" ? 4 : 6 }, now: now)
        XCTAssertEqual(dues.map(\.id), ["pp-tampon", "pp-tampon-max"])   // no change logged for the pad yet
        XCTAssertEqual(dues[0].at, at("2026-12-05 13:00"))
        XCTAssertEqual(dues[1].at, at("2026-12-05 17:00"))                 // 8 hours: the FDA maximum
        XCTAssertEqual(dues[0].text, "Time to change your tampon.")
        let cup = PeriodProducts.dues(using: ["cup"], last: { last[$0] }, hours: { _ in 12 }, now: now)
        XCTAssertEqual(cup.map(\.text), ["Time to empty your cup."])
        XCTAssertTrue(PeriodProducts.dues(using: [], last: { last[$0] }, hours: { _ in 4 }, now: now).isEmpty)
    }

    func testWakeFollowUpsForTheNextTwoAlarmMornings() {
        let now = at("2026-12-05 10:00")   // a Saturday, after today's time
        let f = WakeAlarm.followUps(days: [2, 3, 4, 5, 6], minutes: 6 * 60 + 30, now: now)
        XCTAssertEqual(f.map(\.id), ["wakeF.2026-12-07.1", "wakeF.2026-12-07.2", "wakeF.2026-12-08.1", "wakeF.2026-12-08.2"])
        XCTAssertEqual(f.map(\.minute), [391, 392, 391, 392])
        XCTAssertTrue(WakeAlarm.followUps(days: [], minutes: 390, now: now).isEmpty)
    }

    func testRoutineRemindersLeadCapAndSkip() {
        let now = at("2026-12-05 06:00")   // Saturday
        var r: [String: Learning.RhythmRemind] = [:]
        for (i, m) in [480, 540, 600, 660].enumerated() {
            r["k\(i)"] = Learning.RhythmRemind(key: "open:K\(i)", minute: m, pattern: .everyDay, title: "K\(i)")
        }
        r["wd"] = Learning.RhythmRemind(key: "open:Weekday", minute: 420, pattern: .weekdays, title: "W")
        let p = Learning.plannedRhythms(r, doneToday: { $0 == "open:K0" }, now: now)
        let today = p.filter { AppStore.dayKey($0.day) == "2026-12-05" }
        XCTAssertEqual(today.map(\.minute), [530, 590, 650])           // 10 minutes early, K0 already done, weekdays-only skipped
        let tomorrow = p.filter { AppStore.dayKey($0.day) == "2026-12-06" }
        XCTAssertEqual(tomorrow.count, 3)                              // at most 3 a day
        XCTAssertEqual(tomorrow.first?.minute, 470)
    }

    func testLearnedNudgeTimes() {
        XCTAssertEqual(DayNudges.learnedMinute([1080, 1090, 1100], fallback: 930, shift: 0, range: 600...1200), 930)   // fewer than 4 days
        XCTAssertEqual(DayNudges.learnedMinute([1080, 1090, 1100, 1090], fallback: 930, shift: 0, range: 600...1200), 1090)
        XCTAssertEqual(DayNudges.learnedMinute([420, 430, 425, 425], fallback: 1260, shift: 60, range: 1080...1290), 1080)
        XCTAssertEqual(DayNudges.learnedMinute([0, 720, 360, 1080], fallback: 930, shift: 0, range: 600...1200), 930)  // no steady time
    }

    func testCycleNotices() {
        let today = day("2026-12-05")
        var s = CycleState(cycleLength: 28, periodLength: 5)
        XCTAssertNil(CycleNotice.text(state: s, on: today, migraine: "x"))   // nothing logged: nothing at all
        s.setLegacyStart(day("2026-11-08"), today: today)                     // next due Dec 6
        XCTAssertEqual(CycleNotice.text(state: s, on: today, migraine: nil), "Your period may start tomorrow.")
        XCTAssertEqual(CycleNotice.text(state: s, on: day("2026-12-09"), migraine: nil), "Your period is 3 days late. Log it when it starts.")
        XCTAssertEqual(CycleNotice.text(state: s, on: day("2026-11-20"), migraine: "heads-up"), "heads-up")
        XCTAssertNil(CycleNotice.text(state: s, on: day("2027-03-01"), migraine: nil))   // a long gap: no notices
    }

    func testTimesAreWallClockAcrossDaylightSaving() {
        // The day clocks spring forward in the US: 9 AM is still 9 AM.
        let c = Notify.components(day("2027-03-14"), minute: 9 * 60)
        XCTAssertEqual(c.year, 2027); XCTAssertEqual(c.month, 3); XCTAssertEqual(c.day, 14)
        XCTAssertEqual(c.hour, 9); XCTAssertEqual(c.minute, 0)
        let d = Notify.date(day("2027-03-14"), minute: 9 * 60)!
        XCTAssertEqual(Calendar.current.component(.hour, from: d), 9)
    }
}
