import Foundation
import StoreKit
import SwiftUI

/// What HolySteps used to send about this install (owner decision, Dec 9 2026: "subpoena-free"). The app no longer
/// sends anything here: no "hello" on launch (device, version, time zone, which the server turned into a city from the
/// network address) and no per-account screen timeline. A subpoena to HolySteps finds no list of when an account opened
/// the app or from where. The only usage figures left are FeatureUse's anonymous counts (no sign-in, no device id).
/// The screen naming and masking below stays because FeatureUse and the tests still use it, and version tracking stays
/// on this phone for the "what's new" and update checks.
enum AppTelemetry {
    // MARK: The contract

    static let helloPath = "/api/app/hello"
    static let screensPath = "/api/app/screens"
    static let maxPerPost = 100
    /// Coming back after this long away is a new session (a "resume" hello).
    static let resumeAfter: TimeInterval = 30 * 60

    /// The screen keys the server keeps; anything else would be stored as "other".
    static let allowlist: Set<String> = [
        "home", "faith", "bible", "bible_reader", "bible_studies", "journeys", "devotionals", "sermon", "prayer", "prayer_list",
        "prayer_garden", "verse_memory", "duels", "duel_challenge", "quiz", "hymns", "music", "sanctuary", "listen", "declarations", "sleep",
        "kids", "true_stories", "fitness", "walk", "workout", "form_coach", "programs", "challenges", "leagues", "rewards",
        "community", "circles", "testimonies", "church", "live_rooms", "profile", "settings", "plans", "paywall", "account",
        "backup", "link_computer", "search", "notifications", "onboarding", "signin", "wellness", "calm", "breathe", "mens",
        "womens", "health", "other",
    ]

    /// Screens in the health area by their own names (Cycle, pregnancy, postpartum, baby, menopause, the mental-health
    /// hubs and their audio, Freedom, health readings, medicines, check-ins and mood, About you / Whole You, the doctor
    /// summary, and the tracking around them): always sent as "health".
    static let healthNames: Set<String> = [
        "health", "cycle", "cycle_support", "vitality", "menopause", "perimenopause", "pregnancy", "postpartum", "baby",
        "mental_health", "mind_tracks", "freedom", "blood_pressure", "glucose", "weight", "heart", "temperature", "migraine",
        "headache", "symptoms", "medications", "check_in", "mood", "whole_you", "about_you", "doctor_summary", "calm_check",
        "crisis", "wearables", "apple_health", "body", "habits", "nutrition", "checkups", "skin", "trends", "your_week",
        "bring_data", "sleep_tracking",
    ]
    /// The same, for sub-screens named after them ("cycle_calendar", "pregnancy_tools", "blood_pressure_log" …).
    static let healthPrefixes = [
        "cycle", "period", "pregnan", "postpartum", "baby", "meno", "perimeno", "vitality", "freedom", "medic", "mood",
        "check_in", "checkin", "doctor", "blood", "glucose", "weight", "heart", "temperature", "fever", "migraine",
        "headache", "symptom", "mental", "mind_track", "whole_you", "about_you", "fertil", "ovulat", "contracept",
        "birth_control", "calm_check", "crisis", "skin", "sleep_track", "sleep_apnea", "depress", "anxiety", "grief",
        "addict", "wearable",
    ]

    /// The key sent for a screen's name: "health" for the health area, the name itself when it's on the allowlist,
    /// "other" for anything else.
    static func key(_ name: String) -> String {
        let n = FeatureUse.key(name)
        if healthNames.contains(n) || healthPrefixes.contains(where: { n.hasPrefix($0) }) { return "health" }
        return allowlist.contains(n) ? n : "other"
    }

    /// Opened from inside the health area (the Cycle or Vitality tab): "health", whatever the screen.
    static func resolve(_ name: String, healthArea: Bool) -> String { healthArea ? "health" : key(name) }

    /// The names of the screens the app opens by title (search, the tool tiles on each tab, Home's shortcuts, Profile's
    /// rows, a tapped reminder). A title not listed here is sent as "other" unless its own name masks it.
    static let titles: [String: String] = [
        // Teen Mode's screens: one masked key, never the topic (nothing is sent any more either way).
        "For teens": "health", "Grace for Teens": "health", "Walk & Pray": "health", "Phone Fast": "health",
        "School and sports seasons": "health", "Exam Week Calm": "health", "Teen Sleep": "health", "Youth group code": "health",
        "Teen Body & Mind": "health", "Family plan for teens": "health", "Share with a parent": "health",
        "Teen sermon topics": "health", "What's in Teen Mode?": "health", "My Cycle": "health", "Body & Mind": "health",
        // Faith
        "Read the Bible": "bible_reader", "Bible studies": "bible_studies", "Bible stories for hard days": "bible_studies",
        "Other ancient writings": "bible", "Highlights and notes": "bible", "Bible Reading Plan": "bible", "Bible Journeys": "bible",
        "Journeys": "journeys",
        "Walk through the Bible": "bible", "Reading together": "bible", "Read together": "bible",
        "Devotional Plans": "devotionals", "Bible Quiz": "quiz", "Prayer List": "prayer_list", "Faith Journal": "prayer",
        "Prayer Log": "prayer", "Pray about…": "prayer", "This week's sermon": "sermon", "Sermon notes": "sermon",
        "True stories": "true_stories", "Fasting": "faith", "Your practice": "faith", "Faith Chat": "faith",
        "Verse Memory": "verse_memory", "Prayer garden": "prayer_garden", "Scripture duels": "duels", "Scripture Duels": "duels",
        "Hymns": "hymns", "Gospel songs": "music", "Walking music": "music", "Prayer Wall": "testimonies", "My church": "church",
        "Live rooms": "live_rooms", "Groups": "community", "Family Faith Relay": "community", "Family Relay": "community",
        "Habit Circles": "circles", "Kids profiles": "kids", "Kids Profiles": "kids",
        // Listening and calm
        "Audio Sanctuary": "sanctuary", "Anxious moments": "sanctuary", "Spatial Sanctuary": "sanctuary",
        "Breath prayer": "breathe", "Breathing Pace": "breathe", "Sleep stories": "sleep", "Bible Sleep Stories": "sleep",
        "Bedtime stories": "sleep", "Bible bedtime stories": "sleep",
        "Bedtime reminder": "sleep", "Wake-up alarm": "sleep", "Morning light": "wellness",
        // Fitness
        "Steps": "fitness", "Statistics": "fitness", "Activity statistics": "fitness", "Auto tracking": "fitness",
        "Adaptive Coach": "fitness", "Form Coach": "form_coach", "Strength log": "workout", "Workouts": "workout",
        "Workout programs": "programs", "Challenges": "challenges", "Commitments": "challenges", "Prayer Walk": "walk",
        "Prayer Walk Map": "walk", "Kindness Walk Map": "walk", "Map privacy": "walk", "Weekly league": "leagues", "Leagues": "leagues", "Faith Leagues": "leagues",
        "Rewards": "rewards", "Rewards & Achievements": "rewards",
        // Tabs reached from search
        "Wellness": "health", "Women": "cycle", "Cycle": "cycle", "Vitality": "vitality", "Men": "mens", "Men's wellness": "mens",
        // Profile, plans and account
        "Profile and settings": "settings", "My reminders": "settings", "Trust and privacy": "settings",
        "Our promises to you": "settings", "How HolySteps works": "other", "Safety circle": "other",
        "Your plan": "plans", "Plans and pricing": "plans", "Account": "account", "Backup & restore": "backup",
        "Link a computer": "link_computer",
        // Health area: always "health"
        "Blood pressure": "blood_pressure", "Mind tracks": "mind_tracks", "Accountability partner": "freedom", "Freedom": "freedom",
        "Wellness helper": "medications", "Medicines & supplements": "medications", "Life & Wellness Trends": "trends",
        // Older names, kept so reminders already scheduled with them still open the screen.
        "Health helper": "medications", "Life & Health Trends": "trends", "Life & health trends": "trends",
        "Life & wellness trends": "trends", "About you": "about_you", "Your rhythms": "about_you", "Your week": "your_week",
        "Weekly recap": "your_week", "Weekly report": "your_week", "Crisis help": "crisis", "Body basics": "body", "Body & energy": "body",
        "Body energy": "body", "Checkups & self-checks": "checkups", "Know your numbers": "checkups", "Mood check-in": "mood",
        "Mood and tests": "mood", "Calm Check": "calm_check", "Temperature & fever": "temperature", "Temperature": "temperature",
        "Headache diary": "headache", "Headaches": "headache", "Rings & watches": "wearables", "Wearables": "wearables",
        "Apple Health": "apple_health", "Baby tracker": "baby", "Baby log": "baby", "Cycle Circles": "cycle",
        "Skin journal": "skin", "Skin Journal": "skin", "Bring your data": "bring_data", "Symptom severity": "symptoms",
        "Pregnancy tools": "pregnancy", "New parents": "postpartum", "Help list": "postpartum", "Night shifts": "postpartum",
        "Five minutes for you": "postpartum", "Safety plan": "postpartum", "New parent circle": "postpartum",
        "Partner coaching": "cycle_support", "Partner Coaching": "cycle_support", "Support her cycle": "cycle_support", "Support your partner's cycle": "cycle_support",
        "Food & water": "nutrition", "Habits": "habits",
    ]

    static func key(title: String) -> String { key(titles[title] ?? title) }

    /// The five tabs. The fourth is the Cycle tab (health), Vitality past menopause (health), or Men.
    static func tabName(_ i: Int, male: Bool, postMenopause: Bool) -> String {
        switch i {
        case 0: return "home"
        case 1: return "faith"
        case 2: return "fitness"
        case 3: return male ? "mens" : (postMenopause ? "vitality" : "cycle")
        default: return "profile"
        }
    }

    /// Faith's sections: Today, Pray, Bible, Listen, Mind, Together.
    static func faithSectionName(_ i: Int) -> String {
        switch i {
        case 1: return "prayer"
        case 2: return "bible"
        case 3: return "listen"
        case 4: return "calm"
        case 5: return "community"
        default: return "faith"
        }
    }

    /// The player's screen by what's playing (never its title): mental-health talks are "health".
    static func sermonScreen(_ s: Sermon) -> String {
        switch s.group {
        case .weekly, .facing, .books, .seasons: return "sermon"
        case .sleep: return s.kind == "kids" ? "kids" : "sleep"
        case .mind: return "mental_health"
        case .stories: return "true_stories"
        }
    }

    // MARK: Versions

    enum LaunchKind: Equatable { case firstInstall, update, same }

    /// This start compared with the version that last started. With none stored, an install that already has the
    /// person's data (from before this build) is being updated; otherwise it's a fresh install.
    static func launchKind(stored: String?, current: String, hadData: Bool) -> LaunchKind {
        if let stored { return stored == current ? .same : .update }
        return hadData ? .update : .firstInstall
    }

    static var appVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "" }
    static var versionMark: String { "\(appVersion) (\(build))" }

    // MARK: State

    private enum K {
        static let installId = "telemetry.installId"
        static let version = "telemetry.version"
        static let updatedAt = "telemetry.updatedAt"
        static let firstSeen = "telemetry.firstSeen"
        static let storeEnv = "telemetry.storeEnv"
        static let storeEnvFor = "telemetry.storeEnvFor"
        /// The older "Share how I use HolySteps" choice (FeatureUse): someone who said no stays off.
        static let share = "featureUse.share"
        /// When the person last flipped "Share app activity with HolySteps" (ms), for the hello's activitySetAt.
        static let shareSetAt = "telemetry.activitySetAt"
    }

    static let recorder = TelemetryRecorder()

    /// Made once per install and kept on this phone (never in a backup: Backup.isDeviceKey), so it survives updates.
    static let installId: String = {
        let d = UserDefaults.hs
        if let id = d.string(forKey: K.installId), !id.isEmpty { return id }
        let id = UUID().uuidString.lowercased()
        d.set(id, forKey: K.installId)
        return id
    }()

    /// Off while tests run: unit tests start the app as their host (XCTest is loaded into it), and UI tests launch it
    /// with -uiTestReset.
    static let running: Bool = {
        let p = ProcessInfo.processInfo
        let unitTests = p.environment["XCTestConfigurationFilePath"] != nil || p.environment["XCTestBundlePath"] != nil
            || p.environment["XCTestSessionIdentifier"] != nil || NSClassFromString("XCTestCase") != nil
        return !unitTests && !p.arguments.contains("-uiTestReset")
    }()

    /// "Share app activity with HolySteps" (the 90-day screen timeline): OFF until the person turns it on, as the
    /// privacy policy and the store answers say (owner decision, legal audit L-01). Device, version, sign-ins and the
    /// city and country of the connection are kept either way, for account security.
    static var shareActivity: Bool { shareActivity(stored: UserDefaults.hs.object(forKey: K.share) as? Bool) }
    /// The per-account timeline is gone: nothing about which screens a person opens is ever tied to their account,
    /// whatever they chose before.
    static func shareActivity(stored: Bool?) -> Bool { false }

    static func setShareActivity(_ on: Bool) {
        FeatureUse.shared.setShare(on)
        UserDefaults.hs.set(Double(nowMs()), forKey: K.shareSetAt)
        if !on { recorder.dropScreens() }
    }

    private static func nowMs(_ date: Date = Date()) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }

    // MARK: When it's sent

    /// A cold start (after the account has started): "launch", or "update" on the first start of a new version.
    static func launched() {
        guard running, recorder.markLaunched() else { return }
        let d = UserDefaults.hs
        if d.object(forKey: K.firstSeen) == nil { d.set(Double(nowMs()), forKey: K.firstSeen) }
        let hadData = d.bool(forKey: "onboarded") || !(d.string(forKey: "legalAcceptedVersion") ?? "").isEmpty || d.object(forKey: "name") != nil
        let kind = launchKind(stored: d.string(forKey: K.version), current: versionMark, hadData: hadData)
        if kind != .same || d.object(forKey: K.updatedAt) == nil { d.set(Double(nowMs()), forKey: K.updatedAt) }
        d.set(versionMark, forKey: K.version)
        hello(kind == .update ? "update" : "launch", newSession: true)
    }

    /// The app came to the front: after 30+ minutes away a new session starts where the person is.
    static func foreground() {
        guard running, let away = recorder.takeBackgroundAt(), Date().timeIntervalSince(away) >= resumeAfter else { return }
        hello("resume", newSession: true)
        if let k = recorder.lastScreen { note(k) }
    }

    /// The app went to the background: send the screens waiting.
    static func background() {
        guard running else { return }
        recorder.setBackgroundAt(Date())
        flush(force: true)
    }

    /// Right after signing in or creating an account. [method]: "password" or "restore" on iPhone.
    static func signedIn(method: String, signup: Bool = false) {
        guard running else { return }
        hello(signup ? "signup" : "signin", method: method, newSession: false)
    }

    // MARK: Screens

    /// A screen by its name (masked and allowlisted by key; "health" while in the Cycle or Vitality tab).
    static func screen(_ name: String) { UsageEvents.screen(key: name); note(resolve(name, healthArea: recorder.healthArea)) }

    /// A screen opened by its title (search, tool tiles, Home, Profile rows, reminders).
    static func screen(title: String) { UsageEvents.screen(title: title); note(resolve(titles[title] ?? title, healthArea: recorder.healthArea)) }

    /// A tab was chosen (or showed first). On Faith, the section showing.
    static func tab(_ i: Int, faithSection: Int = 0) {
        let d = UserDefaults.hs
        // No tracker was opened while the fourth tab is still choosing a profile.
        if i == 3 && !["male", "female"].contains(d.string(forKey: "gender") ?? "") {
            recorder.setHealthArea(false)
            return
        }
        let name = tabName(i, male: d.string(forKey: "gender") == "male", postMenopause: d.string(forKey: "lifeStage") == "POSTMENOPAUSE")
        let k = key(name)
        recorder.setHealthArea(k == "health")
        UsageEvents.tab(i, faithSection: faithSection)
        note(i == 1 && faithSection != 0 ? key(faithSectionName(faithSection)) : k)
    }

    /// Faith's section changed while Faith was showing.
    static func faithSection(_ i: Int) { UsageEvents.faithSection(i); note(key(faithSectionName(i))) }

    private static func note(_ k: String) {
        guard running, !KidsMode.active else { return }
        recorder.setLastScreen(k)
        guard shareActivity, recorder.record(k, at: nowMs()) else { return }
        flush(force: false)
    }

    // MARK: Sending

    /// Nothing is sent any more (no device, version, time zone or sign-in event goes to HolySteps). Kept so the
    /// callers stay as they are; the screens noted for the old timeline are dropped.
    private static func hello(_ event: String, method: String? = nil, newSession: Bool) {
        if newSession { _ = recorder.newSession() }
        recorder.dropScreens()
    }

    /// Sends what's waiting, one session and up to 100 events per post. A failure waits longer each time (2, 4, 8
    /// minutes) and the events are dropped after the fourth.
    static func flush(force: Bool) {
        // The per-account screen timeline no longer exists: nothing waits and nothing is posted.
        recorder.dropScreens()
    }

    /// "iPhone15,3" and the like (the simulated model on the simulator).
    static var machine: String {
        #if targetEnvironment(simulator)
        if let m = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !m.isEmpty { return m }
        #endif
        var sys = utsname()
        uname(&sys)
        return withUnsafeBytes(of: &sys.machine) { raw in String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static var osVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0 ? "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "\(v.majorVersion).\(v.minorVersion)"
    }

    /// Recent iPhones by model identifier; the raw identifier is always sent too.
    static let iPhoneNames: [String: String] = [
        "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
        "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2nd generation)",
        "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
        "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
        "iPhone14,6": "iPhone SE (3rd generation)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
        "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
        "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,5": "iPhone 16e",
        "iPhone18,3": "iPhone 17", "iPhone18,4": "iPhone Air", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max",
        "iPhone18,5": "iPhone 17e",
    ]

    static func friendlyName(_ model: String) -> String? {
        if let n = iPhoneNames[model] { return n }
        if model.hasPrefix("iPad") { return "iPad" }
        if model.hasPrefix("iPod") { return "iPod touch" }
        return nil
    }

    /// When HolySteps was installed: the Documents folder's creation date (new with each install, kept by updates), or
    /// the first start this code saw.
    static func installedAt() -> Date {
        if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let values = try? docs.resourceValues(forKeys: [.creationDateKey]), let created = values.creationDate { return created }
        if let ms = UserDefaults.hs.object(forKey: K.firstSeen) as? Double { return Date(timeIntervalSince1970: ms / 1000) }
        return Date()
    }

    static func installer(_ storeEnv: String) -> String {
        switch storeEnv {
        case "production": return "appstore"
        case "sandbox": return "testflight"   // TestFlight, or App Review
        case "xcode": return "xcode"
        default: return "unknown"
        }
    }

    /// StoreKit's word for where this copy came from, remembered for the version once known; "unknown" if StoreKit
    /// doesn't answer within a few seconds (it's asked again next time).
    private static func storeEnv() async -> String {
        let d = UserDefaults.hs
        if d.string(forKey: K.storeEnvFor) == versionMark, let s = d.string(forKey: K.storeEnv) { return s }
        let s = await firstOf(seconds: 5) { await readStoreEnv() } ?? "unknown"
        if s != "unknown" { d.set(s, forKey: K.storeEnv); d.set(versionMark, forKey: K.storeEnvFor) }
        return s
    }

    private static func readStoreEnv() async -> String {
        guard let result = try? await AppTransaction.shared else { return "unknown" }
        let transaction: AppTransaction
        switch result {
        case .verified(let t): transaction = t
        case .unverified(let t, _): transaction = t
        }
        switch transaction.environment {
        case .production: return "production"
        case .sandbox: return "sandbox"
        case .xcode: return "xcode"
        default: return "unknown"
        }
    }

    /// The work's answer, or nil if it takes longer than [seconds] (the work isn't waited for).
    private static func firstOf<T: Sendable>(seconds: Double, _ work: @escaping @Sendable () async -> T) async -> T? {
        await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
            let once = Once()
            Task { let v = await work(); if once.claim() { c.resume(returning: v) } }
            Task {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if once.claim() { c.resume(returning: nil) }
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
    }
}

/// The screens waiting to be sent, and the session they belong to. Its own lock, like FeatureUse: it's called from
/// views, the app's lifecycle and network tasks.
final class TelemetryRecorder: @unchecked Sendable {
    struct Event: Equatable {
        /// This phone's running number for the event, to know which ones a post carried.
        let n: Int
        let sid: String?
        let s: String
        let t: Int64
    }
    struct Batch: Equatable {
        let sessionId: String
        let events: [Event]
    }

    /// At most this many wait (the oldest go first).
    static let cap = 500
    /// The same screen again within this long (coming back to it) isn't a new entry.
    static let repeatMs: Int64 = 30_000

    private let lock = NSLock()
    private var pending: [Event] = []
    private var seq = 0
    private var session: String?
    private var gen = 0
    private var last: (s: String, t: Int64)?
    private var lastKey: String?
    private var inHealthArea = false
    private var awayAt: Date?
    private var launched = false
    private var flushing = false
    private var lastFlushAt: TimeInterval = 0
    private var failures = 0
    private var nextTryAt: TimeInterval = 0

    var pendingEvents: [Event] { lock.withLock { pending } }
    var generation: Int { lock.withLock { gen } }
    var lastScreen: String? { lock.withLock { lastKey } }
    var healthArea: Bool { lock.withLock { inHealthArea } }

    func setHealthArea(_ on: Bool) { lock.withLock { inHealthArea = on } }
    func setLastScreen(_ k: String) { lock.withLock { lastKey = k } }
    func setBackgroundAt(_ d: Date) { lock.withLock { awayAt = d } }
    func takeBackgroundAt() -> Date? { lock.withLock { let a = awayAt; awayAt = nil; return a } }
    func markLaunched() -> Bool { lock.withLock { if launched { return false }; launched = true; return true } }

    /// A screen at a time (ms). false: the same screen again too soon, so nothing was added.
    @discardableResult
    func record(_ s: String, at t: Int64) -> Bool {
        lock.withLock {
            if let l = last, l.s == s, t - l.t < Self.repeatMs { return false }
            last = (s: s, t: t)
            seq += 1
            pending.append(Event(n: seq, sid: session, s: s, t: t))
            if pending.count > Self.cap { pending.removeFirst(pending.count - Self.cap) }
            return true
        }
    }

    /// A new session is starting (launch or resume): screens from now on wait for its id.
    func newSession() -> Int {
        lock.withLock { gen += 1; session = nil; last = nil; return gen }
    }

    /// The server's id for the session started as [generation] (ignored if a newer one has started since). Screens
    /// that were waiting for it join it.
    func setSession(_ sid: String, generation: Int) {
        lock.withLock {
            guard generation == gen else { return }
            session = sid
            pending = pending.map { $0.sid == nil ? Event(n: $0.n, sid: sid, s: $0.s, t: $0.t) : $0 }
        }
    }

    func dropScreens() { lock.withLock { pending = []; last = nil } }

    /// What to post now, or nil: nothing with a session yet, a post already going, less than a minute since the last
    /// (unless [force]), or waiting after a failure.
    func takeBatches(now: TimeInterval, force: Bool) -> [Batch]? {
        lock.withLock {
            guard !flushing, now >= nextTryAt, force || now - lastFlushAt >= 60 else { return nil }
            let list = Self.batches(pending)
            guard !list.isEmpty else { return nil }
            flushing = true
            lastFlushAt = now
            return list
        }
    }

    /// A post finished: what it carried is gone; after a failure the next try waits 2, 4, then 8 minutes, and the
    /// fourth failure in a row drops what was waiting.
    func finished(sent: Set<Int>, ok: Bool, now: TimeInterval) {
        lock.withLock {
            flushing = false
            pending.removeAll { sent.contains($0.n) }
            if ok {
                failures = 0; nextTryAt = 0
            } else {
                failures += 1
                if failures >= 4 {
                    pending.removeAll { $0.sid != nil }
                    failures = 0; nextTryAt = 0
                } else {
                    nextTryAt = now + 60 * pow(2, Double(failures))
                }
            }
        }
    }

    /// Events that have a session, one session per batch, in order, at most [limit] per batch.
    static func batches(_ events: [Event], limit: Int = AppTelemetry.maxPerPost) -> [Batch] {
        var order: [String] = []
        var bySession: [String: [Event]] = [:]
        for e in events {
            guard let sid = e.sid else { continue }
            if bySession[sid] == nil { order.append(sid) }
            bySession[sid, default: []].append(e)
        }
        var out: [Batch] = []
        for sid in order {
            let list = bySession[sid] ?? []
            var i = 0
            while i < list.count {
                out.append(Batch(sessionId: sid, events: Array(list[i..<min(i + limit, list.count)])))
                i += limit
            }
        }
        return out
    }
}

extension View {
    /// Notes this screen on the activity timeline when it appears (AppTelemetry.screen: masked and allowlisted).
    func appScreen(_ name: String) -> some View { onAppear { AppTelemetry.screen(name) } }
}
