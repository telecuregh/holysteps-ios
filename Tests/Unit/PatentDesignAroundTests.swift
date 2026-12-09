import XCTest
@testable import HolySteps

/// Patent design-arounds on iOS (audit report 11): coach-paced reps in Form Coach (P1, Kaia/Sword US 11,282,298 and
/// 11,328,534), no walking-streak milestone rewards and nothing earned taken back (P2, Nike US 9,375,608 family), and a
/// cough rule with no low-frequency energy share and variable-length events (P3, Hyfe US 12,004,851). Pure logic, so
/// these also run on Linux (no Apple frameworks).
final class PatentDesignAroundTests: XCTestCase {
    private let squat = CoachPacedSet.Target(threshold: 100)

    /// Runs the coach from `start` to `until` in 100 ms ticks, feeding `reading(t)` before each tick.
    private func run(_ set: CoachPacedSet, until: Int64, start: Int64 = 0,
                     _ reading: (Int64) -> (Bool, Double?)) -> [(Int64, CoachPacedSet.Call)] {
        var out: [(Int64, CoachPacedSet.Call)] = []
        var t = start
        while t <= until {
            let (seen, value) = reading(t)
            set.onReading(seen: seen, value: value, t)
            for c in set.tick(t) { out.append((t, c)) }
            t += 100
        }
        return out
    }

    // MARK: P1 Form Coach

    func testAutomaticCameraCountingIsOff() {
        XCTAssertFalse(FormCoachMode.autoCountEnabled, "pending attorney review")
    }

    func testTheCoachCallsEveryRepOnItsOwnTempo() {
        let set = CoachPacedSet(target: squat, tempo: .steady, targetReps: 3)
        set.start(0)
        let calls = run(set, until: 20_000) { _ in (true, 80) }
        XCTAssertEqual(calls.prefix(3).map(\.1), [.getReady(3), .getReady(2), .getReady(1)])
        for rep in 1...3 {
            let down = Int64(3_000 + (rep - 1) * 4_500)
            XCTAssertTrue(calls.contains { $0.0 == down && $0.1 == .down(rep) }, "down \(rep)")
            XCTAssertTrue(calls.contains { $0.0 == down + 2_000 && $0.1 == .hold(rep) }, "hold \(rep)")
            XCTAssertTrue(calls.contains { $0.0 == down + 3_000 && $0.1 == .rep(rep, .pass) }, "rep \(rep)")
        }
        XCTAssertEqual(calls.last?.1, .setDone)
        XCTAssertEqual(set.calledReps, 3); XCTAssertEqual(set.passes, 3); XCTAssertEqual(set.phase, .done)
        XCTAssertTrue(set.tick(60_000).isEmpty)
    }

    func testMovementNeverStartsEndsOrCountsARep() {
        func calls(_ reading: @escaping (Int64) -> (Bool, Double?)) -> ([(Int64, CoachPacedSet.Call)], CoachPacedSet) {
            let s = CoachPacedSet(target: squat, targetReps: nil)
            s.start(0)
            return (run(s, until: 15_000, reading), s)
        }
        // Bobbing up and down three times a second vs standing still at the bottom: the same calls at the same times.
        let (bob, bobSet) = calls { t in (true, (t / 150) % 2 == 0 ? 170 : 80) }
        let (still, stillSet) = calls { _ in (true, 80) }
        XCTAssertEqual(bob.map { "\($0.0)" + String(describing: $0.1).prefix(4) }, still.map { "\($0.0)" + String(describing: $0.1).prefix(4) })
        XCTAssertEqual(bobSet.calledReps, stillSet.calledReps)
        XCTAssertEqual(stillSet.calledReps, 3)   // reps called at 6, 10.5 and 15 s, whatever the body did
    }

    func testTheCameraOnlyAnswersAtTheHold() {
        let set = CoachPacedSet(target: squat, targetReps: 3)
        set.start(0)
        _ = run(set, until: 20_000) { t in
            let inRep = ((t - 3_000) % 4_500 + 4_500) % 4_500, rep = (t - 3_000) / 4_500 + 1
            let holding = t >= 3_000 && inRep >= 2_000 && inRep < 3_000
            if !holding { return (true, 80) }
            return rep == 1 ? (true, 140) : rep == 2 ? (true, 80) : (false, nil)
        }
        XCTAssertEqual(set.results, [.tryAgain, .pass, .notSeen])
    }

    func testTwoHoldsWithNobodyPauseTheCoachUntilResume() {
        let set = CoachPacedSet(target: squat, targetReps: nil)
        set.start(0)
        let calls = run(set, until: 30_000) { _ in (false, nil) }
        XCTAssertEqual(set.results, [.notSeen, .notSeen])
        XCTAssertEqual(calls.last?.1, .paused(lost: true))
        XCTAssertTrue(set.tick(90_000).isEmpty)
        set.resume(90_000)
        let after = run(set, until: 100_000, start: 90_000) { _ in (true, 80) }
        XCTAssertEqual(after.first?.1, .getReady(3))
        XCTAssertTrue(after.contains { $0.1 == .rep(3, .pass) })
    }

    func testArmsAreCheckedRaised() {
        let arms = CoachPacedSet(target: .init(threshold: 0.65, atOrAbove: true))
        XCTAssertEqual(arms.judge([(true, 0.8)]), .pass)
        XCTAssertEqual(arms.judge([(true, 0.4)]), .tryAgain)
        XCTAssertEqual(arms.judge([(false, nil)]), .notSeen)
    }

    func testTheVoiceUsesTheLinesGraceRecorded() {
        let v = PacedVoice(move: "Go down", correction: "Go a little deeper.")
        XCTAssertEqual(v.line(.down(1), 0), "Go down.")
        XCTAssertEqual(v.line(.hold(1), 0), "Hold.")
        XCTAssertEqual(v.line(.rep(1, .pass), 0), "one.")
        XCTAssertEqual(v.line(.rep(2, .tryAgain), 1_000), "two. Go a little deeper.")
        XCTAssertEqual(v.line(.rep(3, .tryAgain), 2_000), "three.")
        XCTAssertEqual(v.line(.rep(5, .pass), 31_000), "five. Nice work.")
        XCTAssertEqual(v.line(.rep(10, .tryAgain), 40_000), "ten. Keep going.")
        XCTAssertEqual(v.line(.rep(24, .notSeen), 50_000), "twenty four.")
        XCTAssertNil(v.line(.getReady(3), 0))
        XCTAssertEqual(v.onSeen(true), "I can see you. Start when you're ready.")
        XCTAssertNil(v.onSeen(true))
    }

    // MARK: P2 Walking-streak rewards

    func testWhatWasEarnedBeforeTheChangeIsKept() {
        let snap = LegacyStreakBadges.take(walkRun: 31, finishedStepIds: ["a"])
        XCTAssertTrue(snap.walk7 && snap.walk30)
        XCTAssertFalse(LegacyStreakBadges.take(walkRun: 6, finishedStepIds: []).walk7)
        let before: [(id: String, kind: String)] = [("a", "steps"), ("b", "prayer")]
        XCTAssertEqual(LegacyStreakBadges.won(before, snap), 2)
        // A step challenge finished after the change earns no badge; other kinds still do.
        XCTAssertEqual(LegacyStreakBadges.won(before + [("d", "steps"), ("e", "walks")], snap), 3)
        let d = UserDefaults(suiteName: "patent-test-\(UUID().uuidString)")!
        XCTAssertEqual(LegacyStreakBadges.load(d), LegacyStreakBadges.Snapshot())
        LegacyStreakBadges.saveOnce(d) { snap }
        LegacyStreakBadges.saveOnce(d) { LegacyStreakBadges.Snapshot() }   // later calls change nothing
        XCTAssertEqual(LegacyStreakBadges.load(d), snap)
    }

    // MARK: P3 Cough counting

    private let quiet = SleepSounds.Frame(db: -60, zcr: 0.05, lowRatio: 0.5)

    private func night(low: Double) -> SleepSounds.Detector {
        let d = SleepSounds.Detector(startMs: 5_000_000)
        var t: Int64 = 5_000_000
        func play(_ f: SleepSounds.Frame, _ n: Int) { for _ in 0..<n { d.feed(t, f); t += 100 } }
        play(quiet, 100)
        for frames in [2, 4, 7] { play(SleepSounds.Frame(db: -30, zcr: 0.25, lowRatio: low), frames); play(quiet, 50) }
        play(quiet, 600)
        return d
    }

    func testCoughRuleIgnoresTheLowFrequencyShareAndEventsKeepTheirOwnLength() {
        let boomy = night(low: 0.95).events, hissy = night(low: 0.05).events, usual = night(low: 0.3).events
        XCTAssertEqual(boomy.filter { $0.kind == .COUGH }.count, 3)
        XCTAssertEqual(hissy.filter { $0.kind == .COUGH }.count, 3)
        XCTAssertEqual(boomy, usual)
        XCTAssertEqual(usual.filter { $0.kind == .COUGH }.map(\.durationMs), [200, 400, 700])
        XCTAssertTrue(SleepSounds.isCough(durationMs: 300, attackMs: 0, peakOverFloorDb: 20, zcr: 0.25))
        XCTAssertFalse(SleepSounds.isCough(durationMs: 1_100, attackMs: 0, peakOverFloorDb: 20, zcr: 0.25))
        XCTAssertFalse(SleepSounds.isCough(durationMs: 300, attackMs: 0, peakOverFloorDb: 20, zcr: 0.09))
    }

    func testShortSuddenSnoresAreNeverCoughs() {
        let d = SleepSounds.Detector(startMs: 0)
        var t: Int64 = 0
        func play(_ f: SleepSounds.Frame, _ n: Int) { for _ in 0..<n { d.feed(t, f); t += 100 } }
        play(quiet, 100)
        for _ in 0..<10 { play(SleepSounds.Frame(db: -30, zcr: 0.09, lowRatio: 0.9), 4); play(quiet, 36) }
        XCTAssertEqual(d.events.filter { $0.kind == .COUGH }.count, 0)
        XCTAssertGreaterThanOrEqual(d.events.filter { $0.kind == .SNORE }.count, 8)
    }
}
