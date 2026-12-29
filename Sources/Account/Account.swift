import Foundation
import StoreKit
import Security
import CryptoKit
import UIKit
import UserNotifications

// Phase 2: the account and its plans, as Android does it (firebase/FirebaseAuthManager.kt, data/Plans.kt,
// data/WebStore.kt, data/WebCheckout.kt).
//
// Identity is Firebase anonymous sign-in: one stable account ID per install, no email or password. This talks to
// Firebase over its REST API (Identity Toolkit and Firestore) instead of bundling the Firebase SDK; the API key and
// project come from GoogleService-Info.plist at run time. Without that file the app runs without an account and
// every plan feature stays open (development builds).

enum FirebaseConfig {
    static let values: [String: Any]? = {
        guard let url = Bundle.main.url(forResource: "GoogleService-Info", withExtension: "plist"),
              let d = try? Data(contentsOf: url),
              let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return nil }
        return p
    }()
    static var apiKey: String? { values?["API_KEY"] as? String }
    static var projectId: String? { values?["PROJECT_ID"] as? String }
    static var isConfigured: Bool { apiKey != nil && projectId != nil }
}

/// The refresh token lives in the Keychain (this device only).
enum Keychain {
    static func set(_ value: String?, for key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key, kSecAttrService as String: "com.holysteps.app"]
        SecItemDelete(q as CFDictionary)
        guard let value, let d = value.data(using: .utf8) else { return }
        var add = q
        add[kSecValueData as String] = d
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key, kSecAttrService as String: "com.holysteps.app",
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

/// The four plans (Plans.kt Plan).
enum Plan: String, CaseIterable, Identifiable {
    case faith, fitness, cycle, wellness
    var id: String { rawValue }
    /// The plan names the store, the website and Android use.
    var name: String { ["faith": "Faith", "fitness": "Fitness", "cycle": "Cycle", "wellness": "Wellness"][rawValue]! }
    var emoji: String { ["faith": "🕊️", "fitness": "👣", "cycle": "🌸", "wellness": "💚"][rawValue]! }
    var tagline: String {
        switch self {
        case .faith: "Pray, rest and grow in the Word"
        case .fitness: "Move with purpose"
        case .cycle: "For women: know your body and your season"
        case .wellness: "For men: strength and health for every stage"
        }
    }
    var features: [String] {
        switch self {
        case .faith: ["Every recorded sermon: the whole Through the Bible series and sermons for what you're facing (this week's sermon stays free for everyone)",
                      "Prayer walk map: a short prayer for each place you pass", "Bible bedtime stories, night prayers and kids' bedtime stories",
                      "The full Audio Sanctuary: every prayer journey and soundscape",
                      "Every devotional plan, with each day's full reflection and challenge", "Verse images to share",
                      "Every Bible journey for your walks", "Every Scripture memory verse", "Family Faith Relay"]
        // No hymn or song line: on iPhone the built-in worship songs, hymns and your own music aren't locked (MusicView).
        // Only what the Fitness plan itself unlocks (Feature.plans): adaptiveCoach, formCoach, walkPlus, walkAiCheck, realStakes, wearableInsights.
        case .fitness: ["Adaptive Coach that learns your week", "Camera Form Coach for your reps", "Guided walk plans",
                        "Walk check: a coaching note on every walk", "Commitment challenges with streaks and points", "Sleep and heart insights from your ring or watch"]
        case .cycle: ["The full Women's Mental Health audio library: anxiety, PMS/PMDD, postpartum, grief, burnout, self-worth", "Every cycle phase insight", "Skin journal patterns through your cycle", "Cycle report to share with your doctor", "Partner coaching",
                      "Life and Wellness Trends with 90-day charts", "Weekly whole-person report: what really helps you",
                      "The baby tracker: feeds, sleep, diapers, growth charts, milestones and white noise",
                      "Body & energy: a daily log for menopause, arthritis, thyroid or chronic pain"]
        case .wellness: ["The full Men's Mental Health audio library: depression, anger, grief, anxiety, burnout, recovery", "Your whole men's wellness plan: every move, meal and mindset idea, each day", "Partner coaching: deeper guidance to support your partner through every phase",
                         "Life and Wellness Trends with 90-day charts", "Weekly whole-person report: what really helps you",
                         "Calm check, sleep sounds and breathing insights: what calms you most and how your nights compare",
                         "The baby tracker: feeds, sleep, diapers, growth charts, milestones and white noise",
                         "Body & energy: a daily log for menopause, arthritis, thyroid or chronic pain"]
        }
    }
    static let everyPlanPerks = ["Unlimited faith chat", "Host live rooms and group walks", "Lead up to 3 habit circles",
                                 "Your whole journal, not just the last 7 days", "Start groups of your own"]
}

/// Everything the app can lock (Plans.kt Feature): opens with one of its plans (all four when needsAll), or an
/// older tier from minTier up.
enum Feature: String {
    case bibleJourneys, versesPremium, sanctuaryFull, bibleAudio, devotionalPlans, familyRelay, prayerWalkMap
    case adaptiveCoach, formCoach, walkPlus, walkAiCheck, realStakes, wearableInsights
    case cycleInsights, partnerCoaching, trends, mensHealth, aiUnlimited, liveRooms, habitTemplates
    case babyTracker, bodyEnergy, hymns, bibleNotes, journalHistory, createGroup, church
    case freedomShield, faithCoach, spiritStress
    case mensMindAudio, womenMindAudio

    var minTier: Int {
        switch self {
        case .bibleJourneys, .versesPremium, .devotionalPlans, .prayerWalkMap, .wearableInsights, .mensHealth,
             .babyTracker, .bodyEnergy, .hymns, .bibleNotes, .journalHistory, .createGroup, .faithCoach, .spiritStress,
             .mensMindAudio, .womenMindAudio: 1
        case .aiUnlimited, .liveRooms: 2
        case .sanctuaryFull, .bibleAudio: 3
        case .adaptiveCoach, .formCoach, .walkPlus: 4
        case .cycleInsights, .trends: 5
        case .familyRelay, .realStakes, .partnerCoaching, .habitTemplates, .church, .freedomShield: 6
        case .walkAiCheck: 7
        }
    }
    var plans: Set<Plan> {
        switch self {
        case .mensMindAudio: [.wellness]
        case .womenMindAudio: [.cycle]
        case .spiritStress: [.faith, .wellness]
        case .bibleJourneys, .versesPremium, .sanctuaryFull, .bibleAudio, .devotionalPlans, .familyRelay, .prayerWalkMap, .hymns, .bibleNotes, .faithCoach: [.faith]
        case .adaptiveCoach, .formCoach, .walkPlus, .walkAiCheck, .realStakes: [.fitness]
        case .wearableInsights: [.fitness, .wellness]
        case .cycleInsights: [.cycle]
        case .partnerCoaching, .trends, .babyTracker, .bodyEnergy: [.cycle, .wellness]
        case .mensHealth: [.wellness]
        case .aiUnlimited, .liveRooms, .habitTemplates, .journalHistory, .createGroup, .church, .freedomShield: Set(Plan.allCases)
        }
    }
    var needsAll: Bool { self == .habitTemplates || self == .church || self == .freedomShield }
    /// "🔒 Faith plan": shown on a paid feature a person can't use yet, grayed out and not tappable (Android lockLabel).
    var lockLabel: String {
        if plans.count >= Plan.allCases.count { return tr("🔒 Any plan") }
        let names = Plan.allCases.filter { plans.contains($0) }.map { tr($0.name) }.joined(separator: tr(" or "))
        return tr("🔒 {0} plan").replacingOccurrences(of: "{0}", with: names)
    }
    /// The name the server and Android use for this feature ("bibleAudio" is "BIBLE_AUDIO").
    var serverKey: String {
        rawValue.reduce(into: "") { out, ch in if ch.isUppercase { out.append("_") }; out.append(contentsOf: ch.uppercased()) }
    }
    /// Free for everyone, like the big Bible apps: the whole Bible to read and hear, with highlights and notes.
    var freeLikeBibleApps: Bool { self == .bibleAudio || self == .bibleNotes }
    /// Android's paywall reason line for this feature.
    var lockMessage: String {
        switch self {
        case .bibleJourneys: "Every Bible journey is part of the Faith plan."
        case .versesPremium: "Verse images are part of the Faith plan.\nReading, highlights and notes stay free."
        case .sanctuaryFull: "The full Sanctuary, every journey and soundscape,\nis part of the Faith plan."
        case .bibleAudio: "Listening to the Bible, any chapter read aloud,\nis free for everyone."
        case .devotionalPlans: "Devotional plans are part of the Faith plan."
        case .familyRelay: "Family Faith Relay is part of the Faith plan."
        case .prayerWalkMap: "The Prayer walk map is part of the Faith plan:\na short prayer for each place you pass."
        case .hymns: "Every hymn and worship song\nis part of the Faith plan."
        case .bibleNotes: "Verse images are part of the Faith plan.\nReading, highlights and notes stay free."
        case .adaptiveCoach: "The Adaptive Coach is part of the Fitness plan:\nit learns your sleep, stress and week."
        case .formCoach: "The Camera Form Coach is part of the Fitness plan."
        case .walkPlus: "Guided walk plans and extra walk insights\nare part of the Fitness plan."
        case .walkAiCheck: "A written check on every walk\nis part of the Fitness plan."
        case .realStakes: "Commitment challenges are part of the Fitness plan."
        case .wearableInsights: "Sleep and heart insights from your ring or watch\ncome with the Fitness or Wellness plan. Steps stay free."
        case .cycleInsights: "Every cycle phase insight and your doctor report\nare part of the Cycle plan."
        case .partnerCoaching: "Partner coaching is part of the Cycle and Wellness plans."
        case .trends: "Your full Life and Wellness Trends\ncome with the Cycle or Wellness plan."
        case .mensHealth: "The men's wellness plan is part of the Wellness plan."
        case .babyTracker: "The baby tracker comes with the Cycle or Wellness plan:\nfeeds, sleep, diapers, growth and milestones."
        case .bodyEnergy: "The body & energy log comes with the Cycle or Wellness plan:\nyour energy, pain and rest days."
        case .aiUnlimited: "Unlimited faith guidance"
        case .liveRooms: "Hosting live rooms and group walks\ncomes with every plan. Joining is free."
        case .habitTemplates: "Custom habit circles come with Complete."
        case .journalHistory: "Your older entries are safe.\nEvery plan opens your whole journal."
        case .createGroup: "Groups, circles and posting on the prayer wall\ncome with any plan."
        case .church: "Your church comes with Complete,\nor a seat on your church's own plan."
        case .freedomShield: "Freedom Shield, real app and website blocking\nwith a partner's code, comes with Complete."
        case .spiritStress: "See how prayer days compare for stress and mood\nwith the Faith or Wellness plan."
        case .faithCoach: "Your private faith coach on this iPhone\nis part of the Faith plan."
        case .mensMindAudio: "The full Men's Mental Health audio library\ncomes with the Wellness plan.\nTwo sessions stay free — always."
        case .womenMindAudio: "The full Women's Mental Health audio library\ncomes with the Cycle plan.\nTwo sessions stay free — always."
        }
    }
    /// Which plan the paywall points at (null = Complete).
    var suggestedPlan: Plan? {
        switch self {
        case .spiritStress: .faith
        case .bibleJourneys, .versesPremium, .sanctuaryFull, .bibleAudio, .devotionalPlans, .familyRelay, .prayerWalkMap, .hymns, .bibleNotes, .faithCoach: .faith
        case .adaptiveCoach, .formCoach, .walkPlus, .walkAiCheck, .realStakes: .fitness
        case .cycleInsights, .partnerCoaching: .cycle
        case .mensHealth: .wellness
        case .wearableInsights, .trends, .babyTracker, .bodyEnergy: nil
        case .mensMindAudio: .wellness
        case .womenMindAudio: .cycle
        default: nil
        }
    }
}

/// The plan fields of /users/{uid}.
struct AccountDoc: Codable, Equatable {
    var isPremium = false, adminGrantedPremium = false
    var redeemedLicenseCode = ""
    var subscriptionTier = 0
    var premiumExpiresAt: Int64 = 0, playExpiresAt: Int64 = 0
    var faithEndsAt: Int64 = 0, fitnessEndsAt: Int64 = 0, cycleEndsAt: Int64 = 0, wellnessEndsAt: Int64 = 0
    var trialUsedAt: Int64 = 0
    var banned = false

    func endsAt(_ p: Plan) -> Int64 {
        switch p { case .faith: faithEndsAt; case .fitness: fitnessEndsAt; case .cycle: cycleEndsAt; case .wellness: wellnessEndsAt }
    }
    /// WebStore.runningTier: the older tier this account uses now (license, grant or older Play subscription), or 0.
    func runningTier(now: Int64) -> Int {
        let tier = (1...7).contains(subscriptionTier) ? subscriptionTier : 7
        // Admin grant: lifetime (premiumExpiresAt == 0) or timed (premiumExpiresAt > now). Android's isLifetime/
        // grantActive read the grant's expiry from this same field, gated on adminGrantedPremium — the backend
        // has no separate "adminGrantedUntil" field, so reading one here always came back 0 (never expiring).
        let adminGrant = isPremium && adminGrantedPremium && (premiumExpiresAt == 0 || premiumExpiresAt > now)
        let term = isPremium && !redeemedLicenseCode.isEmpty && premiumExpiresAt > now
        if adminGrant || term { return tier }
        if isPremium && !adminGrantedPremium && playExpiresAt > now { return tier }
        return 0
    }
    /// True when this account has an active admin grant.
    var hasAdminGrant: Bool { isPremium && adminGrantedPremium }
    /// Formatting only. Never pass lifetime sentinels to Foundation date formatters.
    static func displayEnd(_ ms: Int64) -> Date? {
        guard ms > 0, ms < 253_402_300_800_000 else { return nil } // Jan 1, year 10000
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    /// The admin grant expiry date, or nil for lifetime. Only meaningful alongside hasAdminGrant.
    var adminGrantExpiry: Date? {
        guard adminGrantedPremium, premiumExpiresAt > 0 else { return nil }
        return Self.displayEnd(premiumExpiresAt)
    }
    func running(now: Int64) -> Set<Plan> { Set(Plan.allCases.filter { endsAt($0) > now }) }
}

@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    // Local-only (LOCAL-ONLY-CONTRACT 4, owner decisions 1-2): HolySteps has no accounts. A plan is the App Store
    // subscription this Apple ID holds, read and verified on this iPhone by StoreKit 2 (Transaction.currentEntitlements,
    // Family Sharing included). Nothing about it is kept on HolySteps' server. `uid` is now this phone's own random member
    // id, used only inside end-to-end encrypted group items (it is never sent to the server in the clear).

    /// This phone's member id for groups (random, made once, sealed on the phone). Never an account id.
    @Published private(set) var uid: String? = AccountStore.memberId()
    /// The plan state worked out from this Apple ID's App Store entitlements (cached, MAC-protected, for a cold start).
    @Published private(set) var doc: AccountDoc? = AccountStore.loadCachedDoc() {
        didSet { AccountStore.cacheDoc(doc) }
    }
    @Published private(set) var status = ""
    /// Kept for older call sites: the free week is now the App Store's own introductory offer, so the server is never asked.
    @Published private(set) var trialAvailable: Bool?
    /// Plans whose App Store subscription renews by itself (no "ends" reminder for those, plan-lapse M3).
    @Published private(set) var renewingPlans: Set<Plan> = []
    /// A payment problem the App Store reports (billing retry or grace period), with the date access lasts until.
    @Published private(set) var paymentIssue: PaymentIssue?

    struct PaymentIssue: Equatable { let inGrace: Bool; let accessUntil: Date? }

    static let memberIdKey = "localMemberId"
    /// This phone's member id: the hash of its identity key (RelaySign), so every signed group message names its
    /// sender (RELAY-API "Message types v1 / signing"). The random id of earlier builds is kept as a fallback only while
    /// the Keychain can't be read.
    private static func memberId() -> String {
        if let id = RelaySign.myId { return id }
        if let id = UserDefaults.hs.string(forKey: memberIdKey), !id.isEmpty { return id }
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        let id = String((0..<24).map { _ in chars.randomElement()! })
        UserDefaults.hs.set(id, forKey: memberIdKey)
        return id
    }

    private static let docCacheKey = "accountDocCache"
    /// The cached plan state is HMAC-tagged with a key that lives only in this phone's Keychain (and is itself sealed in
    /// SealedDefaults), so editing it can't open a plan. StoreKit replaces it at every launch.
    private static let docCacheMacKey = "accountDocCacheMacKey"
    private static func cacheHmacKey() -> SymmetricKey {
        if let existing = Keychain.get(docCacheMacKey), let data = Data(base64Encoded: existing) {
            return SymmetricKey(data: data)
        }
        let fresh = SymmetricKey(size: .bits256)
        Keychain.set(fresh.withUnsafeBytes { Data($0) }.base64EncodedString(), for: docCacheMacKey)
        return fresh
    }
    private static func loadCachedDoc() -> AccountDoc? {
        guard let stored = UserDefaults.hs.dictionary(forKey: docCacheKey),
              let data = stored["data"] as? Data, let tagB64 = stored["mac"] as? String,
              let tag = Data(base64Encoded: tagB64) else { return nil }
        let expected = HMAC<SHA256>.authenticationCode(for: data, using: cacheHmacKey())
        guard Data(expected) == tag else { return nil }
        return try? JSONDecoder().decode(AccountDoc.self, from: data)
    }
    private static func cacheDoc(_ doc: AccountDoc?) {
        guard let doc, let data = try? JSONEncoder().encode(doc) else {
            UserDefaults.hs.removeObject(forKey: docCacheKey)
            return
        }
        let tag = HMAC<SHA256>.authenticationCode(for: data, using: cacheHmacKey())
        UserDefaults.hs.set(["data": data, "mac": Data(tag).base64EncodedString()], forKey: docCacheKey)
    }

    /// Plans are enforced in every Release build. Only a Debug build without the store setup (CI's UI tests, a developer's
    /// simulator) opens everything, so a release build can never ship with every feature open (plan-lapse L7).
    var configured: Bool {
        #if DEBUG
        return FirebaseConfig.isConfigured
        #else
        return true
        #endif
    }
    /// The plan clock: never goes back, and closes plans after 30 days without reaching Apple or HolySteps (plan-lapse H1).
    var now: Int64 { PlanClock.nowMs() }

    // MARK: What this person can use

    /// Every paid check goes through EntitlementGate (owner, Dec 15): StoreKit-verified ends cached sealed, the
    /// forward-only plan clock, 3 days of offline grace, refunds and server "not entitled" lock at once, ConfigGate.
    var gateInputs: EntitlementGate.Inputs {
        Self.mergedInputs(storeEnds: doc.map { d in Dictionary(uniqueKeysWithValues: Plan.allCases.map { ($0, d.endsAt($0)) }) } ?? [:],
                          accountEnds: AccountPass.ends, now: now, lastOnline: PlanClock.lastOnlineMs, denied: deniedPlans,
                          revoked: EntitlementGate.revokedPlans, configLocked: ConfigGate.locked)
    }

    /// Pure (tested): the App Store ends and the account pass's ends (a gift or a redeemed code), kept apart until here.
    /// A plan the account holds stays open by its own end even when an App Store purchase for it was refunded or turned
    /// down by the server; App Store verdicts never reach the account's plans, and the account never opens a refund.
    nonisolated static func mergedInputs(storeEnds: [Plan: Int64], accountEnds: [Plan: Int64], now: Int64, lastOnline: Int64,
                                         denied: Set<Plan>, revoked: Set<Plan>, configLocked: Bool) -> EntitlementGate.Inputs {
        var ends = storeEnds
        let account = Set(accountEnds.filter { $0.value > 0 }.keys)
        for (p, e) in accountEnds where e > (ends[p] ?? 0) { ends[p] = e }
        return .init(ends: ends, now: now, lastOnline: lastOnline, denied: denied.subtracting(account),
                     revoked: revoked.subtracting(account), configLocked: configLocked)
    }

    func canUse(_ f: Feature) -> Bool {
        guard configured else { return true }          // a Debug build without the store setup: everything open
        let key = f.serverKey
        if PlanOverrides.free.contains(key) { return true }
        if f.freeLikeBibleApps && !PlanOverrides.paid.contains(key) { return true }
        let running = runningPlans
        return f.needsAll ? running.isSuperset(of: Plan.allCases) : !f.plans.isDisjoint(with: running)
    }

    /// When `f` stops being open on this phone (ms), for the widgets and the watch: 0 when it isn't open, far ahead when
    /// it's free or this is a Debug build.
    func openUntilMs(_ f: Feature) -> Int64 {
        guard canUse(f) else { return 0 }
        guard configured, doc != nil, !(f.freeLikeBibleApps || PlanOverrides.free.contains(f.serverKey)) else { return now + 365 * 86_400_000 }
        let i = gateInputs
        let ends = f.plans.map { EntitlementGate.openUntil($0, i) }.filter { $0 > now }
        return ends.max() ?? now + 86_400_000
    }

    var runningPlans: Set<Plan> { EntitlementGate.running(gateInputs) }
    /// Plans open only through the 3-day offline grace.
    var plansInGrace: Set<Plan> { EntitlementGate.inGrace(gateInputs) }
    /// Plans the server's live check said aren't paid for (their products are on the sealed deny list).
    @Published private(set) var deniedPlans: Set<Plan> = []
    var hasAnyPlan: Bool { !runningPlans.isEmpty }
    /// Kept for tests and older call sites; the server free week is gone (the App Store's introductory offer is the free week).
    nonisolated static func shouldStartTrial(trialUsedAt: Int64, hasPlan: Bool, serverAvailable: Bool?) -> Bool {
        trialUsedAt == 0 && !hasPlan && serverAvailable == true
    }

    /// When this Apple ID's free week (the App Store introductory offer) ends or ended.
    var trialEnds: Date? {
        guard let used = doc?.trialUsedAt, used > 0 else { return nil }
        return Self.trialEnd(trialUsedAt: used)
    }

    nonisolated static func trialEnd(trialUsedAt: Int64) -> Date {
        Date(timeIntervalSince1970: Double(trialUsedAt) / 1000 + 7 * 86400)
    }

    /// The free week is on right now.
    var trialRunning: Bool {
        guard let end = trialEnds else { return false }
        return end > Date() && hasAnyPlan
    }

    /// When the free week ends, while it's all this person has (the only App Store entitlement is in its introductory
    /// offer): "Free week · ends Dec 17" (FreeWeekStatus). nil otherwise.
    var freeWeekEnd: Date? {
        guard configured, let end = trialEnds, end > Date(), StoreKitManager.shared.onlyIntroOffer else { return nil }
        return end
    }

    var planName: String {
        guard configured else { return "Development build" }
        let running = runningPlans
        if running.isSuperset(of: Plan.allCases) { return "Complete" }
        if !running.isEmpty { return Plan.allCases.filter { running.contains($0) }.map(\.name).joined(separator: " + ") }
        return "Free"
    }

    /// Display a single App Store date only when the store plans agree.
    /// Account grants have their own gift badge and never imply automatic renewal.
    var latestEnd: Date? {
        guard let doc else { return nil }
        let dates = Set(Plan.allCases.map { doc.endsAt($0) }.filter { $0 > now })
        guard dates.count == 1, let end = dates.first else { return nil }
        return AccountDoc.displayEnd(end)
    }

    // MARK: Start

    /// At launch: the App Store entitlements on this phone, then this install's HolySteps account (anonymous sign-in,
    /// ServerAccount; owner decision Dec 17) so the admin console can give it access and codes can be redeemed onto it.
    func start() async {
        await refreshAccount()
        await ServerAccount.shared.ensureSignedIn()
        guard !dailyStarted else { return }
        dailyStarted = true
        // Every 24 hours while the app stays open: StoreKit again, then the server's live check (owner, Dec 15).
        Task { @MainActor in
            while true {
                try? await Task.sleep(nanoseconds: 24 * 3600 * 1_000_000_000)
                await self.refreshAccount()
                await EntPass.refreshFromStore(force: true)
            }
        }
    }
    private var dailyStarted = false

    /// The server free week is gone: nothing starts by itself. Kept so older call sites compile.
    func autoStartTrial() async {}

    /// Setup is done and the current Terms are accepted.
    static var setUpAndAccepted: Bool {
        let d = UserDefaults.hs
        let setUp: Bool = d.object(forKey: "onboarded") != nil ? d.bool(forKey: "onboarded") : d.object(forKey: "name") != nil
        return setUp && Legal.accepted
    }

    func refreshTrialStatus() async {}

    /// This phone's member id (made on the phone; nothing is asked of the server).
    func ensureUid() async -> String? { uid }

    /// Why a shared action couldn't run, in words for the person.
    var notConnectedMessage: String {
        tr("Couldn't connect — check your internet connection and try again.")
    }

    /// The Firebase-backed HolySteps account token. Account features remain unavailable when the
    /// configuration plist is absent (for example, in an unconfigured local development build).
    func token(force: Bool = false) async -> String? { await ServerAccount.shared.token(force: force) }

    /// Keep the username/password account flow connected to the same Firebase project as the
    /// anonymous install account. The API key is read only from the bundled GoogleService plist.
    func signUp() async { await ServerAccount.shared.ensureSignedIn() }
    func endpoint(_ base: String) -> URL? {
        guard let key = FirebaseConfig.apiKey else { return nil }
        return URL(string: "\(base)?key=\(key)")
    }
    func request(_ url: URL, json: [String: Any]? = nil, form: String? = nil, token: String? = nil, method: String = "POST") -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        if let json {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: json)
        } else if let form {
            r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            r.httpBody = Data(form.utf8)
        }
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return r
    }
    func adoptIdentity(uid newUid: String, idToken: String, refreshToken: String, expiresIn: String?) {
        // UsernameAccount owns its Firebase identity after a successful password sign-in.
        ServerAccount.shared.adoptIdentity(uid: newUid, idToken: idToken, refreshToken: refreshToken, expiresIn: expiresIn)
    }

    /// After "Erase HolySteps on this phone" or the move of an older account: forget the member id and cached plan state.
    /// The HolySteps account goes too only on an erase (`account: true`); the older account's move keeps it.
    func forgetDeletedAccount(account: Bool = false) {
        if account { ServerAccount.shared.forget() }
        doc = nil
        status = ""
        UserDefaults.hs.removeObject(forKey: Self.memberIdKey)
        uid = Self.memberId()
    }

    /// The plans this Apple ID holds now, from StoreKit on this phone (no server).
    func refreshAccount() async {
        let sk = StoreKitManager.shared
        await sk.refreshOwned()
        var d = AccountDoc()
        var renewing: Set<Plan> = []
        let denied = EntitlementGate.deniedProducts
        // Only verified StoreKit entitlements the server hasn't turned down open plans.
        let allowed = sk.entitlements.filter { !denied.contains($0.productId) }
        let storeOpen = Set(allowed.flatMap { StoreKitManager.plans(forItem: $0.itemId) })
        deniedPlans = Set(sk.entitlements.filter { denied.contains($0.productId) }.flatMap { StoreKitManager.plans(forItem: $0.itemId) })
            .subtracting(storeOpen)
        // Refunds and revocations lock at once and get no grace; a fresh verified purchase opens the plan again.
        let revoked = EntitlementGate.revokedPlans.union(sk.revokedItems.flatMap { StoreKitManager.plans(forItem: $0) })
            .subtracting(storeOpen)
        EntitlementGate.setRevoked(revoked)
        for e in allowed {
            let ms = Int64(e.accessUntil.timeIntervalSince1970 * 1000)
            for p in StoreKitManager.plans(forItem: e.itemId) {
                switch p {
                case .faith: d.faithEndsAt = max(d.faithEndsAt, ms)
                case .fitness: d.fitnessEndsAt = max(d.fitnessEndsAt, ms)
                case .cycle: d.cycleEndsAt = max(d.cycleEndsAt, ms)
                case .wellness: d.wellnessEndsAt = max(d.wellnessEndsAt, ms)
                }
                if e.willRenew { renewing.insert(p) }
            }
            // The free week is the App Store's introductory offer: its end is the offer period's end.
            if e.introOffer { d.trialUsedAt = max(d.trialUsedAt, ms - FreeWeekStatus.lengthMs) }
        }
        // Offline: a plan whose end passed while this phone couldn't reach Apple keeps its cached end for 3 days (a renewal
        // it can't see yet), never after a refund, a revocation or a server "not entitled".
        if let old = doc {
            let n = now, online = PlanClock.lastOnlineMs
            for p in Plan.allCases where !storeOpen.contains(p) && !deniedPlans.contains(p) {
                let end = old.endsAt(p)
                guard EntitlementGate.keepsCachedEnd(end, now: n, lastOnline: online, revoked: revoked.contains(p)) else { continue }
                switch p {
                case .faith: d.faithEndsAt = end
                case .fitness: d.fitnessEndsAt = end
                case .cycle: d.cycleEndsAt = end
                case .wellness: d.wellnessEndsAt = end
                }
            }
        }
        // A gift or a redeemed code on the account (AccountPass): shown as "Gift" in Profile. Its plans reach the gate
        // through gateInputs, never through the App Store ends above.
        if let until = AccountPass.giftUntil(now: now) {
            d.isPremium = true
            d.adminGrantedPremium = true
            d.premiumExpiresAt = until
        }
        renewingPlans = renewing
        paymentIssue = sk.paymentIssue
        let before = doc == nil ? nil : runningPlans
        doc = d
        if let before { PlanLapseNotice.noteChange(from: before, to: runningPlans) }
        scheduleEndingNotice()
        // Paid-content keys go with the plans: a plan that closed takes its keys with it.
        ContentKeys.keepOnly(runningPlans)
    }

    /// The soonest end among the running plans that won't renew by themselves.
    var soonestEnd: Date? {
        guard let doc else { return nil }
        let ends = Plan.allCases.filter { !renewingPlans.contains($0) }.map { doc.endsAt($0) }.filter { $0 > now }
        return ends.min().map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    /// Plan notices for the soonest end of a plan that won't renew (plan-lapse M3): three days before, at 10 AM, and
    /// just after it has ended (L9), saying the person's data is kept (M4). The free week gets its own two (L8).
    func scheduleEndingNotice() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["planEnding", "planEnded", FreeWeekStatus.reminderId, FreeWeekStatus.endedId])
        // Teen Mode: no app-initiated notifications (decision 8).
        guard !TeenProfile.isTeen, let end = soonestEnd else { return }
        if let t = trialEnds, abs(end.timeIntervalSince(t)) < 3600 {
            scheduleFreeWeekReminder(end: t)
            return
        }
        let cal = Calendar.current
        let endDay = cal.startOfDay(for: end)
        let ending = Notify.date(CycleLogic.plus(endDay, -3), minute: 600)
        let words = PlanLapseNotice.endedWords(spanish: I18n.shared.spanish)
        let notes: [(String, Date?, String, String)] = [
            ("planEnding", ending, tr("Your plan ends in 3 days"),
             tr("It ends on") + " " + end.formatted(date: .long, time: .omitted) + ". " + tr("Everything you saved stays on this phone either way. Manage it in App Store settings.")),
            ("planEnded", end.addingTimeInterval(120), words.title, words.body),
        ]
        let due = notes.filter { ($0.1 ?? .distantPast) > Date() }
        guard !due.isEmpty else { return }
        Notify.whenAuthorized {
            for (id, at, title, body) in due {
                guard let at else { continue }
                let n = UNMutableNotificationContent()
                n.title = title
                n.body = body
                n.sound = .default
                n.userInfo = ["route": "tab:4"]
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
            NotificationBudget.trimSoon()
        }
    }

    /// "Your free week ends in 3 days" three days before, and "Your free week has ended" just after (plan-lapse L8).
    /// Only when notifications are already allowed: the free week never brings up the permission question.
    private func scheduleFreeWeekReminder(end: Date) {
        let spanish = I18n.shared.spanish
        var plan: [(String, Date, String, String)] = []
        if let at = FreeWeekStatus.reminderDate(end: end, now: Date()) {
            let w = FreeWeekStatus.reminder(end: end, spanish: spanish)
            plan.append((FreeWeekStatus.reminderId, at, w.title, w.body))
        }
        if end > Date(), renewingPlans.isEmpty {
            let w = FreeWeekStatus.ended(spanish: spanish)
            plan.append((FreeWeekStatus.endedId, end.addingTimeInterval(120), w.title, w.body))
        }
        guard !plan.isEmpty else { return }
        Task {
            let c = UNUserNotificationCenter.current()
            switch await c.notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: break
            default: return
            }
            for (id, at, title, body) in plan {
                let n = UNMutableNotificationContent()
                n.title = title
                n.body = body
                n.sound = .default
                n.userInfo = ["route": "tab:4"]
                let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                try? await c.add(UNNotificationRequest(identifier: id, content: n,
                                                       trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
            NotificationBudget.trimSoon()
        }
    }

    // MARK: HolySteps' own server (holysteps.org)

    static let site = "https://holysteps.org"

    struct Reply { let status: Int; let json: [String: Any] }

    // No web checkout on iOS: every plan the iPhone app sells is an In-App Purchase (StoreKitManager.swift), App Review
    // Guideline 3.1.1. A code redeems onto the HolySteps account (LicenseCode, ServerAccount.swift); the plans screen
    // never mentions or links buying anywhere else.
}

/// The plan clock (plan-lapse H1): plan end dates are compared with a time that never goes back, anchored to the
/// newest time Apple or HolySteps' server vouched for (a signed transaction's date, an HTTPS Date header) and to the
/// phone's uptime. Plans close after 30 days without reaching Apple or HolySteps, with "Connect to the internet once so
/// HolySteps can confirm your plan." Kept in this phone's Keychain (ThisDeviceOnly).
enum PlanClock {
    static let checkInDays: Double = 30
    private static let lastSeenKey = "planClockLastSeenMs", lastOnlineKey = "planClockLastOnlineMs"
    private static let lock = NSLock()
    private static var lastSeen: Int64 = Int64(Keychain.get(lastSeenKey) ?? "") ?? 0
    private static var lastOnline: Int64 = Int64(Keychain.get(lastOnlineKey) ?? "") ?? 0
    private static var lastPersist = Date.distantPast
    static let checkInMessage = "Connect to the internet once so HolySteps can confirm your plan."

    /// Pure rule: the time to use, from the wall clock and the newest trusted time seen.
    static func anchored(wallMs: Int64, lastSeenMs: Int64) -> Int64 { max(wallMs, lastSeenMs) }

    /// Pure rule: whether plans wait for a check-in.
    static func needsCheckIn(nowMs: Int64, lastOnlineMs: Int64) -> Bool {
        lastOnlineMs > 0 && Double(nowMs - lastOnlineMs) > checkInDays * 86_400_000
    }

    static func nowMs() -> Int64 {
        lock.lock(); defer { lock.unlock() }
        let wall = Int64(Date().timeIntervalSince1970 * 1000)
        let n = anchored(wallMs: wall, lastSeenMs: lastSeen)
        if n > lastSeen { lastSeen = n; persistSoon() }
        return n
    }

    /// The last time Apple or HolySteps answered (Keychain, ThisDeviceOnly). 0 = never.
    static var lastOnlineMs: Int64 {
        lock.lock(); defer { lock.unlock() }
        return lastOnline
    }

    static var needsCheckIn: Bool {
        let n = nowMs()
        lock.lock(); defer { lock.unlock() }
        if lastOnline == 0 { lastOnline = n; Keychain.set(String(n), for: lastOnlineKey) }
        return needsCheckIn(nowMs: n, lastOnlineMs: lastOnline)
    }

    /// A time Apple or HolySteps vouched for (an HTTPS answer's Date header, a signed transaction's date).
    static func noteTrusted(_ date: Date) {
        let ms = Int64(date.timeIntervalSince1970 * 1000)
        lock.lock(); defer { lock.unlock() }
        if ms > lastSeen { lastSeen = ms }
        lastOnline = max(lastOnline, ms)
        Keychain.set(String(lastSeen), for: lastSeenKey)
        Keychain.set(String(lastOnline), for: lastOnlineKey)
    }

    /// Reads the Date header of an HTTPS answer from HolySteps or Apple.
    static func observe(_ response: URLResponse?) {
        guard let h = response as? HTTPURLResponse, let raw = h.value(forHTTPHeaderField: "Date") else { return }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let d = f.date(from: raw) { noteTrusted(d) }
    }

    /// The App Store answered (the catalog loaded): online, without a server time.
    static func noteOnline() {
        let n = nowMs()
        lock.lock(); defer { lock.unlock() }
        lastOnline = max(lastOnline, n)
        Keychain.set(String(lastOnline), for: lastOnlineKey)
    }

    private static func persistSoon() {
        guard Date().timeIntervalSince(lastPersist) > 3600 else { return }
        lastPersist = Date()
        Keychain.set(String(lastSeen), for: lastSeenKey)
    }
}

/// What the person is told when a plan or the free week ends (plan-lapse M4): their data is kept, features only lock.
/// A one-time card on the first launch after a lapse lists what is now locked.
enum PlanLapseNotice {
    static let pendingKey = "planLapse.pendingCard"

    static func endedWords(spanish: Bool) -> (title: String, body: String) {
        spanish
            ? ("Tu plan terminó", "Todo lo que guardaste sigue aquí, y todo vuelve en cuanto elijas un plan de nuevo. Toca para ver los planes.")
            : ("Your plan has ended", "Everything you saved is still here, and it all comes back the moment you pick a plan again. Tap to see the plans.")
    }

    /// Plans that were running and now aren't: the one-time card names them.
    @MainActor static func noteChange(from old: Set<Plan>, to new: Set<Plan>) {
        let ended = old.subtracting(new)
        guard !ended.isEmpty else { return }
        UserDefaults.hs.set(ended.map(\.rawValue).sorted(), forKey: pendingKey)
    }

    static var pendingPlans: [Plan] { (UserDefaults.hs.stringArray(forKey: pendingKey) ?? []).compactMap(Plan.init(rawValue:)) }
    static func dismiss() { UserDefaults.hs.removeObject(forKey: pendingKey) }
}

/// The website's price list (/api/holysteps/plans), with the store's own prices until it answers.
struct StoreItem: Identifiable, Decodable {
    let id: String
    let kind: String
    let name: String
    let plans: [String]
    let seats: Int
    let period: String
    let price: Double
    let listPrice: Double
    let percentOff: Double
    var priceText: String { String(format: "$%.2f", price) }
    var per: String { period == "month" ? tr("/month") : period == "year" ? tr("/year") : tr(" for 2 years") }
}

@MainActor
final class StorePrices: ObservableObject {
    static let shared = StorePrices()
    @Published private(set) var items: [StoreItem] = StorePrices.defaults

    /// The usual prices (USD), the same as the admin console's, shown until the website's list answers. Churches have
    /// no price in the iPhone app (Guideline 3.1.3(c): contact only), so they aren't here.
    static let defaults: [StoreItem] = {
        func s(_ id: String, _ kind: String, _ name: String, _ plans: [String], _ period: String, _ price: Double, _ seats: Int = 1) -> StoreItem {
            StoreItem(id: id, kind: kind, name: name, plans: plans, seats: seats, period: period, price: price, listPrice: price, percentOff: 0)
        }
        let all = ["faith", "fitness", "cycle", "wellness"]
        // Shown only until the server's and the App Store's prices load; the same set prices as the server.
        let single: [String: (Double, Double)] = ["faith": (3.00, 20.99), "fitness": (3.00, 22.99), "cycle": (3.00, 20.99), "wellness": (3.00, 20.99)]
        // Choose 2 (any two plans): $6.00 a month, $39.99 a year, between a single plan and Complete.
        return all.flatMap { p in [s("\(p)_monthly", "plan", Plan(rawValue: p)!.name, [p], "month", single[p]!.0),
                                   s("\(p)_yearly", "plan", Plan(rawValue: p)!.name, [p], "year", single[p]!.1)] } + [
            s("choose2_monthly", "choose2", "Choose 2", [], "month", 6.00), s("choose2_yearly", "choose2", "Choose 2", [], "year", 39.99),
            s("complete_monthly", "complete", "Complete", all, "month", 10.00), s("complete_yearly", "complete", "Complete", all, "year", 66.99),
            // No 2-year plan on iPhone.
            s("couple_yearly", "family", "Couple", ["faith", "cycle", "wellness"], "year", 99.99, 2), s("family_yearly", "family", "Family", all, "year", 119.99, 6),
        ]
    }()

    /// What four single-purpose apps cost in a year, next to Complete: the main rivals' published US yearly prices as of
    /// Dec 5, 2026 (Hallow $69.99, Flo $59.99, Strava $79.99, Calm $69.99 = $279.96). The website names them; the app
    /// keeps it general. Same list as Android's WebStore.SEPARATE_APPS and the table on holysteps.html.
    nonisolated static let separateApps: [(String, Double)] = [("A prayer app", 69.99), ("A period tracker", 59.99),
                                                              ("A fitness app", 79.99), ("A calm and sleep app", 69.99)]
    nonisolated static var separateAppsTotal: Double { separateApps.reduce(0) { $0 + $1.1 } }

    /// Setup's line under the plans that fit: Complete (all four) against just those plans, each bought on its own.
    nonisolated static func completeNote(completeText: String, complete: Double, apart: Double, count: Int) -> String {
        let diff = complete - apart
        if diff < -0.005 { return tr("Or all four as Complete for \(completeText)/yr, \(String(format: "$%.2f", -diff)) less than these \(count) on their own.") }
        if diff < 0.005 { return tr("Or all four as Complete for \(completeText)/yr, the same as these \(count) on their own.") }
        return tr("Or all four as Complete for \(completeText)/yr, just \(String(format: "$%.2f", diff)) more than these \(count).")
    }

    func item(_ id: String) -> StoreItem? { items.first { $0.id == id } }

    /// The price to show for an item: the App Store's own price (in the person's currency) wins once it loads; until
    /// then the website's list, then the built-in fallback above.
    func shown(_ id: String, teen: Bool = TeenProfile.isTeen) -> (text: String, value: Double)? {
        if let p = StoreKitManager.shared.product(for: id) { return (p.displayPrice, NSDecimalNumber(decimal: p.price).doubleValue) }
        // Teen Mode never shows a website price: only the App Store's own (TEEN-CONTRACT owner decisions).
        if teen { return nil }
        return item(id).map { ($0.priceText, $0.price) }
    }

    func refresh() async {
        guard !TeenProfile.isTeen, let url = URL(string: "https://holysteps.org/api/holysteps/plans"),
              let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        struct Wrap: Decodable { let plans: [StoreItem] }
        if let w = try? JSONDecoder().decode(Wrap.self, from: data), !w.plans.isEmpty { items = w.plans }
    }
}


/// What the admin console has changed without a new release ("Free or paid"): features made free for everyone, and
/// features put behind their plan. The saved copy is used at once; the server's answer replaces it in the background.
enum PlanOverrides {
    private static let freeKey = "planOverridesFree", paidKey = "planOverridesPaid"
    static var free: Set<String> { Set(UserDefaults.hs.stringArray(forKey: freeKey) ?? []) }
    static var paid: Set<String> { Set(UserDefaults.hs.stringArray(forKey: paidKey) ?? []) }

    /// The server's Ed25519 public key for /api/holysteps/app-config (appConfigSign.ts). Public keys are safe to
    /// embed — verification only ever needs this half of the pair, never the private key that signs responses.
    private static let appConfigPublicKeyB64 = "8w/Eg9/J2xLASNmOfSFvPeZ6buGYxB0oX3Af3LNSkNQ="

    /// This app-config endpoint is unauthenticated by design (features.ts: read on every launch, no account needed)
    /// and controls which features are globally free or paid — exactly what a MITM on a network with a rogue CA
    /// installed (a compromised proxy, a malicious configuration profile) would want to rewrite, TLS or not. The
    /// server signs the payload (appConfigSign.ts) so this verifies it's genuinely ours before trusting a single
    /// field from it; this must match that server's appConfigCanonicalBytes exactly, byte for byte, or every real
    /// response fails too, so change the two together.
    private static func canonicalBytes(flags: [String], free: [String], paid: [String]) -> Data? {
        func jsonArray(_ items: [String]) -> String? {
            guard let d = try? JSONSerialization.data(withJSONObject: items.sorted(), options: []) else { return nil }
            return String(data: d, encoding: .utf8)
        }
        guard let flagsJson = jsonArray(flags), let freeJson = jsonArray(free), let paidJson = jsonArray(paid) else { return nil }
        return Data("{\"flags\":\(flagsJson),\"access\":{\"free\":\(freeJson),\"paid\":\(paidJson)}}".utf8)
    }

    private static func verified(sig: String, flags: [String], free: [String], paid: [String]) -> Bool {
        guard let sigData = Data(base64Encoded: sig), !sigData.isEmpty,
              let keyData = Data(base64Encoded: appConfigPublicKeyB64),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData),
              let bytes = canonicalBytes(flags: flags, free: free, paid: paid) else { return false }
        return publicKey.isValidSignature(sigData, for: bytes)
    }

    static func sync() async {
        guard let url = URL(string: "https://holysteps.org/api/holysteps/app-config"),
              let (d, _) = try? await CertPinning.session.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let access = j["access"] as? [String: Any] else { return }
        let flagsRaw = j["flags"] as? [String] ?? []
        let freeRaw = access["free"] as? [String] ?? []
        let paidRaw = access["paid"] as? [String] ?? []
        // Verify against the exact arrays the server signed, before any of our own sanitizing below — a payload
        // that fails this check (missing/invalid sig) is dropped entirely rather than partially trusted.
        guard verified(sig: j["sig"] as? String ?? "", flags: flagsRaw, free: freeRaw, paid: paidRaw) else { return }
        // The console's on/off switches: usage analytics only reports while its switch is on.
        FeatureUse.shared.setFlag(flagsRaw.contains(FeatureUse.flag))
        // The owner's switch for shareable Scripture Duel challenges (default on; off hides the buttons and shows "paused").
        DuelChallengeFlag.set(fromFlags: flagsRaw)
        // My Faith Family (default on; off hides the screen, adds no token to links and makes no mailbox calls).
        FaithFamilyFlag.set(fromFlags: flagsRaw)
        let free = freeRaw.filter { $0.count < 40 }
        let paid = paidRaw.filter { $0.count < 40 && !free.contains($0) }
        UserDefaults.hs.set(free, forKey: freeKey)
        UserDefaults.hs.set(paid, forKey: paidKey)
    }
}
