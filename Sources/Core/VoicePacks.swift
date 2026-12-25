import Foundation
import CryptoKit
import AVFoundation

/// Human narration recorded with Kokoro, hosted on holysteps.org/voice (ported from Android's VoicePacks.kt).
/// Each sermon, and each of the best-loved KJV chapters, has a small "voice pack": every spoken line as its own MP3,
/// joined into one file, plus a JSON index of where each line sits. A pack is downloaded once, checked against its
/// SHA-256, kept on the phone and works offline. A line with no recording falls back to the phone's own voice.
actor VoicePacks {
    static let shared = VoicePacks()
    static let baseURL = URL(string: "https://holysteps.org/voice")!

    struct Voice: Identifiable, Hashable { let id: String; let name: String; let description: String }
    /// The narrators offered for the Bible (Grace narrates by default).
    static let narrators = [
        Voice(id: "af_heart", name: "Grace", description: "Warm and gentle · American"),
        Voice(id: "am_michael", name: "Michael", description: "Calm and steady · American"),
    ]
    /// The preacher of the weekly sermon.
    static let preacher = "am_onyx"
    static let deviceVoice = "device"

    struct Clip { let offset: Int; let length: Int; let ms: Int }

    final class Pack {
        let voice: String
        let id: String
        let file: URL
        private let clips: [String: Clip]
        private var data: Data?

        init(voice: String, id: String, file: URL, clips: [String: Clip]) {
            self.voice = voice; self.id = id; self.file = file; self.clips = clips
        }

        func has(_ text: String) -> Bool { clips[Narration.key(text)] != nil }

        /// The MP3 bytes of one line, or nil when it wasn't recorded.
        func audio(for text: String) -> Data? {
            guard let c = clips[Narration.key(text)] else { return nil }
            if data == nil { data = try? Data(contentsOf: file, options: .mappedIfSafe) }
            guard let d = data, c.offset >= 0, c.offset + c.length <= d.count else { return nil }
            return d.subdata(in: c.offset..<(c.offset + c.length))
        }
    }

    private struct Entry { let file: String; let json: String; let bytes: Int; let sha256: String }

    private var index: [String: [String: Entry]]?
    private var indexAt = Date.distantPast
    private var failedAt = Date.distantPast
    private var loaded: [String: Pack] = [:]

    private static let safeName = try! NSRegularExpression(pattern: #"^[a-z0-9_]+\.[0-9a-f]{12}\.(pack|json)$"#)
    private static func safe(_ s: String) -> Bool {
        safeName.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    private func dir(_ voice: String) -> URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("voice/\(voice)", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // Narration accepts either verified pass. A stale store pass must not mask an account grant.
    nonisolated static func narrationPass(account: String?, store: String?, retry: Bool) -> String? {
        retry ? (store ?? account) : (account ?? store)
    }

    private func get(_ url: URL, timeout: TimeInterval = 30, retry: Bool = false) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        // Builds before 1.4.46 sent the bare name and no sign-in; the server uses the version to tell them apart.
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        req.setValue("HolySteps-iOS/\(v)", forHTTPHeaderField: "User-Agent")
        // Narration for paid sessions is served with the plan pass (X-HS-Pass): it proves a plan and names no one.
        if url.lastPathComponent != "index.json",
           let pass = Self.narrationPass(account: AccountPass.current, store: EntPass.applePass, retry: retry) {
            req.setValue(pass, forHTTPHeaderField: EntPass.header)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // Paid narration refused to an account without a plan, told apart from a real failure (see ensure).
        if status == 401 || status == 403 { throw URLError(.userAuthenticationRequired) }
        guard status == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    private func loadIndex(force: Bool = false) async -> [String: [String: Entry]]? {
        if !force, let index, Date().timeIntervalSince(indexAt) < 6 * 3600 { return index }
        let cache = dir("").appendingPathComponent("index.json")
        var body: Data?
        if Date().timeIntervalSince(failedAt) > 60 {
            body = try? await get(VoicePacks.baseURL.appendingPathComponent("index.json"), timeout: 15)
            if let b = body { try? b.write(to: cache, options: .atomic); indexAt = Date() } else { failedAt = Date() }
        }
        if body == nil, let index { return index }
        guard let data = body ?? (try? Data(contentsOf: cache)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let voices = root["voices"] as? [String: Any] else { return index }
        var out: [String: [String: Entry]] = [:]
        for (voice, v) in voices {
            guard let packs = (v as? [String: Any])?["packs"] as? [String: [String: Any]] else { continue }
            var m: [String: Entry] = [:]
            for (id, p) in packs {
                guard let file = p["file"] as? String, let json = p["json"] as? String, VoicePacks.safe(file), VoicePacks.safe(json) else { continue }
                m[id] = Entry(file: file, json: json, bytes: (p["bytes"] as? NSNumber)?.intValue ?? 0, sha256: p["sha256"] as? String ?? "")
            }
            out[voice] = m
        }
        index = out
        return out
    }

    /// The voices that have a recording of this pack, in the order given.
    func voices(having packId: String, among order: [String]) async -> [String] {
        guard let idx = await loadIndex() else { return [] }
        return order.filter { idx[$0]?[packId] != nil }
    }

    func isDownloaded(voice: String, packId: String) -> Bool {
        loaded["\(voice)/\(packId)"] != nil || localPair(voice: voice, packId: packId) != nil
    }

    /// The pack only if it is already on this phone: no index, no download, no network at all (Kids mode,
    /// TEEN-CONTRACT §2.7).
    func local(voice: String, packId: String) -> Pack? {
        let key = "\(voice)/\(packId)"
        if let p = loaded[key] { return p }
        guard let pair = localPair(voice: voice, packId: packId), let p = try? readPack(voice: voice, packId: packId, pack: pair.0, json: pair.1) else { return nil }
        loaded[key] = p
        return p
    }

    /// The pack, from the phone or downloaded. Nil when there's no recording or it can't be had (the caller then uses
    /// the phone's voice).
    private var refused = Set<String>()
    func accessRefused(_ voice: String, _ id: String) -> Bool { refused.contains(voice + "/" + id) }

    func ensure(voice: String, packId: String, latest: Bool = false, retryAccess: Bool = true) async -> Pack? {
        let key = "\(voice)/\(packId)"
        refused.remove(key)
        if latest { loaded[key] = nil } else if let p = loaded[key] { return p }
        let d = dir(voice)
        let index = await loadIndex(force: latest)   // latest: ask the server for the newest recording list
        var entry = index?[voice]?[packId]
        // A recording added since the list was last fetched (new chapters, new sessions): ask the server once more.
        if entry == nil, localPair(voice: voice, packId: packId) == nil, Date().timeIntervalSince(indexAt) > 120 {
            entry = await loadIndex(force: true)?[voice]?[packId]
        }
        var serverSide = false
        if let e = entry {
            let pack = d.appendingPathComponent(e.file), json = d.appendingPathComponent(e.json)
            do {
                let p = try await fetch(voice: voice, packId: packId, entry: e, pack: pack, json: json, retry: !retryAccess)
                loaded[key] = p
                // Older recordings of this pack are cleared off the phone.
                for f in (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []
                where f.hasPrefix("\(packId).") && f != e.file && f != e.json {
                    try? FileManager.default.removeItem(at: d.appendingPathComponent(f))
                }
                return p
            } catch {
                if (error as? URLError)?.code == .userAuthenticationRequired {
                    if retryAccess && !Task.isCancelled {
                        await EntPass.refreshFromStore(force: true)
                        guard !Task.isCancelled else { return nil }
                        return await ensure(voice: voice, packId: packId, latest: latest, retryAccess: false)
                    }
                    refused.insert(key)
                }
                // No connection, and paid narration refused to an account without a plan, aren't problems with the app.
                let offline: Set<URLError.Code> = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                                                   .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff, .userAuthenticationRequired]
                if let code = (error as? URLError)?.code { serverSide = !offline.contains(code) } else { serverSide = true }
            }
        }
        if let pair = localPair(voice: voice, packId: packId), let p = try? readPack(voice: voice, packId: packId, pack: pair.0, json: pair.1) {
            loaded[key] = p
            return p
        }
        // Nothing to play although the server answered: tell the team (not recorded yet, or the download failed).
        let indexFresh = Date().timeIntervalSince(indexAt) < 600
        if index != nil, (entry == nil && indexFresh) || (entry != nil && serverSide) {
            FeatureUse.shared.problem(entry == nil ? "voice_missing" : "pack_failed", "\(voice)/\(packId)")
        }
        return nil
    }

    private func localPair(voice: String, packId: String) -> (URL, URL)? {
        let d = dir(voice)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []
        for f in files where f.hasPrefix("\(packId).") && f.hasSuffix(".pack") {
            let json = d.appendingPathComponent(String(f.dropLast(5)) + ".json")
            if FileManager.default.fileExists(atPath: json.path) { return (d.appendingPathComponent(f), json) }
        }
        return nil
    }

    private func fetch(voice: String, packId: String, entry e: Entry, pack: URL, json: URL, retry: Bool) async throws -> Pack {
        let fm = FileManager.default
        let size = (try? fm.attributesOfItem(atPath: pack.path)[.size] as? NSNumber)?.intValue ?? -1
        if size != e.bytes {
            let data = try await get(VoicePacks.baseURL.appendingPathComponent("\(voice)/\(e.file)"), timeout: 120, retry: retry)
            let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            if !e.sha256.isEmpty && hex.lowercased() != e.sha256.lowercased() { throw URLError(.cannotDecodeContentData) }
            try data.write(to: pack, options: .atomic)
            var v = URLResourceValues(); v.isExcludedFromBackup = true; var p = pack; try? p.setResourceValues(v)
        }
        if !fm.fileExists(atPath: json.path) {
            let body = try await get(VoicePacks.baseURL.appendingPathComponent("\(voice)/\(e.json)"), retry: retry)
            guard (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["clips"] != nil else { throw URLError(.cannotParseResponse) }
            try body.write(to: json, options: .atomic)
        }
        return try readPack(voice: voice, packId: packId, pack: pack, json: json)
    }

    private func readPack(voice: String, packId: String, pack: URL, json: URL) throws -> Pack {
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any],
              let clips = root["clips"] as? [String: [NSNumber]] else { throw URLError(.cannotParseResponse) }
        var m: [String: Clip] = [:]
        for (k, a) in clips where a.count >= 3 { m[k] = Clip(offset: a[0].intValue, length: a[1].intValue, ms: a[2].intValue) }
        return Pack(voice: voice, id: packId, file: pack, clips: m)
    }

    /// KJV "Psalms", 23 → "bkjv_psalms_23"; RVES → "brves_psalms_23". Matches the server's Bible pack names
    /// (tools/gen_bible_packs.py).
    static func biblePackId(translation: String = "KJV", book: String, ch: Int) -> String {
        let slug = book.lowercased().replacingOccurrences(of: #"[^a-z0-9]+"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return "\(translation == "RVES" ? "brves" : "b" + translation.lowercased())_\(slug)_\(ch)"
    }

    /// Grace reads the Spanish Bible (es_heart); the English one in the narrator the user picked.
    /// The English Bible is always read by Grace (af_heart), whatever narrator is chosen for prayers and sleep.
    static func bibleVoice(narrator: String, translation: String) -> String { translation == "RVES" ? "es_heart" : "af_heart" }

    /// The KJV chapters the narrators recorded (Android's BibleAudio.RECORDED).
    static let recordedChapters: Set<String> = Set([
        ("Psalms", 23), ("John", 3), ("Psalms", 91), ("Jeremiah", 29), ("Philippians", 4), ("Romans", 8), ("Psalms", 1),
        ("Psalms", 121), ("1 Corinthians", 13), ("Isaiah", 40), ("Proverbs", 3), ("Psalms", 46), ("Matthew", 6),
        ("John", 14), ("Psalms", 139), ("Isaiah", 53), ("Psalms", 27), ("John", 15), ("Romans", 12), ("Psalms", 51),
        ("Psalms", 103), ("Hebrews", 11), ("Luke", 15),
    ].map { "\($0.0)|\($0.1)" })

    /// Any KJV chapter may have a recording: the server's index decides (`ensure` returns nil when it doesn't), so
    /// chapters recorded later play in Grace's voice without an app update.
    static let englishBibles: Set<String> = ["KJV", "ASV", "BBE", "DRC", "WBT", "YLT"]
    static func mayBeRecorded(translation: String) -> Bool { englishBibles.contains(translation) || translation == "RVES" || translation == AncientWritings.id }

    static func isRecorded(translation: String, book: String, ch: Int) -> Bool {
        englishBibles.contains(translation)
    }
}

/// Plays one MP3 clip to its end (an AVAudioPlayer per line, like Android's MediaPlayer per clip).

@MainActor
final class ClipPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var done: CheckedContinuation<Bool, Never>?

    var isPlaying: Bool { player?.isPlaying ?? false }
    /// 0...1; kept for the next clip too (the sleep timer's fade-out).
    var volume: Float = 1 { didSet { player?.volume = volume } }

    /// Plays the clip; returns false if it couldn't play. Returns when it ends or is stopped.
    func play(_ data: Data, rate requested: Float? = nil) async -> Bool {
        // The Bible reader passes its own speed; every other recorded voice uses the pace chosen in Profile.
        let rate = requested ?? VoicePace.current
        stop()
        guard let p = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.mp3.rawValue) else { return false }
        p.delegate = self
        p.enableRate = rate != 1.0
        p.rate = rate
        p.volume = volume
        player = p
        return await withCheckedContinuation { cont in
            done = cont
            if !p.play() { finish(false) }
        }
    }

    func pause() { player?.pause() }
    func resume() { player?.play() }

    func stop() {
        player?.stop()
        player = nil
        finish(false)
    }

    private func finish(_ ok: Bool) {
        let c = done
        done = nil
        c?.resume(returning: ok)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard player === self.player else { return }
            self.player = nil
            self.finish(flag)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            guard player === self.player else { return }
            self.player = nil
            self.finish(false)
        }
    }
}
