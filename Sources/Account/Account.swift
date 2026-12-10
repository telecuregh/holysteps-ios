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
                      "Life and Health Trends with 90-day charts", "Weekly whole-person report: what really helps you",
                      "The baby tracker: feeds, sleep, diapers, growth charts, milestones and white noise",
                      "Body & energy: a daily log for menopause, arthritis, thyroid or chronic pain"]
        case .wellness: ["The full Men's Mental Health audio library: depression, anger, grief, anxiety, burnout, recovery", "Your whole men's health plan: every move, meal and mindset idea, each day", "Partner coaching: deeper guidance to support your partner through every phase",
                         "Life and Health Trends with 90-day charts", "Weekly whole-person report: what really helps you",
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
        case .bibleAudio: "Listening to the Bible, any chapter read aloud,\nis part of the Faith plan."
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
        case .trends: "Your full Life and Health Trends\ncome with the Cycle or Wellness plan."
        case .mensHealth: "The men's health plan is part of the Wellness plan."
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
    /// The admin grant expiry date, or nil for lifetime. Only meaningful alongside hasAdminGrant.
    var adminGrantExpiry: Date? {
        guard adminGrantedPremium, premiumExpiresAt > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(premiumExpiresAt) / 1000)
    }
    func running(now: Int64) -> Set<Plan> { Set(Plan.allCases.filter { endsAt($0) > now }) }
}

@MainActor
final class AccountStore: ObservableObject {
    static let shared = AccountStore()

    @Published private(set) var uid: String? = UserDefaults.standard.string(forKey: "accountUid") {
        // Another account on this phone: its free week has to be asked about again.
        didSet { if uid != oldValue { trialAvailable = nil } }
    }
    /// Seeded from the last server response (Android seeds the same way from DataStore) so a returning paying
    /// subscriber sees correct access immediately on a cold start, even fully offline — RootTabView renders
    /// before start()'s network round trip resolves, and canUse() returns false while doc is nil, so without
    /// this every gated feature looked locked until the refresh finished, or for the whole session if it never
    /// could reach the server. refreshAccount() still overwrites this as soon as it succeeds.
    @Published private(set) var doc: AccountDoc? = AccountStore.loadCachedDoc() {
        didSet { AccountStore.cacheDoc(doc) }
    }
    @Published private(set) var status = ""
    /// The server's answer to "can the free week still start for this account on this phone?" (POST
    /// /holysteps/api/trial/status: once per account and once per phone). nil until it has answered (not asked yet,
    /// offline, server busy): then the free week isn't started, and it's asked again next time.
    @Published private(set) var trialAvailable: Bool?
    /// A start is on its way (launch and a return to the app can both ask at once): never two at the same time.
    private var trialStarting = false
    private var idToken: String?
    private var idTokenExpires = Date.distantPast
    private let session = URLSession(configuration: .ephemeral)
    private static let docCacheKey = "accountDocCache"
    /// UserDefaults is a plain plist: anyone with file access to the app's container (no jailbreak needed — a
    /// backup-extraction tool is enough) can open and edit it directly, which would otherwise let someone grant
    /// themselves premium offline just by rewriting this one cached doc. HMAC-tagging it with a key that only ever
    /// lives in the Keychain means an edit that doesn't also know that key decodes into a mismatched tag and is
    /// rejected — the server stays the actual source of truth (refreshAccount() always overwrites this on success);
    /// this only raises the bar on the offline window between launches.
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
        guard let stored = UserDefaults.standard.dictionary(forKey: docCacheKey),
              let data = stored["data"] as? Data, let tagB64 = stored["mac"] as? String,
              let tag = Data(base64Encoded: tagB64) else { return nil }
        let expected = HMAC<SHA256>.authenticationCode(for: data, using: cacheHmacKey())
        guard Data(expected) == tag else { return nil }
        return try? JSONDecoder().decode(AccountDoc.self, from: data)
    }
    private static func cacheDoc(_ doc: AccountDoc?) {
        guard let doc, let data = try? JSONEncoder().encode(doc) else {
            UserDefaults.standard.removeObject(forKey: docCacheKey)
            return
        }
        let tag = HMAC<SHA256>.authenticationCode(for: data, using: cacheHmacKey())
        UserDefaults.standard.set(["data": data, "mac": Data(tag).base64EncodedString()], forKey: docCacheKey)
    }

    var configured: Bool { FirebaseConfig.isConfigured }
    var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: What this person can use

    func canUse(_ f: Feature) -> Bool {
        guard configured else { return true }          // no Firebase file: a development build, everything open
        // The admin console's "Free or paid" choices (PlanOverrides) come before the app's own rules.
        let key = f.serverKey
        if PlanOverrides.free.contains(key) { return true }
        if f.freeLikeBibleApps && !PlanOverrides.paid.contains(key) { return true }
        guard let doc else { return false }
        if doc.runningTier(now: now) >= f.minTier { return true }
        let running = doc.running(now: now)
        return f.needsAll ? running.isSuperset(of: Plan.allCases) : !f.plans.isDisjoint(with: running)
    }

    var runningPlans: Set<Plan> { doc?.running(now: now) ?? [] }
    var hasAnyPlan: Bool { (doc?.runningTier(now: now) ?? 0) > 0 || !runningPlans.isEmpty }
    /// Whether the free week starts by itself now: never used on this account, no plan running, and the server has said
    /// this account on this phone can still start it. (Nothing in the app offers it: it just starts, or it doesn't.)
    nonisolated static func shouldStartTrial(trialUsedAt: Int64, hasPlan: Bool, serverAvailable: Bool?) -> Bool {
        trialUsedAt == 0 && !hasPlan && serverAvailable == true
    }

    /// When this account's free week ends (or ended): the server gives all four plans for 7 days from trialUsedAt.
    var trialEnds: Date? {
        guard let used = doc?.trialUsedAt, used > 0 else { return nil }
        return Self.trialEnd(trialUsedAt: used)
    }

    nonisolated static func trialEnd(trialUsedAt: Int64) -> Date {
        Date(timeIntervalSince1970: Double(trialUsedAt) / 1000 + 7 * 86400)
    }

    /// The free week is on right now (it was started, and its plans haven't ended yet). Nothing in the app offers it; the
    /// person who has it is told it's their free week and when it ends (freeWeekEnd), and never sees the word "trial". The
    /// first-week path and the day-6 "Your week" card show only while this is true.
    var trialRunning: Bool {
        guard let end = trialEnds else { return false }
        return end > Date() && hasAnyPlan
    }

    /// When the free week ends, while it's all this account has (nothing bought): Profile's plan row, Plan and account and
    /// the plans screen show "Free week · ends Dec 17" (FreeWeekStatus). nil otherwise.
    var freeWeekEnd: Date? {
        guard configured, let doc, let end = trialEnds,
              FreeWeekStatus.onlyFreeWeek(doc: doc, now: now, ownsStoreItems: !StoreKitManager.shared.ownedItems.isEmpty) else { return nil }
        return end
    }

    var planName: String {
        guard configured else { return "Development build" }
        let running = runningPlans
        if running.isSuperset(of: Plan.allCases) { return "Complete" }
        if !running.isEmpty { return Plan.allCases.filter { running.contains($0) }.map(\.name).joined(separator: " + ") }
        let tier = doc?.runningTier(now: now) ?? 0
        if tier > 0 { return ["Basic", "Plus", "Faith", "Fit", "Wellness", "Family", "Maximum"][tier - 1] }
        return "Free"
    }

    /// The latest end date among the running plans (for "Renews or ends on …").
    var latestEnd: Date? {
        guard let doc else { return nil }
        let ends = Plan.allCases.map { doc.endsAt($0) }.filter { $0 > now }
        return ends.max().map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    // MARK: Sign-in (anonymous, like Android)

    func start() async {
        guard configured else { return }
        if Keychain.get("refreshToken") == nil { await signUp() }
        // After a reinstall the Keychain still holds the refresh token but UserDefaults lost the account id, and
        // refreshAccount() needs the id before it would ever refresh the token: get the id back from the token first.
        else if uid == nil { _ = await token(force: true) }
        await refreshAccount()
        await autoStartTrial()
    }

    /// A new person's free week of everything starts by itself: nobody taps to begin it, and nothing in the app offers
    /// it. Once the account has arrived, at every launch and every return to the app: if it was never used on this
    /// account and no plan runs, the server is asked whether it can still start for this account on this phone (once
    /// per account, once per phone), and it's started when it can. When it can't, nothing is said. Nothing is
    /// remembered on the phone, so a phone an admin frees again ("Allow free week") gets it at the next launch.
    ///
    /// Never before setup is finished and the Terms are accepted (the app's root starts the account under those screens).
    /// Once the server has said no, it isn't asked again until the next launch or another account.
    func autoStartTrial() async {
        guard Self.setUpAndAccepted, !trialStarting, configured, trialAvailable != false,
              let doc, doc.trialUsedAt == 0, !hasAnyPlan else { return }
        trialStarting = true
        defer { trialStarting = false }
        await refreshTrialStatus()
        guard let fresh = self.doc,
              Self.shouldStartTrial(trialUsedAt: fresh.trialUsedAt, hasPlan: hasAnyPlan, serverAvailable: trialAvailable) else { return }
        _ = await startTrial()
    }

    /// Setup is done (HolyStepsApp's "onboarded", which defaults to a saved name for people from before setup existed)
    /// and the current Terms and Privacy Policy are accepted.
    static var setUpAndAccepted: Bool {
        let d = UserDefaults.standard
        let setUp: Bool = d.object(forKey: "onboarded") != nil ? d.bool(forKey: "onboarded") : d.object(forKey: "name") != nil
        return setUp && Legal.accepted
    }

    /// Asks the server whether the free week can still start for this account on this phone (nothing is started).
    /// No answer (offline, server busy) keeps the last answer, or none.
    func refreshTrialStatus() async {
        guard configured, let doc, doc.trialUsedAt == 0, !hasAnyPlan else { return }
        let asked = uid
        guard let r = await post("/holysteps/api/trial/status", ["device": deviceHash]),
              (200..<300).contains(r.status), let available = r.json["available"] as? Bool, uid == asked else { return }
        trialAvailable = available
    }

    /// The account id, signing in first when there isn't one yet (no connection at launch, or a reinstall).
    /// Everything that writes shared data (partner link, circles, groups) asks this instead of giving up.
    func ensureUid() async -> String? {
        if let uid { return uid }
        await start()
        return uid
    }

    /// Why ensureUid() came back empty, in words for the person.
    var notConnectedMessage: String {
        configured ? tr("Couldn't connect — check your internet connection and try again.")
                   : tr("This build isn't connected to HolySteps accounts. Please update the app.")
    }

    /// Exposed (not private) so UsernameAccount.swift's Identity Toolkit calls (link/sign-in/update password) can
    /// reuse the exact same request plumbing this file already uses for anonymous sign-up and token refresh.
    func endpoint(_ base: String) -> URL? {
        guard let key = FirebaseConfig.apiKey else { return nil }
        return URL(string: "\(base)?key=\(key)")
    }

    func request(_ url: URL, json: [String: Any]? = nil, form: String? = nil, token: String? = nil, method: String = "POST") -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        // Firebase App Check (AppCheck.swift), monitor mode: sent when a token is at hand, never waited for here.
        if let check = AppCheck.latest { r.setValue(check, forHTTPHeaderField: "X-Firebase-AppCheck") }
        if let json { r.httpBody = try? JSONSerialization.data(withJSONObject: json); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let form { r.httpBody = form.data(using: .utf8); r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type") }
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return r
    }

    /// Also used by UsernameAccount.swift to start a fresh anonymous identity before creating an account.
    func signUp() async {
        guard let url = endpoint("https://identitytoolkit.googleapis.com/v1/accounts:signUp") else { return }
        guard let (data, resp) = try? await session.data(for: request(url, json: ["returnSecureToken": true])),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = j["idToken"] as? String, let refresh = j["refreshToken"] as? String, let local = j["localId"] as? String else {
            status = tr("Couldn't connect — check your internet connection."); return
        }
        Keychain.set(refresh, for: "refreshToken")
        setToken(id, expiresIn: j["expiresIn"] as? String)
        uid = local
        UserDefaults.standard.set(local, forKey: "accountUid")
        status = ""
    }

    func setToken(_ t: String, expiresIn: String?) {
        idToken = t
        idTokenExpires = Date().addingTimeInterval((Double(expiresIn ?? "3600") ?? 3600) - 120)
    }

    /// Switches this phone to a different signed-in identity — the Firebase user a username/password account
    /// resolves to — replacing whatever anonymous or previous identity it had. Mirrors Android's
    /// auth.signInWithEmailAndPassword swapping the current FirebaseUser (data/Account.kt's signInWith).
    /// Used by UsernameAccount.swift; refreshAccount() should be called right after so `doc` (and therefore
    /// subscription access) reflects the new identity immediately.
    func adoptIdentity(uid newUid: String, idToken: String, refreshToken: String, expiresIn: String?) {
        Keychain.set(refreshToken, for: "refreshToken")
        setToken(idToken, expiresIn: expiresIn)
        uid = newUid
        UserDefaults.standard.set(newUid, forKey: "accountUid")
    }

    /// After "Delete my account" (AccountDeletion): this phone forgets the deleted account's sign-in, id and cached plan.
    /// The next launch (or the next thing that needs an account, ensureUid) starts a new one, as on a first install.
    func forgetDeletedAccount() {
        Keychain.set(nil, for: "refreshToken")
        idToken = nil
        idTokenExpires = Date.distantPast
        uid = nil
        UserDefaults.standard.removeObject(forKey: "accountUid")
        doc = nil
        status = ""
    }

    /// A fresh ID token for HolySteps' server and Firestore (refreshed a couple of minutes before it runs out).
    func token(force: Bool = false) async -> String? {
        if !force, let idToken, Date() < idTokenExpires { return idToken }
        guard let refresh = Keychain.get("refreshToken"),
              let url = endpoint("https://securetoken.googleapis.com/v1/token") else { return nil }
        let form = "grant_type=refresh_token&refresh_token=\(refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh)"
        guard let (data, resp) = try? await session.data(for: request(url, form: form)),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if (resp as? HTTPURLResponse)?.statusCode != 200 {
            // The account was removed (for example a deletion request): start a fresh one.
            if (resp as? HTTPURLResponse)?.statusCode == 400 {
                Keychain.set(nil, for: "refreshToken")
                // A username account on this phone whose session was ended (its password was reset on another
                // phone, which signs every other phone out): keep the account's name here and say so, rather than
                // quietly carrying on as a new nobody. The phone still gets an identity of its own so everything
                // else keeps working; Account shows "Signed out" with Sign in again (Account.status.sessionEnded).
                if let name = UserDefaults.standard.string(forKey: "usernameAccountName"),
                   UserDefaults.standard.string(forKey: "usernameAccountUid") == uid {
                    idToken = nil
                    await signUp()
                    status = tr("You were signed out of @\(name) on this phone, maybe because its password was changed. Sign in again in Profile → Account.")
                    return idToken
                }
                await signUp(); return idToken
            }
            return nil
        }
        if let id = j["id_token"] as? String { setToken(id, expiresIn: j["expires_in"] as? String) }
        if let r = j["refresh_token"] as? String { Keychain.set(r, for: "refreshToken") }
        if let u = j["user_id"] as? String, u != uid { uid = u; UserDefaults.standard.set(u, forKey: "accountUid") }
        return idToken
    }

    /// Reads /users/{uid} from Firestore (only this account can read its own document).
    func refreshAccount() async {
        guard configured, let project = FirebaseConfig.projectId, let uid, let tok = await token(),
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/users/\(uid)") else { return }
        guard let (data, resp) = try? await session.data(for: request(url, token: tok, method: "GET")) else { return }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { doc = AccountDoc(); return }
        guard code == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let f = j["fields"] as? [String: [String: Any]] else { return }
        func int(_ k: String) -> Int64 {
            if let s = f[k]?["integerValue"] as? String { return Int64(s) ?? 0 }
            if let d = f[k]?["doubleValue"] as? Double { return Int64(d) }
            return 0
        }
        func bool(_ k: String) -> Bool { f[k]?["booleanValue"] as? Bool ?? false }
        func str(_ k: String) -> String { f[k]?["stringValue"] as? String ?? "" }
        doc = AccountDoc(isPremium: bool("isPremium"), adminGrantedPremium: bool("adminGrantedPremium"), redeemedLicenseCode: str("redeemedLicenseCode"),
                         subscriptionTier: Int(int("subscriptionTier")), premiumExpiresAt: int("premiumExpiresAt"), playExpiresAt: int("playExpiresAt"),
                         faithEndsAt: int("faithEndsAt"), fitnessEndsAt: int("fitnessEndsAt"), cycleEndsAt: int("cycleEndsAt"),
                         wellnessEndsAt: int("wellnessEndsAt"), trialUsedAt: int("trialUsedAt"), banned: bool("banned"))
        scheduleEndingNotice()
    }

    /// The soonest end among the running plans: the first one she'd lose.
    var soonestEnd: Date? {
        guard let doc else { return nil }
        let ends = Plan.allCases.map { doc.endsAt($0) }.filter { $0 > now }
        return ends.min().map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    /// Two plan notices for the soonest end, at 10 AM: three days before ("Your plan ends in 3 days") and on the day
    /// ("Your plan has ended"). The words are the same for every plan. Plans that end with the free week get its own
    /// reminder instead, three days before (FreeWeekStatus).
    func scheduleEndingNotice() {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["planEnding", "planEnded", FreeWeekStatus.reminderId])
        guard let end = soonestEnd else { return }
        if let t = trialEnds, abs(end.timeIntervalSince(t)) < 3600 {
            scheduleFreeWeekReminder(end: t)
            return
        }
        let cal = Calendar.current
        let endDay = cal.startOfDay(for: end)
        let notes: [(String, Date, String, String)] = [
            ("planEnding", CycleLogic.plus(endDay, -3), "Your plan ends in 3 days",
             tr("It ends on") + " " + end.formatted(date: .long, time: .omitted) + ". " + tr("Manage it any time in the app, under Plan and account.")),
            ("planEnded", endDay, "Your plan has ended", tr("You can choose a plan any time in the app, under Plan and account.")),
        ]
        let due = notes.filter { (Notify.date($0.1, minute: 600) ?? .distantPast) > Date() }
        guard !due.isEmpty else { return }
        Notify.whenAuthorized {
            for (id, day, title, body) in due {
                let n = UNMutableNotificationContent()
                n.title = tr(title)
                n.body = body
                n.sound = .default
                n.userInfo = ["route": "tab:4"]
                c.add(UNNotificationRequest(identifier: id, content: n,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: Notify.components(day, minute: 600), repeats: false)))
            }
            NotificationBudget.trimSoon()
        }
    }

    /// "Your free week ends in 3 days", once, at 10 AM three days before it ends (outside quiet hours), in the app's
    /// language. Only when notifications are already allowed: the free week never brings up the permission question.
    private func scheduleFreeWeekReminder(end: Date) {
        guard let at = FreeWeekStatus.reminderDate(end: end, now: Date()) else { return }
        let words = FreeWeekStatus.reminder(end: end, spanish: I18n.shared.spanish)
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        Task {
            let c = UNUserNotificationCenter.current()
            switch await c.notificationSettings().authorizationStatus {
            case .authorized, .provisional, .ephemeral: break
            default: return
            }
            let n = UNMutableNotificationContent()
            n.title = words.title
            n.body = words.body
            n.sound = .default
            n.userInfo = ["route": "tab:4"]
            try? await c.add(UNNotificationRequest(identifier: FreeWeekStatus.reminderId, content: n,
                                                   trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            NotificationBudget.trimSoon()
        }
    }

    // MARK: HolySteps' own server (holysteps.org/holysteps/api)

    static let site = "https://holysteps.org"

    struct Reply { let status: Int; let json: [String: Any] }

    private func post(_ path: String, _ body: [String: Any]) async -> Reply? {
        for attempt in 0..<2 {
            guard let tok = await token(force: attempt == 1), let url = URL(string: Self.site + path) else { return nil }
            guard let (data, resp) = try? await session.data(for: request(url, json: body, token: tok)) else { return nil }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 && attempt == 0 { continue }
            return Reply(status: code, json: (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:])
        }
        return nil
    }

    // No web checkout on iOS: every paid plan the iPhone app shows is an In-App Purchase (StoreKitManager.swift).

    /// A stable, private id for this phone (so a free week is given once per phone), never the raw identifier.
    private var deviceHash: String {
        let raw = (UIDevice.current.identifierForVendor?.uuidString ?? uid ?? "") + "holysteps"
        return SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Starts the free week (only from autoStartTrial()). A refusal (used on this account or this phone, a plan already
    /// running) is kept, so it isn't tried again until the server says otherwise.
    private func startTrial() async -> String? {
        guard let r = await post("/holysteps/api/trial/start", ["device": deviceHash]) else { return tr("Couldn't reach HolySteps. Try again in a moment.") }
        // Started: never asked to start again (a refresh that still shows the old account can't send a second start).
        if (200..<300).contains(r.status) { trialAvailable = false; await refreshAccount(); return nil }
        if (400..<500).contains(r.status), r.status != 401, r.status != 429 { trialAvailable = false }
        return tr((r.json["error"] as? String) ?? "Couldn't reach HolySteps. Try again in a moment.")
    }

    // No license-key redemption on iOS: App Review Guideline 3.1.1 names license keys among the mechanisms an app
    // may not use to unlock paid content in place of In-App Purchase, since a code paid for outside the app (on
    // holysteps.org) would unlock the same plans StoreKit now sells. Android keeps /holysteps/api/license/redeem,
    // since Google Play has no equivalent restriction.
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
        let single: [String: (Double, Double)] = ["faith": (6.99, 49.99), "fitness": (7.99, 59.99), "cycle": (6.99, 29.99), "wellness": (6.99, 49.99)]
        // Choose 2 isn't an approved plan: no built-in price for it while it isn't for sale (StoreKitManager.chooseTwoForSale).
        return all.flatMap { p in [s("\(p)_monthly", "plan", Plan(rawValue: p)!.name, [p], "month", single[p]!.0),
                                   s("\(p)_yearly", "plan", Plan(rawValue: p)!.name, [p], "year", single[p]!.1)] } + [
            s("complete_monthly", "complete", "Complete", all, "month", 14.99), s("complete_yearly", "complete", "Complete", all, "year", 99.99),
            // No 2-year plan on iPhone.
            s("couple_yearly", "family", "Couple", ["faith", "cycle", "wellness"], "year", 149.99, 2), s("family_yearly", "family", "Family", all, "year", 179.99, 6),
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
    static var free: Set<String> { Set(UserDefaults.standard.stringArray(forKey: freeKey) ?? []) }
    static var paid: Set<String> { Set(UserDefaults.standard.stringArray(forKey: paidKey) ?? []) }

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
        UserDefaults.standard.set(free, forKey: freeKey)
        UserDefaults.standard.set(paid, forKey: paidKey)
    }
}
