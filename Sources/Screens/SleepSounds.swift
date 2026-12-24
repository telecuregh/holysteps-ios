import SwiftUI
import AVFoundation
import UIKit

/// Sleep sounds overnight (Android data/SleepSounds.kt, audio/SleepSoundsService.kt, ui/screens/SleepSoundsCard.kt).
/// The iPhone's microphone listens on the nightstand and counts coughs, snoring, sleep talking and loud noises. Each
/// tenth of a second becomes three numbers (loudness, how "hissy" it is, and how much is low rumble) in memory; the
/// audio itself is dropped right away. Kept per night: counts, a loudness line per minute and a short event log
/// (time, kind, duration, how loud). Never audio. Nothing is uploaded.
///
/// How it decides, like the established sleep-sound apps: a sound counts only when it rises clearly above an adaptive
/// noise floor (the room's own fan/air hum, which the floor follows), lasts long enough to be more than a click, and
/// has the shape of the kind it's counted as.
enum SleepSounds {
    static let frameMs = 100
    /// Longest night recorded; the listener stops by itself after this.
    static let maxHours = 12
    /// Minutes in a row with no noise or cough (snoring allowed) that count as settled.
    static let settleMinutes = 20

    /// One tenth of a second of sound, reduced to three numbers.
    struct Frame { let db: Double; let zcr: Double; let lowRatio: Double }

    /// Float samples (-1...1) at any rate into a [Frame]: loudness in dBFS, zero-crossing rate (scaled to what it
    /// would be at Android's 16 kHz, which the thresholds were tuned on), and the share of energy below ~500 Hz.
    static func frameOf(_ buf: [Float], sampleRate: Double) -> Frame {
        let n = buf.count
        guard n > 1 else { return Frame(db: -100, zcr: 0, lowRatio: 0) }
        let alpha = 1 - exp(-2 * Double.pi * 500 / sampleRate)     // one-pole low-pass, ~500 Hz (0.178 at 16 kHz)
        var sumSq = 0.0, lowSq = 0.0, y = 0.0, crossings = 0
        var prevPos = buf[0] >= 0
        for i in 0..<n {
            let x = Double(buf[i])
            sumSq += x * x
            y += alpha * (x - y)
            lowSq += y * y
            let pos = buf[i] >= 0
            if i > 0 && pos != prevPos { crossings += 1 }
            prevPos = pos
        }
        let rms = (sumSq / Double(n)).squareRoot()
        let db = rms < 1.0 / 32768 ? -100 : 20 * log10(rms)
        let zcr = min(1, Double(crossings) / Double(n - 1) * sampleRate / 16_000)
        return Frame(db: db, zcr: zcr, lowRatio: sumSq > 0 ? min(1, max(0, lowSq / sumSq)) : 0)
    }

    /// Stored by name, so new kinds only ever go at the end.
    enum Kind: String, Codable { case COUGH, SNORE, WHEEZE, NOISE, TALK, LOUD }

    /// Over the noise floor needed to open an event, and to keep it going.
    static let openDb = 10.0
    static let holdDb = 6.0
    /// A noise this far over the floor (a door, a dog, a car alarm) is logged as a loud noise, not just counted.
    static let loudDb = 25.0
    /// Shorter than this, a sound is a click and isn't counted at all.
    static let minEventMs = 200
    /// Speech pieces closer than this belong to the same bit of talking.
    static let talkJoinMs: Int64 = 1_500
    /// Talking shorter than this in total (a murmur, a sigh) counts as a noise.
    static let talkMinMs = 1_000

    static func noiseKind(_ peakOverFloorDb: Double) -> Kind { peakOverFloorDb >= loudDb ? .LOUD : .NOISE }

    /// A cough lasts this long at most (the whole event, from rising over the floor to fading back).
    static let coughMaxMs = 1_000
    /// A cough reaches its loudest within this time of starting: a sudden burst.
    static let coughAttackMs = 200
    static let coughPeakDb = 15.0
    /// A cough's average zero-crossing rate is at least this. Snoring is only ever below it, so the shapes can't overlap.
    static let coughMinZcr = 0.10

    /// Whether a finished sound event is a cough, from its time-domain shape only: how long the whole event lasted (it
    /// ends when the sound fades, so its length varies), how fast it rose to its peak, how loud the peak was, and its
    /// zero-crossing rate. Same rule as Android's SleepSounds.isCough.
    ///
    /// Patent design-around P3 (Hyfe US 12,004,851, audit report 11 §3.5): the cough decision never looks at how the
    /// sound's energy is spread across frequencies (the "share below 500 Hz" test it used to have is gone), and it never
    /// cuts a fixed-length snippet to classify. Don't add a spectral, spectrogram or learned cough classifier without a
    /// new patent check. Nights saved before the change keep their counts; the rule applies to new nights.
    static func isCough(durationMs: Int, attackMs: Int, peakOverFloorDb: Double, zcr: Double) -> Bool {
        (100...coughMaxMs).contains(durationMs) && attackMs <= coughAttackMs && peakOverFloorDb >= coughPeakDb && zcr >= coughMinZcr
    }

    /// One detected sound. floorDb is the room's level (dBFS) at the time; peakOverFloorDb how far above it it rose.
    struct Event: Codable, Equatable, Hashable {
        var kind: Kind; var atMs: Int64; var durationMs: Int; var peakOverFloorDb: Double; var floorDb: Double = 0
    }

    /// What the person chose to count. Something switched off isn't counted at all, not even as "other sounds".
    /// Wheezing is listened for but not yet counted (still being calibrated), so it stays off.
    struct Tracking: Codable, Equatable {
        var coughs = true, snoring = true, wheezing = false, talking = true
        func keeps(_ k: Kind) -> Bool {
            switch k {
            case .COUGH: coughs
            case .SNORE: snoring
            case .WHEEZE: wheezing
            case .TALK: talking
            case .NOISE, .LOUD: true
            }
        }
    }

    /// Listens frame by frame. Loud stretches stand out from a slowly rising noise floor; each one is sorted by its
    /// shape: a cough is short, sudden and hissy (see isCough); a snore is low and comes back in a rhythm every few seconds;
    /// talking is mid-pitched, rises and falls with syllables, and runs on for a second or more; anything else is a
    /// noise (a loud one when it is far above the floor). Frames heard while the app's own story is speaking are
    /// skipped, and so are the gaps when the listener rests to save battery (pause).
    final class Detector {
        let startMs: Int64
        let tracking: Tracking
        private var floor = Double.nan
        private var inEvent = false
        private var evStart: Int64 = 0
        private var evFrames = 0
        private var evPeak = -200.0
        private var evPeakFrame = 0
        private var evZcr = 0.0, evLow = 0.0, evSwing = 0.0
        private var evPrevDb = Double.nan
        private var evFloor = 0.0
        private var below = 0
        private var pendingTalk: Event?
        private var lastSnoreCandidateMs: Int64 = -1
        private var pendingSnore: Event?
        private(set) var events: [Event] = []
        /// The loudest tenth of a second in each minute, in dB over the floor (0 when quiet).
        private(set) var minuteLevels: [Int] = []
        private(set) var lastMs: Int64
        private(set) var heardFrames: Int64 = 0
        /// When the last sound of any kind ended (or startMs); the battery saver listens fully again after one.
        private(set) var lastEventEndMs: Int64
        var floorDb: Double { floor }

        init(startMs: Int64, tracking: Tracking = Tracking()) {
            self.startMs = startMs; self.tracking = tracking; lastMs = startMs; lastEventEndMs = startMs
        }

        /// Listening rests for a while (battery saver): close any open sound so it isn't stretched across the gap.
        func pause(_ tMs: Int64) { lastMs = tMs; if inEvent { endEvent() } }

        func feed(_ tMs: Int64, _ f: Frame, ownAudioPlaying: Bool = false) {
            lastMs = tMs
            let minute = Int((tMs - startMs) / 60_000)
            while minuteLevels.count <= minute && minuteLevels.count < SleepSounds.maxHours * 60 { minuteLevels.append(0) }
            if ownAudioPlaying { if inEvent { endEvent() }; return }
            heardFrames += 1
            if floor.isNaN { floor = f.db }
            let over = f.db - floor
            if minute < minuteLevels.count { minuteLevels[minute] = max(minuteLevels[minute], min(60, max(0, Int(over)))) }
            if !inEvent {
                if let p = pendingTalk, tMs - (p.atMs + Int64(p.durationMs)) > SleepSounds.talkJoinMs { flushTalk() }
                if over >= SleepSounds.openDb {
                    inEvent = true; evStart = tMs; evFrames = 0; evPeak = -200; evPeakFrame = 0; evZcr = 0; evLow = 0; below = 0
                    evSwing = 0; evPrevDb = .nan; evFloor = floor
                } else {
                    // The floor follows quiet down at once, and rises slowly (about 6 dB a minute) with a fan or rain.
                    floor = f.db < floor ? f.db : floor + 0.01
                    return
                }
            }
            if over >= SleepSounds.holdDb {
                below = 0
                evFrames += 1
                if over > evPeak { evPeak = over; evPeakFrame = evFrames }
                evZcr += f.zcr; evLow += f.lowRatio
                if !evPrevDb.isNaN { evSwing += abs(f.db - evPrevDb) }
                evPrevDb = f.db
                if evFrames * SleepSounds.frameMs >= 8_000 { endEvent() }    // a long sound: close it so the floor can catch up
            } else {
                below += 1
                if below >= 2 { endEvent() }
            }
        }

        private func endEvent() {
            inEvent = false
            guard evFrames > 0 else { return }
            lastEventEndMs = lastMs
            let dur = evFrames * SleepSounds.frameMs
            let zcr = evZcr / Double(evFrames), low = evLow / Double(evFrames)
            let attackMs = (evPeakFrame - 1) * SleepSounds.frameMs
            // Average change in loudness from one tenth of a second to the next: speech rises and falls with
            // syllables (several dB), while a fan, rain or a passing car changes smoothly.
            let swing = evFrames > 1 ? evSwing / Double(evFrames - 1) : 0
            let cough = SleepSounds.isCough(durationMs: dur, attackMs: attackMs, peakOverFloorDb: evPeak, zcr: zcr)
            let snoreLike = !cough && (300...3000).contains(dur) && low >= 0.6 && zcr < 0.1
            let speechy = !cough && !snoreLike && (300...8_000).contains(dur) && (0.2...0.75).contains(low) && (0.03...0.3).contains(zcr) && swing >= 2.5
            if !speechy { flushTalk() }
            if cough {
                events.append(Event(kind: .COUGH, atMs: evStart, durationMs: dur, peakOverFloorDb: evPeak, floorDb: evFloor))
            } else if speechy {
                if var p = pendingTalk, evStart - (p.atMs + Int64(p.durationMs)) <= SleepSounds.talkJoinMs {
                    p.durationMs = Int(evStart + Int64(dur) - p.atMs); p.peakOverFloorDb = max(p.peakOverFloorDb, evPeak)
                    pendingTalk = p
                } else {
                    flushTalk()
                    pendingTalk = Event(kind: .TALK, atMs: evStart, durationMs: dur, peakOverFloorDb: evPeak, floorDb: evFloor)
                }
            } else if dur < SleepSounds.minEventMs && evPeak < SleepSounds.loudDb {
                // a click or a tap: not worth counting
            } else if snoreLike {
                let gap: Int64 = lastSnoreCandidateMs < 0 ? -1 : evStart - lastSnoreCandidateMs
                if (1_500...10_000).contains(gap) {
                    if var p = pendingSnore { p.kind = .SNORE; events.append(p) }
                    pendingSnore = nil
                    events.append(Event(kind: .SNORE, atMs: evStart, durationMs: dur, peakOverFloorDb: evPeak, floorDb: evFloor))
                } else {
                    if var p = pendingSnore { p.kind = SleepSounds.noiseKind(p.peakOverFloorDb); events.append(p) }
                    pendingSnore = Event(kind: .NOISE, atMs: evStart, durationMs: dur, peakOverFloorDb: evPeak, floorDb: evFloor)
                }
                lastSnoreCandidateMs = evStart
            } else {
                events.append(Event(kind: SleepSounds.noiseKind(evPeak), atMs: evStart, durationMs: dur, peakOverFloorDb: evPeak, floorDb: evFloor))
            }
        }

        /// Talking that has stopped is counted as talking if it went on long enough, else as a noise.
        private func flushTalk() {
            guard var p = pendingTalk else { return }
            pendingTalk = nil
            if p.durationMs < SleepSounds.talkMinMs { p.kind = SleepSounds.noiseKind(p.peakOverFloorDb) }
            events.append(p)
        }

        func finish(endMs: Int64? = nil) -> Night {
            if inEvent { endEvent() }
            flushTalk()
            if var p = pendingSnore { p.kind = SleepSounds.noiseKind(p.peakOverFloorDb); events.append(p) }
            pendingSnore = nil
            return SleepSounds.summarize(startMs: startMs, endMs: endMs ?? lastMs, all: events, minuteLevels: minuteLevels,
                                         heardMs: heardFrames * Int64(SleepSounds.frameMs), tracking: tracking)
        }

        /// Counts so far, for the card while listening.
        func live() -> Night { SleepSounds.summarize(startMs: startMs, endMs: lastMs, all: events, minuteLevels: [], heardMs: heardFrames * Int64(SleepSounds.frameMs), tracking: tracking) }
    }

    // MARK: Battery saver

    /// Always listen fully for this long after starting (falling asleep is when most sounds happen).
    static let saverGraceMs: Int64 = 30 * 60_000
    /// On battery, after this long with no sound at all, listen in short windows instead of all the time.
    static let saverAfterQuietMs: Int64 = 10 * 60_000
    static let saverPeriodMs: Int64 = 60_000
    static let saverOnMs: Int64 = 30_000

    /// Whether to listen at nowMs. Plugged in: always. On battery: always for the first half hour and within ten
    /// minutes of the last sound; otherwise half of each minute, and full listening comes straight back with the
    /// first sound heard.
    static func listenNow(nowMs: Int64, startMs: Int64, lastSoundMs: Int64, charging: Bool) -> Bool {
        if charging { return true }
        if nowMs - startMs < saverGraceMs { return true }
        if nowMs - lastSoundMs < saverAfterQuietMs { return true }
        let m = (nowMs - startMs) % saverPeriodMs
        return (m < 0 ? m + saverPeriodMs : m) < saverOnMs
    }

    /// First minute from which settleMinutes pass with no cough or noise (snoring is fine): "settled by".
    static func settledAt(startMs: Int64, endMs: Int64, events: [Event]) -> Int64? {
        let disturbing = Set(events.filter { $0.kind != .SNORE }.map { Int(($0.atMs - startMs) / 60_000) })
        let total = Int((endMs - startMs) / 60_000)
        var run = 0
        for m in 0..<max(0, total) {
            if disturbing.contains(m) { run = 0 } else { run += 1 }
            if run >= settleMinutes { return startMs + Int64(m - settleMinutes + 1) * 60_000 }
        }
        return nil
    }

    static func summarize(startMs: Int64, endMs: Int64, all: [Event], minuteLevels: [Int], heardMs: Int64, tracking: Tracking = Tracking()) -> Night {
        let events = all.filter { tracking.keeps($0.kind) }
        let coughs = events.filter { $0.kind == .COUGH }
        let snoreMinutes = Set(events.filter { $0.kind == .SNORE }.map { ($0.atMs - startMs) / 60_000 }).count
        var seen = Set<Int>()
        let coughMinutes = coughs.map { Int(($0.atMs - startMs) / 60_000) }.filter { seen.insert($0).inserted }
        return Night(startMs: startMs, endMs: endMs, coughs: coughs.count, snoreMinutes: snoreMinutes,
                     noises: events.filter { $0.kind == .NOISE || $0.kind == .LOUD }.count,
                     settledAtMs: settledAt(startMs: startMs, endMs: endMs, events: events), heardMinutes: Int(heardMs / 60_000),
                     coughMinutes: Array(coughMinutes.prefix(300)), minuteLevels: Array(minuteLevels.prefix(maxHours * 60)),
                     countedCoughs: tracking.coughs, countedSnoring: tracking.snoring,
                     snores: events.filter { $0.kind == .SNORE }.count, wheezes: events.filter { $0.kind == .WHEEZE }.count,
                     countedWheezing: tracking.wheezing, talks: events.filter { $0.kind == .TALK }.count,
                     loudNoises: events.filter { $0.kind == .LOUD }.count, countedTalking: tracking.talking, log: eventLog(events))
    }

    /// Most entries kept in one night's event log.
    static let maxLog = 200
    /// Snores closer together than this are one stretch of snoring in the log.
    static let snoreJoinMs: Int64 = 60_000

    /// The night's event log for the morning summary: coughs, talking, loud noises and wheezes one by one, snoring as
    /// stretches, small noises left out (they're only counted). Levels rounded to whole dB. Chronological; past
    /// maxLog, the loudest are kept.
    static func eventLog(_ events: [Event]) -> [Event] {
        var out: [Event] = []
        var snore: Event?
        for e in events.sorted(by: { $0.atMs < $1.atMs }) {
            switch e.kind {
            case .NOISE: break
            case .SNORE:
                if var s = snore, e.atMs - (s.atMs + Int64(s.durationMs)) <= snoreJoinMs {
                    s.durationMs = Int(e.atMs + Int64(e.durationMs) - s.atMs); s.peakOverFloorDb = max(s.peakOverFloorDb, e.peakOverFloorDb)
                    snore = s
                } else {
                    if let s = snore { out.append(s) }
                    snore = e
                }
            default: out.append(e)
            }
        }
        if let s = snore { out.append(s) }
        let rounded = out.map { e -> Event in var r = e; r.peakOverFloorDb = e.peakOverFloorDb.rounded(); r.floorDb = e.floorDb.rounded(); return r }
        if rounded.count <= maxLog { return rounded.sorted { $0.atMs < $1.atMs } }
        return Array(rounded.sorted { $0.peakOverFloorDb > $1.peakOverFloorDb }.prefix(maxLog)).sorted { $0.atMs < $1.atMs }
    }

    /// One night's summary: counts and a loudness line, never audio.
    struct Night: Codable, Equatable {
        var startMs: Int64, endMs: Int64
        var coughs: Int, snoreMinutes: Int, noises: Int
        var settledAtMs: Int64?
        var heardMinutes: Int
        var coughMinutes: [Int] = []
        var minuteLevels: [Int] = []
        /// False when the person had this switched off that night (so 0 means "not counted", not "none").
        var countedCoughs = true
        var countedSnoring = true
        var snores = 0
        var wheezes = 0
        var countedWheezing = false
        var talks = 0
        var loudNoises = 0
        var countedTalking = true
        /// Time, kind, duration and level of each sound worth listing (see eventLog). Never audio.
        var log: [Event] = []
        /// Short clips saved on this phone for this night, only if the person turned saving on (off by default).
        var clips: [Clip]? = nil
        var minutes: Int { max(0, Int((endMs - startMs) / 60_000)) }
    }

    /// A few seconds of saved audio for one cough or snore, kept on the phone so the person can play it back.
    struct Clip: Codable, Equatable, Hashable { var kind: Kind; var atMs: Int64; var file: String }
    /// Most saved clips kept across all nights; the oldest files are deleted first.
    static let maxClips = 60
    /// 100 ms frames of recent audio held in memory for a saved clip (~6 seconds around each sound).
    static let clipFrames = 60

    static let maxNights = 60
    /// Nights shorter than this (a test, a mistaken start) aren't kept.
    static let minMinutes = 60

    struct Notes { let lines: [String]; let seeDoctor: String? }

    /// Plain observations about the latest night against the ones before it. The doctor line is the general advice
    /// health services give (a cough lasting three weeks, loud snoring most nights); it never names a condition.
    static func notes(_ nights: [Night]) -> Notes {
        guard let last = nights.last else { return Notes(lines: [], seeDoctor: nil) }
        let before = Array(nights.dropLast().suffix(14))
        var lines: [String] = []
        let coughBefore = before.filter(\.countedCoughs), snoreBefore = before.filter(\.countedSnoring)
        if last.countedCoughs && coughBefore.count >= 3 {
            let usual = coughBefore.map(\.coughs).sorted()[coughBefore.count / 2]
            if last.coughs >= 5 && last.coughs >= usual * 2 + 3 { lines.append(tr("You coughed more than usual last night") + " (\(last.coughs); " + tr("usually about") + " \(usual)).") }
            else if last.coughs + 3 <= usual { lines.append(tr("Fewer coughs than usual last night.")) }
        }
        if last.countedSnoring && snoreBefore.count >= 3 {
            let usual = snoreBefore.map(\.snoreMinutes).sorted()[snoreBefore.count / 2]
            if last.snoreMinutes >= usual + 30 { lines.append(tr("More snoring than usual") + " (" + tr("about") + " \(last.snoreMinutes) min).") }
        }
        let coughStreak = nights.suffix(21).reversed().prefix { $0.countedCoughs && $0.coughs >= 5 }.count
        let loudSnoreNights = nights.suffix(7).filter { $0.countedSnoring && $0.snoreMinutes >= 60 }.count
        let doctor: String? = coughStreak >= 21
            ? "You've coughed through the night for three weeks. A cough that lasts more than three weeks is worth checking with a doctor."
            : (loudSnoreNights >= 5 && nights.count >= 7
               ? "You've snored for an hour or more on most nights this week. Regular loud snoring, especially with gasping or daytime sleepiness, is worth mentioning to a doctor."
               : nil)
        return Notes(lines: lines, seeDoctor: doctor)
    }
}

// MARK: - Keeping the nights and the choices (on this phone only)

enum SleepSoundStore {
    private static let nightsKey = "sleepSoundNights", trackingKey = "sleepSoundTracking", autoKey = "sleepAutoListen"

    static func load() -> [SleepSounds.Night] {
        guard let d = UserDefaults.hs.data(forKey: nightsKey), let n = try? JSONDecoder().decode([SleepSounds.Night].self, from: d) else { return [] }
        return n.sorted { $0.startMs < $1.startMs }
    }
    static func save(_ nights: [SleepSounds.Night]) {
        if let d = try? JSONEncoder().encode(Array(nights.suffix(SleepSounds.maxNights))) { UserDefaults.hs.set(d, forKey: nightsKey) }
    }
    static var tracking: SleepSounds.Tracking {
        get { UserDefaults.hs.data(forKey: trackingKey).flatMap { try? JSONDecoder().decode(SleepSounds.Tracking.self, from: $0) } ?? .init() }
        set { if let d = try? JSONEncoder().encode(newValue) { UserDefaults.hs.set(d, forKey: trackingKey) } }
    }
    /// Start listening when a sleep story starts at night. Opt-in.
    static var autoListen: Bool {
        get { UserDefaults.hs.bool(forKey: autoKey) }
        set { UserDefaults.hs.set(newValue, forKey: autoKey) }
    }
    /// Save a few seconds of each cough or snore to play back. Off by default; files stay on this phone only.
    static var saveClips: Bool {
        get { UserDefaults.hs.bool(forKey: "sleepSaveClips") }
        set { UserDefaults.hs.set(newValue, forKey: "sleepSaveClips") }
    }
    /// Folder for the clips: in Application Support, left out of iCloud and computer backups so it never leaves the phone.
    static var clipsDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent("sleep_clips", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var v = URLResourceValues(); v.isExcludedFromBackup = true; try? dir.setResourceValues(v)
        }
        return dir
    }
    static func clipURL(_ c: SleepSounds.Clip) -> URL { clipsDir.appendingPathComponent(c.file) }
    static func deleteAllClipFiles() {
        for f in (try? FileManager.default.contentsOfDirectory(at: clipsDir, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
    }
    static var micAllowed: Bool { AVAudioSession.sharedInstance().recordPermission == .granted }
}

// MARK: - The overnight listener

/// Does the sound work off the main thread: turns the microphone's buffers into frames and feeds the detector.
/// Touched only on its own queue.
private final class SleepSoundProcessor {
    let queue = DispatchQueue(label: "com.holysteps.sleepsounds", qos: .utility)
    private(set) var detector: SleepSounds.Detector
    private var pending: [Float] = []
    private var sampleRate: Double = 16_000
    var ownAudioPlaying = false
    var charging = true
    var saveClips = false
    private var ring: [[Float]] = []
    private var lastEvent = 0
    private(set) var clips: [SleepSounds.Clip] = []

    init(startMs: Int64, tracking: SleepSounds.Tracking) { detector = SleepSounds.Detector(startMs: startMs, tracking: tracking) }

    func setRate(_ r: Double) { sampleRate = r }

    func process(_ samples: [Float]) {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if !SleepSounds.listenNow(nowMs: now, startMs: detector.startMs, lastSoundMs: detector.lastEventEndMs, charging: charging) {
            // Resting half of each quiet minute on battery: no frames are worked out at all.
            pending.removeAll(keepingCapacity: true)
            detector.pause(now)
            return
        }
        pending.append(contentsOf: samples)
        let per = max(1, Int(sampleRate / 10))
        var offset = 0
        var frames: [[Float]] = []
        while pending.count - offset >= per { frames.append(Array(pending[offset..<offset + per])); offset += per }
        pending.removeFirst(offset)
        for (i, f) in frames.enumerated() {
            if saveClips && !ownAudioPlaying {
                ring.append(f)
                if ring.count > SleepSounds.clipFrames { ring.removeFirst(ring.count - SleepSounds.clipFrames) }
            }
            detector.feed(now - Int64((frames.count - 1 - i) * SleepSounds.frameMs), SleepSounds.frameOf(f, sampleRate: sampleRate), ownAudioPlaying: ownAudioPlaying)
            // A new event just landed: if it's a cough or snore the person counts, write the rolling window to a clip.
            if saveClips && detector.events.count > lastEvent {
                for e in detector.events[lastEvent...] where (e.kind == .COUGH || e.kind == .SNORE) && detector.tracking.keeps(e.kind)
                    && !clips.contains(where: { $0.atMs == e.atMs && $0.kind == e.kind }) {
                    if let c = capture(e) { clips.append(c) }
                }
                lastEvent = detector.events.count
            }
        }
    }

    /// Copies the in-memory window to a 16-bit mono WAV on the phone and keeps only the newest maxClips files.
    private func capture(_ e: SleepSounds.Event) -> SleepSounds.Clip? {
        let samples = ring.flatMap { $0 }
        guard samples.count >= Int(sampleRate) else { return nil }     // under ~1 second isn't worth saving
        let name = "\(e.kind.rawValue)_\(e.atMs).wav"
        let url = SleepSoundStore.clipsDir.appendingPathComponent(name)
        var data = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { data.append(contentsOf: $0) } }
        let rate = UInt32(sampleRate), byteLen = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); u32(36 + byteLen); data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(byteLen)
        for x in samples { u16(UInt16(bitPattern: Int16(max(-32768, min(32767, (x * 32767).rounded()))))) }
        // Recorded at night with the phone locked: complete protection can't create a file then, so every clip was
        // lost. Sealed with this phone's bg key instead (SealedFile), readable after the first unlock, never in the clear.
        guard (try? SealedFile.write(data, to: url, .bg)) != nil else { return nil }
        let files = ((try? FileManager.default.contentsOfDirectory(at: SleepSoundStore.clipsDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .sorted { ((try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
        for f in files.dropFirst(SleepSounds.maxClips) { try? FileManager.default.removeItem(at: f) }
        return SleepSounds.Clip(kind: e.kind, atMs: e.atMs, file: name)
    }
}

@MainActor
final class SleepSoundsListener: ObservableObject {
    static let shared = SleepSoundsListener()

    @Published private(set) var running = false
    @Published private(set) var startMs: Int64 = 0
    @Published private(set) var live: SleepSounds.Night?
    @Published private(set) var error: String?
    /// Saving clips tonight, and how many so far.
    @Published private(set) var saving = false
    @Published private(set) var savedClips = 0
    @Published var saveClips = SleepSoundStore.saveClips { didSet { SleepSoundStore.saveClips = saveClips } }
    @Published private(set) var nights: [SleepSounds.Night] = SleepSoundStore.load()
    @Published var tracking = SleepSoundStore.tracking { didSet { SleepSoundStore.tracking = tracking } }
    @Published var autoListen = SleepSoundStore.autoListen { didSet { SleepSoundStore.autoListen = autoListen } }

    private var engine: AVAudioEngine?
    private var processor: SleepSoundProcessor?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// Starts listening tonight. The microphone must already be allowed (SleepMicRequest asks with its reason first).
    func start() {
        guard !running else { return }
        error = nil
        guard SleepSoundStore.micAllowed else {
            error = "HolySteps needs the microphone to listen for sounds overnight. Allow it in Settings › HolySteps › Microphone."
            return
        }
        let s = Int64(Date().timeIntervalSince1970 * 1000)
        let p = SleepSoundProcessor(startMs: s, tracking: tracking)
        p.saveClips = SleepSoundStore.saveClips
        saving = p.saveClips
        processor = p
        startMs = s
        guard startEngine() else { processor = nil; return }
        running = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { SleepSoundsListener.shared.tick() }
        }
        let nc = NotificationCenter.default
        observers = [
            // Another player changed the audio setup (or a call ended): listen again with the new one.
            nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { SleepSoundsListener.shared.restartEngine() }
            },
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { n in
                let ended = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
                if ended { MainActor.assumeIsolated { SleepSoundsListener.shared.restartEngine() } }
            },
        ]
        tick()
    }

    /// Recording works alongside the app's own sleep story: play-and-record, mixed, out of the speaker.
    static func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
    }

    private func startEngine() -> Bool {
        do {
            try Self.configureSession()
            let e = AVAudioEngine()
            let input = e.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                error = "The microphone isn't available right now. Try again in a moment."
                return false
            }
            guard let p = processor else { return false }
            p.queue.async { p.setRate(format.sampleRate) }
            Self.installTap(input, format, p)
            e.prepare()
            try e.start()
            engine = e
            return true
        } catch {
            self.error = "Listening didn't start. Check that the microphone is allowed for HolySteps, then try again."
            return false
        }
    }

    /// Built outside the main actor: the tap block runs on the audio thread.
    nonisolated private static func installTap(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ p: SleepSoundProcessor) {
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buf, _ in
            guard let ch = buf.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
            p.queue.async { p.process(samples) }
        }
    }

    private func restartEngine() {
        guard running else { return }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        if !startEngine() { error = "Listening paused: another app or call is using the audio. Open HolySteps to carry on." }
        else { error = nil }
    }

    private func tick() {
        guard running, let p = processor else { return }
        let own = SermonPlayer.shared.playing
        let state = UIDevice.current.batteryState
        let charging = state == .charging || state == .full || state == .unknown
        let (snapshot, saved): (SleepSounds.Night, Int) = p.queue.sync {
            p.ownAudioPlaying = own
            p.charging = charging
            return (p.detector.live(), p.clips.count)
        }
        live = snapshot
        savedClips = saved
        if Int64(Date().timeIntervalSince1970 * 1000) - startMs >= Int64(SleepSounds.maxHours) * 3_600_000 { stop() }
    }

    /// "I'm awake": stops listening and keeps the night if it was long enough.
    func stop() {
        guard running else { return }
        running = false
        timer?.invalidate(); timer = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        if let p = processor {
            let end = Int64(Date().timeIntervalSince1970 * 1000)
            var night = p.queue.sync { p.detector.finish(endMs: end) }
            let clips = p.queue.sync { p.clips }.filter { night.countedCoughs || $0.kind != .COUGH }
            if !clips.isEmpty { night.clips = Array(clips.suffix(SleepSounds.maxClips)) }
            if night.minutes >= SleepSounds.minMinutes {
                nights = (nights + [night]).suffix(SleepSounds.maxNights).map { $0 }
                SleepSoundStore.save(nights)
            }
        }
        processor = nil
        live = nil
        if !SermonPlayer.shared.active { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }

    func clear() { nights = []; SleepSoundStore.save([]); SleepSoundStore.deleteAllClipFiles() }

    /// Deletes one saved clip file and drops it from every kept night.
    func deleteClip(_ c: SleepSounds.Clip) {
        try? FileManager.default.removeItem(at: SleepSoundStore.clipURL(c))
        nights = nights.map { n in var m = n; m.clips = n.clips?.filter { $0 != c }; return m }
        SleepSoundStore.save(nights)
    }
    /// Deletes every saved clip file, keeping the nights' counts.
    func clearClips() {
        SleepSoundStore.deleteAllClipFiles()
        nights = nights.map { n in var m = n; m.clips = nil; return m }
        SleepSoundStore.save(nights)
    }

    /// A sleep story just started: listen too if the person turned that on, the microphone is allowed and it's night
    /// (Android NightSession.onSleepStoryBegan).
    func sleepStoryBegan() {
        guard autoListen, SleepSoundStore.micAllowed, !running else { return }
        guard NightResume.isNight() else { return }
        start()
    }
}

// MARK: - Asking for the microphone, with the reason first

/// The explanation shown before iOS's microphone prompt for overnight sleep sounds (Android SLEEP_MIC_RATIONALE).
let sleepMicRationale = "To log snoring, sleep talking and loud noises overnight, HolySteps listens with the microphone while you sleep. Sound is turned into times and loudness levels on your phone and then discarded: nothing is recorded, uploaded or shared. You can stop it at any time from the Sleep screen."

/// Explains first, then shows iOS's prompt. Calls back with true at once if the microphone is already allowed.
struct SleepMicRequest: ViewModifier {
    @Binding var asking: Bool
    let onResult: (Bool) -> Void
    @State private var explain = false

    func body(content: Content) -> some View {
        content
            .onChange(of: asking) { on in
                guard on else { return }
                asking = false
                switch AVAudioSession.sharedInstance().recordPermission {
                case .granted: onResult(true)
                case .denied: onResult(false)
                default: explain = true
                }
            }
            .alert(tr("Listen while you sleep?"), isPresented: $explain) {
                Button(tr("Continue")) {
                    AVAudioSession.sharedInstance().requestRecordPermission { ok in DispatchQueue.main.async { onResult(ok) } }
                }
                Button(tr("Not now"), role: .cancel) { onResult(false) }
            } message: { Text(tr(sleepMicRationale)) }
    }
}

extension View {
    func sleepMicRequest(_ asking: Binding<Bool>, onResult: @escaping (Bool) -> Void) -> some View {
        modifier(SleepMicRequest(asking: asking, onResult: onResult))
    }
}

// MARK: - The card on the Sleep screen

private let nightTint = Color(hex: 0x818CF8)

/// Start before bed, phone on the nightstand. Last night's counts are free; how it compares with your usual nights
/// comes with sleep and heart insights (Feature.wearableInsights). The doctor note always shows when it applies.
struct SleepSoundsCard: View {
    @ObservedObject private var listener = SleepSoundsListener.shared
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.openURL) private var openURL
    @State private var feedback: String?
    @State private var askToStart = false
    @State private var askForAuto = false
    @State private var paywall = false
    @State private var confirmClear = false
    @State private var showAll = false
    @State private var confirmClips = false
    @StateObject private var clipPlayer = ClipPlayback()

    private static let denied = "HolySteps needs the microphone to listen for sounds overnight. Allow it in Settings › HolySteps › Microphone."

    var body: some View { FirstUseConsentGate(area: .sleepsounds) {
        GlassCard(glow: nightTint.opacity(0.5)) {
            VStack(alignment: .leading, spacing: 8) {
                T("🎙️ Sleep sounds").font(.hs(15, .bold)).foregroundStyle(HS.text)
                if listener.running {
                    let l = listener.live
                    D(tr("Listening since") + " " + time(listener.startMs) + ". " + counts(l, about: false)
                      + (listener.saving && listener.savedClips > 0 ? " · \(listener.savedClips) " + tr("saved") : ""))
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if let e = listener.error { T(e).font(.hs(12)).foregroundStyle(Color(hex: 0xFBBF24)) }
                    pill("I'm awake, stop listening") { listener.stop() }
                } else {
                    D(tr("Put your phone on the nightstand, plugged in, and HolySteps logs the sounds you choose through the night, plus any loud noises.") + " " +
                      tr(listener.saveClips ? "A few seconds of each cough or snore are saved on your phone so you can play them back. They never leave your phone."
                         : "Nothing is recorded: sound is turned into times and loudness levels on your phone and never saved or sent."))
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    toggle("Count coughing", $listener.tracking.coughs)
                    toggle("Count snoring", $listener.tracking.snoring)
                    toggle("Count sleep talking", $listener.tracking.talking)
                    toggle("Start with a sleep story at night", Binding(get: { listener.autoListen }, set: { on in
                        if on { askForAuto = true } else { listener.autoListen = false }
                    }))
                    toggle("Save recordings I can play back", $listener.saveClips)
                    T("Wheezing — being calibrated against real recordings, not counted yet.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    if !listener.tracking.coughs && !listener.tracking.snoring && !listener.tracking.talking {
                        T("With all three off, HolySteps only notes how loud the night was, loud noises, and when it went quiet.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    if let msg = listener.error ?? feedback {
                        T(msg).font(.hs(12)).foregroundStyle(Color(hex: 0xFBBF24))
                        Button { openURL(URL(string: UIApplication.openSettingsURLString)!) } label: {
                            T("Open settings").font(.hs(13, .semibold)).foregroundStyle(HS.readable(0x818CF8)).frame(minHeight: 36)
                        }.buttonStyle(.plain)
                    }
                    pill("Start listening tonight") { feedback = nil; askToStart = true }
                }

                if let last = listener.nights.last, !listener.running { lastNight(last) }

                T("For your own awareness, not a medical test. It can't tell whose cough it is if someone sleeps beside you.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 4)
            }
        }
        .padding(.horizontal, 20).padding(.top, 12)
        .sleepMicRequest($askToStart) { ok in
            if ok { listener.start(); if listener.running { feedback = nil } } else { feedback = Self.denied }
        }
        .sleepMicRequest($askForAuto) { ok in listener.autoListen = ok; if !ok { feedback = Self.denied } }
        .sheet(isPresented: $paywall) { PlansView(feature: .wearableInsights) }
    } }

    @ViewBuilder private func lastNight(_ last: SleepSounds.Night) -> some View {
        let nights = listener.nights
        VStack(alignment: .leading, spacing: 6) {
            D(day(last.startMs) + " · " + time(last.startMs) + " " + tr("to") + " " + time(last.endMs) + " (\(last.minutes / 60)h \(last.minutes % 60)m)")
                .font(.hs(13, .semibold)).foregroundStyle(HS.text)
            D(counts(last, about: true) + (last.settledAtMs.map { "\n" + tr("Quiet and settled from about") + " " + time($0) } ?? ""))
                .font(.hs(13)).foregroundStyle(HS.textSecondary)
            if !last.minuteLevels.isEmpty { loudnessLine(last) }
            if !last.log.isEmpty { eventLog(last) }
            recordings(last)
            let notes = SleepSounds.notes(nights)
            if account.canUse(.wearableInsights) {
                ForEach(notes.lines, id: \.self) { D("• " + $0).font(.hs(13)).foregroundStyle(HS.textSecondary) }
            } else if nights.count >= 2 {
                Button { paywall = true } label: {
                    T("👑 See how each night compares with your usual").font(.hs(13, .semibold)).foregroundStyle(Color(hex: 0xFBBF24)).frame(minHeight: 36)
                }.buttonStyle(.plain)
            }
            if let d = notes.seeDoctor { T(d).font(.hs(12)).foregroundStyle(Color(hex: 0xFCA5A5)) }
            Button {
                if confirmClear { listener.clear(); confirmClear = false } else { confirmClear = true }
            } label: {
                T(confirmClear ? "Tap again to delete all sleep-sound nights (this can't be undone)" : "Clear sleep-sound history")
                    .font(.hs(11)).foregroundStyle(confirmClear ? Color(hex: 0xFCA5A5) : HS.textMuted).frame(minHeight: 32)
            }.buttonStyle(.plain)
        }
        .padding(.top, 8)
    }

    /// Saved clips for the night, on this phone only: tap to hear, delete one or all (Android's Recordings list).
    @ViewBuilder private func recordings(_ n: SleepSounds.Night) -> some View {
        let clips = (n.clips ?? []).filter { FileManager.default.fileExists(atPath: SleepSoundStore.clipURL($0).path) }.sorted { $0.atMs < $1.atMs }
        if !clips.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                D("🎧 " + tr("Recordings") + " · \(clips.count) (" + tr("on this phone only") + ")").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T("Tap to hear exactly what was counted.").font(.hs(11)).foregroundStyle(HS.textMuted)
                ForEach(clips, id: \.self) { c in
                    HStack(spacing: 10) {
                        Button { clipPlayer.toggle(c) } label: {
                            D(clipPlayer.playing == c ? "⏹" : "▶").font(.scaled(14)).foregroundStyle(HS.text)
                                .frame(width: 34, height: 34).background(RoundedRectangle(cornerRadius: 10).fill(nightTint.opacity(0.22)))
                        }.buttonStyle(.plain)
                        D(tr(c.kind == .COUGH ? "Cough" : c.kind == .SNORE ? "Snore" : c.kind == .WHEEZE ? "Wheeze" : "Sound") + " · " + time(c.atMs))
                            .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        Spacer()
                        Button { if clipPlayer.playing == c { clipPlayer.stop() }; listener.deleteClip(c) } label: {
                            Image(systemName: "trash").font(.scaled(13)).padding(6)
                        }.buttonStyle(.plain).accessibilityLabel(Text(tr("Delete")))
                    }
                }
                Button {
                    if confirmClips { clipPlayer.stop(); listener.clearClips(); confirmClips = false } else { confirmClips = true }
                } label: {
                    T(confirmClips ? "Tap again to delete all recordings" : "Delete all recordings")
                        .font(.hs(11)).foregroundStyle(confirmClips ? Color(hex: 0xFCA5A5) : HS.textMuted).frame(minHeight: 32)
                }.buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
    }

    /// The morning summary's list of what was heard: when, what, for how long, and how loud. Collapsed to 6 rows.
    @ViewBuilder private func eventLog(_ n: SleepSounds.Night) -> some View {
        let rows = showAll ? n.log : Array(n.log.prefix(6))
        VStack(alignment: .leading, spacing: 3) {
            D("🕒 " + tr("What was heard") + " · \(n.log.count)").font(.hs(13, .semibold)).foregroundStyle(HS.text)
            T("Times and loudness only. No sound was kept for this list.").font(.hs(11)).foregroundStyle(HS.textMuted)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, e in
                let kl = Self.kindLabel(e.kind)
                HStack(spacing: 6) {
                    Text(kl.0).font(.scaled(13)).frame(width: 24, alignment: .leading)
                    D(tr(kl.1) + " · " + time(e.atMs)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    Spacer()
                    D(Self.duration(e.durationMs) + " · " + tr(Self.loudness(e.peakOverFloorDb))).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            if n.log.count > 6 {
                Button { showAll.toggle() } label: {
                    D(showAll ? tr("Show less") : tr("Show all") + " \(n.log.count)").font(.hs(12, .semibold)).foregroundStyle(HS.readable(0x818CF8)).frame(minHeight: 32)
                }.buttonStyle(.plain)
            }
        }
        .padding(.top, 6)
    }

    static func kindLabel(_ k: SleepSounds.Kind) -> (String, String) {
        switch k {
        case .COUGH: ("😮‍💨", "Cough")
        case .SNORE: ("😴", "Snoring")
        case .TALK: ("💬", "Talking")
        case .LOUD: ("🔊", "Loud noise")
        case .WHEEZE: ("🌬️", "Wheeze")
        case .NOISE: ("·", "Sound")
        }
    }
    static func duration(_ ms: Int) -> String { ms < 60_000 ? "\(max(1, (ms + 500) / 1000)) s" : "\((ms + 30_000) / 60_000) min" }
    /// dB over the room's own level, in words: how much it stood out, not an absolute sound level.
    static func loudness(_ over: Double) -> String { over >= SleepSounds.loudDb ? "very loud" : over >= 18 ? "loud" : "soft" }

    /// Only what was counted that night: a switched-off sound shows nothing rather than a misleading 0.
    private func counts(_ n: SleepSounds.Night?, about: Bool) -> String {
        let t = listener.tracking
        let coughsOn = n?.countedCoughs ?? t.coughs, snoreOn = n?.countedSnoring ?? t.snoring, talkOn = n?.countedTalking ?? t.talking
        var parts: [String] = []
        if coughsOn { parts.append(tr("Coughs") + " \(n?.coughs ?? 0)") }
        if snoreOn {
            let snores = n?.snores ?? 0
            parts.append(tr(about ? "snoring about" : "snoring") + " \(n?.snoreMinutes ?? 0) min" + (snores > 0 ? " (\(snores) " + tr("times") + ")" : ""))
        }
        if talkOn { parts.append(tr("talking") + " \(n?.talks ?? 0)") }
        let loud = n?.loudNoises ?? 0
        parts.append(tr("other sounds") + " \(n?.noises ?? 0)" + (loud > 0 ? " (\(loud) " + tr("loud") + ")" : ""))
        let s = parts.joined(separator: " · ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    /// The night as a line of loudness per minute, coughs marked in red.
    private func loudnessLine(_ n: SleepSounds.Night) -> some View {
        let levels = n.minuteLevels, coughs = Set(n.coughMinutes)
        return Canvas { ctx, size in
            let w = size.width / CGFloat(max(1, levels.count))
            for (i, v) in levels.enumerated() {
                let h = min(1, max(0.02, CGFloat(v) / 40)) * size.height
                ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: size.height - h, width: max(1, w), height: h)),
                         with: .color(coughs.contains(i) ? Color(hex: 0xF87171) : nightTint.opacity(0.7)))
            }
        }
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 8).fill(HS.overlay(0.04)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel(Text(n.countedCoughs ? tr("Loudness through the night") + ", \(n.coughs) " + tr("coughs marked") : tr("Loudness through the night")))
    }

    private func toggle(_ label: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { T(label).font(.hs(14)).foregroundStyle(HS.text) }.tint(nightTint)
    }

    private func pill(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            T(label).font(.hs(13, .bold)).foregroundStyle(Color(hex: 0x1E1B4B))
                .padding(.horizontal, 18).padding(.vertical, 10).frame(minHeight: 44)
                .background(Capsule().fill(nightTint))
        }
        .buttonStyle(.plain).padding(.top, 4)
    }

    private func time(_ ms: Int64) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.hour().minute().locale(I18n.shared.locale))
    }
    private func day(_ ms: Int64) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(I18n.shared.locale))
    }
}

// MARK: - Continue a sleep story (Android NightSession resume)

/// Fall asleep part-way through a sleep story and the night screen offers "Continue …" from where it stopped, for
/// three days. A story stopped within two lines of its end counts as heard. A story started after midnight belongs
/// to the night before. Only at night (8 PM–5 AM, Android's BedtimeDnd.isNight).
@MainActor
final class NightResume: ObservableObject {
    static let shared = NightResume()
    struct Resume: Codable, Equatable { let id: String; let title: String; let line: Int; let lines: Int; let day: String }
    private static let key = "nightResume", nearEndLines = 2, keepDays = 3

    @Published private(set) var resume: Resume?
    /// Set when "Continue" is tapped; the player starts from that line once.
    private var armed: Resume?

    private init() {
        if let d = UserDefaults.hs.data(forKey: Self.key), let r = try? JSONDecoder().decode(Resume.self, from: d), Self.fresh(r) { resume = r }
    }

    static func isNight(_ d: Date = Date()) -> Bool { let h = Calendar.current.component(.hour, from: d); return h >= 20 || h < 5 }

    private static let fmt: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f }()
    private static func fresh(_ r: Resume) -> Bool {
        guard let day = fmt.date(from: r.day), let limit = Calendar.current.date(byAdding: .day, value: -keepDays, to: Calendar.current.startOfDay(for: Date())) else { return false }
        return day >= limit
    }

    /// The player stopped a sleep story at line of lines (finished: heard to the end).
    func onStopped(_ s: Sermon, line: Int, lines: Int, finished: Bool) {
        guard s.group == .sleep else { return }
        let now = Date()
        if !finished && lines > 0 && line >= 1 && line < lines - Self.nearEndLines && Self.isNight(now) {
            let c = Calendar.current
            let d = c.component(.hour, from: now) < 5 ? (c.date(byAdding: .day, value: -1, to: now) ?? now) : now
            let r = Resume(id: s.id, title: s.title, line: line, lines: lines, day: Self.fmt.string(from: d))
            resume = r
            if let data = try? JSONEncoder().encode(r) { UserDefaults.hs.set(data, forKey: Self.key) }
        } else if resume?.id == s.id {
            clear()     // heard to the end this time
        }
    }

    func clear() { resume = nil; UserDefaults.hs.removeObject(forKey: Self.key) }

    /// "Continue" was tapped: arm the line and hand back the story to open.
    func arm() -> Sermon? { guard let r = resume else { return nil }; armed = r; return SleepLibrary.byId(r.id) }

    /// The player asks where to start a story: the armed line once, else nil.
    func takeStart(_ id: String) -> Int? {
        guard let a = armed else { return nil }
        armed = nil
        return a.id == id ? a.line : nil
    }
}

/// Plays one saved clip at a time; tapping the one that's playing stops it.
@MainActor
final class ClipPlayback: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: SleepSounds.Clip?
    private var player: AVAudioPlayer?

    func toggle(_ c: SleepSounds.Clip) {
        if playing == c { stop(); return }
        stop()
        if !SleepSoundsListener.shared.running && !SermonPlayer.shared.active {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        guard let d = SealedFile.read(SleepSoundStore.clipURL(c), migrateAs: .bg), let p = try? AVAudioPlayer(data: d) else { return }
        p.delegate = self
        p.play()
        player = p; playing = c
    }
    func stop() { player?.stop(); player = nil; playing = nil }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.player = nil; self.playing = nil }
    }
}
