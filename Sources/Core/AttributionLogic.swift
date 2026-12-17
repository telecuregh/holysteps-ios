import Foundation

// The pure part of campaign attribution on iPhone (spec: attribution-phones.md). iOS has no install referrer, so the only
// honest source is a link the person opens that carries a campaign code the owner made (https://holysteps.org/get?c=spring-ad,
// from a web page's smart banner or a link in a message). The phone never reads the advertising ID (IDFA), never asks for
// App Tracking Transparency, never reads the pasteboard and never fingerprints or matches by IP. Only the owner-made slug is
// kept, on this phone, and only counts go out (once per install per kind) in the daily usage batch's `att` field, plus the
// slug itself in the linked layer's first week. Checked on its own (Tests/Unit/AttributionTests.swift, also built on Linux).

enum AttributionLogic {
    /// The campaign stays 30 days, then is deleted.
    static let keepDays: Double = 30
    /// The linked layer sends it only in the first 7 days after the first touch.
    static let linkedDays: Double = 7
    /// A link is taken as an install's campaign only while the install is this young (an old install tapping a link is not a new install).
    static let youngInstallDays = 7

    /// `^[a-z0-9][a-z0-9_-]{0,39}$` after lower-casing and trimming, with no run of 6 or more digits (so a phone or card number can't pass as a name).
    static func cleanSlug(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let u = Array(s.utf8)
        guard (1...40).contains(u.count) else { return nil }
        var run = 0
        for (i, b) in u.enumerated() {
            let digit = b >= 48 && b <= 57
            let letter = b >= 97 && b <= 122
            guard digit || letter || (i > 0 && (b == 95 || b == 45)) else { return nil }
            run = digit ? run + 1 : 0
            if run >= 6 { return nil }
        }
        return s
    }

    /// The campaign in an opened link: `c`, else `utm_campaign` (never `utm_source`: shares use it for "share"). Only a clean slug.
    static func slug(inLink url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name.lowercased() == name }?.value }
        return cleanSlug(value("c")) ?? cleanSlug(value("utm_campaign"))
    }

    // MARK: "How did you hear about HolySteps?"

    /// The closed list, the same as Android's (InstallAttribution.HEARD_FROM): (label, key). Kept on this phone only.
    static let heardFrom: [(label: String, key: String)] = [
        ("Friend or family", "friend"), ("Church", "church"), ("Instagram", "instagram"), ("TikTok", "tiktok"),
        ("YouTube", "youtube"), ("Facebook", "facebook"), ("App Store search", "app_store"), ("Other", "other"),
    ]
    /// Wellness mode shows no faith wording, so "Church" is left out there.
    static func heardOptions(faith: Bool) -> [(label: String, key: String)] { heardFrom.filter { faith || $0.key != "church" } }
    static func isHeardKey(_ k: String) -> Bool { heardFrom.contains { $0.key == k } }

    // MARK: Stored memo

    struct Memo: Codable, Equatable, Sendable {
        /// The slug the owner made (first touch wins).
        var c: String
        /// Epoch seconds of the first touch.
        var at: Double
        /// The once-per-install kinds already counted.
        var done: [String] = []
    }

    /// The memo while it is still within its 30 days; nil when there is none or it has expired.
    static func live(_ m: Memo?, now: Double) -> Memo? {
        guard let m, cleanSlug(m.c) == m.c, now >= m.at - 60, now - m.at < keepDays * 86_400 else { return nil }
        return m
    }

    /// The first touch. nil keeps what there is (first touch wins) or refuses a link opened on an install that isn't new.
    static func touch(existing: Memo?, slug: String?, installAgeDays: Int?, now: Double) -> Memo? {
        if let live = live(existing, now: now) { return live }
        guard let slug = cleanSlug(slug) else { return nil }
        if let d = installAgeDays, d > youngInstallDays { return nil }
        return Memo(c: slug, at: now, done: [])
    }

    /// The slug the linked layer may send now (only in the first 7 days).
    static func linkedCamp(_ m: Memo?, now: Double) -> String? {
        guard let m = live(m, now: now), now - m.at < linkedDays * 86_400 else { return nil }
        return m.c
    }

    // MARK: Counts for the daily batch's `att`

    static let groups = ["faith", "fitness", "cycle", "wellness", "complete", "family", "church", "other"]
    /// Kinds counted at most once per install (the rest count each time).
    static let oncePerInstall: Set<String> = ["app_open", "setup", "mode_faith", "mode_wellness", "plans"]

    /// The campaign kinds a day's new feature events stand for. [before] and [after] are the day's dictionary around one change.
    static func kinds(before: [String: Int], after: [String: Int]) -> [String] {
        var out: [String] = []
        func grew(_ key: String) -> Bool { (after[key] ?? 0) > (before[key] ?? 0) }
        if grew("e:step.first_open") { out.append("app_open") }
        if grew("e:step.first_plans_view") { out.append("plans") }
        for g in groups {
            if grew("e:ckplan.\(g)") { out += ["checkout", "ck_\(g)"] }
            if grew("e:buyplan.\(g)") { out += ["purchase", "buy_\(g)"] }
        }
        return out
    }

    /// Adds [kinds] to the day as "a:<kind>" counts, once per install where that applies. Does nothing without a live memo.
    static func add(_ kinds: [String], to day: inout [String: Int], memo: inout Memo?, now: Double) {
        guard var m = live(memo, now: now) else { return }
        for k in kinds {
            guard isKind(k) else { continue }
            if oncePerInstall.contains(k) { if m.done.contains(k) { continue }; m.done.append(k) }
            day["a:" + k] = min(UsageLists.maxValue, (day["a:" + k] ?? 0) + 1)
        }
        memo = m
    }

    /// `visit` is never counted from a phone (the server refuses it); anything else must be a known kind.
    static func isKind(_ k: String) -> Bool {
        if oncePerInstall.contains(k) || k == "checkout" || k == "purchase" { return true }
        if k.hasPrefix("ck_") { return groups.contains(String(k.dropFirst(3))) }
        if k.hasPrefix("buy_") { return groups.contains(String(k.dropFirst(4))) }
        return false
    }

    /// The batch's `att`: exactly `c` and `ev`, or nil (no campaign, nothing to say, or the memo has expired).
    static func body(ev: [String: Int], memo: Memo?, now: Double) -> [String: Any]? {
        guard let m = live(memo, now: now) else { return nil }
        let clean = ev.filter { isKind($0.key) && $0.value >= 1 }.mapValues { min(UsageLists.maxValue, $0) }
        return clean.isEmpty ? nil : ["c": m.c, "ev": clean]
    }
}
