import Foundation
import AudioToolbox
import AVFoundation
import UIKit

/// Grace reads everything the app says aloud. The phone's own voice is never used: when a recording isn't there,
/// the caption stays on screen and nothing is spoken.
@MainActor
enum GraceVoice {
    private static let clip = ClipPlayer()

    /// Plays Grace's recording of `text` from the pack `packId` ("coach_cues", "prayer_guide", "stories"…).
    /// Returns false when there is no recording (offline on first use, or a line she hasn't recorded).
    @discardableResult
    static func say(_ text: String, pack packId: String) async -> Bool {
        prepareSession()
        stayAwake()
        defer { stayAwake() }
        return await sayNow(text, pack: packId)
    }

    private static func sayNow(_ text: String, pack packId: String) async -> Bool {
        // In Spanish, Grace's Spanish recording first. A session she hasn't recorded in Spanish yet (the Wellness ones)
        // plays her English recording instead of staying silent.
        if I18n.shared.spanish, let p = await VoicePacks.shared.ensure(voice: "es_heart", packId: packId) {
            guard let d = p.audio(for: tr(text)) ?? p.audio(for: text) else { return false }
            return await clip.play(d)
        }
        guard let p = await VoicePacks.shared.ensure(voice: "af_heart", packId: packId), let d = p.audio(for: text) else { return false }
        return await clip.play(d)
    }

    /// Grace's recording, or a short tone and a tap when she hasn't recorded the line (never the phone's voice).
    static func sayOrTone(_ text: String, pack packId: String) async {
        if await say(text, pack: packId) { return }
        CueTone.play()
    }

    static func stop() { clip.stop() }

    /// Grace is spoken audio: she plays with the ringer switch on silent and keeps going if the screen locks, like
    /// Android. A screen's own audio setup (music, sleep sounds, a live room) is left as it is.
    private static func prepareSession() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playback && s.category != .playAndRecord {
            try? s.setCategory(.playback, mode: .spokenAudio, options: [.mixWithOthers])
        }
        try? s.setActive(true)
    }

    /// Guided sessions leave quiet gaps for breathing and prayer. Without this the phone dims and locks in a long
    /// gap, iOS pauses the app, and Grace waits until the screen is touched. The screen stays on while she speaks and
    /// for two minutes after her last line (Android keeps the screen on the same way); a screen that turned this on
    /// itself (Breath Prayer, a walk, a workout) keeps control of it.
    private static var ownsAwake = false
    private static var awakeUntil = Date.distantPast
    private static func stayAwake() {
        let app = UIApplication.shared
        if !app.isIdleTimerDisabled { app.isIdleTimerDisabled = true; ownsAwake = true }
        guard ownsAwake else { return }
        awakeUntil = Date().addingTimeInterval(120)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 121_000_000_000)
            if ownsAwake && Date() >= awakeUntil { UIApplication.shared.isIdleTimerDisabled = false; ownsAwake = false }
        }
    }
}

/// The cue when a coach line has no recording: a short system tick (it follows the silent switch) and a haptic tap.
/// The phone's text-to-speech is never used anywhere in HolySteps.
@MainActor
enum CueTone {
    static func play() {
        AudioServicesPlaySystemSound(1057)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
}
