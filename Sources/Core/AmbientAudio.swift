import SwiftUI
import AVFoundation

// ═════════════════════════════════════════════════════════════════════════════
// Ambient sounds (Spatial Sanctuary's rain room, Sounds to fall asleep to, the baby's white noise) under one owner.
// The owner's bug (Dec 9 2026): rain from the Sanctuary kept playing after a Prayer Walk with nothing on screen to stop
// it, and stopped only when another app's audio interrupted it. The rules now:
//  • whatever ambience plays always shows: the Lock Screen / Control Center card with a Stop control, and the in-app
//    "Now playing: Rain · Stop" chip above the tab bar (and over full-screen shortcuts);
//  • only one ambience plays at a time;
//  • a walk or session that ends, is cancelled or is left stops it (AmbientAudio.shared.sessionEnded());
//  • audio session interruptions pause it, and it comes back only when iOS says it should (shouldResume); otherwise
//    it stops, so it never sits half-alive. Headphones unplugged or the media services reset stop it.
// ═════════════════════════════════════════════════════════════════════════════

/// A player of ambient sound. Each one tells AmbientAudio when it starts and stops (started / stopped).
@MainActor
protocol AmbientPlayer: AnyObject {
    /// What is playing, in the app's language ("Rain", "Gentle rain", "White noise").
    var ambientName: String { get }
    /// Silences the sound but keeps it ready to resume (an interruption, or Pause on the Lock Screen).
    func ambientPause()
    /// Starts the sound again after a pause; false when the engine can't start (then it is stopped).
    func ambientResume() -> Bool
    /// Stops for good. The player calls AmbientAudio.shared.stopped(self) itself.
    func ambientStop()
}

/// What happened to the audio.
enum AmbientEvent: Equatable {
    case interruptionBegan
    case interruptionEnded(shouldResume: Bool)
    /// The route lost its output (headphones unplugged, AirPods taken out).
    case oldDeviceUnavailable
    case mediaServicesReset
    /// The engine stopped itself because the output changed (a new route, a new sample rate).
    case engineConfigurationChanged
    case remotePlay, remotePause, remoteToggle, remoteStop
    /// A walk or session ended, was cancelled or was left.
    case sessionEnded
}

/// What to do about it. Pure, so the rules are unit tested (AmbientAudioTests).
enum AmbientAction: Equatable { case none, pause, resume, stop, restartEngine }

enum AmbientPolicy {
    /// [active]: an ambience is on (playing or paused). [paused]: it is silent right now.
    /// [pausedByInterruption]: the silence came from an interruption (not from the person).
    static func action(_ e: AmbientEvent, active: Bool, paused: Bool, pausedByInterruption: Bool) -> AmbientAction {
        guard active else { return .none }
        switch e {
        case .interruptionBegan: return paused ? .none : .pause
        // iOS says resume only when the interruption allows it; otherwise stop, so nothing is left half-alive.
        case .interruptionEnded(let shouldResume):
            guard paused, pausedByInterruption else { return .none }
            return shouldResume ? .resume : .stop
        // Never move the rain from AirPods to the loudspeaker.
        case .oldDeviceUnavailable: return .stop
        case .mediaServicesReset: return .stop
        case .engineConfigurationChanged: return paused ? .none : .restartEngine
        case .remotePlay: return paused ? .resume : .none
        case .remotePause: return paused ? .none : .pause
        case .remoteToggle: return paused ? .resume : .pause
        case .remoteStop, .sessionEnded: return .stop
        }
    }

    /// The chip's words: "Now playing: Rain" or "Paused: Rain".
    static func chipText(name: String, paused: Bool) -> String {
        tr(paused ? "Paused: {0}" : "Now playing: {0}").replacingOccurrences(of: "{0}", with: name)
    }
}

@MainActor
final class AmbientAudio: ObservableObject {
    static let shared = AmbientAudio()

    struct Now: Equatable {
        let name: String
        let paused: Bool
    }

    /// What the chip and the Lock Screen show; nil when no ambience is on.
    @Published private(set) var now: Now?

    private weak var player: AmbientPlayer?
    private var pausedByInterruption = false
    private var observers: [NSObjectProtocol] = []

    init(observeSession: Bool = true) {
        guard observeSession else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let event: AmbientEvent
            switch type {
            case .began: event = .interruptionBegan
            case .ended:
                let opts = AVAudioSession.InterruptionOptions(rawValue: n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                event = .interruptionEnded(shouldResume: opts.contains(.shouldResume))
            @unknown default: return
            }
            Task { @MainActor in self?.handle(event) }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] n in
            guard let raw = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in self?.handle(.oldDeviceUnavailable) }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.mediaServicesReset) }
        })
        observers.append(nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.handle(.engineConfigurationChanged) }
        })
    }

    var isOn: Bool { now != nil && player != nil }

    /// A player began. Any other ambience stops first (one at a time), and the controls and card are claimed.
    func started(_ p: AmbientPlayer) {
        if let old = player, old !== p { old.ambientStop() }
        player = p
        pausedByInterruption = false
        now = Now(name: p.ambientName, paused: false)
        claimControls()
        publishCard()
    }

    private func claimControls() {
        NowPlaying.shared.claim(self, NowPlaying.Handlers(
            play: { [weak self] in self?.handle(.remotePlay) },
            pause: { [weak self] in self?.handle(.remotePause) },
            toggle: { [weak self] in self?.handle(.remoteToggle) },
            stop: { [weak self] in self?.handle(.remoteStop) }))
    }

    /// The player's name changed (another sound picked).
    func renamed(_ p: AmbientPlayer) {
        guard player === p, let n = now else { return }
        now = Now(name: p.ambientName, paused: n.paused)
        publishCard()
    }

    /// A player stopped (by itself, a timer, or through ambientStop).
    func stopped(_ p: AmbientPlayer) {
        guard player === p else { return }
        player = nil
        now = nil
        pausedByInterruption = false
        NowPlaying.shared.release(self)
    }

    /// The chip's and the card's Stop.
    func stop() { handle(.remoteStop) }
    /// The chip's Resume (shown while paused).
    func resume() { handle(.remotePlay) }

    /// A walk or session ended, was cancelled or was left: no ambience keeps playing after it.
    func sessionEnded() { handle(.sessionEnded) }

    func handle(_ e: AmbientEvent) {
        let action = AmbientPolicy.action(e, active: isOn, paused: now?.paused ?? false, pausedByInterruption: pausedByInterruption)
        guard let p = player else { return }
        switch action {
        case .none: break
        case .pause:
            p.ambientPause()
            pausedByInterruption = e == .interruptionBegan
            now = Now(name: p.ambientName, paused: true)
            publishCard()
        case .resume, .restartEngine:
            if p.ambientResume() {
                pausedByInterruption = false
                now = Now(name: p.ambientName, paused: false)
                publishCard()
            } else {
                p.ambientStop()
                stopped(p)
            }
        case .stop:
            p.ambientStop()
            stopped(p)   // in case the player had already let go
        }
    }

    private func publishCard() {
        guard let n = now else { return }
        if !NowPlaying.shared.owns(self) {
            // Another player took the controls since; take them back only when this ambience plays again.
            guard !n.paused else { return }
            claimControls()
        }
        NowPlaying.shared.update(self, kind: .ambience, title: n.name, playing: !n.paused)
    }
}

/// "Now playing: Rain · Stop": shown above the tab bar (and over full-screen shortcuts) whenever an ambience is on, so
/// it can always be stopped from the screen.
struct AmbientChip: View {
    @ObservedObject private var audio = AmbientAudio.shared

    var body: some View {
        if let n = audio.now {
            HStack(spacing: 10) {
                Image(systemName: "waveform").font(.scaled(14, weight: .semibold)).foregroundStyle(HS.gold).accessibilityHidden(true)
                D(AmbientPolicy.chipText(name: n.name, paused: n.paused)).font(.hs(13, .semibold)).foregroundStyle(HS.text).lineLimit(1)
                Spacer(minLength: 4)
                if n.paused {
                    Button { audio.resume() } label: {
                        T("Resume").font(.hs(13, .bold)).foregroundStyle(HS.gold).frame(minWidth: 44, minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    D("·").font(.hs(13)).foregroundStyle(HS.textMuted).accessibilityHidden(true)
                }
                Button { audio.stop() } label: {
                    T("Stop").font(.hs(13, .bold)).foregroundStyle(HS.gold).frame(minWidth: 44, minHeight: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Stop {0}").replacingOccurrences(of: "{0}", with: n.name))
            }
            .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 2)
            .background(Capsule().fill(HS.cardFill))
            .overlay(Capsule().strokeBorder(HS.gold.opacity(0.35), lineWidth: 1))
            .padding(.horizontal, 16).padding(.vertical, 6)
            .transition(.opacity)
            .accessibilityElement(children: .contain)
        }
    }
}
