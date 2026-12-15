import SwiftUI
import AVFoundation

/// Sounds to fall asleep to on the Sleep screen's Sounds tab (Android SleepScreen.kt FallAsleepSoundsCard, played by
/// audio/BabyNoise.kt with the generators of audio/AmbientSynth.kt). Everything is made live on the phone at
/// 22.05 kHz mono, sample for sample the same generators as Android, so there are no audio files and nothing loops
/// audibly. Changing sound crossfades over about 3 s; the timer fades out.
enum AdultSound: String, CaseIterable, Identifiable {
    // Android's BabyNoise.ADULT_SOUNDS, in its order.
    case rain, tentRain, thunder, ocean, stream, wind, night, fire, fan, sanctuary, whiteNoise, pinkNoise, brownNoise
    var id: String { rawValue }
    var label: String {
        switch self {
        case .rain: "Gentle rain"; case .tentRain: "Rain on a tent"; case .thunder: "Distant thunderstorm"
        case .ocean: "Ocean waves"; case .stream: "Forest stream"; case .wind: "Soft wind"; case .night: "Summer night"
        case .fire: "Crackling fire"; case .fan: "Fan"; case .sanctuary: "Sanctuary pad"; case .whiteNoise: "White noise"
        case .pinkNoise: "Pink noise"; case .brownNoise: "Deep hum"
        }
    }
    var emoji: String {
        switch self {
        case .rain: "🌧️"; case .tentRain: "⛺"; case .thunder: "⛈️"; case .ocean: "🌊"; case .stream: "🏞️"; case .wind: "🍃"
        case .night: "🌌"; case .fire: "🔥"; case .fan: "🌀"; case .sanctuary: "🕯️"; case .whiteNoise: "⚪"; case .pinkNoise: "🌸"
        case .brownNoise: "🟤"
        }
    }
}

// MARK: - Generators (Android AmbientSynth.kt)

private let ambientRate = 22_050
private func lpCoef(_ fc: Float, _ sr: Int) -> Float { Float(1.0 - Foundation.exp(-2.0 * Double.pi * Double(fc) / Double(sr))) }
private let twoPi: Float = 6.2831855

private protocol AmbientGen: AnyObject { func next() -> Float }

/// Xorshift white noise in [-1, 1), Paul Kellet's pink filter, and brown noise.
private final class ANoise {
    private var x: UInt32
    init(_ seed: Int32) { x = UInt32(bitPattern: seed | 1) }
    func white() -> Float {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5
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
    private var br: Float = 0
    func brown() -> Float { br = (br + white() * 0.02) * 0.998; return br * 3.2 }
    func chance(_ p: Float) -> Bool { (white() + 1) * 0.5 < p }
    func uniform(_ a: Float, _ b: Float) -> Float { a + (white() + 1) * 0.5 * (b - a) }
}

private final class ALow { private var a: Float; private var y: Float = 0; init(_ a: Float) { self.a = a }; func f(_ x: Float) -> Float { y += a * (x - y); return y } }
private final class AHigh { private let lp: ALow; init(_ a: Float) { lp = ALow(a) }; func f(_ x: Float) -> Float { x - lp.f(x) } }

/// Short decaying sine for droplets, bubbles and crickets.
private final class ABlip {
    private var phase: Float = 0, f: Float, a: Float
    private let glide: Float, inc: Float, k: Float
    init(_ freq: Float, _ glide: Float, _ amp: Float, _ decay: Float, _ sr: Int) {
        f = freq; self.glide = glide; a = amp; inc = twoPi / Float(sr); k = Foundation.exp(-1 / (decay * Float(sr)))
    }
    var done: Bool { a < 0.0005 }
    func next() -> Float { phase += f * inc; f *= glide; a *= k; return Foundation.sin(phase) * a }
}

private func runBlips(_ list: inout [ABlip]) -> Float {
    var s: Float = 0
    var i = 0
    while i < list.count { s += list[i].next(); if list[i].done { list.remove(at: i) } else { i += 1 } }
    return s
}

private final class GWhite: AmbientGen {
    let n = ANoise(41); let lp = ALow(lpCoef(6000, ambientRate))
    func next() -> Float { lp.f(n.white()) * 0.42 }
}
private final class GBrown: AmbientGen {
    let n = ANoise(53); let hp = AHigh(lpCoef(25, ambientRate))
    func next() -> Float { hp.f(n.brown()) * 0.55 + n.pink() * 0.05 }
}
private final class GPink: AmbientGen {
    let n = ANoise(113); let hp = AHigh(lpCoef(30, ambientRate))
    func next() -> Float { hp.f(n.pink()) * 1.1 }
}
private final class GRain: AmbientGen {
    let sr = ambientRate; let n = ANoise(17); let hp = AHigh(0.05); let lp = ALow(0.35); let rumble = ALow(0.004)
    var drops: [ABlip] = []; var t = 0
    func next() -> Float {
        t += 1
        let swell = 0.8 + 0.2 * Foundation.sin(Float(t) * Float(2 * Double.pi / (Double(sr) * 23.0)))
        var s = lp.f(hp.f(n.pink())) * 0.9 * swell + rumble.f(n.white()) * 1.6
        if n.chance(0.0016) && drops.count < 12 { drops.append(ABlip(n.uniform(1800, 4800), 0.99992, n.uniform(0.03, 0.09), n.uniform(0.004, 0.012), sr)) }
        if !drops.isEmpty { s += runBlips(&drops) }
        return s * 0.8
    }
}
private final class GThunder: AmbientGen {
    let sr = ambientRate; let rain = GRain(); let n = ANoise(97)
    let roll = ALow(lpCoef(90, ambientRate)); let rollHp = AHigh(lpCoef(22, ambientRate))
    var t = 0; lazy var nextAt = sr * 12; var start = -1; lazy var length = sr * 6
    func next() -> Float {
        t += 1
        var s = rain.next() * 0.9
        if start < 0 && t >= nextAt { start = t; length = Int(n.uniform(5, 9) * Float(sr)) }
        if start >= 0 {
            let x = Float(t - start) / Float(length)
            if x >= 1 { start = -1; nextAt = t + Int(n.uniform(25, 60) * Float(sr)) }
            else {
                let env = (x < 0.15 ? x / 0.15 : Foundation.exp(-(x - 0.15) * 3.2)) * (0.7 + 0.3 * Foundation.sin(x * 7 * Float.pi))
                s += rollHp.f(roll.f(n.brown())) * env * 2.4
            }
        }
        return s
    }
}
private final class GFire: AmbientGen {
    let sr = ambientRate; let n = ANoise(101)
    let roar = ALow(lpCoef(500, ambientRate)); let roarHp = AHigh(lpCoef(50, ambientRate))
    let flicker = ALow(lpCoef(1.5, ambientRate)); let crackHp = AHigh(lpCoef(1200, ambientRate))
    var crackAmp: Float = 0; var pops: [ABlip] = []
    func next() -> Float {
        let mod = 0.6 + 0.4 * min(abs(flicker.f(n.white() * 30)), 1)
        var s = roarHp.f(roar.f(n.brown())) * 0.9 * mod
        if crackAmp < 0.001 && n.chance(0.0009) { crackAmp = n.uniform(0.08, 0.25) }
        if crackAmp > 0.0005 { s += crackHp.f(n.white()) * crackAmp; crackAmp *= 0.996 }
        if n.chance(0.00012) && pops.count < 4 { pops.append(ABlip(n.uniform(180, 420), 0.9997, n.uniform(0.08, 0.16), 0.02, sr)) }
        if !pops.isEmpty { s += runBlips(&pops) }
        return s * 0.8
    }
}
private final class GWind: AmbientGen {
    let sr = ambientRate; let n = ANoise(107); let gust = ALow(lpCoef(0.08, ambientRate)); let hp = AHigh(lpCoef(80, ambientRate))
    var body: Float = 0; var cutoff = lpCoef(400, ambientRate); var t = 0
    func next() -> Float {
        t += 1
        let g = min(max(0.5 + abs(gust.f(n.white() * 60)), 0.25), 1.2)
        if t & 31 == 0 { cutoff = lpCoef(250 + 900 * g, sr) }
        body += cutoff * (n.pink() - body)
        return hp.f(body) * (0.5 + 0.9 * g) * 1.4
    }
}
private final class GFan: AmbientGen {
    let n = ANoise(109); let air = ALow(lpCoef(2500, ambientRate)); let airHp = AHigh(lpCoef(120, ambientRate))
    let inc = twoPi / Float(ambientRate); var hum: Float = 0; var blade: Float = 0
    func next() -> Float {
        hum += 60 * inc; if hum > twoPi { hum -= twoPi }
        blade += 9 * inc; if blade > twoPi { blade -= twoPi }
        let beat = 0.88 + 0.12 * Foundation.sin(blade)
        return airHp.f(air.f(n.white())) * 0.38 * beat + Foundation.sin(hum) * 0.025
    }
}
private final class GTentRain: AmbientGen {
    let sr = ambientRate; let n = ANoise(127); let hush = ALow(lpCoef(1800, ambientRate)); let hushHp = AHigh(lpCoef(200, ambientRate))
    var taps: [ABlip] = []
    func next() -> Float {
        var s = hushHp.f(hush.f(n.pink())) * 0.45
        if n.chance(0.006) && taps.count < 24 { taps.append(ABlip(n.uniform(700, 1600), 0.9995, n.uniform(0.03, 0.08), n.uniform(0.003, 0.008), sr)) }
        if !taps.isEmpty { s += runBlips(&taps) }
        return s * 0.85
    }
}
private final class GOcean: AmbientGen {
    let sr = ambientRate; let n = ANoise(29)
    let bodyLp = ALow(lpCoef(180, ambientRate)); let bodyHp = AHigh(lpCoef(40, ambientRate)); let washHp = AHigh(lpCoef(90, ambientRate))
    var wash: Float = 0; var period = 10.5 * Float(ambientRate); var phase: Float = 0; var t = 0; var cutoff = lpCoef(300, ambientRate)
    func next() -> Float {
        t += 1
        phase += 1 / period
        if phase >= 1 { phase -= 1; period = n.uniform(8.5, 13) * Float(sr) }
        let p = phase
        let env = p < 0.62 ? (p / 0.62) * (p / 0.62) : Foundation.exp(-(p - 0.62) * 6)
        if t & 31 == 0 { cutoff = lpCoef(260 + 2_800 * env * env, sr) }
        wash += cutoff * (n.pink() - wash)
        let body = bodyHp.f(bodyLp.f(n.brown())) * (0.35 + 0.65 * env)
        return washHp.f(wash) * (0.25 + 1.0 * env) * 1.25 + body * 0.3
    }
}
private final class GStream: AmbientGen {
    let sr = ambientRate; let n = ANoise(43); let hp = AHigh(0.06); let lp = ALow(0.22); let flutter = ALow(0.0009)
    var bubbles: [ABlip] = []
    func next() -> Float {
        let mod = 0.55 + 0.45 * min(abs(flutter.f(n.white() * 40)), 1)
        var s = lp.f(hp.f(n.pink())) * 1.25 * mod
        if n.chance(0.0022) && bubbles.count < 10 { bubbles.append(ABlip(n.uniform(320, 900), 1.00005, n.uniform(0.03, 0.08), n.uniform(0.015, 0.04), sr)) }
        if !bubbles.isEmpty { s += runBlips(&bubbles) }
        return s * 0.75
    }
}
private final class GNight: AmbientGen {
    let sr = ambientRate; let n = ANoise(61); let air = ALow(lpCoef(450, ambientRate)); let airHp = AHigh(lpCoef(60, ambientRate))
    var chirps: [ABlip] = []; lazy var next1 = sr / 2; lazy var next2 = sr * 2; var pulses1 = 0, pulses2 = 0, t = 0
    func next() -> Float {
        t += 1
        var s = airHp.f(air.f(n.pink())) * 0.55
        if t >= next1 {
            chirps.append(ABlip(4_350, 1, 0.07, 0.006, sr))
            pulses1 += 1
            if pulses1 >= 4 { pulses1 = 0; next1 = t + Int(n.uniform(0.45, 0.9) * Float(sr)) } else { next1 = t + Int(0.032 * Float(sr)) }
        }
        if t >= next2 {
            chirps.append(ABlip(3_900, 1, 0.035, 0.007, sr))
            pulses2 += 1
            if pulses2 >= 3 { pulses2 = 0; next2 = t + Int(n.uniform(1.1, 2.4) * Float(sr)) } else { next2 = t + Int(0.04 * Float(sr)) }
        }
        if !chirps.isEmpty { s += runBlips(&chirps) }
        return s
    }
}
private final class GPad: AmbientGen {
    let sr = ambientRate
    let chordA: [Float] = [146.83, 220.00, 293.66, 369.99, 440.00, 659.25]
    let chordB: [Float] = [146.83, 196.00, 293.66, 392.00, 493.88, 587.33]
    var phases = [Float](repeating: 0, count: 24)
    let lfo: [Float] = (0..<12).map { 0.07 + Float($0) * 0.013 }
    let inc = twoPi / Float(ambientRate); let n = ANoise(83); let air = ALow(0.02); var t = 0
    func next() -> Float {
        t += 1
        let sec = Float(t) / Float(sr)
        let morph = 0.5 - 0.5 * Foundation.sin(sec * Float(2 * Double.pi / 40.0))
        var s: Float = 0
        for i in 0..<6 {
            let swell = 0.6 + 0.4 * Foundation.sin(sec * lfo[i] * 2 * Float.pi + Float(i))
            for d in 0...1 {
                let detune: Float = d == 0 ? 0.9985 : 1.0015
                let ia = i * 4 + d, ib = i * 4 + 2 + d
                phases[ia] += chordA[i] * detune * inc
                phases[ib] += chordB[i] * detune * inc
                if phases[ia] > twoPi { phases[ia] -= twoPi }
                if phases[ib] > twoPi { phases[ib] -= twoPi }
                s += (Foundation.sin(phases[ia]) * (1 - morph) + Foundation.sin(phases[ib]) * morph) * swell * (i < 2 ? 0.11 : 0.07)
            }
        }
        s += air.f(n.pink()) * 0.25
        return s * 0.75
    }
}

private func generator(for s: AdultSound) -> AmbientGen {
    switch s {
    case .rain: GRain(); case .tentRain: GTentRain(); case .thunder: GThunder(); case .ocean: GOcean(); case .stream: GStream()
    case .wind: GWind(); case .night: GNight(); case .fire: GFire(); case .fan: GFan(); case .sanctuary: GPad()
    case .whiteNoise: GWhite(); case .pinkNoise: GPink(); case .brownNoise: GBrown()
    }
}

/// The render side, run on the audio thread: volume ramp (≈0.4 s), 3 s crossfade between sounds, a fade-out, and
/// AmbientSynth's tanh soft limiter. Settings are written from the main thread under a lock.
private final class AmbientVoice {
    private let lock = NSLock()
    private var target: AdultSound = .rain
    private var targetVolume: Float = 0.5
    private var fadeSamples = 0, fadeLeft = -1
    private var current: AdultSound?
    private var previous: AdultSound?
    private var crossfade: Float = 1
    private var gens: [AdultSound: AmbientGen] = [:]
    private var volume: Float = 0
    private(set) var silent = false

    func set(sound: AdultSound? = nil, volume: Float? = nil) {
        lock.lock(); if let sound { target = sound }; if let volume { targetVolume = volume }; lock.unlock()
    }
    func reset(sound: AdultSound, volume v: Float) {
        lock.lock(); target = sound; targetVolume = v; fadeLeft = -1; silent = false; current = nil; previous = nil; volume = 0; gens = [:]; lock.unlock()
    }
    func fadeOut(seconds: Double) {
        lock.lock(); fadeSamples = max(1, Int(seconds * Double(ambientRate))); fadeLeft = fadeSamples; lock.unlock()
    }

    func render(_ out: UnsafeMutablePointer<Float>, _ n: Int) {
        lock.lock(); defer { lock.unlock() }
        if current == nil { current = target }
        if target != current { previous = current; current = target; crossfade = 0 }
        guard let cur = current else { return }
        let g = gens[cur] ?? generator(for: cur); gens[cur] = g
        let gp: AmbientGen? = previous.map { p in let x = gens[p] ?? generator(for: p); gens[p] = x; return x }
        for i in 0..<n {
            volume += (targetVolume - volume) * 0.00025
            var s = g.next()
            if let gp, crossfade < 1 {
                crossfade = min(1, crossfade + 1 / (Float(ambientRate) * 3))
                s = s * crossfade + gp.next() * (1 - crossfade)
                if crossfade >= 1 { previous = nil }
            }
            var v = s * volume
            if fadeLeft >= 0 {
                v *= Float(fadeLeft) / Float(fadeSamples)
                fadeLeft -= 1
                if fadeLeft <= 0 { silent = true; fadeLeft = 0 }
            }
            out[i] = silent ? 0 : tanh(v * 1.1)
        }
    }
}

@MainActor
final class FallAsleepSounds: ObservableObject, AmbientPlayer {
    static let shared = FallAsleepSounds()
    static let maxVolume: Float = 1.0
    static let allNightMinutes = 12 * 60
    static let timers = [15, 30, 60, allNightMinutes]

    @Published private(set) var playing = false
    @Published private(set) var endsAt: Date?
    @Published private(set) var fading = false

    private let voice = AmbientVoice()
    private var engine: AVAudioEngine?
    private var endTask: Task<Void, Never>?
    /// The sound now (for the "Now playing" chip and the Lock Screen).
    private var current: AdultSound = .rain
    /// Silenced by an interruption or the Lock Screen's Pause; the timer still ends it.
    private var paused = false

    func start(_ sound: AdultSound, volume: Float, minutes: Int) {
        BabyNoise.shared.stop()
        current = sound
        voice.reset(sound: sound, volume: min(Self.maxVolume, max(0.05, volume)))
        if engine == nil {
            let e = AVAudioEngine()
            let mono = AVAudioFormat(standardFormatWithSampleRate: Double(ambientRate), channels: 1)!
            let src = Self.sourceNode(voice, mono)
            e.attach(src)
            e.connect(src, to: e.mainMixerNode, format: mono)
            engine = e
        }
        // Plays alongside a sleep story (Android's tip: "The story plays over it"), and alongside sleep sounds listening.
        if SleepSoundsListener.shared.running { try? SleepSoundsListener.configureSession() }
        else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        guard (try? engine?.start()) != nil else { return }
        playing = true; fading = false; paused = false
        AmbientAudio.shared.started(self)
        let mins = min(Self.allNightMinutes, max(1, minutes))
        let ends = Date().addingTimeInterval(TimeInterval(mins * 60))
        endsAt = ends
        endTask?.cancel()
        endTask = Task { [weak self] in
            let left = ends.timeIntervalSinceNow
            if left > 0 { try? await Task.sleep(nanoseconds: UInt64(left * 1_000_000_000)) }
            guard !Task.isCancelled, let self else { return }
            self.fadeAndStop(seconds: 30)
        }
    }

    /// Built outside the main actor: the render block runs on the audio thread.
    nonisolated private static func sourceNode(_ v: AmbientVoice, _ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { _, _, frames, abl -> OSStatus in
            let list = UnsafeMutableAudioBufferListPointer(abl)
            if let p = list[0].mData?.assumingMemoryBound(to: Float.self) { v.render(p, Int(frames)) }
            return noErr
        }
    }

    func setSound(_ s: AdultSound) {
        guard playing || paused else { return }
        voice.set(sound: s); current = s
        AmbientAudio.shared.renamed(self)
    }
    func setVolume(_ v: Float) { if playing { voice.set(volume: min(Self.maxVolume, max(0.05, v))) } }

    private func fadeAndStop(seconds: Double) {
        if paused { stop(); return }     // silent already: the timer just ends it
        guard playing else { return }
        fading = true
        voice.fadeOut(seconds: seconds)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((seconds + 0.5) * 1_000_000_000))
            self?.stop()
        }
    }

    func stop() {
        endTask?.cancel(); endTask = nil
        guard playing || paused else { return }
        engine?.pause()
        playing = false; fading = false; endsAt = nil; paused = false
        AmbientAudio.shared.stopped(self)
        if !SermonPlayer.shared.active && !SleepSoundsListener.shared.running {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: AmbientPlayer

    var ambientName: String { tr(current.label) }
    func ambientPause() {
        guard playing else { return }
        engine?.pause()
        playing = false; paused = true
    }
    func ambientResume() -> Bool {
        guard playing || paused, let engine else { return false }
        try? AVAudioSession.sharedInstance().setActive(true)
        guard (try? engine.start()) != nil else { return false }
        playing = true; paused = false
        return true
    }
    func ambientStop() { stop() }
}

/// Android's FallAsleepSoundsCard: pick a sound, how long, how loud; plays with the screen off and fades out.
struct FallAsleepSoundsCard: View {
    @ObservedObject private var player = FallAsleepSounds.shared
    @SealedStorage("fallAsleepSound") private var sound = AdultSound.rain.rawValue
    @SealedStorage("fallAsleepMinutes") private var minutes = 60
    @SealedStorage("fallAsleepVolume") private var volume = 0.5
    @State private var now = Date()
    private let tint = Color(hex: 0x9D7FEA)

    var body: some View {
        let picked = AdultSound(rawValue: sound) ?? .rain
        GlassCard(glow: tint.opacity(0.5)) {
            VStack(alignment: .leading, spacing: 10) {
                T("🎧 Sounds to fall asleep to").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Rain, waves or a soft hum. They keep playing with the screen off and fade out when the timer ends.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                FlowPills(items: AdultSound.allCases.map { ($0.rawValue, $0.emoji + " " + tr($0.label)) }, selected: sound) { id in
                    sound = id
                    if let s = AdultSound(rawValue: id) { player.setSound(s) }
                }
                T("Play for").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                HStack(spacing: 6) {
                    ForEach(FallAsleepSounds.timers, id: \.self) { m in
                        pill(m == FallAsleepSounds.allNightMinutes ? tr("All night") : m < 60 ? "\(m) min" : "\(m / 60) h", selected: minutes == m, tight: true) { minutes = m }
                            .layoutPriority(m == FallAsleepSounds.allNightMinutes ? 1 : 0)
                    }
                }
                T("Volume").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                Slider(value: $volume, in: 0.05...Double(FallAsleepSounds.maxVolume)).tint(tint)
                    .onChange(of: volume) { _, v in player.setVolume(Float(v)) }
                if player.playing {
                    let left = (player.endsAt ?? now).timeIntervalSince(now)
                    D(player.fading || left <= 0 ? tr("Fading out…")
                      : minutes == FallAsleepSounds.allNightMinutes ? tr("Playing · stops by morning")
                      : { let m = max(1, Int(left / 60)); return m < 60 ? tr("Playing · fades out in") + " \(m) min" : tr("Playing · fades out in") + " \(m / 60) h \(m % 60) min" }())
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    pill(tr("Stop"), selected: false) { player.stop() }
                } else {
                    pill("▶ " + tr("Play"), selected: true) { player.start(picked, volume: Float(volume), minutes: minutes) }
                }
                T("Tip: start a sound, then a sleep story. The story plays over it.").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
        .padding(.horizontal, 20).padding(.top, 12)
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { now = $0 }
    }

    private func pill(_ label: String, selected: Bool, tight: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            D(label).font(.hs(tight ? 12 : 13, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, tight ? 4 : 12).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(selected ? tint.opacity(0.28) : HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? tint : HS.gold.opacity(0.22)))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}

/// Wrapping row of selectable pills (Compose FlowRow).
private struct FlowPills: View {
    let items: [(String, String)]
    let selected: String
    let onPick: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.0) { item in
                let on = item.0 == selected
                Button { onPick(item.0) } label: {
                    D(item.1).font(.hs(13, .semibold)).foregroundStyle(HS.text).lineLimit(1)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(on ? Color(hex: 0x9D7FEA).opacity(0.28) : HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color(hex: 0x9D7FEA) : HS.gold.opacity(0.22)))
                }.buttonStyle(.plain)
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height); widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
