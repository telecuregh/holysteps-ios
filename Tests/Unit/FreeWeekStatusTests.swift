import XCTest
@testable import HolySteps

/// The free week, told to the person who has it: "Free week · ends Dec 17" while it runs, and one reminder three days
/// before it ends at 10 AM (outside quiet hours), in English and Spanish. Never "trial".
final class FreeWeekStatusTests: XCTestCase {
    private var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    // MARK: Badge

    func testBadgeNamesTheFreeWeekAndItsEndDate() {
        let end: Date = date(2026, 12, 17, 15, 20)
        XCTAssertEqual(FreeWeekStatus.badge(end: end, spanish: false, calendar: cal), "Free week · ends Dec 17")
        XCTAssertEqual(FreeWeekStatus.badge(end: end, spanish: true, calendar: cal), "Semana gratis · termina el 17 de diciembre")
        XCTAssertEqual(FreeWeekStatus.badge(end: date(2027, 1, 3, 9), spanish: false, calendar: cal), "Free week · ends Jan 3")
        XCTAssertEqual(FreeWeekStatus.badge(end: date(2027, 9, 30, 9), spanish: false, calendar: cal), "Free week · ends Sep 30")
        XCTAssertEqual(FreeWeekStatus.badge(end: date(2027, 9, 30, 9), spanish: true, calendar: cal), "Semana gratis · termina el 30 de septiembre")
    }

    func testTheDateIsTheDayOnThePhonesClock() {
        // 11:30 PM in New York on Dec 17 is already Dec 18 in UTC: the badge follows the phone's own day.
        let end: Date = date(2026, 12, 17, 23, 30)
        XCTAssertEqual(FreeWeekStatus.badge(end: end, spanish: false, calendar: cal), "Free week · ends Dec 17")
    }

    func testNeverCalledATrial() {
        let end: Date = date(2026, 12, 17, 15)
        var lines: [String] = [FreeWeekStatus.badge(end: end, spanish: false, calendar: cal), FreeWeekStatus.badge(end: end, spanish: true, calendar: cal),
                               FreeWeekStatus.note(spanish: false), FreeWeekStatus.note(spanish: true)]
        for spanish in [false, true] {
            let r = FreeWeekStatus.reminder(end: end, spanish: spanish, calendar: cal)
            lines += [r.title, r.body]
        }
        for l in lines {
            XCTAssertNil(l.range(of: "trial", options: .caseInsensitive), l)
            XCTAssertNil(l.range(of: "prueba", options: .caseInsensitive), l)
            XCTAssertNil(l.range(of: "welcome week", options: .caseInsensitive), l)
        }
        XCTAssertTrue(lines[0].hasPrefix("Free week"))
        XCTAssertTrue(lines[1].hasPrefix("Semana gratis"))
    }

    // MARK: Reminder

    func testReminderIsAtTenAMThreeDaysBeforeTheEndDay() throws {
        let end: Date = date(2026, 12, 17, 15, 20)
        let at: Date = try XCTUnwrap(FreeWeekStatus.reminderDate(end: end, now: date(2026, 12, 10, 15, 20), calendar: cal))
        XCTAssertEqual(at, date(2026, 12, 14, 10, 0))
        XCTAssertFalse(TeenQuiet.isQuiet(at, calendar: cal), "never in quiet hours")
    }

    func testReminderForAFreeWeekStartedLateAtNight() throws {
        // Started 11:50 PM Dec 3: ends 11:50 PM Dec 10, so the reminder is 10 AM Dec 7, not at night.
        let end: Date = date(2026, 12, 10, 23, 50)
        let at: Date = try XCTUnwrap(FreeWeekStatus.reminderDate(end: end, now: date(2026, 12, 3, 23, 50), calendar: cal))
        XCTAssertEqual(at, date(2026, 12, 7, 10, 0))
        let hour: Int = cal.component(.hour, from: at)
        XCTAssertFalse(hour >= TeenQuiet.startHour || hour < TeenQuiet.endHour)
    }

    func testReminderKeepsTenAMAcrossDaylightSaving() throws {
        // US clocks spring forward on Mar 14, 2027: the reminder is still 10 AM on the wall clock.
        let end: Date = date(2027, 3, 16, 12, 0)
        let at: Date = try XCTUnwrap(FreeWeekStatus.reminderDate(end: end, now: date(2027, 3, 9, 12, 0), calendar: cal))
        let c = cal.dateComponents([.month, .day, .hour, .minute], from: at)
        XCTAssertEqual([c.month, c.day, c.hour, c.minute], [3, 13, 10, 0])
    }

    func testNoReminderOnceItsMomentHasPassed() {
        let end: Date = date(2026, 12, 17, 15, 20)
        XCTAssertNil(FreeWeekStatus.reminderDate(end: end, now: date(2026, 12, 14, 10, 0), calendar: cal))
        XCTAssertNil(FreeWeekStatus.reminderDate(end: end, now: date(2026, 12, 15, 9, 0), calendar: cal))
        XCTAssertNotNil(FreeWeekStatus.reminderDate(end: end, now: date(2026, 12, 14, 9, 59), calendar: cal))
    }

    func testReminderWords() {
        let end: Date = date(2026, 12, 17, 15, 20)
        let en = FreeWeekStatus.reminder(end: end, spanish: false, calendar: cal)
        XCTAssertEqual(en.title, "Your free week ends in 3 days")
        XCTAssertEqual(en.body, "It ends on December 17. Everything you save stays yours either way.")
        let es = FreeWeekStatus.reminder(end: end, spanish: true, calendar: cal)
        XCTAssertEqual(es.title, "Tu semana gratis termina en 3 días")
        XCTAssertEqual(es.body, "Termina el 17 de diciembre. Todo lo que guardes sigue siendo tuyo, pase lo que pase.")
    }

    func testReminderRanksWithPlanNoticesAndTeensDontGetIt() {
        XCTAssertTrue(FreeWeekStatus.reminderId.hasPrefix("plan"))
        XCTAssertEqual(NotificationBudget.rank(FreeWeekStatus.reminderId), NotificationBudget.rank("planEnding"))
        XCTAssertFalse(TeenQuiet.keeps(id: FreeWeekStatus.reminderId, fireDate: date(2026, 12, 14, 10), calendar: cal))
    }

    // MARK: When it shows

    func testShowsOnlyWhileTheFreeWeekIsAllTheyHave() {
        let start: Int64 = 1_765_382_400_000                  // the free week's first moment
        let end: Int64 = start + FreeWeekStatus.lengthMs
        let now: Int64 = start + 2 * 86_400_000
        var doc = AccountDoc()
        doc.trialUsedAt = start
        doc.faithEndsAt = end; doc.fitnessEndsAt = end; doc.cycleEndsAt = end; doc.wellnessEndsAt = end
        XCTAssertTrue(FreeWeekStatus.onlyFreeWeek(doc: doc, now: now, ownsStoreItems: false))
        // Bought on the App Store during the week: their plan shows, not the free week.
        XCTAssertFalse(FreeWeekStatus.onlyFreeWeek(doc: doc, now: now, ownsStoreItems: true))
        // A plan that runs past the free week (bought on another phone or the website).
        var paid = doc
        paid.faithEndsAt = end + 30 * 86_400_000
        XCTAssertFalse(FreeWeekStatus.onlyFreeWeek(doc: paid, now: now, ownsStoreItems: false))
        // Over: nothing about it shows.
        XCTAssertFalse(FreeWeekStatus.onlyFreeWeek(doc: doc, now: end + 1, ownsStoreItems: false))
        // Never started.
        XCTAssertFalse(FreeWeekStatus.onlyFreeWeek(doc: AccountDoc(), now: now, ownsStoreItems: false))
        // The server writes each plan's end a moment after trialUsedAt: still the free week.
        var late = doc
        late.cycleEndsAt = end + 60_000
        XCTAssertTrue(FreeWeekStatus.onlyFreeWeek(doc: late, now: now, ownsStoreItems: false))
    }

    func testTheFreeWeekLastsSevenDays() {
        let used: Int64 = 1_765_382_400_000
        XCTAssertEqual(AccountStore.trialEnd(trialUsedAt: used).timeIntervalSince1970,
                       Double(used + FreeWeekStatus.lengthMs) / 1000, accuracy: 0.001)
    }
}
