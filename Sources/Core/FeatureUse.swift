import Foundation
import SwiftUI

/// Android's FeatureUse.kt: which parts of HolySteps get opened, and the problems the app runs into, so the team can see
/// what to fix.
///
/// Nothing at all unless the console's "Usage analytics & monitoring" switch is on (app-config flag "usage_analytics").
/// Then, as the privacy policy says:
///  - Everyone: counts and problem codes are sent with no sign-in and no device id, so they can't be tied to anyone; and
///    while the app is open, which screen is showing, with a random code made at each launch (the console's live view).
///  - The per-account timeline that people could share with their sign-in was removed on Dec 9 2026 ("subpoena-free"):
///    nothing here is ever sent with a sign-in, and a timeline shared before is deleted on the server once.
/// Never anything a person writes, prays or logs: only screen names, times, counts and problem codes.
///
/// Called from anywhere (views, actors, players), so it keeps its own lock instead of living on the main actor.
final class FeatureUse: @unchecked Sendable {
    static let shared = FeatureUse()
    static let flag = "usage_analytics"

    private let lock = NSLock()
    private let d = UserDefaults.standard
    private var counts: [String: Int]
    private var problems: [[String: String]]
    /// People who share: (screen, time in ms) not yet sent.
    private var events: [(k: String, t: Int64)]
    private var lastSeen: [String: Date] = [:]
    private var sending = false
    /// A new random code each time the app starts: the live view counts people with it, never names them.
    private let session = UUID().uuidString
    private var current = ""
    private var lastPingAt = Date.distantPast
    private var lastPingKey = ""
    private var heartbeat: Task<Void, Never>?

    private init() {
        counts = (d.dictionary(forKey: "featureUse.counts") as? [String: Int]) ?? [:]
        problems = (d.array(forKey: "featureUse.problems") as? [[String: String]]) ?? []
        events = ((d.array(forKey: "featureUse.events") as? [[String: Any]]) ?? []).compactMap { e -> (k: String, t: Int64)? in
            guard let k = e["k"] as? String, let t = (e["t"] as? NSNumber)?.int64Value else { return nil }
            return (k: k, t: t)
        }
        // Anyone who shared their timeline with their account before: ask the server once to delete it, and keep only
        // anonymous counts from now on.
        if d.bool(forKey: "featureUse.share") { d.set(false, forKey: "featureUse.share"); d.set(true, forKey: "featureUse.forgetPending") }
        events = []
        if d.bool(forKey: "featureUse.forgetPending") { Task { await self.forget() } }
    }

    var flagOn: Bool { d.bool(forKey: "featureUse.flag") }

    /// Always anonymous now (Dec 9 2026, "subpoena-free"): nothing is ever sent with a sign-in, so there is no
    /// per-account timeline to keep. Someone who shared before has it deleted on the server once (see init).
    var shareChoice: Bool? { false }

    private static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    /// The console's switch, read from app-config. Off: nothing is kept or sent, and anything waiting is dropped.
    func setFlag(_ on: Bool) {
        d.set(on, forKey: "featureUse.flag")
        guard !on else { return }
        lock.withLock { counts = [:]; problems = []; events = [] }
        save()
    }

    /// Sharing with an account no longer exists; kept for callers. Always stays anonymous.
    func setShare(_ on: Bool) {
        d.set(false, forKey: "featureUse.share")
        lock.withLock { events = [] }
        save()
    }

    /// One use of a feature: a screen by its name ("Bible Quiz" counts as bible_quiz), a tab, or a kind of listening.
    func use(_ name: String) {
        guard flagOn, !KidsMode.active else { return }
        let key = Self.key(name)
        guard !key.isEmpty else { return }
        let now = Date()
        let sharing = shareChoice == true
        let counted: Bool = lock.withLock {
            // The same screen showing again within a minute (coming back from a screen it opened) isn't a new visit.
            if let t = lastSeen[key], now.timeIntervalSince(t) < 60 { return false }
            lastSeen[key] = now
            if counts.count < 80 || counts[key] != nil { counts[key, default: 0] += 1 }
            if sharing { note(key, Int64(now.timeIntervalSince1970 * 1000)) }
            if !key.hasPrefix("listen_") { current = key }
            return true
        }
        guard counted else { return }
        save()
        if !key.hasPrefix("listen_") { ping(heartbeatTick: false) }
        if sharing { maybeFlush() }
    }

    /// One timeline entry (people who share); the same thing twice within two seconds is one. Call with the lock held.
    private func note(_ k: String, _ t: Int64) {
        if let last = events.last, last.k == k, t - last.t < 2_000 { return }
        events.append((k: k, t: t))
        if events.count > 300 { events.removeFirst(events.count - 300) }
    }

    /// The app came to the front: "opened the app" on the timeline, and the live view hears from it every ~2 minutes.
    func appForeground() {
        guard flagOn else { return }
        if shareChoice == true { lock.withLock { note("app_open", Self.nowMs()) }; save() }
        let old = lock.withLock { () -> Task<Void, Never>? in let h = heartbeat; heartbeat = nil; return h }
        old?.cancel()
        let task = Task { [weak self] in
            while !Task.isCancelled {
                self?.ping(heartbeatTick: true)
                self?.maybeFlush()
                try? await Task.sleep(nanoseconds: 110_000_000_000)
            }
        }
        lock.withLock { heartbeat = task }
    }

    /// The app went to the background: "closed the app", leave the live view, and send what's waiting.
    func appBackground() {
        let old = lock.withLock { () -> Task<Void, Never>? in let h = heartbeat; heartbeat = nil; return h }
        old?.cancel()
        guard flagOn else { return }
        if shareChoice == true { lock.withLock { note("app_close", Self.nowMs()) }; save() }
        let s = session
        Task { _ = await Self.post("/holysteps/api/usage/live", ["s": s, "leave": true], token: nil) }
        lock.withLock { lastPingAt = .distantPast; lastPingKey = "" }
        flush()
    }

    /// Tells the live view which screen is open: when it changes (at most every 15 s) and every ~2 minutes.
    private func ping(heartbeatTick: Bool) {
        if KidsMode.active { return }
        guard flagOn else { return }
        let now = Date()
        let next: String? = lock.withLock {
            let key = current.isEmpty ? "home" : current
            let due = heartbeatTick ? now.timeIntervalSince(lastPingAt) >= 105 : (key != lastPingKey && now.timeIntervalSince(lastPingAt) >= 15)
            guard due else { return nil }
            lastPingAt = now; lastPingKey = key
            return key
        }
        guard let k = next else { return }
        let s = session
        Task { _ = await Self.post("/holysteps/api/usage/live", ["s": s, "k": k, "p": "ios"], token: nil) }
    }

    /// People who share: their timeline goes up about once a minute while they use the app.
    private func maybeFlush() {
        guard flagOn, shareChoice == true else { return }
        let pending = lock.withLock { !events.isEmpty }
        if pending && Date().timeIntervalSince1970 - d.double(forKey: "featureUse.sentAt") >= 60 { flush() }
    }

    /// Something went wrong that the person can't fix themselves: narration that isn't recorded, audio that won't play.
    /// [kind] is a code (voice_missing, pack_failed, audio_failed, sermon_audio); [detail] names the content, never
    /// anything the person wrote.
    func problem(_ kind: String, _ detail: String = "") {
        guard flagOn, !KidsMode.active else { return }
        let item = ["kind": kind, "detail": String(detail.prefix(160))]
        let added: Bool = lock.withLock {
            guard problems.count < 20, problems.filter({ $0 == item }).count < 2 else { return false }
            problems.append(item)
            return true
        }
        if added { save() }
    }

    /// "Bible Quiz" → bible_quiz: lowercase letters, digits and underscores, as the server keeps them.
    static func key(_ s: String) -> String {
        var out = ""
        for ch in s.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { out.append(ch) }
            else if !out.hasSuffix("_") { out.append("_") }
        }
        return String(out.trimmingCharacters(in: CharacterSet(charactersIn: "_")).prefix(40))
    }

    /// Sends what's waiting: people who share about once a minute, everyone else at most every 30 minutes (sooner when
    /// a problem is waiting). Called as the app goes to the background, and while it's open for people who share.
    func flush() {
        guard flagOn, !KidsMode.active else { return }
        let sharing = shareChoice == true
        let snap: (counts: [String: Int], problems: [[String: String]], events: [(k: String, t: Int64)])? = lock.withLock {
            guard !sending else { return nil }
            let ev = sharing ? events : []
            if counts.isEmpty && problems.isEmpty && ev.isEmpty { return nil }
            let gap: Double = sharing ? 30 : 30 * 60
            if problems.isEmpty && Date().timeIntervalSince1970 - d.double(forKey: "featureUse.sentAt") < gap { return nil }
            sending = true
            return (counts: counts, problems: problems, events: ev)
        }
        guard let snap else { return }
        Task {
            defer { self.lock.withLock { self.sending = false } }
            var token: String?
            if sharing { token = await AccountStore.shared.token() }
            var body: [String: Any] = [
                "features": snap.counts, "problems": snap.problems, "share": token != nil, "platform": "ios",
                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            ]
            if token != nil { body["events"] = snap.events.map { ["k": $0.k, "t": NSNumber(value: $0.t)] as [String: Any] } }
            guard let (status, data) = await Self.post("/holysteps/api/usage", body, token: token), (200..<300).contains(status) else { return }
            if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], j["off"] as? Bool == true {
                self.setFlag(false); return
            }
            self.lock.withLock {
                for (k, n) in snap.counts { let left = (self.counts[k] ?? 0) - n; self.counts[k] = left > 0 ? left : nil }
                self.problems.removeFirst(min(snap.problems.count, self.problems.count))
                // Sent entries are the oldest ones (new ones are only ever added at the end).
                if token != nil { self.events.removeFirst(min(snap.events.count, self.events.count)) }
            }
            self.d.set(Date().timeIntervalSince1970, forKey: "featureUse.sentAt")
            self.save()
        }
    }

    /// POSTs [body] as JSON to the HolySteps server; (status, data), or nil when it couldn't be reached.
    private static func post(_ path: String, _ body: [String: Any], token: String?) async -> (Int, Data)? {
        guard let url = URL(string: AppLinks.site + path) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else { return nil }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// Stopped sharing: asks the server to delete what was kept under this account (tried again next launch if offline).
    private func forget() async {
        d.set(true, forKey: "featureUse.forgetPending")
        guard let token = await AccountStore.shared.token() else {
            d.removeObject(forKey: "featureUse.forgetPending")   // no account: nothing was kept
            return
        }
        if let (status, _) = await Self.post("/holysteps/api/usage/forget", [:], token: token), (200..<300).contains(status) {
            d.removeObject(forKey: "featureUse.forgetPending")
        }
    }

    private func save() {
        let (c, p, e) = lock.withLock { (counts, problems, events.map { ["k": $0.k, "t": NSNumber(value: $0.t)] as [String: Any] }) }
        d.set(c, forKey: "featureUse.counts")
        d.set(p, forKey: "featureUse.problems")
        d.set(e, forKey: "featureUse.events")
    }
}

/// Tells the phones that turned on duel alerts that someone is looking for a Scripture duel (Android's
/// DuelAlerts.announce). The server sends the push; at most one announcement every 5 minutes from this phone.
enum DuelAnnounce {
    static func searching() {
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        guard now - d.double(forKey: "duelAnnouncedAt") >= 5 * 60 else { return }
        d.set(now, forKey: "duelAnnouncedAt")
        Task {
            guard let token = await AccountStore.shared.token(),
                  let url = URL(string: AppLinks.site + "/holysteps/api/duel/seeking") else { return }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.httpBody = Data("{}".utf8)
            _ = try? await URLSession.shared.data(for: req)
        }
    }
}
