import Foundation

/// Grace reads everything the app says aloud. The phone's own voice is never used: when a recording isn't there,
/// the caption stays on screen and nothing is spoken.
@MainActor
enum GraceVoice {
    private static let clip = ClipPlayer()

    /// Plays Grace's recording of `text` from the pack `packId` ("coach_cues", "prayer_guide", "stories"…).
    /// Returns false when there is no recording (offline on first use, or a line she hasn't recorded).
    @discardableResult
    static func say(_ text: String, pack packId: String) async -> Bool {
        // In Spanish, Grace's Spanish recording first. A session she hasn't recorded in Spanish yet (the Wellness ones)
        // plays her English recording instead of staying silent.
        if I18n.shared.spanish, let p = await VoicePacks.shared.ensure(voice: "es_heart", packId: packId) {
            guard let d = p.audio(for: tr(text)) ?? p.audio(for: text) else { return false }
            return await clip.play(d)
        }
        guard let p = await VoicePacks.shared.ensure(voice: "af_heart", packId: packId), let d = p.audio(for: text) else { return false }
        return await clip.play(d)
    }

    static func stop() { clip.stop() }
}
