import SwiftUI
import CryptoKit
// Apple's Screen Time frameworks are compiled and linked ONLY when HS_SCREEN_TIME is defined (project.yml: Debug builds
// for a device). App Store (Release) builds have no import, no call and no entitlement for them; see the stand-ins at
// the end of this file. Tests/Unit/ScreenTimeGuardTests.swift and the workflows' check keep it that way.
#if HS_SCREEN_TIME
import FamilyControls
import ManagedSettings
import NetworkExtension
#endif

// ═══════════════════════════════════════════════════════════════════════════════
// Site and app blocking (Android's blocker/BlockSettings.kt, BlockPolicy.kt and FreedomSiteBlockScreen.kt), built on
// Apple's Screen Time API instead of Android's on-device DNS VPN:
//   • FamilyControls asks the person (individual authorization, Face ID / passcode) to let HolySteps manage limits.
//   • ManagedSettings does the blocking: Apple's adult-content web filter plus named sites (adult backstop, gambling,
//     the person's own list, minus anything they allowed), shields on the apps and websites they pick, and the
//     "loophole" settings (apps can't be deleted, the clock stays automatic so a wait can't be skipped).
//   • NEDNSSettingsManager sets the resolver (Cloudflare Families or Cloudflare over HTTPS) as the phone's encrypted
//     DNS, which the person switches on once in Settings. No VPN, no private API, nothing read from what they browse.
//
// The rules for changing it are Android's, unchanged: making it STRONGER applies at once; making it WEAKER waits
// `delayMin` minutes, then has CONFIRM_WINDOW minutes to be confirmed; one weakening change waits at a time; while it
// is off everything applies at once. An accountability partner's 6-digit code (stored only as a salted hash) can
// still turn it off at once. Settings live in Freedom's sealed state, on this phone only.
//
// Left out of App Store builds entirely until Apple approves the Family Controls distribution entitlement: the rules
// below (plain Swift, tested) are always compiled; everything that touches Apple's frameworks sits inside
// #if HS_SCREEN_TIME further down.
// ═══════════════════════════════════════════════════════════════════════════════

enum BlockFlag: String, Codable, CaseIterable {
    case ADULT, GAMBLING, SAFE_SEARCH, YOUTUBE, LOOPHOLES
    var label: String {
        switch self {
        case .ADULT: "Adult sites"; case .GAMBLING: "Gambling sites"; case .SAFE_SEARCH: "Safe search"
        case .YOUTUBE: "Restricted YouTube"; case .LOOPHOLES: "Close loopholes"
        }
    }
}

enum ResolverChoice: String, Codable, CaseIterable {
    case FAMILY, CLOUDFLARE, NETWORK
    var label: String { switch self { case .FAMILY: "Cloudflare Families"; case .CLOUDFLARE: "Cloudflare"; case .NETWORK: "My network's own" } }
    var detail: String {
        switch self {
        case .FAMILY: "Blocks adult content and malware at the resolver too, so it catches sites our own list doesn't."
        case .CLOUDFLARE: "A fast, neutral resolver. Only Apple's filter and your own list block anything."
        case .NETWORK: "Keeps work or school names working. Only Apple's filter and your own list block anything."
        }
    }
    var servers: [String] {
        switch self {
        case .FAMILY: ["1.1.1.3", "1.0.0.3", "2606:4700:4700::1113", "2606:4700:4700::1003"]
        case .CLOUDFLARE: ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"]
        case .NETWORK: []
        }
    }
    var dohURL: URL? {
        switch self {
        case .FAMILY: URL(string: "https://family.cloudflare-dns.com/dns-query")
        case .CLOUDFLARE: URL(string: "https://cloudflare-dns.com/dns-query")
        case .NETWORK: nil
        }
    }
    var strictness: Int { switch self { case .FAMILY: 2; case .CLOUDFLARE: 1; case .NETWORK: 0 } }
}

enum BlockEdit: Codable, Equatable {
    case master(Bool)
    case flag(BlockFlag, Bool)
    case addCustom(String), removeCustom(String)
    case addAllowed(String), removeAllowed(String)
    case delay(Int)
    case resolver(ResolverChoice)
    /// A new pick of apps and websites to shield (an encoded FamilyActivitySelection; iOS only).
    case apps(Data)

    var describe: String {
        switch self {
        case .master(let on): on ? tr("Turn site blocking on") : tr("Turn site blocking off")
        case .flag(let f, let on): tr(on ? "Turn {0} on" : "Turn {0} off").replacingOccurrences(of: "{0}", with: tr(f.label).lowercased())
        case .addCustom(let n): tr("Block") + " " + n
        case .removeCustom(let n): tr("Stop blocking") + " " + n
        case .addAllowed(let n): tr("Always allow") + " " + n
        case .removeAllowed(let n): tr("Stop allowing") + " " + n
        case .delay(let m): tr("Change the waiting time to") + " " + BlockSettings.waitLabel(m)
        case .resolver(let r): tr("Use {0} to look up sites").replacingOccurrences(of: "{0}", with: tr(r.label))
        case .apps: tr("Change the apps and websites you chose")
        }
    }
}

/// A weakening change that is waiting out its delay.
struct PendingChange: Codable, Equatable {
    let edit: BlockEdit
    let requestedMs: Int64
    let readyMs: Int64
    let expiresMs: Int64
    func isReady(_ now: Int64) -> Bool { now >= readyMs && now <= expiresMs }
    func isExpired(_ now: Int64) -> Bool { now > expiresMs }
}

enum EditResult {
    /// The change took effect now.
    case applied(BlockSettings)
    /// The change weakens the filter, so it is waiting out the delay.
    case waiting(BlockSettings, PendingChange)
    /// Nothing changed, and the text says why in words the screen can show.
    case refused(BlockSettings, String)

    var settings: BlockSettings {
        switch self { case .applied(let s), .waiting(let s, _), .refused(let s, _): s }
    }
}

struct BlockSettings: Codable, Equatable {
    static let delayOptions = [5, 10, 30, 60, 240]
    static let defaultDelay = 10
    static let confirmWindowMin = 30
    /// Apple's web filter honours about fifty named sites in all, so the person's own lists stay well under that.
    static let maxCustom = 40
    static let maxAllowed = 40
    static let maxNamedSites = 50
    private static let minMs: Int64 = 60_000

    /// The person turned blocking on. Whether it's working right now is FilterStatus's business.
    var enabled = false
    var adult = true
    var gambling = false
    var safeSearch = true
    var youtubeRestricted = false
    var closeLoopholes = true
    var custom: Set<String> = []
    var allowed: Set<String> = []
    var resolver: ResolverChoice = .FAMILY
    var delayMin = BlockSettings.defaultDelay
    var pending: PendingChange?
    /// The apps and websites picked to shield (an encoded FamilyActivitySelection).
    var apps: Data?
    /// The Screen Time permission was taken away while blocking was meant to be on.
    var revoked = false
    var revokedMs: Int64 = 0

    init() {}

    enum CodingKeys: String, CodingKey { case enabled, adult, gambling, safeSearch, youtubeRestricted, closeLoopholes, custom, allowed, resolver, delayMin, pending, apps, revoked, revokedMs }
    /// Damaged or missing values fall back to safe defaults, and names that can't be used are dropped (Android's parseBlockSettings).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? false
        adult = (try? c.decodeIfPresent(Bool.self, forKey: .adult)) ?? true
        gambling = (try? c.decodeIfPresent(Bool.self, forKey: .gambling)) ?? false
        safeSearch = (try? c.decodeIfPresent(Bool.self, forKey: .safeSearch)) ?? true
        youtubeRestricted = (try? c.decodeIfPresent(Bool.self, forKey: .youtubeRestricted)) ?? false
        closeLoopholes = (try? c.decodeIfPresent(Bool.self, forKey: .closeLoopholes)) ?? true
        let rawCustom = (try? c.decodeIfPresent([String].self, forKey: .custom)) ?? []
        custom = Set(rawCustom.compactMap(Self.normalizeDomain).filter { !BlockPolicy.listed(BlockPolicy.alwaysAllowed, $0) }.prefix(Self.maxCustom))
        allowed = Set(((try? c.decodeIfPresent([String].self, forKey: .allowed)) ?? []).compactMap(Self.normalizeDomain).prefix(Self.maxAllowed))
        resolver = (try? c.decodeIfPresent(ResolverChoice.self, forKey: .resolver)) ?? .FAMILY
        let d = (try? c.decodeIfPresent(Int.self, forKey: .delayMin)) ?? Self.defaultDelay
        delayMin = Self.delayOptions.contains(d) ? d : Self.defaultDelay
        pending = try? c.decodeIfPresent(PendingChange.self, forKey: .pending)
        apps = try? c.decodeIfPresent(Data.self, forKey: .apps)
        revoked = (try? c.decodeIfPresent(Bool.self, forKey: .revoked)) ?? false
        revokedMs = (try? c.decodeIfPresent(Int64.self, forKey: .revokedMs)) ?? 0
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled); try c.encode(adult, forKey: .adult); try c.encode(gambling, forKey: .gambling)
        try c.encode(safeSearch, forKey: .safeSearch); try c.encode(youtubeRestricted, forKey: .youtubeRestricted)
        try c.encode(closeLoopholes, forKey: .closeLoopholes)
        try c.encode(custom.sorted(), forKey: .custom); try c.encode(allowed.sorted(), forKey: .allowed)
        try c.encode(resolver, forKey: .resolver); try c.encode(delayMin, forKey: .delayMin)
        try c.encodeIfPresent(pending, forKey: .pending); try c.encodeIfPresent(apps, forKey: .apps)
        try c.encode(revoked, forKey: .revoked); try c.encode(revokedMs, forKey: .revokedMs)
    }

    func flag(_ f: BlockFlag) -> Bool {
        switch f { case .ADULT: adult; case .GAMBLING: gambling; case .SAFE_SEARCH: safeSearch; case .YOUTUBE: youtubeRestricted; case .LOOPHOLES: closeLoopholes }
    }
    private func withFlag(_ f: BlockFlag, _ on: Bool) -> BlockSettings {
        var s = self
        switch f {
        case .ADULT: s.adult = on; case .GAMBLING: s.gambling = on; case .SAFE_SEARCH: s.safeSearch = on
        case .YOUTUBE: s.youtubeRestricted = on; case .LOOPHOLES: s.closeLoopholes = on
        }
        return s
    }

    /// True if `edit` would make blocking weaker than it is now (and so has to wait).
    func weakens(_ edit: BlockEdit) -> Bool {
        switch edit {
        case .master(let on): return !on && enabled
        case .flag(let f, let on): return !on && flag(f)
        case .addCustom: return false
        case .removeCustom(let n): return custom.contains(n)
        case .addAllowed(let n): return !allowed.contains(n)
        case .removeAllowed: return false
        case .delay(let m): return m < delayMin
        case .resolver(let r): return r.strictness < resolver.strictness
        case .apps(let new): return !AppPick.covers(new, apps)
        }
    }

    private func applying(_ edit: BlockEdit) -> BlockSettings {
        var s = self
        switch edit {
        case .master(let on): s.enabled = on; s.revoked = false; s.revokedMs = 0
        case .flag(let f, let on): s = withFlag(f, on)
        case .addCustom(let n): s.custom.insert(n); s.allowed.remove(n)
        case .removeCustom(let n): s.custom.remove(n)
        case .addAllowed(let n): s.allowed.insert(n); s.custom.remove(n)
        case .removeAllowed(let n): s.allowed.remove(n)
        case .delay(let m): s.delayMin = m
        case .resolver(let r): s.resolver = r
        case .apps(let d): s.apps = d
        }
        return s
    }

    /// A refusal message, or nil if the edit makes sense.
    private func problem(_ edit: BlockEdit) -> String? {
        switch edit {
        case .addCustom(let n):
            if BlockPolicy.listed(BlockPolicy.alwaysAllowed, n) { return "HolySteps and your phone's own services can't be blocked, or the app would stop working." }
            if custom.contains(n) { return "That site is already on your list." }
            if custom.count >= Self.maxCustom { return "Your list is full (\(Self.maxCustom) sites)." }
            return nil
        case .addAllowed(let n):
            if allowed.contains(n) { return "That site is already allowed." }
            if allowed.count >= Self.maxAllowed { return "Your allowed list is full (\(Self.maxAllowed) sites)." }
            return nil
        case .removeCustom(let n): return custom.contains(n) ? nil : "That site isn't on your list."
        case .removeAllowed(let n): return allowed.contains(n) ? nil : "That site isn't on your allowed list."
        case .delay(let m): return Self.delayOptions.contains(m) ? nil : "Choose one of the waiting times shown."
        default: return nil
        }
    }

    /// Asks for `edit`. Strengthening changes apply now; weakening ones start the wait (one at a time).
    func request(_ edit: BlockEdit, now: Int64) -> EditResult {
        let s = expire(now)
        if let why = s.problem(edit) { return .refused(s, why) }
        if case .delay(let m) = edit, m == s.delayMin { return .refused(s, "That is already your waiting time.") }
        if !s.weakens(edit) || !s.enabled { return .applied(s.applying(edit)) }
        if s.pending != nil { return .refused(s, "A change is already waiting. Finish or cancel it first.") }
        let ready = now + Int64(s.delayMin) * Self.minMs
        let change = PendingChange(edit: edit, requestedMs: now, readyMs: ready, expiresMs: ready + Int64(Self.confirmWindowMin) * Self.minMs)
        var w = s; w.pending = change
        return .waiting(w, change)
    }

    /// Applies the waiting change if its delay is over and the confirm window is still open.
    func confirmPending(now: Int64) -> EditResult {
        let s = expire(now)
        guard let p = s.pending else { return .refused(s, "There is no change waiting.") }
        if now < p.readyMs { return .refused(s, "Not yet. This change can be confirmed in \(Self.minutesLeft(p.readyMs - now)).") }
        var a = s.applying(p.edit); a.pending = nil
        return .applied(a)
    }

    func cancelPending() -> BlockSettings { var s = self; s.pending = nil; return s }

    /// Drops a waiting change whose confirm window has closed.
    func expire(_ now: Int64) -> BlockSettings { pending?.isExpired(now) == true ? cancelPending() : self }

    /// Records the permission being taken away from outside the app. The wait can't be enforced against iOS itself.
    func markRevoked(_ now: Int64) -> BlockSettings { guard enabled else { return self }; var s = self; s.revoked = true; s.revokedMs = now; return s }
    func clearRevoked() -> BlockSettings { var s = self; s.revoked = false; s.revokedMs = 0; return s }

    static func minutesLeft(_ ms: Int64) -> String {
        let m = (ms + minMs - 1) / minMs
        return m <= 1 ? "a minute" : m < 60 ? "\(m) minutes" : "\(m / 60) h \(m % 60) min"
    }
    static func waitLabel(_ m: Int) -> String { m < 60 ? "\(m) min" : "\(m / 60) h" }

    /// Turns what the person typed or pasted ("https://www.Example.com/page?x=1") into the bare name to block, or nil if
    /// it isn't a usable site name. Plain addresses are refused: Apple's filter works on names (Android's normalizeDomain).
    static func normalizeDomain(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty, s.count <= 400 else { return nil }
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        for sep in ["/", "?", "#"] { if let r = s.range(of: sep) { s = String(s[..<r.lowerBound]) } }
        if let r = s.range(of: "@", options: .backwards) { s = String(s[r.upperBound...]) }
        if s.hasPrefix("[") { return nil }
        if let r = s.range(of: ":") { s = String(s[..<r.lowerBound]) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if s.hasPrefix("www.") { s = String(s.dropFirst(4)) }
        if s.unicodeScalars.contains(where: { $0.value > 127 }) {
            guard let ascii = URL(string: "https://\(s)")?.host, !ascii.unicodeScalars.contains(where: { $0.value > 127 }) else { return nil }
            s = ascii.lowercased()
        }
        guard (3...253).contains(s.count), s.contains(".") else { return nil }
        let labels = s.split(separator: ".", omittingEmptySubsequences: false)
        if labels.contains(where: { $0.isEmpty || $0.count > 63 || $0.hasPrefix("-") || $0.hasSuffix("-") }) { return nil }
        if !s.allSatisfy({ ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "." }) { return nil }
        guard let tld = labels.last, tld.count >= 2, !tld.allSatisfy(\.isNumber) else { return nil }
        return s
    }
}

/// What is blocked by name (Android's BlockPolicy lists).
enum BlockPolicy {
    /// Names that must always work: HolySteps itself, its backend and the phone's own services.
    static let alwaysAllowed: Set<String> = [
        "holysteps.org", "getonthejob.com", "googleapis.com", "gstatic.com", "firebaseio.com", "firebaseapp.com", "firebase.com",
        "crashlytics.com", "apple.com", "icloud.com", "cloudflare.com",
    ]
    /// Large, well-known adult sites: Apple's filter covers far more; these are the backstop.
    static let adultDomains: [String] = [
        "pornhub.com", "xvideos.com", "xnxx.com", "xhamster.com", "redtube.com", "youporn.com", "spankbang.com", "eporner.com",
        "onlyfans.com", "chaturbate.com", "stripchat.com", "fansly.com", "livejasmin.com", "bongacams.com", "motherless.com", "erome.com",
    ]
    /// The biggest US sportsbooks, casinos and poker rooms first (only about fifty names fit Apple's filter).
    static let gamblingDomains: [String] = [
        "draftkings.com", "fanduel.com", "betmgm.com", "caesarscasino.com", "espnbet.com", "betrivers.com", "hardrock.bet",
        "bet365.com", "bovada.lv", "betonline.ag", "mybookie.ag", "stake.com", "pokerstars.com", "ggpoker.com", "fanatics.com",
        "prizepicks.com", "underdogfantasy.com", "chumbacasino.com", "luckylandslots.com", "pulsz.com", "wowvegas.com",
        "ignitioncasino.eu", "williamhill.com", "betway.com", "roobet.com",
    ]

    /// The site and every parent of it ("a.b.example.com" → "b.example.com", "example.com").
    static func suffixes(_ name: String) -> [String] {
        var parts = name.split(separator: ".").map(String.init)
        var out: [String] = []
        while parts.count >= 2 { out.append(parts.joined(separator: ".")); parts.removeFirst() }
        return out
    }
    static func listed(_ set: Set<String>, _ name: String) -> Bool { suffixes(name).contains(where: set.contains) }

    /// The named sites to hand Apple's filter: the person's own list first, then gambling, then the adult backstop,
    /// never more than Apple honours, never one they allowed and never one of the app's own services.
    static func namedSites(_ s: BlockSettings) -> [String] {
        var out: [String] = []
        func add(_ list: [String]) {
            for n in list where out.count < BlockSettings.maxNamedSites && !out.contains(n) && !listed(s.allowed, n) && !listed(alwaysAllowed, n) { out.append(n) }
        }
        add(s.custom.sorted())
        if s.gambling { add(gamblingDomains) }
        if s.adult { add(adultDomains) }
        return out
    }
}

enum FilterStatus { case unavailable, off, running, stopped }

#if HS_SCREEN_TIME
// ── Debug builds for a device only: everything below, down to #else, uses FamilyControls, ManagedSettings or NetworkExtension. ──

/// The apps and websites the person picked (FamilyActivitySelection), encoded so the rules can compare picks.
enum AppPick {
    static func decode(_ d: Data?) -> FamilyActivitySelection? { d.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) } }
    static func encode(_ s: FamilyActivitySelection) -> Data? { try? JSONEncoder().encode(s) }
    static func count(_ d: Data?) -> Int {
        guard let s = decode(d) else { return 0 }
        return s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
    }
    /// True when `new` still blocks everything `old` did (so changing to it isn't weaker).
    static func covers(_ new: Data, _ old: Data?) -> Bool {
        guard let o = decode(old) else { return true }
        guard let n = decode(new) else { return count(old) == 0 }
        return o.applicationTokens.isSubset(of: n.applicationTokens) && o.categoryTokens.isSubset(of: n.categoryTokens)
            && o.webDomainTokens.isSubset(of: n.webDomainTokens)
    }
}

/// The phone's encrypted DNS (Settings › General › VPN & Device Management › DNS), set to the chosen resolver.
enum FreedomDNS {
    static func apply(_ r: ResolverChoice, on: Bool) async {
        let m = NEDNSSettingsManager.shared()
        try? await m.loadFromPreferences()
        guard on, r != .NETWORK, let url = r.dohURL else {
            if m.dnsSettings != nil { try? await m.removeFromPreferences() }
            return
        }
        let doh = NEDNSOverHTTPSSettings(servers: r.servers)
        doh.serverURL = url
        m.dnsSettings = doh
        m.localizedDescription = "HolySteps"
        try? await m.saveToPreferences()
    }
    /// True when the person has switched HolySteps' DNS on in Settings.
    static func isOn() async -> Bool {
        let m = NEDNSSettingsManager.shared()
        try? await m.loadFromPreferences()
        return m.dnsSettings != nil && m.isEnabled
    }
}

@MainActor
final class FreedomShield: ObservableObject {
    static let shared = FreedomShield()
    /// This class is only compiled where the Screen Time code is (HS_SCREEN_TIME, see project.yml), so it is on here.
    /// Every other build gets the stand-in at the end of this file, where this is false.
    static var available: Bool { true }

    private let store = ManagedSettingsStore(named: ManagedSettingsStore.Name("holysteps.freedom"))
    private let d = UserDefaults.hs
    @Published private(set) var authorized = false
    @Published private(set) var dnsOn = false
    @Published private(set) var lockedUntil: Date?

    private init() {
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        lockedUntil = d.object(forKey: "shieldLockUntil") as? Date
        // The first Shield kept its own on/off and pick; carry them into Freedom's settings once.
        if d.object(forKey: "shieldOn") != nil || d.data(forKey: "shieldSelection") != nil {
            let wasOn = d.bool(forKey: "shieldOn"), pick = d.data(forKey: "shieldSelection"), adult = d.object(forKey: "shieldAdult") as? Bool ?? true
            FreedomStore.shared.update { $0.block.enabled = $0.block.enabled || wasOn; if $0.block.apps == nil { $0.block.apps = pick }; $0.block.adult = $0.block.adult && adult }
            for k in ["shieldOn", "shieldSelection", "shieldAdult", "shieldUnlockAt"] { d.removeObject(forKey: k) }
        }
    }

    var settings: BlockSettings { FreedomStore.shared.state.block }

    var status: FilterStatus {
        guard Self.available else { return .unavailable }
        let s = settings
        if !s.enabled { return .off }
        return authorized && !s.revoked ? .running : .stopped
    }

    func authorize() async -> Bool {
        do { try await AuthorizationCenter.shared.requestAuthorization(for: .individual) } catch {}
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        return authorized
    }

    /// Runs an edit through the waiting rules, saves the outcome and applies it.
    @discardableResult
    func edit(_ e: BlockEdit) -> EditResult {
        let wasOn = settings.enabled
        let r = FreedomStore.shared.updateReturning { st -> EditResult in
            let result = st.block.request(e, now: Freedom.nowMs)
            st.block = result.settings
            return result
        }
        if case .applied = r { apply(); if wasOn && !settings.enabled { turnedOff() } }
        return r
    }

    func confirmPending() -> EditResult {
        let wasOn = settings.enabled
        let r = FreedomStore.shared.updateReturning { st -> EditResult in
            let result = st.block.confirmPending(now: Freedom.nowMs)
            st.block = result.settings
            return result
        }
        if case .applied = r { apply(); if wasOn && !settings.enabled { turnedOff() } }
        return r
    }

    func cancelPending() { FreedomStore.shared.update { $0.block = $0.block.cancelPending() } }

    /// Turning on asks for the Screen Time permission first.
    func turnOn() async -> Bool {
        if !authorized { _ = await authorize() }
        guard authorized else { return false }
        FreedomStore.shared.update { $0.block = $0.block.clearRevoked() }
        _ = edit(.master(true))
        apply()
        return true
    }

    /// Makes ManagedSettings and the DNS match the saved settings.
    func apply() {
        let s = settings
        Task { await FreedomDNS.apply(s.resolver, on: s.enabled); dnsOn = await FreedomDNS.isOn() }
        guard authorized else { return }
        guard s.enabled else { store.clearAllSettings(); return }
        let pick = AppPick.decode(s.apps)
        store.shield.applications = (pick?.applicationTokens).flatMap { $0.isEmpty ? nil : $0 }
        store.shield.applicationCategories = (pick?.categoryTokens).flatMap { $0.isEmpty ? nil : ShieldSettings.ActivityCategoryPolicy<Application>.specific($0) }
        store.shield.webDomains = (pick?.webDomainTokens).flatMap { $0.isEmpty ? nil : $0 }
        store.shield.webDomainCategories = (pick?.categoryTokens).flatMap { $0.isEmpty ? nil : ShieldSettings.ActivityCategoryPolicy<WebDomain>.specific($0) }
        let named = Set(BlockPolicy.namedSites(s).map { WebDomain(domain: $0) })
        let allowed = Set(s.allowed.sorted().prefix(BlockSettings.maxAllowed).map { WebDomain(domain: $0) })
        if s.adult {
            store.webContent.blockedByFilter = .auto(named, except: allowed)
        } else {
            store.webContent.blockedByFilter = named.isEmpty ? nil : .specific(named)
        }
        store.application.denyAppRemoval = s.closeLoopholes ? true : nil
        store.dateAndTime.requireAutomaticDateAndTime = s.closeLoopholes ? true : nil
    }

    /// Each time the app opens: if the person turned blocking on but iOS no longer lets HolySteps manage it,
    /// say so, and tell the accountability partner once (when they asked to be told), like Android's watchdog.
    func checkHealth() {
        guard Self.available else { return }
        authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        let s = settings
        if s.enabled && !authorized && !s.revoked {
            FreedomStore.shared.update { $0.block = $0.block.markRevoked(Freedom.nowMs) }
            PartnerModel.shared.protectionOff()
        } else if s.enabled && authorized {
            apply()
        }
    }

    private func turnedOff() {
        store.clearAllSettings()
        PartnerModel.shared.protectionOff()
    }

    func stopForErase() {
        store.clearAllSettings()
        Task { await FreedomDNS.apply(.NETWORK, on: false) }
    }

    // ── The accountability partner's code: turns blocking off at once (a lost code still has the wait) ──

    var hasCode: Bool { d.string(forKey: "shieldCodeHash") != nil }
    var isLocked: Bool { (lockedUntil ?? .distantPast) > Date() }
    var lockoutMessage: String? {
        guard let t = lockedUntil, t > Date() else { return nil }
        let remaining = t.timeIntervalSinceNow
        let f = DateComponentsFormatter()
        f.allowedUnits = remaining < 3600 ? [.minute, .second] : [.hour, .minute]
        f.unitsStyle = .short; f.maximumUnitCount = 2
        return tr("Too many tries. Try again in {0}.").replacingOccurrences(of: "{0}", with: f.string(from: remaining) ?? tr("a moment"))
    }

    func setCode(_ code: String) { d.set(hash(code), forKey: "shieldCodeHash"); resetAttempts(); objectWillChange.send() }
    func removeCode(_ code: String) -> Bool {
        guard check(code) else { registerFailure(); return false }
        d.removeObject(forKey: "shieldCodeHash"); resetAttempts(); objectWillChange.send(); return true
    }
    private func check(_ code: String) -> Bool { !isLocked && d.string(forKey: "shieldCodeHash") == hash(code) }

    /// Off at once with the partner's code. A 6-digit code has only a million possibilities, so repeated wrong guesses
    /// lock the check out for an escalating wait.
    func turnOff(code: String) -> Bool {
        guard hasCode, !isLocked else { return false }
        guard check(code) else { registerFailure(); return false }
        resetAttempts()
        FreedomStore.shared.update { $0.block.enabled = false; $0.block.pending = nil; $0.block.revoked = false }
        apply()
        turnedOff()
        return true
    }

    private func registerFailure() {
        let fails = d.integer(forKey: "shieldFailCount") + 1
        d.set(fails, forKey: "shieldFailCount")
        if let wait = Self.lockoutSeconds(fails) {
            let until = Date().addingTimeInterval(wait)
            lockedUntil = until
            d.set(until, forKey: "shieldLockUntil")
        }
    }
    private func resetAttempts() { d.removeObject(forKey: "shieldFailCount"); lockedUntil = nil; d.removeObject(forKey: "shieldLockUntil") }
    private static func lockoutSeconds(_ fails: Int) -> TimeInterval? {
        switch fails {
        case ..<3: nil; case 3..<5: 30; case 5..<7: 120; case 7..<10: 600; case 10..<15: 3600; default: 24 * 3600
        }
    }
    private func hash(_ code: String) -> String {
        let salt = d.string(forKey: "shieldSalt") ?? { let s = UUID().uuidString; d.set(s, forKey: "shieldSalt"); return s }()
        return SHA256.hash(data: Data((salt + code).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Freedom home card

struct SiteBlockCard: View {
    @ObservedObject private var shield = FreedomShield.shared
    @ObservedObject private var freedom = FreedomStore.shared
    var body: some View {
        let status = shield.status
        NavigationLink { SiteBlockView() } label: {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        T("Site blocking").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        if status == .stopped {
                            T("Not running").font(.hs(11, .bold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(FreedomColor.help))
                        }
                        Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                    }
                    T(status == .running ? "On. Adult and gambling sites, your own list and the apps you chose are blocked on this phone."
                      : status == .stopped ? "Turned on, but iOS stopped it. Open to turn it back on."
                      : "Make the sites and apps that pull you under harder to reach. Private, on this phone.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Site blocking screen

struct SiteBlockView: View {
    @ObservedObject private var shield = FreedomShield.shared
    @ObservedObject private var freedom = FreedomStore.shared
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var partner = PartnerModel.shared
    @State private var message = ""
    @State private var customInput = ""
    @State private var allowInput = ""
    @State private var picking = false
    @State private var selection = FamilyActivitySelection()
    @State private var paywall = false
    @State private var code = ""
    @State private var newCode = ""
    @State private var codeWrong = false
    @State private var permissionFailed = false
    @State private var now = Freedom.nowMs

    var body: some View {
        let s = freedom.state.block
        let status = shield.status
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("Site blocking").font(.hs(26, .bold)).foregroundStyle(HS.text).padding(.top, 58)
                    if status == .unavailable {
                        card("Coming soon on iPhone") {
                            T("Blocking on iPhone uses Apple's Screen Time, which Apple has to approve for HolySteps first. Everything else in Freedom works today.")
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        }
                    } else {
                        T("Make the sites and apps that pull you under harder to reach, on this phone. It's a safety net for a hard moment, not a lock.")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        statusCard(s, status)
                        if let p = s.expire(now).pending { pendingCard(p) }
                        if !message.isEmpty { D(message).font(.hs(13)).foregroundStyle(HS.faith) }
                        whatToBlock(s)
                        appsCard(s)
                        listCard(title: "Your own list", body: "Add any site you want gone, such as a forum or a video site. Blocking a site blocks everything under it. Apple's filter takes about fifty named sites in all, so keep this to the ones that matter.",
                                 input: $customInput, placeholder: "Site to block", button: "Add", items: s.custom) { n in
                            edit(.addCustom(n)); if freedom.state.block.custom.contains(n) { customInput = "" }
                        } remove: { edit(.removeCustom($0)) }
                        listCard(title: "Blocked by mistake?", body: "Lists are never perfect. Allow a site here and it always works, even if it's on a list. Because that weakens blocking, it waits like turning something off.",
                                 input: $allowInput, placeholder: "Site to allow", button: "Allow", items: s.allowed) { n in
                            edit(.addAllowed(n)); allowInput = ""
                        } remove: { edit(.removeAllowed($0)) }
                        resolverCard(s)
                        delayCard(s)
                        codeCard(s)
                        limitsCard
                    }
                    Spacer().frame(height: 60)
                }
                .padding(.horizontal, 20)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .hsBackButton()
        .familyActivityPicker(isPresented: $picking, selection: $selection)
        .onChange(of: picking) { _, open in
            guard !open, let data = AppPick.encode(selection) else { return }
            if data != freedom.state.block.apps { edit(.apps(data)) }
        }
        .sheet(isPresented: $paywall) { PlansView(feature: .freedomShield) }
        .onAppear { shield.checkHealth(); shield.apply() }
        .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in now = Freedom.nowMs }
    }

    private func edit(_ e: BlockEdit) {
        let at = Freedom.nowMs
        switch shield.edit(e) {
        case .applied: message = ""
        case .waiting(_, let c): message = tr("Started. You can confirm this in {0}, and you'll then have {1} minutes to do it.")
            .replacingOccurrences(of: "{0}", with: tr(BlockSettings.minutesLeft(c.readyMs - at))).replacingOccurrences(of: "{1}", with: "\(BlockSettings.confirmWindowMin)")
        case .refused(_, let why): message = tr(why)
        }
        now = Freedom.nowMs
    }

    private func card<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                content()
            }
        }
    }

    private func action(_ label: String, enabled: Bool = true, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            T(label).font(.hs(13, .semibold)).foregroundStyle(enabled ? HS.faith : HS.textMuted)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(HS.faith.opacity(enabled ? 0.14 : 0.05)))
        }
        .buttonStyle(.plain).disabled(!enabled)
    }

    private func statusCard(_ s: BlockSettings, _ status: FilterStatus) -> some View {
        card(status == .running ? "On and protecting" : status == .stopped ? "Turned on, but not running" : "Off") {
            switch status {
            case .running: T("Blocking is on. Nothing you browse is read or stored.").font(.hs(13)).foregroundStyle(HS.textMuted)
            case .stopped:
                D(s.revoked && s.revokedMs > 0
                  ? tr("Screen Time permission for HolySteps was turned off on {0}. Turn it back on to protect this phone again.")
                    .replacingOccurrences(of: "{0}", with: Freedom.date(s.revokedMs).formatted(date: .abbreviated, time: .shortened))
                  : tr("HolySteps no longer has Screen Time permission. Turn it back on to protect this phone again."))
                    .font(.hs(13)).foregroundStyle(HS.text)
            default: T("Nothing is being blocked. Choose what to block below, then turn it on.").font(.hs(13)).foregroundStyle(HS.textMuted)
            }
            if permissionFailed {
                T("iPhone needs your OK in Screen Time for blocking to work. Nothing was turned on.").font(.hs(12)).foregroundStyle(FreedomColor.slip)
            }
            HStack(spacing: 8) {
                if status == .off || status == .stopped {
                    action(status == .off ? "Turn on" : "Turn back on") {
                        Task { permissionFailed = !(await shield.turnOn()); now = Freedom.nowMs }
                    }
                }
                if status == .running || status == .stopped, s.pending?.edit != BlockEdit.master(false) {
                    action("Turn off") { edit(.master(false)) }
                }
            }
            .padding(.top, 4)
        }
    }

    private func pendingCard(_ p: PendingChange) -> some View {
        let ready = p.isReady(now)
        return card("A change is waiting") {
            D(p.edit.describe).font(.hs(14, .semibold)).foregroundStyle(HS.text)
            D(ready ? tr("Ready. Confirm within {0} or it will be dropped.").replacingOccurrences(of: "{0}", with: tr(BlockSettings.minutesLeft(p.expiresMs - now)))
              : tr("You asked for this on purpose, and the wait is there for the hard night. You can confirm in {0}.").replacingOccurrences(of: "{0}", with: tr(BlockSettings.minutesLeft(p.readyMs - now))))
                .font(.hs(13)).foregroundStyle(HS.textMuted)
            HStack(spacing: 8) {
                action("Confirm", enabled: ready) {
                    if case .refused(_, let why) = shield.confirmPending() { message = tr(why) } else { message = "" }
                    now = Freedom.nowMs
                }
                action("Cancel it") { shield.cancelPending(); message = "" }
            }
        }
    }

    private func whatToBlock(_ s: BlockSettings) -> some View {
        card("What to block") {
            switchRow("Adult sites", "Apple's adult-content filter in Safari and apps that show web pages, plus well-known sites by name.", s.adult) { edit(.flag(.ADULT, $0)) }
            switchRow("Gambling sites", "The biggest sportsbooks, casinos and poker sites.", s.gambling) { edit(.flag(.GAMBLING, $0)) }
            switchRow("Close loopholes", "Apps can't be deleted while this is on (deleting HolySteps would remove the blocks), and the clock stays automatic so a wait can't be skipped.", s.closeLoopholes) { edit(.flag(.LOOPHOLES, $0)) }
            D(tr("Turning something on happens at once. Turning something off waits {0}.").replacingOccurrences(of: "{0}", with: BlockSettings.waitLabel(s.delayMin)))
                .font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }

    private func switchRow(_ title: String, _ body: String, _ on: Bool, _ change: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: change)) {
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                T(body).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
        .tint(HS.goldButton)
    }

    /// iPhone only: shield whole apps and websites with Apple's picker (part of Complete; no Android counterpart).
    private func appsCard(_ s: BlockSettings) -> some View {
        let n = AppPick.count(s.apps)
        let can = account.canUse(.freedomShield)
        return card("Apps and websites") {
            T("Choose apps, categories or websites that won't open while blocking is on. Removing one waits like turning something off.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
            HStack {
                D(n == 0 ? tr("None chosen") : tr("{0} chosen").replacingOccurrences(of: "{0}", with: "\(n)")).font(.hs(14)).foregroundStyle(HS.text)
                Spacer()
                action(can ? "Choose" : "Unlock") {
                    if !can { paywall = true; return }
                    Task {
                        if !shield.authorized { _ = await shield.authorize() }
                        if shield.authorized {
                            selection = AppPick.decode(freedom.state.block.apps) ?? FamilyActivitySelection()
                            picking = true
                        } else { permissionFailed = true }
                    }
                }
            }
            if !can { T("Blocking whole apps comes with Complete. Site blocking is free.").font(.hs(11)).foregroundStyle(HS.textMuted) }
        }
    }

    private func listCard(title: String, body: String, input: Binding<String>, placeholder: String, button: String, items: Set<String>,
                          add: @escaping (String) -> Void, remove: @escaping (String) -> Void) -> some View {
        card(title) {
            T(body).font(.hs(12)).foregroundStyle(HS.textMuted)
            HStack(spacing: 8) {
                TextField(tr(placeholder), text: input)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .font(.hs(14)).padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                    .onChange(of: input.wrappedValue) { _, v in if v.count > 120 { input.wrappedValue = String(v.prefix(120)) } }
                action(button) {
                    if let n = BlockSettings.normalizeDomain(input.wrappedValue) { add(n) }
                    else { message = tr("That doesn't look like a site name. Try something like example.com.") }
                }
            }
            ForEach(items.sorted(), id: \.self) { name in
                HStack {
                    D(name).font(.hs(14)).foregroundStyle(HS.text)
                    Spacer()
                    action("Remove") { remove(name) }
                }
            }
        }
    }

    private func resolverCard(_ s: BlockSettings) -> some View {
        card("Who looks up sites for you") {
            T("Your phone asks a resolver for a site's address. Whichever you choose sees the names your phone looks up, and nothing else.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
            ChipLayout(spacing: 8) {
                ForEach(ResolverChoice.allCases, id: \.self) { r in
                    FreedomChip(label: r.label, selected: s.resolver == r) { if s.resolver != r { edit(.resolver(r)) } }
                }
            }
            T(s.resolver.detail).font(.hs(12)).foregroundStyle(HS.textSecondary)
            if s.enabled && s.resolver != .NETWORK && !shield.dnsOn {
                T("One more step: open Settings › General › VPN & Device Management › DNS, and choose HolySteps.")
                    .font(.hs(12)).foregroundStyle(FreedomColor.slip)
                action("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
            }
        }
    }

    private func delayCard(_ s: BlockSettings) -> some View {
        card("Waiting time") {
            T("How long you wait before turning protection down. A longer wait gives a hard moment time to pass. You can make it longer at any time, but shortening it waits too.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
            ChipLayout(spacing: 8) {
                ForEach(BlockSettings.delayOptions, id: \.self) { m in
                    FreedomChip(label: BlockSettings.waitLabel(m), selected: s.delayMin == m) { if s.delayMin != m { edit(.delay(m)) } }
                }
            }
        }
    }

    /// The partner's code (iPhone extra): with it, blocking turns off at once; without it, the wait applies.
    private func codeCard(_ s: BlockSettings) -> some View {
        card("Partner's code (optional)") {
            if !shield.hasCode {
                T("Hand your phone to someone you trust and let them type a 6-digit code only they know. With it, they can turn blocking off for you at once. Without it, the wait still works.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                SecureField(tr("6 digits"), text: $newCode).keyboardType(.numberPad).textContentType(.oneTimeCode)
                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                    .onChange(of: newCode) { _, v in let c = String(v.filter(\.isNumber).prefix(6)); if c != v { newCode = c } }
                action("Save code", enabled: newCode.count == 6) { shield.setCode(newCode); newCode = "" }
            } else {
                T("Your partner's code is set. They can type it here to turn blocking off at once, or to remove the code.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                SecureField(tr("Partner's code"), text: $code).keyboardType(.numberPad)
                    .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill)).disabled(shield.isLocked)
                if let msg = shield.lockoutMessage { D(msg).font(.hs(12)).foregroundStyle(.red) }
                else if codeWrong { T("That code isn't right.").font(.hs(12)).foregroundStyle(.red) }
                HStack(spacing: 8) {
                    if s.enabled { action("Turn off with code", enabled: !shield.isLocked) { codeWrong = !shield.turnOff(code: code); code = "" } }
                    action("Remove code", enabled: !shield.isLocked) { codeWrong = !shield.removeCode(code); code = "" }
                }
            }
        }
    }

    private var limitsCard: some View {
        card("What this can and can't do") {
            bullet("It uses Apple's Screen Time. HolySteps never sees or stores what you browse; the names you add stay on this phone.")
            bullet("It can be bypassed. Anyone who knows this phone's passcode can take HolySteps' Screen Time permission away in Settings. The wait only slows you down inside HolySteps.")
            bullet(partner.link?.alertProtection == true ? "If the Screen Time permission is taken away or blocking is turned off, your accountability partner is told that protection went off."
                   : "If you have an accountability partner, you can have them told when protection goes off. Switch it on in their settings.")
            bullet("Apple's filter covers Safari and apps that show web pages. Search engines' own safe search and YouTube's restricted mode can't be set by an app on iPhone; turn them on in those apps.")
            bullet("It's only as good as its lists. A new site can slip through. Add it to your own list, and keep your reasons close.")
        }
    }

    private func bullet(_ t: String) -> some View {
        HStack(alignment: .top, spacing: 6) { D("•").foregroundStyle(HS.faith); T(t).font(.hs(12)).foregroundStyle(HS.textSecondary) }
    }
}

#else
// ── App Store (Release) and simulator builds: no Screen Time, Family Controls or NetworkExtension code at all. ──
// The same names the rest of the app calls, with nothing behind them. `available` is false, so Freedom shows its
// step-by-step guide (BlockGuide) and none of this is ever on screen.

enum AppPick {
    /// There is no picker in this build, so a saved pick can't be read.
    static func decode(_ d: Data?) -> Data? { nil }
    static func count(_ d: Data?) -> Int { 0 }
    /// A pick can't be compared here, so only the first pick or the same pick counts as "not weaker".
    static func covers(_ new: Data, _ old: Data?) -> Bool { old == nil || old == new }
}

enum FreedomDNS {
    static func apply(_ r: ResolverChoice, on: Bool) async {}
    static func isOn() async -> Bool { false }
}

@MainActor
final class FreedomShield: ObservableObject {
    static let shared = FreedomShield()
    static var available: Bool { false }

    @Published private(set) var authorized = false
    @Published private(set) var dnsOn = false

    private init() {}

    var settings: BlockSettings { FreedomStore.shared.state.block }
    var status: FilterStatus { .unavailable }

    func authorize() async -> Bool { false }
    func turnOn() async -> Bool { false }
    func apply() {}
    func checkHealth() {}
    func stopForErase() {}

    /// Only the bookkeeping: the saved settings follow the same waiting rules, and nothing is blocked.
    @discardableResult
    func edit(_ e: BlockEdit) -> EditResult {
        FreedomStore.shared.updateReturning { st -> EditResult in
            let result = st.block.request(e, now: Freedom.nowMs)
            st.block = result.settings
            return result
        }
    }

    func confirmPending() -> EditResult {
        FreedomStore.shared.updateReturning { st -> EditResult in
            let result = st.block.confirmPending(now: Freedom.nowMs)
            st.block = result.settings
            return result
        }
    }

    func cancelPending() { FreedomStore.shared.update { $0.block = $0.block.cancelPending() } }
}

struct SiteBlockCard: View {
    var body: some View { EmptyView() }
}

struct SiteBlockView: View {
    var body: some View { EmptyView() }
}
#endif
