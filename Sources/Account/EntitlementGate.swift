import Foundation

/// The one gate every paid check goes through (owner, Dec 15: "unpaid users must not get paid features, even with
/// everything local"). AccountStore.canUse, runningPlans and the widgets read it; nothing else decides.
///
/// A plan is open when:
///  - StoreKit 2 verified it on this phone (Transaction.currentEntitlements, VerificationResult.verified only), cached
///    sealed and MAC-protected with its end time, never as a plain flag;
///  - the plan clock (forward-only, anchored to Apple-signed and server times, plan-lapse H1) is before its end, or, if
///    this phone hasn't been online since that end, within 3 days after it (a renewal it couldn't see yet);
///  - the server's live check didn't say "not entitled" for it (the online answer always wins over the cache);
///  - it wasn't refunded or revoked (locks at once, no grace);
///  - this build isn't below the minimum version or on the blocked list (ConfigGate).
/// When a plan ends, its features lock and every record stays on the phone.
enum EntitlementGate {
    static let offlineGraceMs: Int64 = 3 * 86_400_000

    struct Inputs: Equatable {
        var ends: [Plan: Int64]
        var now: Int64
        /// The last time Apple or HolySteps' server answered (0 = never).
        var lastOnline: Int64
        var denied: Set<Plan> = []
        var revoked: Set<Plan> = []
        var configLocked = false
    }

    /// Pure (tested).
    static func open(_ p: Plan, _ i: Inputs) -> Bool {
        if i.configLocked || i.denied.contains(p) || i.revoked.contains(p) { return false }
        let end = i.ends[p] ?? 0
        guard end > 0 else { return false }
        if i.now < end { return true }
        return i.lastOnline < end && i.now < end + offlineGraceMs
    }

    static func running(_ i: Inputs) -> Set<Plan> { Set(Plan.allCases.filter { open($0, i) }) }

    /// Pure (tested): whether a cached end may be kept when StoreKit no longer lists the plan: only when it has passed
    /// (a plan StoreKit drops before its end was refunded or revoked), while this phone hasn't been online since, within
    /// the grace, and never after a refund, a revocation or a "not entitled" from the server.
    static func keepsCachedEnd(_ end: Int64, now: Int64, lastOnline: Int64, revoked: Bool) -> Bool {
        !revoked && end > 0 && now >= end && lastOnline < end && now < end + offlineGraceMs
    }

    /// Pure (tested): plans open only through the offline grace (the "connect to the internet" note shows for these).
    static func inGrace(_ i: Inputs) -> Set<Plan> {
        running(i).filter { (i.ends[$0] ?? 0) <= i.now }
    }

    /// Pure: until when `p` stays open (0 when it isn't).
    static func openUntil(_ p: Plan, _ i: Inputs) -> Int64 {
        guard open(p, i) else { return 0 }
        let end = i.ends[p] ?? 0
        return end > i.now ? end : end + offlineGraceMs
    }

    // MARK: Stored verdicts (sealed on this phone)

    private static let deniedKey = "entGate.deniedProducts", revokedKey = "entGate.revokedPlans"

    /// Products the server's live check said aren't entitled (cleared when it says they are).
    static var deniedProducts: Set<String> { Set(UserDefaults.hs.stringArray(forKey: deniedKey) ?? []) }
    static func setDenied(_ productId: String, _ denied: Bool) {
        var s = deniedProducts
        if denied { s.insert(productId) } else { s.remove(productId) }
        UserDefaults.hs.set(Array(s).sorted(), forKey: deniedKey)
    }

    /// Plans whose purchase was refunded or revoked (cleared when a fresh verified purchase opens them again).
    static var revokedPlans: Set<Plan> { Set((UserDefaults.hs.stringArray(forKey: revokedKey) ?? []).compactMap(Plan.init(rawValue:))) }
    static func setRevoked(_ plans: Set<Plan>) { UserDefaults.hs.set(plans.map(\.rawValue).sorted(), forKey: revokedKey) }
}

/// GET /holysteps/api/v2/config at launch (owner, Dec 15): a build below `min_version`, or listed in `blocked_builds`,
/// shows "Please update HolySteps from the App Store" and locks paid features. Data stays. The last answer is kept
/// sealed, so a cracked build stays locked offline once it has been told.
enum ConfigGate {
    static let url = URL(string: AppLinks.site + "/holysteps/api/v2/config")!
    static let lockedKey = "configGate.locked"
    static let message = "Please update HolySteps from the App Store."

    static var locked: Bool { UserDefaults.hs.bool(forKey: lockedKey) }

    /// Pure (tested): "1.4.9" < "1.4.10", numeric part by part.
    static func below(_ version: String, min: String) -> Bool {
        let a = version.split(separator: ".").map { Int($0) ?? 0 }, b = min.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    /// Pure (tested): whether this build must update, from the config answer. The server's shape (appControl.ts):
    /// {v:1, min_version:{android, ios}, blocked_builds:[{platform, version?, version_code?}], integrity_mode}.
    static func mustUpdate(version: String, build: String, json: [String: Any]) -> Bool {
        let min = (json["min_version"] as? [String: Any])?["ios"] as? String ?? (json["min_version"] as? String ?? "")
        if !min.isEmpty, below(version, min: min) { return true }
        for b in json["blocked_builds"] as? [[String: Any]] ?? [] where (b["platform"] as? String ?? "ios") == "ios" {
            if let v = b["version"] as? String, v == version { return true }
            if let c = b["version_code"] as? NSNumber, "\(c.intValue)" == build { return true }
        }
        return false
    }

    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var buildNumber: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }

    /// Sets the lock (also from a 426 "update_required" on the content keys) and tells the screens.
    static func setLocked(_ on: Bool) {
        guard on != locked else { return }
        UserDefaults.hs.set(on, forKey: lockedKey)
        Task { @MainActor in AccountStore.shared.objectWillChange.send() }
    }

    private static var lastRun = Date.distantPast
    /// At launch, and when the app comes back at most once an hour. Without an answer the last one stands.
    static func refresh(force: Bool = false) async {
        guard !KidsMode.active, force || Date().timeIntervalSince(lastRun) > 3600 else { return }
        lastRun = Date()
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await UsageEvents.watch(r, { try await URLSession(configuration: .ephemeral).data(for: r) }),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        PlanClock.observe(resp)
        setLocked(mustUpdate(version: appVersion, build: buildNumber, json: j))
    }
}
