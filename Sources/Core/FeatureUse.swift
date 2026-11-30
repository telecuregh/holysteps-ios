import Foundation
import SwiftUI

/// Android's FeatureUse.kt: which parts of HolySteps get opened, and the problems the app runs into, so the team can see
/// what to fix.
///
/// Nothing at all unless the console's "Usage analytics & monitoring" switch is on (app-config flag "usage_analytics").
/// Then two levels, as the privacy policy says:
///  - Everyone: counts and problem codes are sent with no sign-in and no device id, so they can't be tied to anyone.
///  - Only if the person chose "Share how I use HolySteps": sent with their sign-in, so the team can see what that
///    person uses and fix problems for them. Turning it off deletes what was shared.
/// Never anything a person writes, prays or logs: only screen names, counts and problem codes.
///
/// Called from anywhere (views, actors, players), so it keeps its own lock instead of living on the main actor.
final class FeatureUse: ObservableObject, @unchecked Sendable {
    static let shared = FeatureUse()
    static let flag = "usage_analytics"

    /// True when it's a good moment to ask once whether to share (the switch is on and they haven't answered).
    @Published private(set) var askNow = false

    private let lock = NSLock()
    private let d = UserDefaults.standard
    private var counts: [String: Int]
    private var problems: [[String: String]]
    private var opensThisRun = 0
    private var lastSeen: [String: Date] = [:]
    private var sending = false

    private init() {
        counts = (d.dictionary(forKey: "featureUse.counts") as? [String: Int]) ?? [:]
        problems = (d.array(forKey: "featureUse.problems") as? [[String: String]]) ?? []
        if d.bool(forKey: "featureUse.forgetPending") { Task { await self.forget() } }
    }

    var flagOn: Bool { d.bool(forKey: "featureUse.flag") }

    /// true = share with my account, false = anonymous only, nil = not asked yet.
    var shareChoice: Bool? { d.object(forKey: "featureUse.share") == nil ? nil : d.bool(forKey: "featureUse.share") }

    /// The console's switch, read from app-config. Off: nothing is kept or sent, and anything waiting is dropped.
    func setFlag(_ on: Bool) {
        d.set(on, forKey: "featureUse.flag")
        guard !on else { return }
        lock.lock(); counts = [:]; problems = []; lock.unlock()
        save()
        DispatchQueue.main.async { self.askNow = false }
    }

    func setShare(_ on: Bool) {
        let was = shareChoice
        d.set(on, forKey: "featureUse.share")
        DispatchQueue.main.async { self.askNow = false }
        if !on && was == true { Task { await forget() } }
    }

    /// The question was closed without an answer: ask again another day.
    func dismissAsk() { DispatchQueue.main.async { self.askNow = false } }

    /// One use of a feature: a screen by its name ("Bible Quiz" counts as bible_quiz), a tab, or a kind of listening.
    func use(_ name: String) {
        guard flagOn else { return }
        let key = Self.key(name)
        guard !key.isEmpty else { return }
        let now = Date()
        lock.lock()
        // The same screen showing again within a minute (coming back from a screen it opened) isn't a new visit.
        if let t = lastSeen[key], now.timeIntervalSince(t) < 60 { lock.unlock(); return }
        lastSeen[key] = now
        if counts.count < 80 || counts[key] != nil { counts[key, default: 0] += 1 }
        opensThisRun += 1
        let ask = opensThisRun >= 4
        lock.unlock()
        save()
        if ask && shareChoice == nil { DispatchQueue.main.async { if !self.askNow { self.askNow = true } } }
    }

    /// Something went wrong that the person can't fix themselves: narration that isn't recorded, audio that won't play.
    /// [kind] is a code (voice_missing, pack_failed, audio_failed, sermon_audio); [detail] names the content, never
    /// anything the person wrote.
    func problem(_ kind: String, _ detail: String = "") {
        guard flagOn else { return }
        let item = ["kind": kind, "detail": String(detail.prefix(160))]
        lock.lock()
        guard problems.count < 20, problems.filter({ $0 == item }).count < 2 else { lock.unlock(); return }
        problems.append(item)
        lock.unlock()
        save()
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

    /// Sends what's waiting: at most every 30 minutes, sooner when a problem is waiting. Called as the app goes to the
    /// background.
    func flush() {
        guard flagOn else { return }
        lock.lock()
        let sentCounts = counts, sentProblems = problems
        let busy = sending
        lock.unlock()
        guard !busy, !(sentCounts.isEmpty && sentProblems.isEmpty) else { return }
        if sentProblems.isEmpty && Date().timeIntervalSince1970 - d.double(forKey: "featureUse.sentAt") < 30 * 60 { return }
        lock.lock(); sending = true; lock.unlock()
        Task {
            defer { self.lock.lock(); self.sending = false; self.lock.unlock() }
            var token: String?
            if self.shareChoice == true { token = await AccountStore.shared.token() }
            guard let url = URL(string: AppLinks.site + "/holysteps/api/usage") else { return }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            let body: [String: Any] = [
                "features": sentCounts, "problems": sentProblems, "share": token != nil, "platform": "ios",
                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let status = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else { return }
            if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], j["off"] as? Bool == true {
                self.setFlag(false); return
            }
            self.lock.lock()
            for (k, n) in sentCounts { let left = (self.counts[k] ?? 0) - n; self.counts[k] = left > 0 ? left : nil }
            self.problems.removeFirst(min(sentProblems.count, self.problems.count))
            self.lock.unlock()
            self.d.set(Date().timeIntervalSince1970, forKey: "featureUse.sentAt")
            self.save()
        }
    }

    /// Stopped sharing: asks the server to delete what was kept under this account (tried again next launch if offline).
    private func forget() async {
        d.set(true, forKey: "featureUse.forgetPending")
        guard let token = await AccountStore.shared.token() else {
            d.removeObject(forKey: "featureUse.forgetPending")   // no account: nothing was kept
            return
        }
        guard let url = URL(string: AppLinks.site + "/holysteps/api/usage/forget") else { return }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.httpBody = Data("{}".utf8)
        if let (_, resp) = try? await URLSession.shared.data(for: req),
           let status = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) {
            d.removeObject(forKey: "featureUse.forgetPending")
        }
    }

    private func save() {
        lock.lock()
        let c = counts, p = problems
        lock.unlock()
        d.set(c, forKey: "featureUse.counts")
        d.set(p, forKey: "featureUse.problems")
    }
}

/// "Share how I use HolySteps" in Profile → Your data (Android's UsageShareSwitch).
struct UsageShareToggle: View {
    @State private var on = FeatureUse.shared.shareChoice == true

    var body: some View {
        // Shown while the console collects usage, and always to someone sharing, so they can stop.
        if FeatureUse.shared.flagOn || on {
            Toggle(isOn: Binding(get: { on }, set: { on = $0; FeatureUse.shared.setShare($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Share how I use HolySteps").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(on ? "On: which features you open and any app errors are linked to your account, so we can fix problems for you. Never what you write, pray or log."
                         : "Off: only anonymous counts that can't be tied to you. Turning this off deletes what you shared.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            .tint(HS.goldButton)
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xD9B49F).opacity(on ? 0.55 : 0.22), lineWidth: 1))
        }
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
