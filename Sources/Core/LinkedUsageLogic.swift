import Foundation

// The pure part of "linked usage details" (screens and features the person opens, tied to a random install ID), the iPhone
// twin of webapp/src/linked.ts. Off unless the server says on; adults only; only after the person taps OK on the one-time
// notice. It knows nothing about screens, StoreKit or settings, so it is checked on its own (Tests/Unit/LinkedUsageTests.swift,
// also built with the Swift toolchain on Linux). Spec: linked-analytics.md and LINKED-ANALYTICS.md; server: linkedCore.ts.
//
// What is sent: event names from a closed list, their time, and at most four properties that are slugs or fixed buckets. Never
// anything the person wrote or logged: no free text, no numbers other than the event times. Wellness areas are always
// coarsened to `health_area`.

struct LinkedEvent: Codable, Equatable, Sendable {
    var n: String
    var t: Int
    var p: [String: String]?
}

struct LinkedScreenMemo: Codable, Equatable, Sendable {
    var s: String
    var at: Double
}

/// What the phone keeps for the linked layer (sealed with the app's other settings, never in a backup or an export).
struct LinkedState: Codable, Equatable, Sendable {
    var id: String
    var noticeSeen: Bool
    var q: [LinkedEvent] = []
    var lastAt: Double = 0
    var screen: LinkedScreenMemo?
    /// The optional name for support, only if the person typed and saved one (never read from contacts or the account). Kept with the ID and never put in events.
    var name: String?
}

/// Why a typed name for support isn't accepted (the screen turns each into a friendly line).
enum LinkedNameProblem: Equatable, Sendable {
    case tooShort, tooLong, badCharacters, looksLikeContact
}

/// The result of checking a typed name: nothing typed (which clears it), a clean name to send, or the reason it isn't allowed.
enum LinkedNameCheck: Equatable, Sendable {
    case empty
    case ok(String)
    case rejected(LinkedNameProblem)
}

/// The optional "Name for support" (contract: people-contract.md). Same rules as the server: Unicode NFC, trimmed, spaces collapsed,
/// 2 to 24 characters, letters of any language, digits and space . _ - ' only; never an email, a link, a run of 6 or more digits or
/// only digits.
enum LinkedName {
    static let minLength = 2
    static let maxLength = 24
    static let allowedPunctuation: Set<Character> = [" ", ".", "_", "-", "'"]

    static func isDigit(_ c: Character) -> Bool { c.unicodeScalars.allSatisfy { $0.properties.numericType == .decimal } }
    static func isLetterLike(_ c: Character) -> Bool {
        c.isLetter || c.unicodeScalars.allSatisfy { $0.properties.generalCategory == .nonspacingMark || $0.properties.generalCategory == .spacingMark }
    }

    /// NFC, curly apostrophes made straight, trimmed, runs of whitespace made one space.
    static func normalize(_ raw: String) -> String {
        let nfc = raw.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "\u{2018}", with: "'")
        let parts = nfc.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        return parts.joined(separator: " ")
    }

    static func check(_ raw: String) -> LinkedNameCheck {
        let n = normalize(raw)
        if n.isEmpty { return .empty }
        let lower = n.lowercased()
        if lower.contains("@") || lower.contains("://") || lower.contains("www.") { return .rejected(.looksLikeContact) }
        var run = 0, longest = 0
        for c in n { if isDigit(c) { run += 1; longest = max(longest, run) } else { run = 0 } }
        if longest >= 6 { return .rejected(.looksLikeContact) }
        for c in n where !(isLetterLike(c) || isDigit(c) || allowedPunctuation.contains(c)) { return .rejected(.badCharacters) }
        if n.count < minLength { return .rejected(.tooShort) }
        if n.count > maxLength { return .rejected(.tooLong) }
        if n.allSatisfy({ isDigit($0) || $0 == " " }) { return .rejected(.looksLikeContact) }
        return .ok(n)
    }

    /// The JSON body of POST /la/name: exactly id, app and name ("" clears it).
    static func body(id: String, name: String) -> [String: String] { ["id": id, "app": "ios", "name": name] }

    enum Reply: Equatable, Sendable {
        /// 204: saved (or cleared).
        case saved
        /// 400: the server refused this name.
        case invalid
        /// 404: the owner's switch is off, so the field goes away.
        case off
        /// Anything else, or no answer: nothing changed, try again later.
        case failed
    }
    static func decide(status: Int?) -> Reply {
        switch status {
        case 204: return .saved
        case 400: return .invalid
        case 404: return .off
        default: return .failed
        }
    }
}

enum LinkedLogic {
    static let configPath = "/holysteps/api/v2/config"
    static let eventsPath = "/holysteps/api/v2/la/events"
    static let deletePath = "/holysteps/api/v2/la/delete"
    static let namePath = "/holysteps/api/v2/la/name"
    static let maxQueue = 500
    static let batch = 200
    static let flushAt = 40
    static let maxBatchesPerFlush = 3
    static let sessionGapMs: Double = 30 * 60_000
    static let flushEverySeconds: Double = 300
    static let configEverySeconds: Double = 6 * 3600

    // MARK: Closed vocabulary

    /// Event names this app may send: the aggregate analytics' kinds (UsageLists.kinds) and the five linked-only names.
    static let eventNames: Set<String> = ["open", "use", "first", "lock", "plans", "checkout", "buy", "err", "slow", "fail", "step", "ckplan", "buyplan",
                                          "screen", "session_start", "error_shown", "paywall_hit", "upgrade",
                                          // The Today card's seven fixed ids (TODAY-SPEC, TodayEvent), sent with no properties.
                                          "today_open", "today_word_done", "today_walk_done", "today_care_done", "today_complete",
                                          "today_upsell_shown", "today_upsell_tap"]
    static let durations = ["instant", "short", "medium", "long", "very_long"]
    static let planKeys = ["faith", "fitness", "cycle", "wellness", "all", "complete", "family", "church", "other", "health_area"]
    static let slugProps: Set<String> = ["s", "from", "feature", "code", "src", "tab"]
    static let healthArea = "health_area"

    /// Health-adjacent areas are never named (linkedCore.ts HEALTH_SLUGS / HEALTH_PREFIXES / HEALTH_TOKENS).
    static let healthSlugs: Set<String> = ["cycle", "cyclecircles", "bp", "headache", "helper", "men", "mind", "mindlib", "sleep", "light", "skin", "wtools",
                                           "family", "freedom", "baby", "pregnancy", "postpartum", "wellness", "wellness_tab", "checkin", "trends", "mood", "body",
                                           "temperature", "calm"]
    static let healthPrefixes = ["cycle", "men", "mind", "baby", "freedom", "skin", "headache", "bp", "sleep", "pregnancy", "postpartum", "wtools", "checkin", "mood"]
    static let healthPrefixesMore = ["family", "mindlib", "wearables", "profile_wellness", "teen", "w"]
    static let healthTokens: Set<String> = ["cycle", "period", "fertility", "ovulation", "pregnancy", "preg", "postpartum", "baby", "breast", "menopause", "contraception",
                                            "cramp", "cramps", "symptom", "symptoms", "medication", "blood", "pressure", "bp", "heart", "pulse", "glucose", "weight",
                                            "migraine", "headache", "sleep", "mood", "anxiety", "wellness", "health", "body", "temperature", "wearable", "wearables",
                                            "mens", "her", "energy", "food", "numbers", "freedom"]

    // MARK: Small checks

    /// 32 lowercase hex characters.
    static func isID(_ s: String) -> Bool {
        s.utf8.count == 32 && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// `^[a-z][a-z0-9_]{0,39}$` with no two digits in a row (keeps numbers, measurements and dates from passing as names).
    static func isSlug(_ s: String) -> Bool {
        let u = Array(s.utf8)
        guard (1...40).contains(u.count), u[0] >= 97, u[0] <= 122 else { return false }
        var prevDigit = false
        for b in u {
            let digit = b >= 48 && b <= 57
            guard digit || (b >= 97 && b <= 122) || b == 95 else { return false }
            if digit && prevDigit { return false }
            prevDigit = digit
        }
        return true
    }

    static func isHealth(_ v: String) -> Bool {
        healthSlugs.contains(v) || healthPrefixes.contains { v.hasPrefix($0 + "_") }
            || healthPrefixesMore.contains { v == $0 || v.hasPrefix($0 + "_") } || v.split(separator: "_").contains { healthTokens.contains(String($0)) }
    }
    static func coarsen(_ v: String) -> String { isHealth(v) ? healthArea : v }

    static func durationBucket(ms: Double) -> String {
        ms < 5_000 ? "instant" : ms < 30_000 ? "short" : ms < 120_000 ? "medium" : ms < 600_000 ? "long" : "very_long"
    }

    /// Days since this install's first day, as the server's bucket.
    static func tenure(days: Double) -> String {
        days < 1 ? "day0" : days < 7 ? "week1" : days < 30 ? "month1" : days < 90 ? "month3" : "older"
    }

    /// Sixteen random bytes as 32 lowercase hex characters (the caller brings SecRandomCopyBytes; never derived from the device).
    static func newID(from bytes: [UInt8]) -> String? {
        guard bytes.count == 16 else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// The Support ID as the person reads it aloud: groups of four. nil for anything that isn't an ID.
    static func supportID(_ id: String?) -> String? {
        guard let id, isID(id) else { return nil }
        var out: [String] = []
        var i = id.startIndex
        while i < id.endIndex { let j = id.index(i, offsetBy: 4); out.append(String(id[i..<j])); i = j }
        return out.joined(separator: " ")
    }

    /// What copying it gives: the ID without spaces.
    static func copyText(_ id: String) -> String { id }

    // MARK: Event rules

    /// An event as it may be sent, or nil. Properties that aren't allowed are dropped, never sent.
    static func sanitize(_ e: LinkedEvent) -> LinkedEvent? {
        guard eventNames.contains(e.n), isSlug(e.n) else { return nil }
        var p: [String: String] = [:]
        for (k, v) in (e.p ?? [:]).sorted(by: { $0.key < $1.key }) {
            if slugProps.contains(k) { if isSlug(v) { p[k] = coarsen(v) } }
            else if k == "d" { if durations.contains(v) { p[k] = v } }
            else if k == "plan" { if planKeys.contains(v) { p[k] = (v == "cycle" || v == "wellness") ? healthArea : v } }
        }
        if p.count > 4 { p = Dictionary(uniqueKeysWithValues: p.sorted { $0.key < $1.key }.prefix(4).map { ($0.key, $0.value) }) }
        return LinkedEvent(n: e.n, t: e.t, p: p.isEmpty ? nil : p)
    }

    /// An aggregate-analytics feature event ("e:<kind>.<id>" in the day's dictionary) as a linked event: the kind is the name,
    /// and the id goes in `code` (routes, steps), `plan` (plan groups) or `feature`.
    static func fromFeatureEvent(kind: String, id: String, screen: String?, nowMs: Int) -> LinkedEvent? {
        let key = (kind == "fail" || kind == "step") ? "code" : (kind == "ckplan" || kind == "buyplan") ? "plan" : "feature"
        var p = [key: id]
        if let screen, isSlug(screen) { p["s"] = screen }
        return sanitize(LinkedEvent(n: kind, t: nowMs, p: p))
    }

    // MARK: Gate

    /// May events be queued now? All must hold: the server says on; an adult (never Teen Mode, a Kids Profile or before the age
    /// band is known); "Share anonymous usage counts" is on with its notice seen; the person tapped OK on the linked notice.
    static func allowed(serverOn: Bool, adult: Bool, countsOn: Bool, countsNoticeSeen: Bool, linkedOff: Bool, linkedNoticeSeen: Bool) -> Bool {
        serverOn && adult && countsOn && countsNoticeSeen && !linkedOff && linkedNoticeSeen
    }

    /// The one-time notice should be shown now.
    static func needsNotice(serverOn: Bool, adult: Bool, countsOn: Bool, countsNoticeSeen: Bool, linkedOff: Bool, linkedNoticeSeen: Bool) -> Bool {
        serverOn && adult && countsOn && countsNoticeSeen && !linkedOff && !linkedNoticeSeen
    }

    // MARK: Queue

    /// Queues one event (the caller already checked the gate). A new session starts after 30 minutes of quiet.
    @discardableResult
    static func record(_ s: inout LinkedState, _ n: String, _ p: [String: String] = [:], nowMs: Double) -> Bool {
        guard let e = sanitize(LinkedEvent(n: n, t: Int(nowMs), p: p.isEmpty ? nil : p)) else { return false }
        if s.lastAt == 0 || nowMs - s.lastAt > sessionGapMs { s.q.append(LinkedEvent(n: "session_start", t: Int(nowMs), p: nil)) }
        s.lastAt = nowMs
        s.q.append(e)
        if s.q.count > maxQueue { s.q.removeFirst(s.q.count - maxQueue) }
        return true
    }

    /// A screen was opened: "screen" with where it came from and how long that one was open. The same screen twice is one.
    @discardableResult
    static func screen(_ s: inout LinkedState, _ id: String, nowMs: Double) -> Bool {
        guard isSlug(id) else { return false }
        let prev = s.screen
        if prev?.s == id { return false }
        var p = ["s": id]
        if let prev, nowMs - prev.at < sessionGapMs * 4 { p["from"] = prev.s; p["d"] = durationBucket(ms: nowMs - prev.at) }
        s.screen = LinkedScreenMemo(s: id, at: nowMs)
        return record(&s, "screen", p, nowMs: nowMs)
    }

    /// The next batch to send as a JSON-ready dictionary, or nil. Events older than the server accepts (7 days) are dropped.
    static func payload(_ s: inout LinkedState, version: String, plan: String, lang: String, tenureDays: Double, camp: String?, nowMs: Double) -> [String: Any]? {
        guard !s.q.isEmpty else { return nil }
        let head = Array(s.q.prefix(batch))
        let ok = head.filter { Double($0.t) >= nowMs - 7 * 86_400_000 + 60_000 && Double($0.t) <= nowMs + 5 * 60_000 }.compactMap(sanitize)
        if ok.isEmpty { s.q.removeFirst(min(batch, s.q.count)); return nil }
        let events: [[String: Any]] = ok.map { e in
            var d: [String: Any] = ["n": e.n, "t": e.t]
            if let p = e.p, !p.isEmpty { d["p"] = p }
            return d
        }
        var b: [String: Any] = ["id": s.id, "app": "ios", "ver": version,
                                "seg": ["plan": plan == "paid" ? "paid" : "free", "lang": lang == "es" ? "es" : "en", "age": "adult", "tenure": tenure(days: tenureDays)],
                                "events": events]
        if let camp, AttributionLogic.cleanSlug(camp) != nil { b["camp"] = camp }
        return b
    }

    /// What to do with the server's answer to a batch.
    enum Reply: Equatable {
        /// 204, or another 4xx: the batch is gone for good.
        case drop
        /// 404 "off": the owner turned it off: drop the whole queue and stop until the config says on again.
        case off
        /// 429: drop it and wait.
        case dropAndWait
        /// 5xx or no answer: keep it for later.
        case keep
    }
    static func decide(status: Int?) -> Reply {
        guard let status else { return .keep }
        if status >= 500 { return .keep }
        if status == 404 { return .off }
        if status == 429 { return .dropAndWait }
        return .drop
    }

    /// The server's config answer: whether linked usage is on, and how many days events are kept (14 to 90, else 90).
    static func serverSays(_ json: [String: Any]?) -> (on: Bool, days: Int) {
        let on = (json?["linked_analytics"] as? Bool) == true
        let d = (json?["linked_analytics_days"] as? NSNumber)?.intValue ?? 90
        return (on, (14...90).contains(d) ? d : 90)
    }
}
