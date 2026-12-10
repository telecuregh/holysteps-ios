import XCTest
@testable import HolySteps

/// The owner's bug (Dec 9 2026): rain from the Sanctuary kept playing after a Prayer Walk with nothing on screen to
/// stop it. Ambient sound now always shows (Lock Screen card with Stop, the "Now playing: Rain · Stop" chip), stops
/// when a walk or session ends or is left, and handles interruptions (AmbientAudio.swift).
@MainActor
final class AmbientAudioTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    /// A player that only records what it was asked to do.
    final class FakePlayer: AmbientPlayer {
        let audio: AmbientAudio
        var name: String
        var playing = true
        var canResume = true
        var log: [String] = []
        init(_ audio: AmbientAudio, name: String) { self.audio = audio; self.name = name }
        var ambientName: String { name }
        func ambientPause() { playing = false; log.append("pause") }
        func ambientResume() -> Bool { log.append("resume"); playing = canResume; return canResume }
        func ambientStop() { playing = false; log.append("stop"); audio.stopped(self) }
    }

    private func make(_ name: String = "Rain") -> (AmbientAudio, FakePlayer) {
        let a = AmbientAudio(observeSession: false)
        let p = FakePlayer(a, name: name)
        a.started(p)
        return (a, p)
    }

    // MARK: The rules

    func testPolicyDoesNothingWithNoAmbience() {
        for e: AmbientEvent in [.interruptionBegan, .interruptionEnded(shouldResume: true), .oldDeviceUnavailable, .mediaServicesReset,
                                .engineConfigurationChanged, .remotePlay, .remotePause, .remoteToggle, .remoteStop, .sessionEnded] {
            XCTAssertEqual(AmbientPolicy.action(e, active: false, paused: false, pausedByInterruption: false), AmbientAction.none, "\(e)")
        }
    }

    func testPolicyInterruptions() {
        typealias P = AmbientPolicy
        XCTAssertEqual(P.action(.interruptionBegan, active: true, paused: false, pausedByInterruption: false), .pause)
        XCTAssertEqual(P.action(.interruptionBegan, active: true, paused: true, pausedByInterruption: false), AmbientAction.none)
        // Comes back only when iOS says it may; otherwise it stops (never left half-alive).
        XCTAssertEqual(P.action(.interruptionEnded(shouldResume: true), active: true, paused: true, pausedByInterruption: true), .resume)
        XCTAssertEqual(P.action(.interruptionEnded(shouldResume: false), active: true, paused: true, pausedByInterruption: true), .stop)
        // Paused by the person (Lock Screen): the end of someone else's interruption doesn't start it.
        XCTAssertEqual(P.action(.interruptionEnded(shouldResume: true), active: true, paused: true, pausedByInterruption: false), AmbientAction.none)
        XCTAssertEqual(P.action(.interruptionEnded(shouldResume: true), active: true, paused: false, pausedByInterruption: false), AmbientAction.none)
    }

    func testPolicyRoutesAndRemote() {
        typealias P = AmbientPolicy
        // Headphones out: never move the rain to the loudspeaker.
        XCTAssertEqual(P.action(.oldDeviceUnavailable, active: true, paused: false, pausedByInterruption: false), .stop)
        XCTAssertEqual(P.action(.mediaServicesReset, active: true, paused: true, pausedByInterruption: true), .stop)
        XCTAssertEqual(P.action(.engineConfigurationChanged, active: true, paused: false, pausedByInterruption: false), .restartEngine)
        XCTAssertEqual(P.action(.engineConfigurationChanged, active: true, paused: true, pausedByInterruption: false), AmbientAction.none)
        XCTAssertEqual(P.action(.remotePause, active: true, paused: false, pausedByInterruption: false), .pause)
        XCTAssertEqual(P.action(.remotePlay, active: true, paused: true, pausedByInterruption: false), .resume)
        XCTAssertEqual(P.action(.remotePlay, active: true, paused: false, pausedByInterruption: false), AmbientAction.none)
        XCTAssertEqual(P.action(.remoteToggle, active: true, paused: false, pausedByInterruption: false), .pause)
        XCTAssertEqual(P.action(.remoteToggle, active: true, paused: true, pausedByInterruption: false), .resume)
        XCTAssertEqual(P.action(.remoteStop, active: true, paused: true, pausedByInterruption: false), .stop)
        // A walk or session that ends, is cancelled or is left always stops it, playing or paused.
        XCTAssertEqual(P.action(.sessionEnded, active: true, paused: false, pausedByInterruption: false), .stop)
        XCTAssertEqual(P.action(.sessionEnded, active: true, paused: true, pausedByInterruption: true), .stop)
    }

    // MARK: The owner

    func testStartedShowsTheChipAndSessionEndStopsIt() {
        let (a, p) = make()
        XCTAssertEqual(a.now, AmbientAudio.Now(name: "Rain", paused: false))
        XCTAssertTrue(a.isOn)
        a.sessionEnded()
        XCTAssertEqual(p.log, ["stop"])
        XCTAssertNil(a.now, "nothing left on screen because nothing plays")
        XCTAssertFalse(a.isOn)
        a.sessionEnded()
        XCTAssertEqual(p.log, ["stop"], "a second end does nothing")
    }

    func testChipStop() {
        let (a, p) = make()
        a.stop()
        XCTAssertFalse(p.playing)
        XCTAssertNil(a.now)
    }

    func testOnlyOneAmbienceAtATime() {
        let (a, first) = make("Rain")
        let second = FakePlayer(a, name: "White noise")
        a.started(second)
        XCTAssertEqual(first.log, ["stop"])
        XCTAssertEqual(a.now?.name, "White noise")
        // The first one's late "stopped" can't take the second off the screen.
        a.stopped(first)
        XCTAssertEqual(a.now?.name, "White noise")
    }

    func testInterruptionPausesThenResumes() {
        let (a, p) = make()
        a.handle(.interruptionBegan)
        XCTAssertEqual(a.now, AmbientAudio.Now(name: "Rain", paused: true), "still on screen while paused, with Stop")
        a.handle(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(p.log, ["pause", "resume"])
        XCTAssertEqual(a.now?.paused, false)
    }

    func testInterruptionWithoutResumeStops() {
        let (a, p) = make()
        a.handle(.interruptionBegan)
        a.handle(.interruptionEnded(shouldResume: false))
        XCTAssertEqual(p.log, ["pause", "stop"])
        XCTAssertNil(a.now)
    }

    func testResumeThatFailsStops() {
        let (a, p) = make()
        p.canResume = false
        a.handle(.interruptionBegan)
        a.handle(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(p.log, ["pause", "resume", "stop"])
        XCTAssertNil(a.now)
    }

    func testLockScreenPauseIsNotUndoneByAnInterruptionEnding() {
        let (a, p) = make()
        a.handle(.remotePause)
        a.handle(.interruptionEnded(shouldResume: true))
        XCTAssertEqual(p.log, ["pause"])
        XCTAssertEqual(a.now?.paused, true)
        a.handle(.remotePlay)
        XCTAssertEqual(p.log, ["pause", "resume"])
    }

    func testHeadphonesOutStops() {
        let (a, p) = make()
        a.handle(.oldDeviceUnavailable)
        XCTAssertEqual(p.log, ["stop"])
        XCTAssertNil(a.now)
    }

    func testRenameFollowsTheSound() {
        let (a, p) = make("Rain")
        p.name = "Creek"
        a.renamed(p)
        XCTAssertEqual(a.now?.name, "Creek")
        let other = FakePlayer(a, name: "Fan")
        a.renamed(other)
        XCTAssertEqual(a.now?.name, "Creek", "only the player that plays names the chip")
    }

    // MARK: Words

    func testChipWordsInEnglishAndSpanish() {
        XCTAssertEqual(AmbientPolicy.chipText(name: "Rain", paused: false), "Now playing: Rain")
        XCTAssertEqual(AmbientPolicy.chipText(name: "Rain", paused: true), "Paused: Rain")
        I18n.shared.setChoice(.es)
        XCTAssertEqual(AmbientPolicy.chipText(name: tr("Rain"), paused: false), "Reproduciendo: Lluvia")
        XCTAssertEqual(AmbientPolicy.chipText(name: tr("Rain"), paused: true), "En pausa: Lluvia")
        XCTAssertEqual(tr("Stop"), "Detener")
        XCTAssertEqual(tr("Ambient sound"), "Sonido ambiental")
        XCTAssertEqual(tr("Stop {0}").replacingOccurrences(of: "{0}", with: tr("Rain")), "Detener Lluvia")
    }

    func testEveryAmbientSoundHasAName() {
        I18n.shared.setChoice(.es)
        for l in SoundLayer.allCases { XCTAssertNotEqual(tr(l.title), l.title, l.title) }
        for s in AdultSound.allCases { XCTAssertNotEqual(tr(s.label), s.label, s.label) }
        for s in BabySound.allCases { XCTAssertNotEqual(tr(s.label), s.label, s.label) }
    }
}
