import XCTest
@testable import HolySteps

/// The live walk's auto-pause (WalkTick): standing still with GPS drifting never counts as walking, the clock and the
/// calories stop a few seconds after the last footstep, and they go on again by themselves with the next steps.
final class WalkTickTests: XCTestCase {
    func testLiveGait() {
        XCTAssertEqual(WalkTick.gait(.init(sinceStep: 1, gpsKmh: 5, cadence: 105)), "Walking")
        XCTAssertEqual(WalkTick.gait(.init(sinceStep: 1, gpsKmh: 7.5, cadence: 144)), "Jogging")
        XCTAssertEqual(WalkTick.gait(.init(sinceStep: 1, outdoor: false, cadence: 155)), "Jogging")
        XCTAssertEqual(WalkTick.gait(.init(sinceStep: 1, gpsKmh: 10, cadence: 150)), "Running")
        XCTAssertEqual(WalkTick.gait(.init(sinceStep: 1, cadence: 160)), "Running")
        XCTAssertNil(WalkTick.gait(.init(sinceStep: 30, cadence: 160)))
        XCTAssertNil(WalkTick.gait(.init(sinceStep: 0, inVehicle: true, gpsKmh: 45)))
        XCTAssertNil(WalkTick.gait(.init(sinceStep: nil, outdoor: false, stepsAvailable: false)))
    }

    private let kg = 70.0

    /// A little GPS drift while standing: 0 to 3 km/h, the same every run.
    private func jitter(_ t: Int) -> Double { Double((t * 37) % 31) / 10 }

    func testStandingWithGPSJitterAndNoStepsStopsTheClockAndCalories() {
        var st = WalkTick.State()
        var kcalAt8 = 0.0
        for t in 0..<60 {
            // The walk started at t = 0 (counts as a step); no footsteps after that.
            let s = WalkTick.Sensors(sinceStep: Double(t), outdoor: true, gpsKmh: jitter(t), cadence: nil)
            let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
            if t >= 8 {
                XCTAssertEqual(out.motion, .still, "second \(t)")
                XCTAssertNil(out.band)
            }
            if t == 7 { kcalAt8 = st.kcal }
        }
        XCTAssertLessThanOrEqual(st.activeSec, 8)
        XCTAssertEqual(st.activeSec + st.stillSec, 60)
        XCTAssertEqual(st.kcal, kcalAt8, "no calories after the walk paused itself")
        XCTAssertEqual(Int(st.kcal), 0)
        XCTAssertEqual(st.bandSec.reduce(0, +), st.activeSec)
    }

    func testGPSSpeedAloneNeverCountsAsWalking() {
        var st = WalkTick.State()
        for t in 0..<30 {
            // Brisk-looking GPS speed, but not one footstep yet.
            let s = WalkTick.Sensors(sinceStep: nil, outdoor: true, gpsKmh: 4 + Double(t % 3), cadence: nil)
            XCTAssertEqual(WalkTick.advance(&st, s, manualPause: false, kg: kg).motion, .still)
        }
        XCTAssertEqual(st.activeSec, 0)
        XCTAssertEqual(st.stillSec, 30)
        XCTAssertEqual(st.kcal, 0)
        XCTAssertEqual(st.bandSec, [0, 0, 0, 0, 0])
    }

    func testWalkingCounts() {
        var st = WalkTick.State()
        for t in 0..<60 {
            // Steps every couple of seconds at 5 km/h.
            let s = WalkTick.Sensors(sinceStep: Double(t % 3), outdoor: true, gpsKmh: 5, cadence: 110)
            let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
            XCTAssertEqual(out.motion, .moving)
            XCTAssertEqual(out.band, .moderate)
        }
        XCTAssertEqual(st.activeSec, 60)
        XCTAssertEqual(st.stillSec, 0)
        XCTAssertEqual(st.bandSec[PaceBand.moderate.rawValue], 60)
        // Active calories: (MET − 1) × kg × hours.
        let expected = (WalkEnergy.met(kmh: 5, treadmill: false) - 1) * kg / 60
        XCTAssertEqual(st.kcal, expected, accuracy: 0.0001)
    }

    func testIndoorWalkingCountsFromCadence() {
        var st = WalkTick.State()
        let s = WalkTick.Sensors(sinceStep: 1, outdoor: false, gpsKmh: nil, cadence: 125, strideM: 0.7)
        let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
        XCTAssertEqual(out.motion, .moving)
        XCTAssertEqual(out.band, .brisk)
        XCTAssertEqual(out.kmh ?? 0, 125 * 0.7 * 60 / 1000, accuracy: 0.0001)
        XCTAssertGreaterThan(st.kcal, 0)
    }

    func testResumesByItselfWhenStepsComeAgain() {
        var st = WalkTick.State()
        // Walk 20 s, stand 30 s (no steps), walk 20 s again.
        for t in 0..<70 {
            let since: Double = t < 20 ? 1 : t < 50 ? Double(t - 19) : 1
            let s = WalkTick.Sensors(sinceStep: since, outdoor: true, gpsKmh: t >= 20 && t < 50 ? jitter(t) : 5, cadence: 110)
            let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
            if t >= 50 { XCTAssertEqual(out.motion, .moving, "second \(t)") }
        }
        // 40 s walking plus at most the 8 s before the pause kicked in.
        XCTAssertGreaterThanOrEqual(st.activeSec, 40)
        XCTAssertLessThanOrEqual(st.activeSec, 48)
        XCTAssertEqual(st.activeSec + st.stillSec, 70)
    }

    func testManualPauseChangesNothing() {
        var st = WalkTick.State(activeSec: 100, stillSec: 5, bandSec: [0, 0, 100, 0, 0], kcal: 10)
        let before = st
        for _ in 0..<30 {
            let s = WalkTick.Sensors(sinceStep: 0.5, outdoor: true, gpsKmh: 5, cadence: 110)
            XCTAssertEqual(WalkTick.advance(&st, s, manualPause: true, kg: kg).motion, .paused)
        }
        XCTAssertEqual(st, before)
    }

    func testInAVehicleIsNotWalking() {
        var st = WalkTick.State()
        let s = WalkTick.Sensors(sinceStep: 1, inVehicle: true, outdoor: true, gpsKmh: 40, cadence: 30)
        XCTAssertEqual(WalkTick.advance(&st, s, manualPause: false, kg: kg).motion, .still)
        XCTAssertEqual(st.activeSec, 0)
        XCTAssertEqual(st.kcal, 0)
    }

    // MARK: No step counting (Motion & Fitness off): GPS outdoors, the clock indoors

    func testNoPedometerOutdoorsStandingWithGPSJitterIsNotWalking() {
        var st = WalkTick.State()
        for t in 0..<60 {
            // Drift standing still: 0 to 2.4 km/h, under the 2.5 km/h the fallback needs.
            let s = WalkTick.Sensors(sinceStep: nil, outdoor: true, gpsKmh: Double((t * 37) % 25) / 10, stepsAvailable: false)
            XCTAssertEqual(WalkTick.advance(&st, s, manualPause: false, kg: kg).motion, .still, "second \(t)")
        }
        XCTAssertEqual(st.activeSec, 0)
        XCTAssertEqual(st.stillSec, 60)
        XCTAssertEqual(st.kcal, 0)
    }

    func testNoPedometerOutdoorsWalkingByGPSCounts() {
        var st = WalkTick.State()
        for _ in 0..<60 {
            let s = WalkTick.Sensors(sinceStep: nil, outdoor: true, gpsKmh: 4.5, stepsAvailable: false)
            let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
            XCTAssertEqual(out.motion, .moving)
            XCTAssertEqual(out.band, .moderate)
        }
        XCTAssertEqual(st.activeSec, 60)
        XCTAssertEqual(st.kcal, (WalkEnergy.met(kmh: 4.5, treadmill: false) - 1) * kg / 60, accuracy: 0.0001)
        // Exactly the threshold counts; just under doesn't; no fix at all doesn't.
        XCTAssertTrue(WalkTick.moving(WalkTick.Sensors(outdoor: true, gpsKmh: 2.5, stepsAvailable: false)))
        XCTAssertFalse(WalkTick.moving(WalkTick.Sensors(outdoor: true, gpsKmh: 2.4, stepsAvailable: false)))
        XCTAssertFalse(WalkTick.moving(WalkTick.Sensors(outdoor: true, gpsKmh: nil, stepsAvailable: false)))
    }

    func testNoPedometerIndoorsClockRunsAtStrollCalories() {
        var st = WalkTick.State()
        for _ in 0..<60 {
            let s = WalkTick.Sensors(sinceStep: nil, outdoor: false, gpsKmh: nil, cadence: nil, stepsAvailable: false)
            let out = WalkTick.advance(&st, s, manualPause: false, kg: kg)
            XCTAssertEqual(out.motion, .moving)
            XCTAssertEqual(out.band, .stroll)
        }
        XCTAssertEqual(st.activeSec, 60)
        XCTAssertEqual(st.bandSec[PaceBand.stroll.rawValue], 60)
        let strollActiveMet = WalkEnergy.met(kmh: PaceBand.stroll.minKmh + 0.4, treadmill: true) - 1
        XCTAssertEqual(st.kcal, strollActiveMet * kg / 60, accuracy: 0.0001)
    }

    func testNoPedometerManualPauseStillStopsEverything() {
        var st = WalkTick.State()
        let s = WalkTick.Sensors(sinceStep: nil, outdoor: false, stepsAvailable: false)
        XCTAssertEqual(WalkTick.advance(&st, s, manualPause: true, kg: kg).motion, .paused)
        XCTAssertEqual(st, WalkTick.State())
    }

    func testMotionHintHasSpanish() {
        I18n.shared.setChoice(.es)
        defer { I18n.shared.setChoice(.system) }
        XCTAssertEqual(tr("Turn on Motion & Fitness for HolySteps so it can tell when you stop."),
                       "Activa Movimiento y forma física para HolySteps para que sepa cuándo te detienes.")
    }

    func testActiveCaloriesLeaveOutRest() {
        XCTAssertEqual(WalkEnergy.activeKcal(met: 1, kg: 70, seconds: 3600), 0)
        XCTAssertEqual(WalkEnergy.activeKcal(met: 0.5, kg: 70, seconds: 3600), 0)
        XCTAssertEqual(WalkEnergy.activeKcal(met: 3.5, kg: 70, seconds: 3600), 175, accuracy: 0.0001)
    }

    func testAutoPausedWalksKeepStandingApartInAnalytics() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        func rec(_ auto: Bool?) -> WalkRecord {
            WalkRecord(id: "w", start: start, end: start.addingTimeInterval(900), outdoor: true, planId: "free",
                       activeSec: 600, stillSec: 300, distanceM: 800, steps: 1000, bandSec: [0, 0, 600, 0, 0],
                       avgKmh: 4.8, kcal: 40, route: [], autoPause: auto)
        }
        XCTAssertEqual(rec(true).movingSec, 600)
        XCTAssertEqual(rec(nil).movingSec, 300)
        XCTAssertLessThan(WalkAnalytics.metMinutesAboveRest(rec(true)), WalkAnalytics.metMinutesAboveRest(rec(nil)))
    }

    func testPausedChipHasSpanish() {
        I18n.shared.setChoice(.es)
        defer { I18n.shared.setChoice(.system) }
        XCTAssertEqual(tr("Paused · not moving"), "En pausa · sin moverte")
    }
}
