import Foundation

/// The campaign that brought this install, kept on this phone only (AttributionLogic has the rules and the spec). It comes from
/// one place: a link the person opens (holysteps.org/get?c=<slug>, or the same on the web page's smart banner). Nothing is read
/// from the system: no advertising ID, no App Tracking Transparency, no pasteboard, no fingerprint, no IP match.
/// Kept 30 days; deleted when usage counts are turned off, in Teen Mode or a Kids Profile, and by "Erase all my data".
enum InstallCampaign {
    static let memoKey = "campaign.memo"
    static let heardKey = "campaign.heard"
    static let heardAskedKey = "campaign.heardAsked"

    static func load(_ d: UserDefaults = .hs) -> AttributionLogic.Memo? {
        d.data(forKey: memoKey).flatMap { try? JSONDecoder().decode(AttributionLogic.Memo.self, from: $0) }
    }
    static func save(_ m: AttributionLogic.Memo?, _ d: UserDefaults = .hs) {
        if let m, let data = try? JSONEncoder().encode(m) { d.set(data, forKey: memoKey) } else { d.removeObject(forKey: memoKey) }
    }

    /// The link the app was opened with (DeepLinks.open). Only our own links; only a clean slug; the first touch wins.
    @MainActor
    static func noteLink(_ url: URL, now: Date = Date()) {
        guard DeepLinks.isOurs(url), let slug = AttributionLogic.slug(inLink: url) else { return }
        guard UsageCounts.shared.enabled, !UsageCounts.excluded else { return }
        let d = UserDefaults.hs
        let age = installAgeDays(now: now)
        guard let m = AttributionLogic.touch(existing: load(d), slug: slug, installAgeDays: age, now: now.timeIntervalSince1970) else { return }
        if m != load(d) { save(m, d) }
    }

    /// Whole days since this install's first day (the phone's own record; never sent). nil when not known yet (a brand new install).
    static func installAgeDays(now: Date = Date()) -> Int? {
        guard let first = UsageCounts.shared.firstDay, let a = UsageLogic.ordinal(first), let b = UsageLogic.ordinal(AppStore.dayKey(now)) else { return nil }
        return max(0, b - a)
    }

    /// Forgets the campaign (counts turned off, Teen Mode, a Kids Profile, "Erase all my data").
    static func forget(_ d: UserDefaults = .hs) {
        d.removeObject(forKey: memoKey)
        d.removeObject(forKey: heardKey)
    }

    /// The age or mode changed, or the 30 days passed: whatever shouldn't be kept goes.
    static func purgeIfNeeded(now: Date = Date()) {
        let d = UserDefaults.hs
        if UsageCounts.excluded || !UsageCounts.shared.enabled { forget(d); return }
        if let m = load(d), AttributionLogic.live(m, now: now.timeIntervalSince1970) == nil { save(nil, d) }
    }

    // MARK: "How did you hear about HolySteps?" (kept on this phone, never sent: the same as on Android)

    static var heard: String? { UserDefaults.hs.string(forKey: heardKey).flatMap { AttributionLogic.isHeardKey($0) ? $0 : nil } }
    static func setHeard(_ key: String?) {
        if let key, AttributionLogic.isHeardKey(key) { UserDefaults.hs.set(key, forKey: heardKey) } else { UserDefaults.hs.removeObject(forKey: heardKey) }
    }

    /// Setup finished: counted once (with the content mode), only while a campaign is on file.
    static func setupDone(faith: Bool) {
        UsageCounts.shared.recordCampaign(["setup", faith ? "mode_faith" : "mode_wellness"])
    }
}

extension UsageCounts {
    /// Adds campaign kinds to today's counts (gated like every other count: switch on, not Teen or Kids, age known).
    func recordCampaign(_ kinds: [String], on day: String = AppStore.dayKey()) {
        guard enabled, !Self.excluded, ageKnown() else { return }
        lock.lock(); defer { lock.unlock() }
        var memo = InstallCampaign.load(d)
        guard memo != nil else { return }
        var all = (d.dictionary(forKey: Self.countsKey) as? [String: [String: Int]]) ?? [:]
        var today = all[day] ?? [:]
        let before = (today, memo)
        AttributionLogic.add(kinds, to: &today, memo: &memo, now: Date().timeIntervalSince1970)
        if today != before.0 { all[day] = today; d.set(all, forKey: Self.countsKey) }
        if memo != before.1 { InstallCampaign.save(memo, d) }
    }
}
