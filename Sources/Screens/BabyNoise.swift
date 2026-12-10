import SwiftUI
import AVFoundation

/// Baby sleep sounds: white noise, a deep hum, shushing or a heartbeat, made live on the phone (no audio files),
/// with a timer or all night. Ported from Android's audio/BabyNoise.kt + AmbientSynth.kt's four baby generators,
/// using the same live-synthesis approach already proven on iOS by SpatialSanctuary.swift's SoundVoice/AVAudioEngine
/// pattern (so nothing new to license, download, or keep in sync with a separate media pipeline).
enum BabySound: String, CaseIterable, Identifiable {
    case whiteNoise, deepHum, shush, heartbeat
    var id: String { rawValue }
    var label: String {
        switch self {
        case .whiteNoise: "White noise"; case .deepHum: "Deep hum"; case .shush: "Shushing"; case .heartbeat: "Heartbeat"
        }
    }
    var emoji: String {
        switch self {
        case .whiteNoise: "⚪"; case .deepHum: "🟤"; case .shush: "🤫"; case .heartbeat: "💓"
        }
    }
}

/// Fast xorshift noise, with Paul Kellet's economy pink filter and a brown (random-walk) integrator on top —
/// the exact generator Android's AmbientSynth.Noise uses, so these sounds come out the same.
private final class HSNoise {
    private var x: UInt32
    init(_ seed: Int) { x = UInt32(truncatingIfNeeded: seed) | 1 }
    func white() -> Float {
        x ^= (x << 13); x ^= (x >> 17); x ^= (x << 5)
        return Float(x & 0xFFFFFF) / 8_388_608 - 1
    }
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0
    func pink() -> Float {
        let w = white()
        b0 = 0.99765 * b0 + w * 0.0990460
        b1 = 0.96300 * b1 + w * 0.2965164
        b2 = 0.57000 * b2 + w * 1.0526913
        return (b0 + b1 + b2 + w * 0.1848) * 0.18
    }
    private var brownState: Float = 0
    func brown() -> Float {
        brownState = (brownState + white() * 0.02) * 0.998
        return brownState * 3.2
    }
}

private func hsLpCoef(_ fc: Float, _ sr: Float) -> Float { 1 - exp(-2 * Float.pi * fc / sr) }

private final class HSOnePoleLow {
    private let a: Float; private var y: Float = 0
    init(_ a: Float) { self.a = a }
    func f(_ x: Float) -> Float { y += a * (x - y); return y }
}
private final class HSOnePoleHigh {
    private let lp: HSOnePoleLow
    init(_ a: Float) { lp = HSOnePoleLow(a) }
    func f(_ x: Float) -> Float { x - lp.f(x) }
}

/// One baby-sleep generator; render() runs on the real-time audio thread and never allocates.
private final class BabySoundVoice {
    let sound: BabySound
    var gain: Float = 0
    private var level: Float = 0
    private let sr: Float
    // White noise
    private lazy var wnNoise = HSNoise(41)
    private lazy var wnLp = HSOnePoleLow(hsLpCoef(6000, sr))
    // Deep hum (brown noise)
    private lazy var dhNoise = HSNoise(53)
    private lazy var dhHp = HSOnePoleHigh(hsLpCoef(25, sr))
    // Shushing
    private lazy var shNoise = HSNoise(67)
    private lazy var shHp = HSOnePoleHigh(hsLpCoef(1500, sr))
    private lazy var shLp = HSOnePoleLow(hsLpCoef(7000, sr))
    private var shT: Int = 0
    // Heartbeat
    private lazy var hbNoise = HSNoise(79)
    private lazy var hbBed = HSOnePoleLow(hsLpCoef(300, sr))
    private lazy var hbBeat: Int = Int(sr * 60 / 66)
    private lazy var hbInc: Float = 2 * .pi / sr
    private var hbT: Int = 0
    private var hbPhase: Float = 0

    init(_ sound: BabySound, sampleRate: Float) { self.sound = sound; sr = sampleRate }

    private func whiteNoiseSample() -> Float { wnLp.f(wnNoise.white()) * 0.42 }
    private func deepHumSample() -> Float { dhHp.f(dhNoise.brown()) * 0.55 + dhNoise.pink() * 0.05 }
    private func shushSample() -> Float {
        shT += 1
        let period = Int(sr * 1.6)
        let phase = Float(shT % period) / Float(period)
        let s = sin(Float.pi * phase)
        let env: Float = 0.35 + 0.65 * s * s
        return shLp.f(shHp.f(shNoise.white())) * env * 0.75 + shNoise.pink() * 0.04
    }
    private func heartbeatSample() -> Float {
        hbT += 1
        let pos = hbT % hbBeat
        func thump(_ start: Int, _ amp: Float) -> Float {
            let d = pos - start
            if d < 0 || Float(d) > sr / 6 { return 0 }
            let x = Float(d) / sr
            return amp * exp(-x * 28) * (1 - exp(-x * 400))
        }
        let env = thump(0, 1) + thump(Int(sr * 0.28), 0.7)
        hbPhase += 55 * hbInc
        if hbPhase > 2 * .pi { hbPhase -= 2 * .pi }
        return sin(hbPhase) * env * 0.8 + hbBed.f(hbNoise.brown()) * 0.25
    }

    func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        for i in 0..<n {
            level += (gain - level) * 0.0005
            let s: Float
            switch sound {
            case .whiteNoise: s = whiteNoiseSample()
            case .deepHum: s = deepHumSample()
            case .shush: s = shushSample()
            case .heartbeat: s = heartbeatSample()
            }
            out[i] = tanh(s * level * 1.1) // soft limiter — never clips harshly
        }
    }
}

@MainActor
final class BabyNoise: ObservableObject, AmbientPlayer {
    static let shared = BabyNoise()

    /// Kept low: AAP advice is a machine under 50 dB, at least 2 m (7 ft) from the crib.
    static let defaultVolume: Float = 0.3
    static let maxVolume: Float = 0.6
    static let timers = [30, 60, 120, allNightMinutes]
    static let allNightMinutes = 12 * 60

    @Published private(set) var playing = false
    @Published var sound: BabySound = .whiteNoise { didSet { if playing { voice(for: sound).gain = level }; AmbientAudio.shared.renamed(self) } }
    @Published var volume: Float = defaultVolume { didSet { volume = volume.clamped(0.05, Self.maxVolume); level = volume; if playing { voice(for: sound).gain = level } } }
    @Published private(set) var endsAt: Date?

    private var level: Float = defaultVolume
    private let engine = AVAudioEngine()
    private let mixer = AVAudioMixerNode()
    private var voices: [BabySound: BabySoundVoice] = [:]
    private var nodes: [BabySound: AVAudioSourceNode] = [:]
    private var built = false
    private var endTask: Task<Void, Never>?
    /// Silenced by an interruption or the Lock Screen's Pause; the timer still ends it.
    private var paused = false

    private func voice(for s: BabySound) -> BabySoundVoice {
        if let v = voices[s] { return v }
        let v = BabySoundVoice(s, sampleRate: 22_050)
        voices[s] = v
        return v
    }

    private func build() {
        guard !built else { return }
        built = true
        let sr = 22_050.0
        let mono = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1)!
        engine.attach(mixer)
        for s in BabySound.allCases {
            let v = voice(for: s)
            let src = Self.sourceNode(v, mono)
            nodes[s] = src
            engine.attach(src)
            engine.connect(src, to: mixer, format: mono)
        }
        engine.connect(mixer, to: engine.mainMixerNode, format: nil)
    }

    nonisolated private static func sourceNode(_ v: BabySoundVoice, _ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            if let p = list[0].mData?.assumingMemoryBound(to: Float.self) { v.render(p, Int(frames)) }
            return noErr
        }
    }

    func start(_ sound: BabySound, volume: Float, minutes: Int) {
        build()
        self.sound = sound
        level = volume.clamped(0.05, Self.maxVolume)
        self.volume = level
        for (s, v) in voices { v.gain = s == sound ? level : 0 }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        guard (try? engine.start()) != nil else { return }
        playing = true; paused = false
        AmbientAudio.shared.started(self)
        let mins = minutes.clamped(1, Self.allNightMinutes)
        let ends = Date().addingTimeInterval(TimeInterval(mins * 60))
        endsAt = ends
        endTask?.cancel()
        endTask = Task { [weak self] in
            let left = ends.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
            guard !Task.isCancelled, let self else { return }
            self.stop(fade: 20)
        }
    }

    func setSound(_ s: BabySound) {
        guard playing else { sound = s; return }
        for (vs, v) in voices { v.gain = vs == s ? level : 0 }
        sound = s
    }

    func setVolume(_ v: Float) { volume = v }

    /// Stops now, or fades out over [fadeSeconds] first (used when the timer ends, so the change doesn't wake the baby).
    func stop(fade fadeSeconds: Double = 0) {
        endTask?.cancel(); endTask = nil
        if paused { finish(); return }   // silent already
        guard playing else { return }
        if fadeSeconds > 0 {
            let steps = 20
            let startLevel = level
            Task { [weak self] in
                for i in 1...steps {
                    try? await Task.sleep(nanoseconds: UInt64(fadeSeconds / Double(steps) * 1_000_000_000))
                    guard let self, self.playing else { return }
                    let g = startLevel * Float(steps - i) / Float(steps)
                    self.voices[self.sound]?.gain = g
                }
                self?.finish()
            }
        } else {
            finish()
        }
    }

    private func finish() {
        for v in voices.values { v.gain = 0 }
        engine.pause()
        playing = false; paused = false
        endsAt = nil
        AmbientAudio.shared.stopped(self)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: AmbientPlayer

    var ambientName: String { tr(sound.label) }
    func ambientPause() {
        guard playing else { return }
        engine.pause()
        playing = false; paused = true
    }
    func ambientResume() -> Bool {
        guard playing || paused else { return false }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard (try? engine.start()) != nil else { return false }
        playing = true; paused = false
        return true
    }
    func ambientStop() { stop() }
}

private extension Float {
    func clamped(_ lo: Float, _ hi: Float) -> Float { Swift.max(lo, Swift.min(hi, self)) }
}
private extension Int {
    func clamped(_ lo: Int, _ hi: Int) -> Int { Swift.max(lo, Swift.min(hi, self)) }
}

/// The "White noise" card shown in the baby log's sleep section.
struct BabyNoiseCard: View {
    @ObservedObject private var noise = BabyNoise.shared
    @State private var minutes = 60
    @State private var now = Date()
    private let tick = Foundation.Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("🔊 White noise").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                HStack(spacing: 6) {
                    ForEach(BabySound.allCases) { s in
                        let on = noise.sound == s
                        Button { noise.setSound(s) } label: {
                            T("\(s.emoji) \(s.label)").font(.hs(12, .semibold))
                                .foregroundStyle(on ? HS.text : HS.textSecondary)
                                .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity)
                                .background(Capsule().fill(on ? Color(hex: 0x38BDF8).opacity(0.25) : HS.overlay(0.05)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 6) {
                    ForEach(BabyNoise.timers, id: \.self) { m in
                        Button { minutes = m } label: {
                            D(m == BabyNoise.allNightMinutes ? tr("All night") : (m < 60 ? "\(m) min" : "\(m / 60) h"))
                                .font(.hs(12, .semibold)).foregroundStyle(minutes == m ? HS.onGold : HS.text)
                                .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity)
                                .background(Capsule().fill(minutes == m ? HS.goldFill : AnyShapeStyle(HS.overlay(0.07))))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Slider(value: Binding(get: { Double(noise.volume) }, set: { noise.setVolume(Float($0)) }), in: 0.05...Double(BabyNoise.maxVolume))
                    .tint(HS.gold)
                if noise.playing, let ends = noise.endsAt {
                    let left = max(0, ends.timeIntervalSince(now))
                    D(left > 0 ? tr("Playing · stops in") + " " + BabyLog.minutes(left) : tr("Fading out…"))
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                    Button { noise.stop() } label: {
                        T("Stop").font(.hs(14, .semibold)).foregroundStyle(HS.text).frame(maxWidth: .infinity)
                            .padding(.vertical, 11).background(Capsule().fill(HS.overlay(0.08)))
                    }.buttonStyle(.plain)
                } else {
                    Button { noise.start(noise.sound, volume: noise.volume, minutes: minutes) } label: {
                        T("Play").font(.hs(14, .semibold)).foregroundStyle(HS.onGold).frame(maxWidth: .infinity)
                            .padding(.vertical, 11).background(GoldSatin(shape: Capsule()))
                    }.buttonStyle(.plain)
                }
            }
        }
        .onReceive(tick) { now = $0 }
    }
}
