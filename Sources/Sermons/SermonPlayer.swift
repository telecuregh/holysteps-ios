import Foundation
import AVFoundation
import MediaPlayer

/// Plays a sermon paragraph by paragraph: the preacher's recording (holysteps.org/voice) where the line was
/// recorded, otherwise the iPhone's own voice, with the words shown as captions. Works with the screen off and
/// shows on the Lock Screen. Sermons Joel recorded play his whole recording, with the script as captions.
@MainActor
final class SermonPlayer: NSObject, ObservableObject {
    static let shared = SermonPlayer()

    @Published private(set) var sermon: Sermon?
    /// What's said, paragraph by paragraph, in the app's language ("" for a pause).
    @Published private(set) var captions: [String] = []
    @Published private(set) var index = 0
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var finished = false
    /// "Preacher" when the recording is playing this line, empty when a line has no recording (nothing is spoken).
    @Published private(set) var reader = ""
    /// Why Joel's recording isn't playing (no plan, offline), shown under the captions; nil when it plays.
    @Published private(set) var note: String?
    /// True when the recording needs a plan, so the player offers "See plans" under the note.
    @Published private(set) var needsPlan = false

    var active: Bool { sermon != nil }
    var progress: Double { captions.isEmpty ? 0 : Double(index) / Double(captions.count) }

    private var segments: [Sermon.Segment] = []
    private var task: Task<Void, Never>?
    private let clip = ClipPlayer()
    private var speaking: CheckedContinuation<Void, Never>?
    private var pack: VoicePacks.Pack?
    private var spanishPack: VoicePacks.Pack?
    @Published var audioError: String?
    private var retryAudio = false
    private var paused = false
    /// Joel's full recording, when the sermon has one (bundled, or on holysteps.org for signed-in accounts).
    private var recording: AVPlayer?
    /// Keeps the decrypting loader alive while its recording plays.
    private var audioLoader: CTRLoader?
    /// The recording's length in seconds while one plays (0 when the lines are played one by one).
    private var recordingDuration: Double = 0

    // MARK: Sleep timer (Android Sanctuary's): 15/30/45/60 minutes, or the end of this sermon, fading out at the end.

    /// When the timer stops playback; nil when off or set to the end of the sermon.
    @Published private(set) var sleepEndsAt: Date?
    /// The timer is set to stop at the end of this sermon or story.
    @Published private(set) var sleepAtEnd = false
    private var sleepTask: Task<Void, Never>?
    /// How long the sound fades before the timer stops it.
    private static let fadeSeconds: Double = 60
    private var volume: Float = 1 { didSet { recording?.volume = volume; clip.volume = volume } }

    override private init() {
        super.init()
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            let began = (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            Task { @MainActor in if began { self?.pause() } }
        }
    }

    // MARK: Control

    func play(_ s: Sermon, from start: Int = 0) {
        MusicPlayer.shared.stop()
        BibleListening.shared.stop()
        if let old = sermon { NightResume.shared.onStopped(old, line: index, lines: segments.count, finished: finished) }
        stopPlayback()
        // "Continue" on the night screen: start where the person fell asleep (Android NightSession.takeStart).
        let start = start == 0 ? (NightResume.shared.takeStart(s.id) ?? 0) : start
        sermon = s
        SermonReflection.noteListen(s.id)
        switch s.group {
        case .weekly, .facing, .books, .seasons: FeatureUse.shared.use("listen_sermon")
        default: FeatureUse.shared.use("listen_" + s.group.rawValue)   // sleep, mind, stories
        }
        // Listening counts the moment it starts (a sleep story is meant to be fallen asleep to).
        ActivityLog.shared.add(s.group == .sleep ? (s.kind == "night" ? .prayerAudio : .sleepStory) : s.group == .mind ? .sleepStory : .sermon)
        segments = s.segments
        captions = segments.map { if case .speech(let t) = $0 { return tr(t) } else { return "" } }
        index = max(0, min(start, max(0, segments.count - 1)))
        finished = false
        paused = false
        pack = nil
        spanishPack = nil
        audioError = nil
        retryAudio = false
        note = nil
        needsPlan = false
        loading = true
        // Sleep sounds with stories (Android NightSession.onSleepStoryBegan): starts listening first, so the
        // session below is set up for playing and listening together.
        if s.group == .sleep { SleepSoundsListener.shared.sleepStoryBegan() }
        activateSession()
        claimControls()
        task = Task { await run(s) }
        LiveActivities.start(.sermon, title: tr(s.group == .sleep ? "Sleep" : s.group == .mind ? "Story" : "Sermon"), liveState(s))
    }

    /// The Lock Screen card: the sermon's title and how far along it is.
    private func liveState(_ s: Sermon) -> HolyStepsActivityAttributes.ContentState {
        .init(headline: tr(s.title), detail: paused ? tr("Paused") : tr("Listening"), endsAt: nil, since: nil,
              progress: Double(index) / Double(max(1, segments.count)), paused: paused)
    }

    func toggle() { playing ? pause() : resume() }

    /// The Lock Screen, Control Center and AirPods controls come to this player (NowPlaying owns them).
    private func claimControls() {
        NowPlaying.shared.claim(self, .init(
            play: { [weak self] in self?.resume() },
            pause: { [weak self] in self?.pause() },
            toggle: { [weak self] in self?.toggle() },
            next: { [weak self] in self?.skip(1) },
            previous: { [weak self] in self?.skip(-1) },
            seek: { [weak self] t in self?.seek(to: t) },
            skip: { [weak self] by in self?.skip(seconds: by) }))
    }

    /// Seconds from the start: the recording moves there; read line by line, the line at that point plays.
    func seek(to t: Double) {
        guard active else { return }
        if let r = recording, recordingDuration > 0 {
            let to = max(0, min(t, recordingDuration - 1))
            r.seek(to: CMTime(seconds: to, preferredTimescale: 600))
            index = captionIndex(at: to / recordingDuration)
            updateNowPlaying(elapsed: to)
        } else {
            let total = estimatedDuration
            guard total > 0 else { return }
            jump(to: captionIndex(at: max(0, min(1, t / total))))
        }
    }

    /// The 15-second buttons: moves through the recording, or a paragraph forward or back when there's none.
    func skip(seconds by: Double) {
        guard active else { return }
        if let r = recording, recordingDuration > 0 { seek(to: r.currentTime().seconds + by) }
        else { skip(by > 0 ? 1 : -1) }
    }

    /// Minutes (15, 30, 45, 60), -1 for the end of this sermon, or 0 for off.
    func setSleepTimer(_ minutes: Int) {
        sleepTask?.cancel(); sleepTask = nil
        sleepEndsAt = nil
        sleepAtEnd = minutes == -1
        volume = 1
        guard minutes > 0 else { return }
        let total = Double(minutes * 60)
        sleepEndsAt = Date().addingTimeInterval(total)
        sleepTask = Task { [weak self] in
            let fade = min(Self.fadeSeconds, total)
            try? await Task.sleep(nanoseconds: UInt64((total - fade) * 1_000_000_000))
            if Task.isCancelled { return }
            await self?.fadeOutAndStop(over: fade)
        }
    }

    /// Lowers the sound step by step over `seconds`, then stops (the volume is back to full for the next sermon).
    private func fadeOutAndStop(over seconds: Double) async {
        let steps = 30
        for i in 1...steps {
            try? await Task.sleep(nanoseconds: UInt64(seconds / Double(steps) * 1_000_000_000))
            if Task.isCancelled { return }
            volume = Float(1 - Double(i) / Double(steps))
        }
        stop()
    }

    private func clearSleepTimer() {
        sleepTask?.cancel(); sleepTask = nil
        sleepEndsAt = nil
        sleepAtEnd = false
        volume = 1
    }

    func pause() {
        guard active, playing else { return }
        paused = true
        playing = false
        clip.pause()
        recording?.pause()
        updateNowPlaying()
        if let s = sermon { LiveActivities.update(liveState(s)) }
    }

    func resume() {
        guard let s = sermon else { return }
        if retryAudio { play(s, from: index); return }
        if finished { play(s); return }
        activateSession()
        if !NowPlaying.shared.owns(self) { claimControls() }
        paused = false
        playing = true
        clip.resume()
        recording?.play()
        updateNowPlaying()
        if let s = sermon { LiveActivities.update(liveState(s)) }
    }

    /// Moves a paragraph forward or back.
    func skip(_ by: Int) { jump(to: index + by) }

    func jump(to i: Int) {
        guard let s = sermon else { return }
        let target = max(0, min(i, segments.count - 1))
        let wasPaused = paused
        stopPlayback()
        index = target
        finished = false
        paused = wasPaused
        task = Task { await run(s, keepPack: true) }
    }

    func stop() {
        if let s = sermon { NightResume.shared.onStopped(s, line: index, lines: segments.count, finished: finished) }
        stopPlayback()
        if sermon != nil { LiveActivities.end() }
        sermon = nil
        captions = []
        clearSleepTimer()
        NowPlaying.shared.release(self)
        // Keep the session while sleep sounds are still listening overnight.
        if !SleepSoundsListener.shared.running {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func stopPlayback() {
        task?.cancel()
        task = nil
        clip.stop()
        recording?.pause()
        recording = nil
        recordingDuration = 0
        audioLoader = nil
        finishSpeaking()
        playing = false
    }

    private func activateSession() {
        // While sleep sounds listen, the story plays through the same play-and-record session instead of
        // replacing it (which would turn the microphone off for the night).
        if SleepSoundsListener.shared.running { try? SleepSoundsListener.configureSession(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    // MARK: The loop

    /// One of the sermon's recorded takes, a different one each time it's played (Android's recordedTakes).
    private func take(_ s: Sermon) -> URL? {
        // A child's space streams nothing (KidsMode): the phone's own voice reads the story. The recordings are English.
        guard !s.recorded.isEmpty, I18n.shared.language == "en", !KidsMode.active else { return nil }
        let k = "sermonTake.\(s.id)"
        let n = UserDefaults.hs.integer(forKey: k)
        let raw = s.recorded[n % s.recorded.count]
        // Every recording comes from holysteps.org, encrypted per file (SermonAudio); none ship as plain files in the app.
        guard let u = URL(string: raw), u.scheme == "https", u.host == "holysteps.org" else { return nil }
        return u
    }

    /// How far through the captions a point in the recording is, by the length of each paragraph.
    private func captionIndex(at fraction: Double) -> Int {
        let w = segments.map { seg -> Double in
            switch seg { case .speech(let t): Double(t.split(whereSeparator: \.isWhitespace).count); case .pause(let n): Double(n) * 2.25 }
        }
        let total = max(1, w.reduce(0, +))
        var acc = 0.0
        for (i, x) in w.enumerated() { acc += x; if acc / total >= fraction { return i } }
        return max(0, w.count - 1)
    }
    private func fraction(at index: Int) -> Double {
        let w = segments.map { seg -> Double in
            switch seg { case .speech(let t): Double(t.split(whereSeparator: \.isWhitespace).count); case .pause(let n): Double(n) * 2.25 }
        }
        let total = max(1, w.reduce(0, +))
        return w.prefix(index).reduce(0, +) / total
    }

    /// Plays Joel's recording from the current paragraph. False when it can't be had (offline, not signed in).
    private func runRecording(_ s: Sermon, _ url: URL) async -> Bool {
        note = nil; needsPlan = false
        let started = Date()
        let asset: AVURLAsset
        if let file = SermonAudio.fileOf(url) {
            // Joel's protected recordings: the key and an encrypted copy from the server, decrypted as it plays.
            switch await SermonAudio.prepare(file) {
            case .ready(let a, let loader): asset = a; audioLoader = loader
            case .failed(let p):
                note = SermonAudio.message(p); needsPlan = (p == .notAllowed)
                if p == .notFound || p == .failed { FeatureUse.shared.problem("sermon_audio", "sermon_\(s.id): \(p == .notFound ? "not_found" : "failed")") }
                return false
            }
        } else {
            var options: [String: Any] = [:]
            if !url.isFileURL {
                var req = URLRequest(url: url)
                await HolyStepsSignIn.authorize(&req)
                if let h = req.allHTTPHeaderFields { options["AVURLAssetHTTPHeaderFieldsKey"] = h }
            }
            asset = AVURLAsset(url: url, options: options)
        }
        guard let duration = try? await asset.load(.duration), duration.seconds > 1, !Task.isCancelled else { return false }
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        player.volume = volume
        recording = player
        recordingDuration = duration.seconds
        let start = fraction(at: index) * duration.seconds
        if start > 1 { await player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
        loading = false
        UsageEvents.slow(UsageLogic.feature(forKey: AppTelemetry.sermonScreen(s)), since: started)   // usage counts: slow to start
        reader = "Joel"
        playing = !paused
        if !paused { player.play() }
        updateNowPlaying()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled || recording !== player { return true }
            if item.status == .failed { recording = nil; return false }
            let t = player.currentTime().seconds
            let i = captionIndex(at: t / duration.seconds)
            if i != index { index = i; updateNowPlaying() }
            // Sleep timer set to the end of the sermon: the last minute fades out.
            if sleepAtEnd { volume = Float(max(0, min(1, (duration.seconds - t) / Self.fadeSeconds))) }
            if t >= duration.seconds - 0.4 { break }
        }
        if Task.isCancelled { return true }
        recording = nil
        UserDefaults.hs.set(UserDefaults.hs.integer(forKey: "sermonTake.\(s.id)") + 1, forKey: "sermonTake.\(s.id)")
        index = max(0, segments.count - 1)
        finished = true
        if let s = sermon { NightResume.shared.onStopped(s, line: index, lines: segments.count, finished: true) }
        LiveActivities.end()
        playing = false
        if s.group != .sleep && s.group != .mind { SermonWeek.shared.markHeard(s.id); ReviewPrompt.positiveMoment() }
        updateNowPlaying()
        if sleepAtEnd { stop() }
        return true
    }

    private func unavailable(_ reason: String) {
        guard !Task.isCancelled else { return }
        loading = false
        playing = false
        paused = false
        retryAudio = true
        audioError = reason
        note = reason
        LiveActivities.end()
        updateNowPlaying()
    }

    private func loadSleep(_ s: Sermon) async -> Bool {
        let localOnly = KidsMode.active
        let spanish = I18n.shared.spanish
        let library = VoicePacks.shared
        func load(_ voice: String, retry: Bool) async -> VoicePacks.Pack? {
            if localOnly { return await library.local(voice: voice, packId: s.packId) }
            return await library.ensure(voice: voice, packId: s.packId, retryAccess: retry)
        }
        let es = spanish ? await load("es_heart", retry: true) : nil
        guard !Task.isCancelled else { return false }
        let denied = spanish && !localOnly ? await library.accessRefused("es_heart", s.packId) : false
        let lines = segments.compactMap { segment -> String? in
            if case .speech(let text) = segment { return text }
            return nil
        }
        let missing = lines.filter { t in
            guard let es else { return true }
            return GraceSessionReader.recordingKey(t, translated: tr(t), has: es.has) == nil
        }
        let en = missing.isEmpty ? nil : await load("af_heart", retry: !denied)
        let refused = localOnly ? false : await library.accessRefused("af_heart", s.packId)
        guard !Task.isCancelled else { return false }
        guard !lines.isEmpty, missing.allSatisfy({ en?.has($0) == true }) else {
            if localOnly { unavailable(tr("Ask a grown-up to download this recording first.")) }
            else if denied || refused { unavailable(tr("We couldn’t confirm your plan. Try again or restore purchases in Plans.")) }
            else { unavailable(tr("Grace's recording couldn't be loaded. Check your connection and try again.")) }
            return false
        }
        spanishPack = es
        pack = en
        retryAudio = false
        audioError = nil
        note = !missing.isEmpty && I18n.shared.language != "en" ? tr("English audio") : nil
        return true
    }

    private func run(_ s: Sermon, keepPack: Bool = false) async {
        let started = Date()
        // A recording uploaded in the admin console in place of this one plays first.
        if !KidsMode.active, let url = VoiceReplacements.url(for: s.id) ?? take(s), await runRecording(s, url) { return }
        if Task.isCancelled { return }
        if s.group == .sleep {
            guard await loadSleep(s) else { return }
        } else if !(keepPack && pack != nil) && I18n.shared.language == "en" && !KidsMode.active {
            // These preacher/Grace recordings are English. Other languages keep translated captions on screen
            // without silently presenting English audio as localized narration.
            pack = await VoicePacks.shared.ensure(voice: s.voice ?? VoicePacks.preacher, packId: s.packId)
            // Not recorded in that voice yet: Grace has every recording, so she reads it rather than nobody.
            if pack == nil && (s.voice ?? VoicePacks.preacher) != "af_heart" {
                pack = await VoicePacks.shared.ensure(voice: "af_heart", packId: s.packId)
            }
        }
        // A child's space: only a story already saved on this phone (downloaded on the grown-up side), never streamed.
        if s.group != .sleep && KidsMode.active && !I18n.shared.spanish {
            pack = await VoicePacks.shared.local(voice: s.voice ?? VoicePacks.preacher, packId: s.packId)
            if pack == nil { pack = await VoicePacks.shared.local(voice: "af_heart", packId: s.packId) }
        }
        if Task.isCancelled { return }
        loading = false
        UsageEvents.slow(UsageLogic.feature(forKey: AppTelemetry.sermonScreen(s)), since: started)   // usage counts: slow to start
        playing = !paused
        updateNowPlaying()
        while index < segments.count {
            while paused && !Task.isCancelled { try? await Task.sleep(nanoseconds: 200_000_000) }
            if Task.isCancelled { return }
            switch segments[index] {
            case .speech(let text):
                if s.group == .sleep {
                    let localized = spanishPack.flatMap { voice in
                        GraceSessionReader.recordingKey(text, translated: tr(text), has: voice.has).flatMap { voice.audio(for: $0) }
                    }
                    reader = "Grace"
                    guard let bytes = localized ?? pack?.audio(for: text), await clip.play(bytes) else {
                        unavailable(tr("This recording couldn’t play. Tap Play to retry."))
                        return
                    }
                } else if I18n.shared.language == "en", let data = pack?.audio(for: text) {
                    reader = s.voice == nil ? tr("Preacher") : "Grace"
                    _ = await clip.play(data)
                } else {
                    reader = ""   // no recording of this line: nothing is spoken
                    await speak(captions[index])
                }
            case .pause(let n):
                var left = Double(n)
                while left > 0 && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    if !paused { left -= 0.25 }
                }
            }
            if Task.isCancelled { return }
            while paused && !Task.isCancelled { try? await Task.sleep(nanoseconds: 200_000_000) }
            if Task.isCancelled { return }
            if index + 1 >= segments.count { break }
            index += 1
            updateNowPlaying()
        }
        finished = true
        if let s = sermon { NightResume.shared.onStopped(s, line: index, lines: segments.count, finished: true) }
        LiveActivities.end()
        playing = false
        if s.group != .sleep && s.group != .mind { SermonWeek.shared.markHeard(s.id); ReviewPrompt.positiveMoment() }
        updateNowPlaying()
        if sleepAtEnd { stop() }
    }

    private func speak(_ text: String) async {
        // A line with no recording is never read by the phone's voice: the caption stays up for a calm reading pace.
        let words = Double(text.split(separator: " ").count)
        try? await Task.sleep(nanoseconds: UInt64(min(14, words / 2.6 + 0.8) * 1_000_000_000))
    }

    private func finishSpeaking() {
        let c = speaking
        speaking = nil
        c?.resume()
    }

    /// Read line by line, the length is estimated from the words (about 2.5 a second) and the pauses.
    private var estimatedDuration: Double {
        segments.reduce(0.0) { acc, seg in
            switch seg {
            case .speech(let t): acc + Double(t.split(whereSeparator: \.isWhitespace).count) / 2.5 + 0.6
            case .pause(let n): acc + Double(n)
            }
        }
    }

    /// The Now Playing card: title, who is speaking, length, how far along, artwork and whether it's playing.
    private func updateNowPlaying(elapsed known: Double? = nil) {
        guard let s = sermon else { return }
        let kind: NowPlaying.Kind = s.group == .sleep ? .sleepStory : (s.group == .mind || s.group == .stories) ? .story : .sermon
        let duration: Double, elapsed: Double
        if let r = recording, recordingDuration > 0 {
            duration = recordingDuration
            elapsed = known ?? r.currentTime().seconds
        } else {
            duration = estimatedDuration
            elapsed = finished ? duration : fraction(at: index) * duration
        }
        let artist = recording != nil ? "Joel" : (s.voice == nil ? tr("Preacher") : "Grace")
        NowPlaying.shared.update(self, kind: kind, title: tr(s.title), artist: artist,
                                 duration: duration, elapsed: elapsed, playing: playing)
    }
}
