import XCTest
@testable import HolySteps

final class HomeProgressTests: XCTestCase {
    private let all: Set<HomeMetric> = [.fitness, .faith, .wellness, .cycle]

    func testRetainedRecordsAreNotReadWhenAccessIsOff() {
        let check = CheckIn(date: "2027-01-02", mood: 1, energy: 1, clarity: 2, peace: 1, sleep: "poor")
        let flare = BodyEnergy.Day(date: check.date, flare: true)
        let hidden = LivingHome.checkIns(allowed: false) {
            XCTFail("No read after withdrawal")
            return [check]
        }
        let body = LivingHome.bodyDay(allowed: false) {
            XCTFail("No body log read after withdrawal")
            return flare
        }
        XCTAssertTrue(hidden.isEmpty)
        XCTAssertFalse(BodyEnergy.adjust(body).rest)
        XCTAssertEqual(BodyEnergy.adjust(body).multiplier, 1)
        XCTAssertEqual(LivingHome.checkIns(allowed: true) { [check] }, [check])
        XCTAssertTrue(BodyEnergy.adjust(LivingHome.bodyDay(allowed: true) { flare }).rest)
    }

    func testFocusedHomeKeepsOnlyReachableAreas() {
        XCTAssertEqual(HomeProgressVisibility.applicable(focus: 0, cycleAvailable: true), all)
        XCTAssertEqual(HomeProgressVisibility.applicable(focus: 1, cycleAvailable: true), [.faith, .wellness])
        XCTAssertEqual(HomeProgressVisibility.applicable(focus: 2, cycleAvailable: true), [.fitness, .wellness])
        XCTAssertEqual(HomeProgressVisibility.applicable(focus: 3, cycleAvailable: true), [.cycle, .wellness])
        XCTAssertEqual(HomeProgressVisibility.applicable(focus: 3, cycleAvailable: false), [.wellness])
    }

    func testHeaderMatchesTheActionAndAdjustedGoal() {
        var t = LivingHome.Today()
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 6, metrics: all), .walk(remaining: nil))
        t.stepsToday = 6240
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: all), .walk(remaining: 1760))
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 6500, hour: 9, metrics: all), .walk(remaining: 260))
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 6000, hour: 10, metrics: all), .faith)
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: [.wellness]), .checkIn)
        t.faith = false
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: [.faith]), .mind)
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 20, metrics: all), .windDown)
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 2, metrics: all), .windDown)
    }

    func testNoActivityPromptForRestOrLowReadiness() {
        var t = LivingHome.Today()
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 0, hour: 9, metrics: all), .checkIn)
        let flags: [WritableKeyPath<LivingHome.Today, Bool>] = [\.bodyRest, \.flareOrPain, \.sabbath, \.hrvLow]
        for flag in flags {
            t[keyPath: flag] = true
            XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: all), .checkIn)
            t[keyPath: flag] = false
        }
        t.energy = 2
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: all), .checkIn)
        t.energy = 5
        t.sleepMin = 330
        XCTAssertEqual(HomeHeroAction.choose(today: t, target: 8000, hour: 9, metrics: all), .checkIn)
    }

    func testCyclePrivacyTakesPriorityOverDay() {
        XCTAssertEqual(HomeCycleStatus.resolve(visible: false, locked: false, paused: false, day: 12), .hidden)
        XCTAssertEqual(HomeCycleStatus.resolve(visible: true, locked: true, paused: false, day: 12), .locked)
        XCTAssertEqual(HomeCycleStatus.resolve(visible: true, locked: true, paused: true, day: 12), .hidden)
        XCTAssertEqual(HomeCycleStatus.resolve(visible: true, locked: false, paused: true, day: 12), .hidden)
        XCTAssertEqual(HomeCycleStatus.resolve(visible: true, locked: false, paused: false, day: nil), .setup)
        XCTAssertEqual(HomeCycleStatus.resolve(visible: true, locked: false, paused: false, day: 12), .day(12))
        XCTAssertFalse(HomeCycleStatus.locked.showsData)
        XCTAssertFalse(HomeCycleStatus.setup.showsData)
    }

    func testWeekAcrossYearBoundaryIgnoresMissingAndInvalidRecords() throws {
        let now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 9)))
        let week = HomeProgress.days(now: now, steps: ["2027-01-01": 0, "2027-01-02": 8300],
                                     prayed: ["2026-12-26", "2026-12-27", "2027-01-02"],
                                     energy: ["2026-12-30": 9, "2027-01-02": 4], cycleLogged: ["2026-12-28"])
        let progress = HomeProgress(faith: true, metrics: all, cycle: .day(4), week: week, target: 8000, resting: false)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(progress.prayedDays, 2)
        XCTAssertEqual(progress.today?.energy, 4)
        XCTAssertEqual(progress.today?.steps, 8300)
        XCTAssertEqual(progress.stepRatio, 1)
        XCTAssertTrue(week[1].cycleLogged)
        XCTAssertFalse(week[3].hasEntry)
        XCTAssertFalse(week[5].hasEntry)
    }

    func testFirstVisitDoesNotManufactureProgress() {
        let week = HomeProgress.days(now: Date(), steps: [:], prayed: [], energy: [:], cycleLogged: [])
        let progress = HomeProgress(faith: false, metrics: all, cycle: .hidden, week: week, target: 8000, resting: false)
        XCTAssertFalse(progress.recorded)
        XCTAssertNil(progress.stepRatio)
        XCTAssertEqual(progress.ordered, [.fitness, .faith, .wellness])
    }
}
