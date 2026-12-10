import Foundation
import Combine
import CryptoKit

/// My Faith Family (TREE-CONTRACT.md section 3), the pure part: the state kept on this phone, the token, box id, box key,
/// slot secret and slot id, the fixed-size sealed count box, the typed code, ISO weeks, the weekly size buckets,
/// counting, and who may choose "who brought you". The same bytes as Android's FaithFamily.kt, so an iPhone and an
/// Android phone read each other's boxes. Nothing here talks to a server (FaithFamilySync does, without any account).
///
///  - token `t`: 16 characters of PairCrypto's alphabet, made by the inviter's phone; travels only after "#".
///  - box id `b` = hex SHA-256("hs-ff-box-v1|" + t); box key K = PairCrypto.key(t, "ff/" + b); AAD "ff/" + b.
///  - slot secret `w`: 32 random bytes, base64url without padding; slot id `s` = hex SHA-256(w).
///  - slot box: "HSV" 1 ‖ nonce 12 ‖ 96 bytes ‖ tag 16, standard base64, always 172 characters.
enum FaithFamily {
    static let key = "faithFamily.v1"
    static let alphabet: Set<Character> = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let host = "holysteps.org"

    static let maxInvites = 300
    static let maxSlots = 200
    static let maxLabel = 24
    static let newDays = 14
    static let inviteDays = 30
    static let maxN = 100_000
    static let maxK = 10_000
    static let plainSize = 96
    static let boxSize = 172
    static let vias: Set<String> = ["family", "group", "safety", "pair", "duel"]
    static let buckets = ["1", "2", "3-5", "6-10", "11-25", "26-50", "51-100", "101+"]
    private static let magic: [UInt8] = [0x48, 0x53, 0x56, 1]

    // MARK: Ids and keys

    static func isToken(_ t: String) -> Bool { t.count == 16 && t.allSatisfy { alphabet.contains($0) } }
    static func newToken() -> String { PairCrypto.newSecret() }

    static func sha256hex(_ s: String) -> String { SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
    static func boxId(_ t: String) -> String { sha256hex("hs-ff-box-v1|" + t) }
    static func context(_ b: String) -> String { "ff/" + b }
    static func boxKey(_ t: String, _ b: String) -> SymmetricKey { PairCrypto.key(t, docId: context(b)) }

    /// 32 random bytes, base64url without padding (43 characters). Kept on this phone only.
    static func newSlotSecret() -> String {
        var g = SystemRandomNumberGenerator()
        return slotSecret(bytes: (0..<32).map { _ in UInt8.random(in: 0...255, using: &g) })
    }
    static func slotSecret(bytes: [UInt8]) -> String { SGCrypto.base64url(Data(bytes)) }
    static func slotId(_ w: String) -> String { sha256hex(w) }
    static func isSlotSecret(_ w: String) -> Bool { w.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil }
    static func isHex64(_ s: String) -> Bool { s.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil }

    // MARK: The sealed count box (2.1)

    /// {"v":1,"n":…,"k":…,"jw":"YYYY-Www","p":"000…"}, padded with "0" to exactly 96 UTF-8 bytes. nil when out of range.
    static func plaintext(n: Int, k: Int, jw: String) -> Data? {
        guard (0...maxN).contains(n), (0...maxK).contains(k), isWeek(jw) else { return nil }
        let head = "{\"v\":1,\"n\":\(n),\"k\":\(k),\"jw\":\"\(jw)\",\"p\":\""
        let pad = plainSize - head.utf8.count - 2
        guard pad >= 0 else { return nil }
        let out = Data((head + String(repeating: "0", count: pad) + "\"}").utf8)
        return out.count == plainSize ? out : nil
    }

    /// The slot box for the box of token [t]. [nonce] only for the shared test vector; a fresh random one otherwise.
    static func sealSlot(t: String, n: Int, k: Int, jw: String, nonce: [UInt8]? = nil) -> String? {
        let b = boxId(t)
        guard let plain = plaintext(n: min(n, maxN), k: min(k, maxK), jw: jw) else { return nil }
        let iv: AES.GCM.Nonce
        if let nonce {
            guard let x = try? AES.GCM.Nonce(data: Data(nonce)) else { return nil }
            iv = x
        } else { iv = AES.GCM.Nonce() }
        guard let sealed = try? AES.GCM.seal(plain, using: boxKey(t, b), nonce: iv, authenticating: Data(context(b).utf8)) else { return nil }
        let out = (Data(magic) + Data(sealed.nonce) + sealed.ciphertext + sealed.tag).base64EncodedString()
        return out.count == boxSize ? out : nil
    }

    struct SlotValue: Equatable { let n: Int; let k: Int; let jw: String }

    /// What a slot box says, or nil for anything that isn't a 96-byte plaintext sealed for this box with n and k in range.
    static func openSlot(t: String, box: String) -> SlotValue? {
        guard box.count == boxSize, let d = Data(base64Encoded: box), d.count == 4 + 12 + plainSize + 16,
              Array(d.prefix(4)) == magic else { return nil }
        let b = boxId(t)
        guard let iv = try? AES.GCM.Nonce(data: d.subdata(in: 4..<16)),
              let sealed = try? AES.GCM.SealedBox(nonce: iv, ciphertext: d.subdata(in: 16..<(16 + plainSize)), tag: d.subdata(in: (16 + plainSize)..<d.count)),
              let plain = try? AES.GCM.open(sealed, using: boxKey(t, b), authenticating: Data(context(b).utf8)),
              plain.count == plainSize,
              let o = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any],
              (o["v"] as? NSNumber)?.intValue == 1,
              let n = (o["n"] as? NSNumber)?.intValue, let k = (o["k"] as? NSNumber)?.intValue,
              (0...maxN).contains(n), (0...maxK).contains(k),
              let jw = o["jw"] as? String, isWeek(jw) else { return nil }
        return SlotValue(n: n, k: k, jw: jw)
    }

    // MARK: Typed form and links

    /// FF-XXXX-XXXX-XXXX-XXXX.
    static func typed(_ t: String) -> String {
        let c = Array(t)
        return "FF-" + stride(from: 0, to: c.count, by: 4).map { String(c[$0..<min($0 + 4, c.count)]) }.joined(separator: "-")
    }

    /// The token in a typed code: with or without "FF-" and dashes or spaces, any case. 0 is not mapped to O (not in the
    /// alphabet, so such a code is invalid).
    static func parseTyped(_ s: String) -> String? {
        var c = String(s.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
        if c.count == 18 && c.hasPrefix("FF") { c = String(c.dropFirst(2)) }
        return isToken(c) ? c : nil
    }

    /// A pasted family link (t=) or another invite link (ft=), or a typed code.
    static func parseCode(_ input: String) -> String? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 600 else { return nil }
        if s.contains("#"), let url = URL(string: s), url.scheme != nil {
            return fragmentValue(url, "t").flatMap(validToken) ?? fragmentValue(url, "ft").flatMap(validToken)
        }
        return parseTyped(s)
    }

    private static func validToken(_ s: String) -> String? { isToken(s.uppercased()) ? s.uppercased() : nil }

    /// A name=value pair after "#" (never the query: the token must not reach a server).
    static func fragmentValue(_ url: URL, _ name: String) -> String? {
        guard let frag = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment, !frag.isEmpty else { return nil }
        for part in frag.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            if kv.count == 2, kv[0].lowercased() == name { return kv[1].removingPercentEncoding ?? kv[1] }
        }
        return nil
    }

    /// https://holysteps.org/family#t=TOKEN and holysteps://family#t=TOKEN: the token, or nil.
    static func familyToken(in url: URL) -> String? { fragmentValue(url, "t").flatMap(validToken) }

    /// The `ft` a join or duel link carries, or nil.
    static func offeredToken(in url: URL) -> String? { fragmentValue(url, "ft").flatMap(validToken) }

    static func cleanRef(_ r: String?) -> String? {
        guard let r = r?.uppercased(), r.range(of: "^[A-Z0-9]{4,12}$", options: .regularExpression) != nil else { return nil }
        return r
    }

    /// https://holysteps.org/family#t=TOKEN[&r=REF].
    static func familyURL(token: String, ref: String?) -> URL {
        var s = "https://\(host)/family#t=\(token)"
        if let r = cleanRef(ref) { s += "&r=" + r }
        return URL(string: s)!
    }

    /// [url] with `ft=TOKEN` at the end of its fragment (older apps ignore the unknown key).
    static func appending(ft token: String?, to url: URL) -> URL {
        guard let token, isToken(token) else { return url }
        let s = url.absoluteString
        return URL(string: s + (s.contains("#") ? "&" : "#") + "ft=" + token) ?? url
    }

    // MARK: Days and weeks

    private static var utc: TimeZone { TimeZone(identifier: "UTC")! }
    private static var isoCal: Calendar { var c = Calendar(identifier: .iso8601); c.timeZone = utc; return c }

    static func isWeek(_ s: String) -> Bool { s.range(of: "^[0-9]{4}-W[0-9]{2}$", options: .regularExpression) != nil }

    /// "YYYY-Www" (ISO 8601, Monday start) in UTC.
    static func isoWeek(_ date: Date) -> String {
        let c = isoCal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return String(format: "%04d-W%02d", c.yearForWeekOfYear ?? 0, c.weekOfYear ?? 0)
    }
    /// The Monday of an ISO week (UTC), or nil.
    static func weekStart(_ jw: String) -> Date? {
        guard isWeek(jw), let y = Int(jw.prefix(4)), let w = Int(jw.suffix(2)) else { return nil }
        return isoCal.date(from: DateComponents(weekday: 2, weekOfYear: w, yearForWeekOfYear: y))
    }

    private static func day(_ key: String) -> Date? {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = utc
        return f.date(from: key)
    }
    /// Whole days from [a] to [b] ("yyyy-MM-dd"); a large number when either can't be read.
    static func daysBetween(_ a: String, _ b: String) -> Int {
        guard let x = day(a), let y = day(b) else { return 100_000 }
        return Int(((y.timeIntervalSince(x)) / 86_400).rounded())
    }

    /// The weekly tally's size bucket (3.7).
    static func bucket(_ size: Int) -> String {
        switch size {
        case ..<2: return "1"
        case 2: return "2"
        case 3...5: return "3-5"
        case 6...10: return "6-10"
        case 11...25: return "11-25"
        case 26...50: return "26-50"
        case 51...100: return "51-100"
        default: return "101+"
        }
    }

    // MARK: Counting (3.5)

    struct Counts: Equatable {
        let direct: Int
        let further: Int
        var total: Int { direct + further }
    }

    static func liveSlots(_ s: FFState) -> [FFSlot] { s.invites.flatMap(\.slots) }

    static func counts(_ s: FFState) -> Counts {
        let slots = liveSlots(s)
        return Counts(direct: slots.count, further: slots.reduce(0) { $0 + max(0, min($1.n, maxN)) })
    }

    /// "You brought 3 people to HolySteps, and they brought 5 more." (and the singular and zero forms).
    static func headline(_ c: Counts, translate: (String) -> String = FFCopy.tr) -> String {
        func f(_ t: String, _ a: [Int]) -> String {
            var s = translate(t)
            for (i, v) in a.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: "\(v)") }
            return s
        }
        if c.direct == 0 { return translate("Your tree starts with you. Invite someone to grow it.") }
        if c.direct == 1 {
            return c.further > 0 ? f("You brought 1 person to HolySteps, and they brought {0} more.", [c.further])
                                 : translate("You brought 1 person to HolySteps.")
        }
        return c.further > 0 ? f("You brought {0} people to HolySteps, and they brought {1} more.", [c.direct, c.further])
                             : f("You brought {0} people to HolySteps.", [c.direct])
    }

    /// The share card's line (3.9). Only for direct >= 1.
    static func cardLine(_ c: Counts, translate: (String) -> String = FFCopy.tr) -> String {
        func f(_ t: String, _ a: [Int]) -> String {
            var s = translate(t)
            for (i, v) in a.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: "\(v)") }
            return s
        }
        if c.direct == 1 {
            return c.further > 0 ? f("I brought 1 person to HolySteps, and they brought {0} more.", [c.further])
                                 : translate("I brought 1 person to HolySteps.")
        }
        return c.further > 0 ? f("I brought {0} people to HolySteps, and they brought {1} more.", [c.direct, c.further])
                             : f("I brought {0} people to HolySteps.", [c.direct])
    }

    // MARK: Who may choose "who brought you" (3.4)

    enum Refusal: Equatable { case off, teen, kids, hasParent, hasChildren, notNew, ownToken, badCode }

    /// nil when this phone may choose a parent now (D4: new, and has brought nobody yet, so no loop can form).
    static func canChooseParent(_ s: FFState, today: String, teen: Bool, kids: Bool, flagOn: Bool) -> Refusal? {
        if !flagOn { return .off }
        if teen { return .teen }
        if kids { return .kids }
        if s.parent != nil { return .hasParent }
        if s.everHadChild || s.invites.contains(where: { !$0.slots.isEmpty }) { return .hasChildren }
        if daysBetween(s.firstOpenDay, today) > newDays { return .notNew }
        return nil
    }

    /// nil when [token] may be offered as "who brought you".
    static func refusal(token: String?, _ s: FFState, today: String, teen: Bool, kids: Bool, flagOn: Bool) -> Refusal? {
        if let r = canChooseParent(s, today: today, teen: teen, kids: kids, flagOn: flagOn) { return r }
        guard let t = token, isToken(t) else { return .badCode }
        if s.invites.contains(where: { $0.t == t }) { return .ownToken }
        return nil
    }

    /// The line shown for an explicit typed or pasted code (3.4); nil for reasons the code field is never shown for.
    static func refusalLine(_ r: Refusal) -> String? {
        switch r {
        case .hasChildren: return "You've already brought people to HolySteps, so your tree starts with you."
        case .notNew: return "This invite is for people new to HolySteps."
        case .hasParent: return "You're already on the tree of the person who brought you."
        case .badCode, .ownToken: return "That code isn't valid."
        case .off, .teen, .kids: return nil
        }
    }

    // MARK: Changes to the state

    /// A fresh invite (one per share sheet or QR shown); returns its token.
    @discardableResult
    static func newInvite(_ s: inout FFState, via: String, today: String, token: String = FaithFamily.newToken()) -> String {
        s.invites.append(FFInvite(t: token, b: boxId(token), via: vias.contains(via) ? via : "family", made: today, lastRead: "", slots: []))
        prune(&s, today: today)
        return token
    }

    /// "Yes, they brought me": a new slot secret, stored with the week this phone joined the tree.
    static func adopt(_ s: inout FFState, token: String, today: String, week: String, secret: String = FaithFamily.newSlotSecret()) {
        s.parent = FFParent(t: token, b: boxId(token), w: secret, jw: week, lastPut: "", lastN: -1, lastK: -1, label: "")
        s.pendingToken = nil
    }

    static func cleanLabel(_ l: String) -> String {
        String(l.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLabel))
    }

    /// Limits of 3.3: an invite with no slots goes 30 days after it was made; at most 300 invites (oldest without slots
    /// first) and 200 slots each.
    static func prune(_ s: inout FFState, today: String) {
        s.invites.removeAll { $0.slots.isEmpty && daysBetween($0.made, today) >= inviteDays }
        for i in s.invites.indices where s.invites[i].slots.count > maxSlots { s.invites[i].slots = Array(s.invites[i].slots.prefix(maxSlots)) }
        while s.invites.count > maxInvites {
            if let i = s.invites.indices.filter({ s.invites[$0].slots.isEmpty }).min(by: { s.invites[$0].made < s.invites[$1].made }) {
                s.invites.remove(at: i)
            } else if let i = s.invites.indices.min(by: { s.invites[$0].made < s.invites[$1].made }) {
                s.invites.remove(at: i)
            }
        }
        if let p = s.parent, cleanLabel(p.label) != p.label { s.parent?.label = cleanLabel(p.label) }
    }

    /// The box ids to read: invites under 30 days old or with slots.
    static func readIds(_ s: FFState, today: String) -> [String] {
        s.invites.filter { !$0.slots.isEmpty || daysBetween($0.made, today) < inviteDays }.map(\.b)
    }

    /// One read's answer for the box ids that were asked: a slot missing from 2 reads in a row is removed.
    static func applyRead(_ s: inout FFState, rows: [String: [(s: String, box: String)]], asked: Set<String>, today: String) {
        for i in s.invites.indices where asked.contains(s.invites[i].b) {
            let inv = s.invites[i]
            var opened: [String: SlotValue] = [:]
            for r in rows[inv.b] ?? [] where isHex64(r.s) {
                if let v = openSlot(t: inv.t, box: r.box) { opened[r.s] = v }
            }
            var kept: [FFSlot] = []
            for var slot in inv.slots {
                if let v = opened.removeValue(forKey: slot.s) {
                    slot.n = v.n; slot.k = v.k; slot.jw = v.jw; slot.seen = today; slot.missing = 0
                    kept.append(slot)
                } else {
                    slot.missing += 1
                    if slot.missing < 2 { kept.append(slot) }
                }
            }
            for (sid, v) in opened.sorted(by: { $0.key < $1.key }) where kept.count < maxSlots {
                kept.append(FFSlot(s: sid, n: v.n, k: v.k, jw: v.jw, seen: today, missing: 0, label: ""))
            }
            s.invites[i].slots = kept
            s.invites[i].lastRead = today
            if !kept.isEmpty { s.everHadChild = true }
        }
        prune(&s, today: today)
    }

    /// The (n, k) to write into the parent's box, when it changed since the last write or that write is 30+ days old.
    static func pendingPut(_ s: FFState, today: String) -> (n: Int, k: Int)? {
        guard let p = s.parent else { return nil }
        let c = counts(s)
        let n = min(c.total, maxN), k = min(c.direct, maxK)
        if p.lastPut.isEmpty || n != p.lastN || k != p.lastK || daysBetween(p.lastPut, today) >= 30 { return (n, k) }
        return nil
    }

    /// The tally's bucket for [week], once per ISO week and only with direct >= 1.
    static func pendingTally(_ s: FFState, week: String) -> String? {
        let c = counts(s)
        guard c.direct >= 1, s.lastTallyWeek != week else { return nil }
        return bucket(c.total)
    }
}

// MARK: - The state on this phone (3.3): UserDefaults "faithFamily.v1", JSON Data

struct FFSlot: Codable, Equatable {
    var s: String
    var n: Int
    var k: Int
    var jw: String
    var seen: String
    var missing: Int
    var label: String

    init(s: String, n: Int, k: Int, jw: String, seen: String, missing: Int, label: String) {
        self.s = s; self.n = n; self.k = k; self.jw = jw; self.seen = seen; self.missing = missing; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        s = try c.decode(String.self, forKey: .s)
        n = try c.decodeIfPresent(Int.self, forKey: .n) ?? 0
        k = try c.decodeIfPresent(Int.self, forKey: .k) ?? 0
        jw = try c.decodeIfPresent(String.self, forKey: .jw) ?? ""
        seen = try c.decodeIfPresent(String.self, forKey: .seen) ?? ""
        missing = try c.decodeIfPresent(Int.self, forKey: .missing) ?? 0
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
    }
}

struct FFInvite: Codable, Equatable {
    var t: String
    var b: String
    var via: String
    var made: String
    var lastRead: String
    var slots: [FFSlot]

    init(t: String, b: String, via: String, made: String, lastRead: String, slots: [FFSlot]) {
        self.t = t; self.b = b; self.via = via; self.made = made; self.lastRead = lastRead; self.slots = slots
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(String.self, forKey: .t)
        b = try c.decodeIfPresent(String.self, forKey: .b) ?? FaithFamily.boxId(t)
        via = try c.decodeIfPresent(String.self, forKey: .via) ?? "family"
        made = try c.decodeIfPresent(String.self, forKey: .made) ?? ""
        lastRead = try c.decodeIfPresent(String.self, forKey: .lastRead) ?? ""
        slots = try c.decodeIfPresent([FFSlot].self, forKey: .slots) ?? []
    }
}

struct FFParent: Codable, Equatable {
    var t: String
    var b: String
    var w: String
    var jw: String
    var lastPut: String
    var lastN: Int
    var lastK: Int
    var label: String

    init(t: String, b: String, w: String, jw: String, lastPut: String, lastN: Int, lastK: Int, label: String) {
        self.t = t; self.b = b; self.w = w; self.jw = jw; self.lastPut = lastPut; self.lastN = lastN; self.lastK = lastK; self.label = label
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        t = try c.decode(String.self, forKey: .t)
        b = try c.decodeIfPresent(String.self, forKey: .b) ?? FaithFamily.boxId(t)
        w = try c.decode(String.self, forKey: .w)
        jw = try c.decodeIfPresent(String.self, forKey: .jw) ?? ""
        lastPut = try c.decodeIfPresent(String.self, forKey: .lastPut) ?? ""
        lastN = try c.decodeIfPresent(Int.self, forKey: .lastN) ?? -1
        lastK = try c.decodeIfPresent(Int.self, forKey: .lastK) ?? -1
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
    }
}

struct FFState: Codable, Equatable {
    var v: Int = 1
    var firstOpenDay: String
    var parent: FFParent?
    var invites: [FFInvite] = []
    var lastTallyWeek: String = ""
    var pendingToken: String?
    var everHadChild: Bool = false
    /// Short hashes of tokens already offered on this phone, so the sheet shows at most once per token (iOS only;
    /// readers that don't know the key ignore it).
    var asked: [String]?

    init(firstOpenDay: String) { self.firstOpenDay = firstOpenDay }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = try c.decodeIfPresent(Int.self, forKey: .v) ?? 1
        firstOpenDay = try c.decodeIfPresent(String.self, forKey: .firstOpenDay) ?? AppStore.dayKey()
        parent = try c.decodeIfPresent(FFParent.self, forKey: .parent)
        invites = try c.decodeIfPresent([FFInvite].self, forKey: .invites) ?? []
        lastTallyWeek = try c.decodeIfPresent(String.self, forKey: .lastTallyWeek) ?? ""
        pendingToken = try c.decodeIfPresent(String.self, forKey: .pendingToken)
        everHadChild = try c.decodeIfPresent(Bool.self, forKey: .everHadChild) ?? false
        asked = try c.decodeIfPresent([String].self, forKey: .asked)
    }

    /// Notes that [token] was offered; false when it already was.
    mutating func markAsked(_ token: String) -> Bool {
        let h = String(FaithFamily.sha256hex("hs-ff-asked|" + token).prefix(12))
        var list = asked ?? []
        if list.contains(h) { return false }
        list.append(h)
        asked = Array(list.suffix(50))
        return true
    }
}

/// Load and save on this phone. It lives in UserDefaults, so it travels in the sealed backup (Backup.swift) and is left
/// out of the HolySteps Link snapshot (Backup.isLinkExcludedKey).
enum FaithFamilyStore {
    private static let lock = NSLock()
    static let changed = Notification.Name("faithFamilyChanged")

    static func load(_ d: UserDefaults = .standard) -> FFState? {
        guard let data = d.data(forKey: FaithFamily.key) else { return nil }
        return try? JSONDecoder().decode(FFState.self, from: data)
    }
    static func save(_ s: FFState, _ d: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        d.set(data, forKey: FaithFamily.key)
    }

    /// The first day this phone ran HolySteps: the earlier of the install date and the first-week start (both restored or
    /// kept on an update), so an existing user is never "new".
    static func firstRunDay(_ d: UserDefaults = .standard) -> String {
        var day = AppStore.dayKey(AppTelemetry.installedAt())
        if let fw = d.string(forKey: "firstWeekStart"), fw.count == 10, fw < day { day = fw }
        return day
    }

    /// The state, made once (firstOpenDay is set the first time this code runs and never again).
    @discardableResult
    static func state(_ d: UserDefaults = .standard) -> FFState {
        lock.lock(); defer { lock.unlock() }
        if let s = load(d) { return s }
        let s = FFState(firstOpenDay: firstRunDay(d))
        save(s, d)
        return s
    }

    /// The state as it is, without writing anything (a teen's phone never gets one written).
    static func peek(_ d: UserDefaults = .standard) -> FFState { load(d) ?? FFState(firstOpenDay: firstRunDay(d)) }

    /// Changes the state and saves it.
    @discardableResult
    static func update<T>(_ d: UserDefaults = .standard, _ change: (inout FFState) -> T) -> T {
        lock.lock()
        var s = load(d) ?? FFState(firstOpenDay: firstRunDay(d))
        let out = change(&s)
        save(s, d)
        lock.unlock()
        NotificationCenter.default.post(name: changed, object: nil)
        return out
    }

    static func erase(_ d: UserDefaults = .standard) {
        lock.lock(); d.removeObject(forKey: FaithFamily.key); lock.unlock()
        NotificationCenter.default.post(name: changed, object: nil)
    }
}

// MARK: - The owner's switch (feature flag faith_family, default on)

enum FaithFamilyFlag {
    static let flag = "faith_family"
    static let key = "faithFamily.flagOn"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static func set(fromFlags flags: [String], _ d: UserDefaults = .standard) { d.set(flags.contains(flag), forKey: key) }
}

// MARK: - `ft` in invite links (3.1)

/// Adds a fresh Faith Family token to links made for sharing. Never for teens, Kids Mode or with the switch off; never for
/// verse, quote, prayer, testimony, recap or walk shares (those use ShareLinks, which this never touches).
enum FaithFamilyLinks {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var recent: [String: (t: String, at: Date)] = [:]
    /// A share button is drawn again and again while its screen is open: the same link keeps its token for 10 minutes
    /// instead of making an invite on every redraw. Each new share session gets a fresh one.
    static let reuseWindow: TimeInterval = 600

    static func allowed(teen: Bool = TeenProfile.isTeen, kids: Bool = KidsMode.active, flagOn: Bool = FaithFamilyFlag.isOn) -> Bool {
        flagOn && !teen && !kids
    }

    /// The kind of invite a code is: safety, pair (partner coaching or accountability) or group; nil for codes that carry
    /// no token (a shared baby log).
    static func via(code: String, kind: String?) -> String? {
        let k = kind?.lowercased() ?? ""
        if k == "safety" { return "safety" }
        if k == "baby" { return nil }
        let c = code.uppercased()
        if c.hasPrefix("LINK-") || c.hasPrefix("PAIR-") { return "pair" }
        return "group"
    }

    /// A token for [scope] (the link it goes in), made and saved as an invite; nil when not allowed.
    static func token(via: String, scope: String, allowed ok: Bool = FaithFamilyLinks.allowed(), now: Date = Date(), _ d: UserDefaults = .standard) -> String? {
        guard ok else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let r = recent[scope], now.timeIntervalSince(r.at) < reuseWindow { return r.t }
        let t = FaithFamilyStore.update(d) { FaithFamily.newInvite(&$0, via: via, today: AppStore.dayKey(now)) }
        recent[scope] = (t, now)
        return t
    }

    /// A fresh token every time (the Faith Family screen's "Invite someone" and the share card).
    static func freshToken(allowed ok: Bool = FaithFamilyLinks.allowed(), _ d: UserDefaults = .standard) -> String? {
        guard ok else { return nil }
        return FaithFamilyStore.update(d) { FaithFamily.newInvite(&$0, via: "family", today: AppStore.dayKey()) }
    }

    /// An invite link with `ft` added where allowed.
    static func invite(_ url: URL, via: String?, allowed ok: Bool = FaithFamilyLinks.allowed(), _ d: UserDefaults = .standard) -> URL {
        guard let via else { return url }
        return FaithFamily.appending(ft: token(via: via, scope: url.absoluteString, allowed: ok, d), to: url)
    }

    /// The family link with the referral ref where today's referral share would add it.
    static func familyLink(ref: String?, allowed ok: Bool = FaithFamilyLinks.allowed(), _ d: UserDefaults = .standard) -> URL? {
        freshToken(allowed: ok, d).map { FaithFamily.familyURL(token: $0, ref: ref) }
    }
}

// MARK: - Offers that arrive by link

/// A token that arrived with a join or duel link waits here until that screen is closed; then the sheet asks.
@MainActor
final class FaithFamilyOffers: ObservableObject {
    static let shared = FaithFamilyOffers()
    @Published var pending: String?

    /// A token kept from the last run (it arrived while another screen or setup was showing).
    private init() { pending = FaithFamilyStore.load()?.pendingToken }

    /// Keeps [token] for the sheet when this phone may choose a parent and it wasn't offered before; otherwise drops it.
    func offer(_ token: String?) {
        // Teens, Kids Mode and the switch off: nothing is read or written at all (D6).
        guard let t = token, FaithFamily.isToken(t), !TeenProfile.isTeen, !KidsMode.active, FaithFamilyFlag.isOn else { return }
        let today = AppStore.dayKey()
        guard FaithFamily.refusal(token: t, FaithFamilyStore.peek(), today: today, teen: false, kids: false, flagOn: true) == nil else { return }
        let ok = FaithFamilyStore.update { (s: inout FFState) -> Bool in
            guard FaithFamily.refusal(token: t, s, today: today, teen: false, kids: false, flagOn: true) == nil,
                  s.markAsked(t) else { return false }
            s.pendingToken = t
            return true
        }
        if ok { pending = t }
    }

    func clear() {
        pending = nil
        FaithFamilyStore.update { $0.pendingToken = nil }
    }
}

// MARK: - Copy

/// The app's shared translation (FFCopy's own `tr` would hide it inside the enum).
private func appTr(_ s: String) -> String { tr(s) }

/// The screen's words. Spanish comes from ios_es_faithfamily.json first, so a word another screen translates differently
/// ("Challenges", "Walk Safety") reads as the contract says here without changing that screen.
enum FFCopy {
    nonisolated(unsafe) private static var table: [String: String]?
    private static let lock = NSLock()

    static func spanishTable() -> [String: String] {
        lock.lock(); defer { lock.unlock() }
        if let t = table { return t }
        let t = Bundle.main.resourceData("ios_es_faithfamily.json")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] } ?? [:]
        table = t
        return t
    }

    static func tr(_ s: String) -> String {
        guard I18n.shared.spanish else { return s }
        return spanishTable()[s] ?? appTr(s)
    }

    static func fmt(_ template: String, _ args: String...) -> String {
        var s = tr(template)
        for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: a) }
        return s
    }

    /// "{0} people" or "1 person".
    static func people(_ n: Int) -> String { n == 1 ? tr("1 person") : fmt("{0} people", "\(n)") }
}
