import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// The pure part of the anonymous usage counts, v2 (feature events). It knows nothing about screens, StoreKit or the
// person's settings, so it is checked on its own (Tests/Unit/UsageEventsLogicTests.swift, also built with the Swift
// toolchain on Linux). Spec: analytics-events.md ("HolySteps anonymous usage counts, v2"); server: metricsCore.ts.
// Everything here is a label or a count: no id of any kind, no time finer than the local day (the hour of day is the one
// exception), nothing a person types, and never anything about the body: a wellness area is a yes/no "opened".

/// The server's lists. They must match metricsCore.ts exactly (the web copy has a test for it).
enum UsageLists {
    static let features: [String] = [
        "home", "faith_tab", "fitness_tab", "wellness_tab", "profile", "settings", "search", "plans", "backup", "privacy", "trust", "how", "kids", "web_limits",
        "bible", "listen", "journal", "prayer_list", "fasting", "devotion", "verses", "verse_memory", "reading_plan", "prayer_guide", "comfort", "declare", "quiz",
        "chat", "duels", "church", "prayerwall", "readtogether", "familyrelay", "garden", "spirit", "tradition", "sermon", "stories", "studies",
        "bible_walk", "bible_map", "ancient", "journeys", "audio_sanctuary", "music", "hymns", "faith_family", "report",
        "walks", "fitness", "pedometer", "wearables", "leagues", "habitcircles", "prayer_walk", "safety", "form_coach", "workouts", "programs",
        "treadmill", "challenges",
        "freedom", "mind", "mindlib", "sleep", "light", "cycle", "cyclecircles", "skin", "men", "wtools", "bp", "headache", "helper", "family",
        "teen", "reminders", "rewards", "community", "groups", "live", "widgets", "explain",
    ]
    static let featureSet = Set(features)
    /// Wellness areas: "open" is a 0/1 flag a day; no "use", no hour of day.
    static let health: Set<String> = ["freedom", "mind", "mindlib", "sleep", "light", "cycle", "cyclecircles", "skin", "men", "wtools", "bp", "headache", "helper", "family", "wellness_tab"]
    /// The app's own frame (tabs, Profile pages): not "a feature" for the first-feature steps.
    static let frame: Set<String> = ["home", "faith_tab", "fitness_tab", "wellness_tab", "profile", "settings", "search", "plans", "backup", "privacy", "trust", "how", "kids", "web_limits", "explain"]
    static let routes: [String] = ["relay", "rooms", "ai", "web_plan", "sub", "content", "config", "push", "launch", "integrity", "other"]
    static let steps: [String] = ["first_open", "notice_ok", "first_feature", "three_features", "first_backup", "first_reminder", "first_plans_view", "first_checkout", "first_paid", "linked_phone"]
    static let planGroups: [String] = ["faith", "fitness", "cycle", "wellness", "complete", "family", "church", "other"]
    static let kinds: [String] = ["open", "use", "first", "lock", "plans", "checkout", "buy", "err", "slow", "fail", "step", "ckplan", "buyplan"]

    /// A plan lock or purchase is attributed to the feature that opened Plans for this long.
    static let attributionSeconds: Double = 2 * 86_400
    /// A screen that took longer than this to show its content is a slow screen.
    static let slowMs = 1500
    static let maxValue = 999
    static let maxEv = 300
    static let maxHr = 300
    static let maxCounters = 80
}

/// How the phone's day dictionary is laid out: plain keys are the v1 counters; "e:<kind>.<id>" feature events;
/// "h:<id>.<hh>" opens by hour; "x:crash" a crash on that day.
enum UsageLogic {
    static let evPrefix = "e:", hrPrefix = "h:", attPrefix = "a:", crashKey = "x:crash"

    // MARK: Plans

    /// Item id ("faith_yearly", "complete_monthly", "couple_yearly", "family_yearly", "choose2_yearly") → plan group.
    static func planGroup(ofItem item: String) -> String {
        let p = item.lowercased()
        if p.hasPrefix("couple") || p.hasPrefix("family") { return "family" }
        if p.hasPrefix("church") { return "church" }
        return ["faith", "fitness", "cycle", "wellness", "complete"].first { p == $0 || p.hasPrefix($0 + "_") } ?? "other"
    }

    /// The segment's plan group: no plan → none; Couple or Family → family; Complete (or all four plans) → complete;
    /// one single plan → its name; anything else (two plans, a pair, legacy tiers) → other. [items] are the store items
    /// held now ("faith_yearly"…), [running] the plans open now ("faith"…).
    static func pid(items: Set<String>, running: Set<String>) -> String {
        if running.isEmpty { return "none" }
        let groups = Set(items.map(planGroup(ofItem:)))
        if groups.contains("church") { return "church" }
        if groups.contains("family") { return "family" }
        if groups.contains("complete") || running.count >= 4 { return "complete" }
        if running.count == 1, let only = running.first, UsageLists.planGroups.contains(only) { return only }
        return "other"
    }

    // MARK: Segments

    /// "en", "en-GB" → en; "es", "es-ES" → es; anything else → other.
    static func lang(_ tag: String) -> String {
        let t = tag.lowercased()
        if t == "es" || t.hasPrefix("es-") || t.hasPrefix("es_") { return "es" }
        if t == "en" || t.hasPrefix("en-") || t.hasPrefix("en_") { return "en" }
        return "other"
    }

    /// Days between the install's first local day and the batch's day, as a bucket: d0, d1_7, d8_30, d31p.
    static func ageBucket(day: String, firstDay: String?) -> String {
        guard let firstDay, let a = ordinal(firstDay), let b = ordinal(day) else { return "d0" }
        let n = b - a
        return n <= 0 ? "d0" : n <= 7 ? "d1_7" : n <= 30 ? "d8_30" : "d31p"
    }

    /// Days since 1970-01-01 of "yyyy-MM-dd" (no time zone involved: both sides are local days).
    static func ordinal(_ day: String) -> Int? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        var y = p[0], m = p[1]
        let d = p[2]
        if m <= 2 { y -= 1; m += 12 }
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m - 3) + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    // MARK: Screen → feature (iOS screens carry a title or a screen key, never a route)

    /// The feature for a search/tool title ("Read the Bible"). nil for a screen with no fitting id (not counted).
    static func feature(forTitle title: String) -> String? {
        if let f = titleFeatures[title] { return f }
        return nil
    }

    /// The feature for a screen key (AppTelemetry names: "bible_reader", "sanctuary", "paywall", tab and section names).
    /// Anything in a Kids Profile, any teen screen, crisis help and unknown names give nil.
    static func feature(forKey raw: String) -> String? {
        let k = normalized(raw)
        if k.isEmpty || k.hasPrefix("kids") || k.hasPrefix("teen") || k.hasPrefix("crisis") { return nil }
        if let f = keyFeatures[k] { return f }
        if UsageLists.featureSet.contains(k) { return k }
        for (prefix, f) in prefixFeatures where k.hasPrefix(prefix) { return f }
        return nil
    }

    /// Lowercase letters, digits and underscores (the same as FeatureUse.key, without the 40-character cut).
    static func normalized(_ s: String) -> String {
        var out = ""
        for ch in s.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { out.append(ch) }
            else if !out.hasSuffix("_") { out.append("_") }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    static let titleFeatures: [String: String] = [
        "Read the Bible": "bible", "Bible studies": "studies", "Bible stories for hard days": "studies", "Other ancient writings": "ancient",
        "Blood pressure": "bp", "Highlights and notes": "bible", "Bible Reading Plan": "reading_plan", "Devotional Plans": "devotion",
        "Bible Quiz": "quiz", "Prayer List": "prayer_list", "Faith Journal": "journal", "Prayer Log": "prayer_list",
        "This week's sermon": "sermon", "Sermon notes": "sermon", "True stories": "stories", "Pray about…": "prayer_guide", "Fasting": "fasting",
        "Your practice": "tradition", "Faith Chat": "chat", "Adaptive Coach": "fitness", "Form Coach": "form_coach", "Strength log": "workouts",
        "Mind tracks": "mind", "Accountability partner": "freedom", "Freedom": "freedom", "Journeys": "journeys", "Bible Journeys": "journeys",
        "Morning light": "light", "My reminders": "reminders", "Wake-up alarm": "reminders", "Wellness helper": "helper",
        "Medicines & supplements": "helper", "Health helper": "helper", "Life & Wellness Trends": "wtools", "Life & Health Trends": "wtools",
        "Life & health trends": "wtools", "Life & wellness trends": "wtools", "Weekly report": "report", "Your week": "report", "Weekly recap": "report",
        "Hymns": "hymns", "Gospel songs": "music", "Walking music": "music", "Bedtime stories": "sleep", "Bedtime reminder": "sleep",
        "Sleep stories": "sleep", "Bible Sleep Stories": "sleep", "Bible bedtime stories": "sleep", "Steps": "pedometer",
        "Statistics": "fitness", "Activity statistics": "fitness", "Auto tracking": "pedometer",
        "Cycle": "cycle", "Women": "cycle", "Vitality": "cycle", "Men": "men", "Men's wellness": "men", "Support your partner's cycle": "men",
        "Profile and settings": "profile", "Body basics": "wtools", "Checkups & self-checks": "wtools", "Mood check-in": "mind",
        "Walk through the Bible": "bible_walk", "How HolySteps works": "how", "Groups": "groups", "Reading together": "readtogether",
        "Read together": "readtogether", "Weekly league": "leagues", "Leagues": "leagues", "Faith Leagues": "leagues", "Scripture duels": "duels",
        "Safety circle": "safety", "Partner coaching": "cycle", "Partner Coaching": "cycle", "Support her cycle": "cycle", "Headache diary": "headache",
        "Headaches": "headache", "Prayer Walk": "prayer_walk", "Prayer Walk Map": "prayer_walk", "Kindness Walk Map": "prayer_walk",
        "Verse Memory": "verse_memory", "Prayer garden": "garden", "Audio Sanctuary": "audio_sanctuary", "Spatial Sanctuary": "audio_sanctuary",
        "Anxious moments": "audio_sanctuary", "Breath prayer": "audio_sanctuary", "Prayer Wall": "prayerwall", "Habit Circles": "habitcircles",
        "Family Faith Relay": "familyrelay", "Family Relay": "familyrelay", "My church": "church", "Live rooms": "live", "Calm Check": "mind",
        "Breathing Pace": "mind", "Temperature & fever": "wtools", "Temperature": "wtools", "Rewards": "rewards", "Rewards & Achievements": "rewards",
        "Backup & restore": "backup", "Rings & watches": "wearables", "Wearables": "wearables", "Apple Health": "wearables",
        "Baby tracker": "family", "Baby log": "family", "Challenges": "challenges", "Commitments": "challenges", "Workout programs": "programs",
        "Workouts": "workouts", "Body & energy": "wtools", "Body energy": "wtools", "Trust and privacy": "trust", "Our promises to you": "trust",
        "Cycle Circles": "cyclecircles", "Skin journal": "skin", "Skin Journal": "skin", "Bring your data": "cycle", "Mood and tests": "cycle",
        "Symptom severity": "cycle", "Pregnancy tools": "family", "New parents": "family", "Help list": "family", "Night shifts": "family",
        "Five minutes for you": "family", "Safety plan": "family", "New parent circle": "family",
        "Plans and pricing": "plans", "Your plan": "plans", "Account": "settings", "Link a computer": "settings",
        "Food & water": "wtools", "Habits": "wtools",
        // Not counted: Kids profiles (a Kids Profile never counts), crisis help, and screens with no fitting id.
        "Kids profiles": "", "Kids Profiles": "", "Crisis help": "", "About you": "", "Your rhythms": "", "Map privacy": "",
    ].filter { !$0.value.isEmpty }

    static let keyFeatures: [String: String] = [
        "home": "home", "faith": "faith_tab", "fitness": "fitness_tab", "bible": "bible", "bible_reader": "bible", "bible_studies": "studies",
        "devotionals": "devotion", "prayer": "prayer_list", "prayer_garden": "garden", "testimonies": "prayerwall", "circles": "habitcircles",
        "live_rooms": "live", "duel_challenge": "duels", "sanctuary": "audio_sanctuary", "declarations": "declare", "true_stories": "stories",
        "walk": "walks", "workout": "workouts", "paywall": "plans", "account": "settings", "link_computer": "settings",
        "notifications": "reminders", "calm": "mind", "breathe": "mind", "mens": "men", "womens": "cycle", "vitality": "cycle",
        "wellness": "wellness_tab", "blood_pressure": "bp", "mind_tracks": "mind", "medications": "helper", "trends": "wtools",
        "your_week": "report", "body": "wtools", "checkups": "wtools", "mood": "mind", "calm_check": "mind", "check_in": "mind",
        "mental_health": "mind", "temperature": "wtools", "wearables": "wearables", "apple_health": "wearables", "baby": "family",
        "bring_data": "cycle", "symptoms": "cycle", "pregnancy": "family", "postpartum": "family", "cycle_support": "cycle",
        "nutrition": "wtools", "habits": "wtools", "language": "settings", "mens_health": "men", "sleep_tracking": "sleep",
        "community": "community",
        // No fitting id: not counted.
        "health": "", "onboarding": "", "signin": "", "age_gate": "", "other": "", "about_you": "", "kids": "",
    ].filter { !$0.value.isEmpty }

    /// Sub-screens named after their area ("cycle_calendar", "blood_pressure_log", "sleep_apnea"…).
    static let prefixFeatures: [(String, String)] = [
        ("cycle", "cycle"), ("period", "cycle"), ("fertil", "cycle"), ("ovulat", "cycle"), ("contracept", "cycle"), ("birth_control", "cycle"),
        ("pregnan", "family"), ("postpartum", "family"), ("baby", "family"), ("blood", "bp"), ("headache", "headache"), ("migraine", "headache"),
        ("skin", "skin"), ("sleep", "sleep"), ("freedom", "freedom"), ("mood", "mind"), ("mental", "mind"), ("bible", "bible"),
    ]

    /// What an `ActivityLog` entry is a "use" of (something saved or done). nil where the area is a wellness area (its "use"
    /// is never sent) or no id fits.
    static func feature(forActivity e: String) -> String? {
        switch e {
        case "verse": return "verses"
        case "walk": return "walks"
        case "sermon": return "sermon"
        case "journal": return "journal"
        case "quiz": return "quiz"
        case "recap": return "report"
        case "commitmentCheckIn": return "challenges"
        case "workoutSet": return "form_coach"
        default: return nil
        }
    }

    /// What a `FeatureUse.use(name)` call (a kind of listening or a duel step) is a "use" of.
    static func feature(forUse name: String) -> String? {
        let k = normalized(name)
        if k.hasPrefix("listen_music_hymn") { return "hymns" }
        if k.hasPrefix("listen_music") { return "music" }
        switch k {
        case "listen_bible": return "listen"
        case "listen_session": return "audio_sanctuary"
        case "listen_stories": return "stories"
        case "duel_challenge_created", "duel_challenge_played": return "duels"
        case "treadmill": return "treadmill"
        default: return nil
        }
    }

    /// The feature a store `Feature` (a paid thing) belongs to, by its Swift case name.
    static func feature(forPaidFeature raw: String) -> String? {
        switch raw {
        case "bibleJourneys": return "journeys"
        case "versesPremium": return "verses"
        case "sanctuaryFull": return "audio_sanctuary"
        case "bibleAudio": return "listen"
        case "devotionalPlans": return "devotion"
        case "familyRelay": return "familyrelay"
        case "prayerWalkMap": return "prayer_walk"
        case "adaptiveCoach": return "fitness"
        case "formCoach": return "form_coach"
        case "walkPlus", "walkAiCheck": return "walks"
        case "realStakes": return "challenges"
        case "wearableInsights": return "wearables"
        case "cycleInsights", "partnerCoaching": return "cycle"
        case "trends", "bodyEnergy": return "wtools"
        case "mensHealth": return "men"
        case "aiUnlimited", "faithCoach": return "chat"
        case "liveRooms": return "live"
        case "habitTemplates": return "habitcircles"
        case "babyTracker": return "family"
        case "hymns": return "hymns"
        case "bibleNotes": return "bible"
        case "journalHistory": return "journal"
        case "createGroup": return "groups"
        case "church": return "church"
        case "freedomShield": return "freedom"
        case "spiritStress", "mensMindAudio", "womenMindAudio": return "mind"
        default: return nil
        }
    }

    /// A problem kind (FeatureUse.problem) → the feature whose screen shows it, when it names one.
    static func feature(forProblem kind: String) -> String? {
        let k = normalized(kind)
        if k.hasPrefix("sermon") { return "sermon" }
        if k.hasPrefix("voice") || k.hasPrefix("pack") { return "audio_sanctuary" }
        return nil
    }

    // MARK: Requests

    /// The route of a request to HolySteps' own API (null for anything else, and for the usage endpoints themselves).
    static func route(forPath path: String) -> String? {
        let base = "/holysteps/api/"
        guard path.hasPrefix(base), path != base + "metrics/daily", !path.hasPrefix(base + "v2/la/") else { return nil }
        let r = String(path.dropFirst(base.count))
        if r.hasPrefix("v2/relay/") || r.hasPrefix("relay") { return "relay" }
        if r.hasPrefix("v2/rooms") { return "rooms" }
        if r.hasPrefix("ai/") { return "ai" }
        if r.hasPrefix("v2/web/push") { return "push" }
        if r.hasPrefix("v2/web/launch") { return "launch" }
        if r.hasPrefix("v2/web/") { return "web_plan" }
        if r.hasPrefix("v2/sub") { return "sub" }
        if r.hasPrefix("v2/content") || r.hasPrefix("content") || r.hasPrefix("sermons") || r.hasPrefix("library") { return "content" }
        if r.hasPrefix("v2/config") { return "config" }
        if r.hasPrefix("v2/integrity") { return "integrity" }
        return "other"
    }

    // MARK: Day dictionary

    /// Adds one to [key] (or sets 1 for a flag). A new key is refused past the cap for its kind. Returns true if changed.
    @discardableResult
    static func bump(_ day: inout [String: Int], _ key: String, flag: Bool = false) -> Bool {
        if flag {
            if day[key] == 1 { return false }
            guard day[key] != nil || hasRoom(day, key) else { return false }
            day[key] = 1
            return true
        }
        guard day[key] != nil || hasRoom(day, key) else { return false }
        let n = day[key] ?? 0
        guard n < UsageLists.maxValue else { return false }
        day[key] = n + 1
        return true
    }

    private static func hasRoom(_ day: [String: Int], _ key: String) -> Bool {
        if key.hasPrefix(evPrefix) { return day.keys.filter { $0.hasPrefix(evPrefix) }.count < UsageLists.maxEv }
        if key.hasPrefix(hrPrefix) { return day.keys.filter { $0.hasPrefix(hrPrefix) }.count < UsageLists.maxHr }
        if key == crashKey { return true }
        return day.keys.filter { !$0.contains(":") }.count < UsageLists.maxCounters
    }

    /// One feature event for a day: refused for an id that isn't on the server's list for that kind, and for a "use" of a
    /// wellness area. Flags (a 0/1 a day): first, step, and the "open" of a wellness area.
    @discardableResult
    static func event(_ day: inout [String: Int], _ kind: String, _ id: String) -> Bool {
        guard UsageLists.kinds.contains(kind) else { return false }
        switch kind {
        case "fail": guard UsageLists.routes.contains(id) else { return false }
        case "step": guard UsageLists.steps.contains(id) else { return false }
        case "ckplan", "buyplan": guard UsageLists.planGroups.contains(id) else { return false }
        default: guard UsageLists.featureSet.contains(id) else { return false }
        }
        let isFeature = !["fail", "step", "ckplan", "buyplan"].contains(kind)
        if isFeature && UsageLists.health.contains(id) && kind == "use" { return false }
        let flag = kind == "first" || kind == "step" || (isFeature && UsageLists.health.contains(id) && kind == "open")
        return bump(&day, "\(evPrefix)\(kind).\(id)", flag: flag)
    }

    /// An open by hour of day ("app.07", "bible.21"); never for a wellness area. [hour] is the device's local hour.
    @discardableResult
    static func hour(_ day: inout [String: Int], _ id: String, hour: Int) -> Bool {
        guard id == "app" || (UsageLists.featureSet.contains(id) && !UsageLists.health.contains(id)), (0...23).contains(hour) else { return false }
        return bump(&day, "\(hrPrefix)\(id).\(hour < 10 ? "0" : "")\(hour)")
    }

    /// A day's dictionary split into what the batch carries.
    struct Split: Equatable {
        var counts: [String: Int] = [:], ev: [String: Int] = [:], hr: [String: Int] = [:], att: [String: Int] = [:], crash = false
    }
    static func split(_ day: [String: Int]) -> Split {
        var s = Split()
        for (k, v) in day where v >= 1 {
            let n = min(UsageLists.maxValue, v)
            if k.hasPrefix(evPrefix) { s.ev[String(k.dropFirst(evPrefix.count))] = n }
            else if k.hasPrefix(hrPrefix) { s.hr[String(k.dropFirst(hrPrefix.count))] = n }
            else if k.hasPrefix(attPrefix) { s.att[String(k.dropFirst(attPrefix.count))] = n }
            else if k == crashKey { s.crash = true }
            else if !k.contains(":") { s.counts[k] = n }
        }
        return s
    }

    /// The v2 request body for a day. The 7 v1 fields are always there; seg/ev/hr/crash only when there is something.
    static func body(day: String, counts: [String: Int], version: String, osMajor: Int, country: String, paid: Bool,
                     seg: [String: String]?, ev: [String: Int], hr: [String: Int], crash: Bool, att: [String: Any]? = nil) -> [String: Any] {
        var b: [String: Any] = ["day": day, "app": "ios", "ver": version, "os": String(osMajor), "cc": country, "plan": paid ? "paid" : "free",
                                "counts": counts.mapValues { min(UsageLists.maxValue, $0) }]
        if let seg { b["seg"] = seg }
        if !ev.isEmpty { b["ev"] = ev }
        if !hr.isEmpty { b["hr"] = hr }
        if crash { b["crash"] = 1 }
        if let att { b["att"] = att }   // the campaign slug the owner made and once-per-install counts (AttributionLogic.body)
        return b
    }

    // MARK: Sending

    enum Decision: Equatable {
        /// 204 or 400: the server took it or will never take it: remove the day.
        case remove
        /// 403 asking for a proof-of-work stamp: solve it with these bits and slot, then send again.
        case stamp(bits: Int, slot: Int64)
        /// Anything else (403 integrity_required or update_required, 429, 5xx, other 4xx, no answer): keep the day.
        case keep
    }

    /// What to do with the server's answer. [body] is the JSON the server sent (may be empty).
    static func decide(status: Int?, body: Data?) -> Decision {
        guard let status else { return .keep }
        if status == 204 || status == 200 || status == 400 { return .remove }
        if status == 403, let body, let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any], j["code"] as? String == "pow_required",
           let bits = (j["bits"] as? NSNumber)?.intValue, let slot = (j["slot"] as? NSNumber)?.int64Value, (0...maxPhoneBits).contains(bits) {
            return .stamp(bits: bits, slot: slot)
        }
        return .keep
    }

    /// A stamp harder than this isn't worked out on a phone; the day stays for a later try.
    static let maxPhoneBits = 22
    static let powSlotMs: Int64 = 600_000

    static func leadingZeroBits(_ d: [UInt8]) -> Int {
        var bits = 0
        for byte in d {
            if byte == 0 { bits += 8; continue }
            bits += byte.leadingZeroBitCount
            break
        }
        return bits
    }

    /// The server's stamp (pow.ts): `<slot>.<salt>`, accepted when sha256("hs-pow-v1|<class>|<slot>|<salt>") has [bits]
    /// leading zero bits. The salt is 8 random characters then a base-36 counter, at most 32 characters.
    static func stamp(cls: String, bits: Int, slot: Int64, random: [UInt8]? = nil) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        var gen = SystemRandomNumberGenerator()
        let r = random ?? (0..<8).map { _ in UInt8.random(in: 0...255, using: &gen) }
        let pre = String(r.prefix(8).map { alphabet[Int($0) % alphabet.count] })
        var i = 0
        while true {
            let salt = pre + String(i, radix: 36)
            let h = SHA256.hash(data: Data("hs-pow-v1|\(cls)|\(slot)|\(salt)".utf8))
            if leadingZeroBits(Array(h)) >= bits { return "\(slot).\(salt)" }
            i += 1
        }
    }

    static func stampSlot(now: Date) -> Int64 { Int64(now.timeIntervalSince1970 * 1000) / powSlotMs }

    /// The request for one day's batch: the integrity pass when there is one, else the stamp. Never a cookie or a credential.
    static func request(_ data: Data, to url: URL, pass: String?, stamp: String?, version: String) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(version, forHTTPHeaderField: "X-HS-App-Version")
        if let pass { r.setValue(pass, forHTTPHeaderField: "X-HS-Integrity") }
        else if let stamp { r.setValue(stamp, forHTTPHeaderField: "X-HS-Pow") }
        r.httpBody = data
        return r
    }

    /// Sends one batch and says what to do with the day. Without a pass, a stamp (16 bits) goes with it; when the server
    /// answers 403 pow_required, a stamp with its bits and slot is solved and the batch sent again, at most twice more.
    /// [send] does the network call and returns the status and body (nil status: no answer).
    static func deliver(_ data: Data, to url: URL, pass: String?, version: String,
                        send: (URLRequest) async -> (Int?, Data?)) async -> Decision {
        var stamp: String?
        if pass == nil {
            let slot = stampSlot(now: Date())
            stamp = await Task.detached(priority: .utility) { UsageLogic.stamp(cls: "metrics", bits: 16, slot: slot) }.value
        }
        var tries = 0
        while true {
            let (status, body) = await send(request(data, to: url, pass: pass, stamp: stamp, version: version))
            let decision = decide(status: status, body: body)
            guard case .stamp(let bits, let slot) = decision, pass == nil, tries < 2 else { return decision == .remove ? .remove : .keep }
            tries += 1
            stamp = await Task.detached(priority: .utility) { UsageLogic.stamp(cls: "metrics", bits: bits, slot: slot) }.value
        }
    }
}

/// The once-per-install memory and the "which feature opened Plans" attribution, with the same rules as the web
/// (webapp/src/metrics.ts). Pure: every call changes [day] (today's dictionary) and itself, nothing else.
struct UsageEngine: Equatable {
    /// Features this install has ever opened (a local set; never sent as a list).
    var seen: Set<String> = []
    /// Milestones done on this install (a local set; never sent as a list).
    var steps: Set<String> = []
    /// The feature that opened Plans last, and when (epoch seconds).
    var src: (f: String, at: Double)?
    /// The purchase flow last started: attributed feature, plan group and when.
    var ck: (f: String, g: String, at: Double)?
    /// The feature opened last (not Plans), for "which feature opened Plans" and for handled errors.
    var current: String?
    /// Plan locks already counted since the last screen was opened.
    var locksThisOpen: Set<String> = []

    static func == (a: UsageEngine, b: UsageEngine) -> Bool {
        a.seen == b.seen && a.steps == b.steps && a.src?.f == b.src?.f && a.src?.at == b.src?.at
            && a.ck?.f == b.ck?.f && a.ck?.g == b.ck?.g && a.ck?.at == b.ck?.at && a.current == b.current && a.locksThisOpen == b.locksThisOpen
    }

    /// A once-per-install milestone.
    mutating func step(_ id: String, _ day: inout [String: Int]) {
        guard UsageLists.steps.contains(id), !steps.contains(id) else { return }
        steps.insert(id)
        UsageLogic.event(&day, "step", id)
    }

    /// The app opened (cold start or back in front): its hour and the first-open step.
    mutating func appOpen(hour: Int, _ day: inout [String: Int]) {
        UsageLogic.hour(&day, "app", hour: hour)
        step("first_open", &day)
    }

    /// A feature's screen opened: its open, its hour (not for wellness areas), first use and the first-feature steps.
    mutating func screenOpen(_ id: String, hour: Int, _ day: inout [String: Int]) {
        guard UsageLists.featureSet.contains(id) else { return }
        if id != "plans" { current = id; locksThisOpen = [] }
        UsageLogic.event(&day, "open", id)
        UsageLogic.hour(&day, id, hour: hour)
        if !seen.contains(id) {
            seen.insert(id)
            UsageLogic.event(&day, "first", id)
            let real = seen.filter { !UsageLists.frame.contains($0) }.count
            if !UsageLists.frame.contains(id) && real >= 1 { step("first_feature", &day) }
            if !UsageLists.frame.contains(id) && real >= 3 { step("three_features", &day) }
        }
    }

    /// Something saved or done in a feature.
    mutating func use(_ id: String, _ day: inout [String: Int]) { UsageLogic.event(&day, "use", id) }

    /// A plan lock was shown on [id]'s screen: once per screen open.
    mutating func lock(_ id: String, _ day: inout [String: Int]) {
        guard UsageLists.featureSet.contains(id), !locksThisOpen.contains(id) else { return }
        locksThisOpen.insert(id)
        UsageLogic.event(&day, "lock", id)
    }

    /// The Plans screen opened, attributed to the screen shown before it (`profile` for Settings, Profile or none).
    mutating func plansOpened(now: Double, _ day: inout [String: Int]) {
        var f = current ?? "profile"
        if f == "settings" || f == "plans" || !UsageLists.featureSet.contains(f) { f = "profile" }
        UsageLogic.event(&day, "plans", f)
        src = (f, now)
        step("first_plans_view", &day)
    }

    /// A purchase flow started for a store item: attributed to the feature that opened Plans within 2 days, else `profile`.
    mutating func checkoutStarted(item: String, now: Double, _ day: inout [String: Int]) {
        let from: String
        if let s = src, now - s.at < UsageLists.attributionSeconds { from = s.f } else { from = "profile" }
        let g = UsageLogic.planGroup(ofItem: item)
        UsageLogic.event(&day, "checkout", from)
        UsageLogic.event(&day, "ckplan", g)
        ck = (from, g, now)
        step("first_checkout", &day)
    }

    /// The purchase completed (StoreKit success, verified): attributed like the checkout that started it.
    mutating func purchased(now: Double, _ day: inout [String: Int]) {
        guard let c = ck, now - c.at <= UsageLists.attributionSeconds else { return }
        UsageLogic.event(&day, "buy", c.f)
        UsageLogic.event(&day, "buyplan", c.g)
        ck = nil
        step("first_paid", &day)
    }

    /// A handled error shown on a feature's screen (the current one when [id] is nil).
    mutating func problem(_ id: String?, _ day: inout [String: Int]) {
        let f = id.flatMap { UsageLists.featureSet.contains($0) ? $0 : nil } ?? current ?? "home"
        UsageLogic.event(&day, "err", f)
    }

    /// A screen that took [ms] to show its content: counted when over the limit.
    mutating func slow(_ id: String, ms: Int, _ day: inout [String: Int]) {
        guard ms > UsageLists.slowMs else { return }
        UsageLogic.event(&day, "slow", id)
    }

    /// A request to HolySteps' API failed (network error or 5xx).
    mutating func failed(route: String, _ day: inout [String: Int]) { UsageLogic.event(&day, "fail", route) }

    /// The app crashed on this day.
    mutating func crashed(_ day: inout [String: Int]) { day[UsageLogic.crashKey] = 1 }

    // MARK: Storage form (plain property-list values, kept in the sealed store)

    func stored() -> [String: Any] {
        var d: [String: Any] = ["seen": seen.sorted(), "steps": steps.sorted()]
        if let s = src { d["src"] = [s.f, s.at] as [Any] }
        if let c = ck { d["ck"] = [c.f, c.g, c.at] as [Any] }
        if let c = current { d["cur"] = c }
        return d
    }

    static func from(stored d: [String: Any]?) -> UsageEngine {
        var e = UsageEngine()
        guard let d else { return e }
        e.seen = Set((d["seen"] as? [String] ?? []).filter { UsageLists.featureSet.contains($0) })
        e.steps = Set((d["steps"] as? [String] ?? []).filter { UsageLists.steps.contains($0) })
        if let s = d["src"] as? [Any], s.count == 2, let f = s[0] as? String, let at = (s[1] as? NSNumber)?.doubleValue, UsageLists.featureSet.contains(f) { e.src = (f, at) }
        if let c = d["ck"] as? [Any], c.count == 3, let f = c[0] as? String, let g = c[1] as? String, let at = (c[2] as? NSNumber)?.doubleValue,
           UsageLists.featureSet.contains(f), UsageLists.planGroups.contains(g) { e.ck = (f, g, at) }
        if let c = d["cur"] as? String, UsageLists.featureSet.contains(c) { e.current = c }
        return e
    }
}
