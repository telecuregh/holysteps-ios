import Foundation

// ═══════════════════════════════════════════════════════════════════════════════
// Android's instrumental hymns (HymnData.kt, HymnScore.kt, HymnSynth.kt), the same notes and the same sound: old
// public-domain tunes played on the phone with three soft voices and a little room (a harp-like voice for the tune, an
// organ-like pad for the chord, and a low note under it). All of it is generated, so there is nothing to download,
// stream or license. A hymn is rendered once to a WAV file in Caches, then played like any other song.
// ═══════════════════════════════════════════════════════════════════════════════

struct Hymn: Identifiable {
    let id, title, tune, composer, year, key: String
    /// Quarter notes per minute.
    let bpm: Int
    let blurb: String
    let notation: String
    var subtitle: String { "\(tune) · \(composer), \(year)" }

    static let renderVersion = 1

    static let all: [Hymn] = [
        Hymn(id: "amazing_grace", title: "Amazing Grace", tune: "New Britain", composer: "traditional American", year: "1829", key: "G", bpm: 72,
             blurb: "John Newton's words (1779) to a tune sung across America for nearly two centuries.",
             notation: """
             D12 | G24 B6 G6 | B24 A12 | G24 E12 | D24 D12 |
             G24 B6 G6 | B24 A6 B6 | d36- | d12 z12 B12 |
             d24 B6 G6 | B24 A12 | G24 E12 | D24 D12 |
             G24 B4 A4 G4 | B24 A12 | G36- | G24
             """),
        Hymn(id: "abide_with_me", title: "Abide with Me", tune: "Eventide", composer: "William H. Monk", year: "1861", key: "Eb", bpm: 56,
             blurb: "Henry Lyte's evening prayer for God's nearness, written near the end of his life.",
             notation: """
             G12 G6 F6 E12 B12 | c6 B6 B6 A6 G24 |
             G12 A6 B6 c12 B12 | A6 F6 G6 =A6 B24 |
             G12 G6 F6 E12 B12 | B6 _A6 A6 G6 F24 |
             F12 G6 A6 G6 F6 E6 A6 | G12 F12 E24
             """),
        Hymn(id: "joy_to_the_world", title: "Joy to the World", tune: "Antioch", composer: "arr. from G. F. Handel", year: "1836", key: "D", bpm: 100,
             blurb: "Isaac Watts's Psalm 98 hymn, a song of the Lord's coming that isn't only for Christmas.",
             notation: """
             d12 c9 B3 | A18 G6 | F12 E12 | D18 A6 |
             B18 B6 | c18 c6 | d18 d6 | d6 c6 B6 A6 |
             A9 G3 A6 d6 | d6 c6 B6 A6 | A9 G3 F6 F6 | F6 F6 F6 F3 G3 |
             A18 G3 F3 | E6 E6 E6 E3 F3 | G18 F3 E3 | D6 d12 B6 |
             A9 G3 F6 G6 | F12 E12 | D24
             """),
        Hymn(id: "ode_to_joy", title: "Joyful, Joyful, We Adore Thee", tune: "Hymn to Joy", composer: "Ludwig van Beethoven", year: "1824", key: "D", bpm: 96,
             blurb: "Beethoven's theme from his Ninth Symphony, the tune Henry van Dyke's hymn of praise is sung to.",
             notation: """
             F12 F12 G12 A12 | A12 G12 F12 E12 | D12 D12 E12 F12 | F18 E6 E24 |
             F12 F12 G12 A12 | A12 G12 F12 E12 | D12 D12 E12 F12 | E18 D6 D24
             """),
    ]

    var item: MusicItem { MusicItem(id: "hymn:\(id)", title: title, subtitle: subtitle, source: .hymn(id)) }

    /// The length in seconds as rendered.
    var seconds: Double {
        guard let s = try? HymnScore.parse(notation, key: key) else { return 0 }
        return 0.5 + Double(s.totalTicks) * 60 / Double(bpm) / Double(HymnScore.ticksPerQuarter) + 3.5
    }

    private static var dir: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("hymns", isDirectory: true) }
    private static func path(_ id: String) -> URL { dir.appendingPathComponent("\(id)_v\(renderVersion).wav") }

    /// The rendered file if it's been made already (the player asks for this).
    static func cachedFile(_ id: String) -> URL? {
        let u = path(id)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil
    }

    /// The rendered file, made the first time it's asked for (well under a second on a phone).
    func file() async -> URL? {
        let dir = Hymn.dir, url = Hymn.path(id)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let hymn = self
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let samples = try? HymnSynth.render(hymn) else { return nil }
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let tmp = dir.appendingPathComponent("\(hymn.id).tmp")
            guard (try? HymnSynth.wav(samples).write(to: tmp, options: .atomic)) != nil else { return nil }
            try? FileManager.default.removeItem(at: url)
            return (try? FileManager.default.moveItem(at: tmp, to: url)) != nil ? url : nil
        }.value
    }
}

// MARK: - Score

/// Notation, one note after another, separated by spaces:
///   [accidental] letter [octave marks] length      e.g.  G24  ^F12  d6  B,12  z12
///   accidental: ^ sharp, _ flat, = natural   (anything else in the key comes from the key signature)
///   letter:     C D E F G A B = the octave from middle C up; c d e ... = the octave above; , lowers an octave, ' raises
///   length:     in "ticks", 12 to a quarter note
///   z = a rest, a trailing - ties the note to the next one of the same pitch, | marks a bar line.
enum HymnScore {
    static let ticksPerQuarter = 12
    struct Note { let midi, startTick, lengthTicks: Int }
    struct Bar { let startTick, endTick: Int; let notes: [Note] }
    struct Score { let notes: [Note]; let bars: [Bar]; let totalTicks: Int }
    struct Chord { let startTick, endTick, rootPc: Int; let minor: Bool
        var pitchClasses: [Int] { [rootPc, (rootPc + (minor ? 3 : 4)) % 12, (rootPc + 7) % 12] } }
    struct Bad: Error {}

    private static let letters = Array("CDEFGAB")
    private static let naturalPc = [0, 2, 4, 5, 7, 9, 11]
    private static func sig(_ adj: [(Character, Int)]) -> [Int] {
        var a = [Int](repeating: 0, count: 7)
        for (l, d) in adj { if let i = letters.firstIndex(of: l) { a[i] = d } }
        return a
    }
    private static let signatures: [String: [Int]] = [
        "C": sig([]), "G": sig([("F", 1)]), "D": sig([("F", 1), ("C", 1)]), "A": sig([("F", 1), ("C", 1), ("G", 1)]),
        "F": sig([("B", -1)]), "Bb": sig([("B", -1), ("E", -1)]), "Eb": sig([("B", -1), ("E", -1), ("A", -1)]),
        "Ab": sig([("B", -1), ("E", -1), ("A", -1), ("D", -1)]),
    ]
    static func tonic(_ key: String) -> Int {
        ["C": 0, "G": 7, "D": 2, "A": 9, "F": 5, "Bb": 10, "Eb": 3, "Ab": 8][key] ?? 0
    }

    static func parse(_ notation: String, key: String) throws -> Score {
        guard let sig = signatures[key] else { throw Bad() }
        var raw: [(midi: Int, len: Int, tied: Bool)] = []
        var barCuts: [Int] = []
        var rawTick = 0
        for token in notation.split(whereSeparator: { $0.isWhitespace }).map(String.init) where !token.isEmpty {
            if token == "|" { barCuts.append(rawTick); continue }
            var t = Array(token)
            let tied = t.last == "-"
            if tied { t.removeLast() }
            if t.first == "z" {
                guard let len = Int(String(t.dropFirst())), len > 0 else { throw Bad() }
                raw.append((-1, len, false)); rawTick += len; continue
            }
            var i = 0
            var accidental: Int?
            switch t.first ?? " " { case "^": accidental = 1; i += 1; case "_": accidental = -1; i += 1; case "=": accidental = 0; i += 1; default: break }
            guard i < t.count else { throw Bad() }
            let letter = t[i]; i += 1
            guard let idx = letters.firstIndex(of: Character(letter.uppercased())) else { throw Bad() }
            var octave = letter.isLowercase ? 5 : 4
            while i < t.count && (t[i] == "," || t[i] == "'") { octave += t[i] == "'" ? 1 : -1; i += 1 }
            guard let len = Int(String(t[i...])), len > 0 else { throw Bad() }
            raw.append((12 * (octave + 1) + naturalPc[idx] + (accidental ?? sig[idx]), len, tied))
            rawTick += len
        }
        // Join tied notes of the same pitch.
        var joined: [(midi: Int, len: Int, tied: Bool)] = []
        for n in raw {
            if let prev = joined.last, prev.tied, prev.midi == n.midi, n.midi >= 0 {
                joined[joined.count - 1] = (prev.midi, prev.len + n.len, n.tied)
            } else { joined.append(n) }
        }
        var notes: [Note] = []
        var tick = 0
        for n in joined {
            if n.midi >= 0 { notes.append(Note(midi: n.midi, startTick: tick, lengthTicks: n.len)) }
            tick += n.len
        }
        // Bars: split at the bar lines as written (a tied note belongs to the bar where it starts).
        let cuts = Array(Set([0] + barCuts.filter { $0 >= 1 && $0 < tick } + [tick])).sorted()
        var bars: [Bar] = []
        for k in 0..<max(0, cuts.count - 1) where cuts[k + 1] > cuts[k] {
            let a = cuts[k], b = cuts[k + 1]
            bars.append(Bar(startTick: a, endTick: b, notes: notes.filter { $0.startTick >= a && $0.startTick < b }))
        }
        return Score(notes: notes, bars: bars, totalTicks: tick)
    }

    /// Diatonic triads of a major key: semitones above the tonic, whether minor, and a small bias for the common ones.
    private static let degrees: [(Int, Bool, Double)] = [(0, false, 0.08), (7, false, 0.07), (5, false, 0.06), (9, true, 0.04), (2, true, 0.03), (4, true, 0.0)]

    /// One chord for each bar: the diatonic triad that holds the most of the bar's melody. A short pickup bar shares
    /// the chord of the bar after it, and the last bar always rests on the tonic chord.
    static func arrange(_ score: Score, key: String) -> [Chord] {
        let home = Self.tonic(key)
        guard !score.bars.isEmpty else { return [] }
        let barLen = score.bars.map { $0.endTick - $0.startTick }.max() ?? 0
        var windows: [(Int, Int, [Note])] = []
        let pickup = score.bars.count > 1 && (score.bars[0].endTick - score.bars[0].startTick) < barLen / 2
        for (i, b) in score.bars.enumerated() {
            if i == 0 && pickup {
                let next = score.bars[1]
                windows.append((b.startTick, next.endTick, b.notes + next.notes))
            } else if !(i == 1 && pickup) {
                windows.append((b.startTick, b.endTick, b.notes))
            }
        }
        var out: [Chord] = []
        for (wi, w) in windows.enumerated() {
            let (start, end, notes) = w
            if wi == windows.count - 1 { out.append(Chord(startTick: start, endTick: end, rootPc: home, minor: false)); continue }
            let total = Double(max(1, notes.reduce(0) { $0 + $1.lengthTicks }))
            var best: Chord?
            var bestScore = -Double.infinity
            for (semis, minor, bias) in degrees {
                let chord = Chord(startTick: start, endTick: end, rootPc: (home + semis) % 12, minor: minor)
                let pcs = chord.pitchClasses
                var inside = 0.0, outside = 0.0
                for n in notes {
                    let w = Double(n.lengthTicks) * (n.startTick == start ? 1.5 : 1.0)
                    if pcs.contains(n.midi % 12) { inside += w } else { outside += w }
                }
                let s = inside - 0.6 * outside + bias * total
                if s > bestScore + 1e-9 { bestScore = s; best = chord }
            }
            if let best { out.append(best) }
        }
        return out
    }
}

// MARK: - Synth

enum HymnSynth {
    static let sampleRate = 22_050

    private static func midiToHz(_ m: Int) -> Double { 440 * pow(2, Double(m - 69) / 12) }

    /// A sine oscillator that needs one multiply per sample instead of a sin() call.
    private struct Osc {
        let c: Double; var y1: Double; var y2: Double
        init(_ hz: Double, _ sr: Int, phase: Double = 0) {
            c = 2 * cos(2 * .pi * hz / Double(sr))
            y1 = sin(phase - 2 * .pi * hz / Double(sr))
            y2 = sin(phase - 4 * .pi * hz / Double(sr))
        }
        mutating func next() -> Double { let y = c * y1 - y2; y2 = y1; y1 = y; return y }
    }

    /// A harp-like note: bright at first, softening as it rings.
    private static func addTune(_ out: inout [Float], _ midi: Int, _ start: Int, _ length: Int, _ sr: Int, _ level: Double) {
        let hz = midiToHz(midi)
        let partials: [Double] = [1, 2, 3, 4, 5], amps = [1.0, 0.42, 0.20, 0.09, 0.04], taus = [2.4, 1.3, 0.8, 0.5, 0.3]
        let tail = Int(Double(sr) * 0.35), total = length + tail
        var oscs = partials.map { Osc(hz * $0, sr) }
        let k = taus.map { exp(-1 / ($0 * Double(sr))) }
        var env = amps
        let attack = max(1, Int(Double(sr) * 0.012))
        for i in 0..<total {
            let idx = start + i
            if idx >= out.count { break }
            var s = 0.0
            for p in 0..<oscs.count { s += oscs[p].next() * env[p]; env[p] *= k[p] }
            let a = i < attack ? Double(i) / Double(attack) : 1
            // After the written length the note is damped quickly, like lifting a finger.
            let r = i < length ? 1 : exp(-Double(i - length) / (0.09 * Double(sr)))
            out[idx] += Float(s * a * r * level)
        }
    }

    /// A soft organ-like note held for the length plus a gentle release.
    private static func addPad(_ out: inout [Float], _ midi: Int, _ start: Int, _ length: Int, _ sr: Int, _ level: Double, attackSec: Double, releaseSec: Double) {
        let hz = midiToHz(midi)
        let amps = [1.0, 0.45, 0.2, 0.08]
        var oscs = (0..<(amps.count * 2)).map { j -> Osc in
            let p = Double(j / 2 + 1)
            let detune = j % 2 == 0 ? 1.0008 : 0.9992   // two slightly different pitches make it shimmer
            return Osc(hz * p * detune, sr, phase: Double(j) * 0.7)
        }
        let attack = max(1, Int(Double(sr) * attackSec)), release = max(1, Int(Double(sr) * releaseSec))
        for i in 0..<(length + release) {
            let idx = start + i
            if idx >= out.count { break }
            var s = 0.0
            for j in 0..<oscs.count { s += oscs[j].next() * amps[j / 2] }
            let a = i < attack ? Double(i) / Double(attack) : 1
            let r = i < length ? 1 : 1 - Double(i - length) / Double(release)
            out[idx] += Float(s * 0.5 * a * r * level)
        }
    }

    /// A small, fixed room: parallel combs into two all-passes. Deterministic, so a hymn always renders the same.
    private static func addRoom(_ dry: [Float], _ sr: Int, wet: Float) -> [Float] {
        let combMs = [29.7, 37.1, 41.1, 43.7], combFb: [Float] = [0.80, 0.78, 0.76, 0.74]
        var acc = [Float](repeating: 0, count: dry.count)
        for c in 0..<combMs.count {
            let d = Int(combMs[c] * Double(sr) / 1000)
            var buf = [Float](repeating: 0, count: d)
            var p = 0
            for i in 0..<dry.count {
                let y = buf[p]
                buf[p] = dry[i] + y * combFb[c]
                p = p + 1 == d ? 0 : p + 1
                acc[i] += y * 0.25
            }
        }
        for (delayMs, g) in [(5.0, Float(0.7)), (1.7, Float(0.7))] {
            let d = Int(delayMs * Double(sr) / 1000)
            var buf = [Float](repeating: 0, count: d)
            var p = 0
            for i in 0..<acc.count {
                let x = acc[i], y = buf[p]
                let v = -g * x + y
                buf[p] = x + g * v
                p = p + 1 == d ? 0 : p + 1
                acc[i] = v
            }
        }
        return (0..<dry.count).map { dry[$0] + acc[$0] * wet }
    }

    /// Renders a hymn to mono samples in -1...1.
    static func render(_ hymn: Hymn) throws -> [Float] {
        let sr = sampleRate
        let score = try HymnScore.parse(hymn.notation, key: hymn.key)
        let chords = HymnScore.arrange(score, key: hymn.key)
        let perTick = Double(sr) * 60 / Double(hymn.bpm) / Double(HymnScore.ticksPerQuarter)
        let lead = Int(Double(sr) * 0.5), tailRoom = Int(Double(sr) * 3.5)
        var dry = [Float](repeating: 0, count: lead + Int(Double(score.totalTicks) * perTick) + tailRoom)
        for (i, note) in score.notes.enumerated() {
            let start = lead + Int(Double(note.startTick) * perTick), len = Int(Double(note.lengthTicks) * perTick)
            // The tune sits a little above the chords; the closing note gets a gentle swell of extra ring.
            let last = i == score.notes.count - 1
            addTune(&dry, note.midi, start, last ? len + Int(Double(sr) * 1.2) : len, sr, 0.30)
        }
        for (i, chord) in chords.enumerated() {
            let start = lead + Int(Double(chord.startTick) * perTick), end = lead + Int(Double(chord.endTick) * perTick)
            let len = (end - start) + (i == chords.count - 1 ? Int(Double(sr) * 1.6) : Int(Double(sr) * 0.12))
            let root = 48 + ((chord.rootPc - 48 % 12) + 12) % 12          // root in C3..B3
            for m in [root, root + (chord.minor ? 3 : 4), root + 7] { addPad(&dry, m, start, len, sr, 0.085, attackSec: 0.30, releaseSec: 0.45) }
            let bass = 36 + ((chord.rootPc - 36 % 12) + 12) % 12          // bass in C2..B2
            addPad(&dry, bass, start, len, sr, 0.16, attackSec: 0.18, releaseSec: 0.5)
        }
        var out = addRoom(dry, sr, wet: 0.30)
        let peak = out.reduce(Float(0)) { max($0, abs($1)) }
        let gain: Float = peak > 0 ? 0.85 / peak : 1
        // Fade the very start and end so a looped or queued hymn never clicks.
        let fadeIn = Int(Double(sr) * 0.02), fadeOut = Int(Double(sr) * 0.4)
        for i in 0..<out.count {
            var g = gain
            if i < fadeIn { g *= Float(i) / Float(fadeIn) }
            let fromEnd = out.count - 1 - i
            if fromEnd < fadeOut { g *= Float(fromEnd) / Float(fadeOut) }
            out[i] *= g
        }
        return out
    }

    /// 16-bit mono PCM as a WAV file.
    static func wav(_ samples: [Float], sampleRate: Int = sampleRate) -> Data {
        var d = Data(capacity: 44 + samples.count * 2)
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        let dataBytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataBytes); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(dataBytes)
        var pcm = [Int16](repeating: 0, count: samples.count)
        for i in 0..<samples.count { pcm[i] = Int16(max(-32_768, min(32_767, Int(samples[i] * 32_000)))) }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
