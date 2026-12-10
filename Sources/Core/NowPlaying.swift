import Foundation
import MediaPlayer
import UIKit

/// The one owner of the Lock Screen, Control Center, AirPods and car controls (MPRemoteCommandCenter) and of the
/// Now Playing card. Every player (sermons and sleep stories, Bible listening, music) registers its handlers here
/// when it starts, so a tap reaches only the player that is playing now, never several at once.
@MainActor
final class NowPlaying {
    static let shared = NowPlaying()

    /// What is playing, for the card's subtitle and artwork.
    enum Kind {
        case sermon, sleepStory, story, bible, song, ambience

        var label: String {
            switch self {
            case .sermon: tr("Sermon")
            case .sleepStory: tr("Sleep story")
            case .story: tr("Story")
            case .bible: tr("Bible")
            case .song: tr("Worship")
            case .ambience: tr("Ambient sound")
            }
        }

        /// An image from the app's own asset catalog for the Lock Screen (no network, nothing personal).
        var artworkName: String {
            switch self {
            case .sermon: "screen_church"
            case .sleepStory: "screen_sleep"
            case .story: "screen_calm"
            case .bible: "screen_faith"
            case .song: "screen_calm_2"
            case .ambience: "screen_calm_3"
            }
        }
    }

    /// What a player can do from the remote controls. A nil handler turns that control off while the player owns them.
    struct Handlers {
        var play: @MainActor () -> Void
        var pause: @MainActor () -> Void
        var toggle: @MainActor () -> Void
        var next: (@MainActor () -> Void)? = nil
        var previous: (@MainActor () -> Void)? = nil
        /// Seconds from the start (the scrubber on the Lock Screen).
        var seek: (@MainActor (Double) -> Void)? = nil
        /// Seconds to move forward (positive) or back (negative), for the 15-second skip buttons.
        var skip: (@MainActor (Double) -> Void)? = nil
        /// The Stop control (ambient sounds: stopping ends them and takes the card away).
        var stop: (@MainActor () -> Void)? = nil
    }

    private var owner: ObjectIdentifier?
    private var handlers: Handlers?
    private var artwork: [String: MPMediaItemArtwork] = [:]

    private init() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.play() }; return .success }
        rc.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.pause() }; return .success }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.toggle() }; return .success }
        rc.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.next?() }; return .success }
        rc.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.previous?() }; return .success }
        rc.stopCommand.addTarget { [weak self] _ in Task { @MainActor in self?.handlers?.stop?() }; return .success }
        rc.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            Task { @MainActor in self?.handlers?.seek?(t) }
            return .success
        }
        rc.skipForwardCommand.preferredIntervals = [15]
        rc.skipBackwardCommand.preferredIntervals = [15]
        rc.skipForwardCommand.addTarget { [weak self] e in
            let by = (e as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in self?.handlers?.skip?(by) }
            return .success
        }
        rc.skipBackwardCommand.addTarget { [weak self] e in
            let by = (e as? MPSkipIntervalCommandEvent)?.interval ?? 15
            Task { @MainActor in self?.handlers?.skip?(-by) }
            return .success
        }
        enableCommands()
    }

    /// The player starting now takes the controls (the one before it loses them).
    func claim(_ player: AnyObject, _ h: Handlers) {
        owner = ObjectIdentifier(player)
        handlers = h
        enableCommands()
    }

    /// The player stopped: the controls and the card go away, unless another player has taken them since.
    func release(_ player: AnyObject) {
        guard owner == ObjectIdentifier(player) else { return }
        owner = nil
        handlers = nil
        enableCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func owns(_ player: AnyObject) -> Bool { owner == ObjectIdentifier(player) }

    /// The Now Playing card. Only the player that owns the controls can change it.
    func update(_ player: AnyObject, kind: Kind, title: String, artist: String? = nil,
                duration: Double? = nil, elapsed: Double? = nil, playing: Bool) {
        guard owns(player) else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist ?? "HolySteps",
            MPMediaItemPropertyAlbumTitle: "HolySteps · " + kind.label,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let duration, duration.isFinite, duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let elapsed, elapsed.isFinite { info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = max(0, elapsed) }
        if let art = artwork(kind.artworkName) { info[MPMediaItemPropertyArtwork] = art }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func artwork(_ name: String) -> MPMediaItemArtwork? {
        if let a = artwork[name] { return a }
        guard let image = UIImage(named: name) else { return nil }
        let a = NowPlaying.makeArtwork(image)
        artwork[name] = a
        return a
    }

    /// Built outside the main actor: the system asks for the image on a background queue.
    nonisolated private static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func enableCommands() {
        let rc = MPRemoteCommandCenter.shared()
        let h = handlers
        rc.playCommand.isEnabled = h != nil
        rc.pauseCommand.isEnabled = h != nil
        rc.togglePlayPauseCommand.isEnabled = h != nil
        rc.nextTrackCommand.isEnabled = h?.next != nil
        rc.previousTrackCommand.isEnabled = h?.previous != nil
        rc.changePlaybackPositionCommand.isEnabled = h?.seek != nil
        rc.skipForwardCommand.isEnabled = h?.skip != nil
        rc.skipBackwardCommand.isEnabled = h?.skip != nil
        rc.stopCommand.isEnabled = h?.stop != nil
    }
}
