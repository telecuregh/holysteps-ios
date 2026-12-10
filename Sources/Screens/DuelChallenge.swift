import Foundation
import CryptoKit

// Shareable Scripture Duel challenges (DUEL-CHALLENGE-CONTRACT.md, iOS part). This file is the pure core, with the same
// names and the same algorithms as Android's DuelChallenge.kt: the 12-character code, the derived ids, DuelSplitMix64, the
// frozen verse/quiz/book pool and the deterministic rounds, the scoring and its plausibility bounds, the link parser,
// the share text, the fixed Bible nicknames and the small local store. Nothing here touches the network, the clipboard
// or the screen, and nothing here ever holds an account id, an email or an IP address.
//
// Live matchmaking duels (the queue, their random rounds and the rating) are not touched: they keep their own random rounds and the
// rating. A challenge result never changes the rating.

// MARK: - DuelSplitMix64

/// DuelSplitMix64 (public domain, Vigna): the same stream on every phone for the same seed.
struct DuelSplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 31 random bits, then modulo: n >= 1.
    mutating func below(_ n: Int) -> Int { Int((next() >> 33) % UInt64(n)) }

    /// Fisher-Yates from the end. A list of 0 or 1 items makes no call.
    mutating func shuffle<T>(_ list: [T]) -> [T] {
        var a = list
        var i = a.count - 1
        while i >= 1 {
            let j = below(i + 1)
            a.swapAt(i, j)
            i -= 1
        }
        return a
    }
}

// MARK: - The frozen pool (duel_pool_v1.json, bundled byte for byte)

struct DuelPoolVerse: Decodable {
    let id, ref, esRef, book, en, es, enA, enB, esA, esB: String
    let ok: Bool
    let elig: [Int]
}
struct DuelPoolQuiz: Decodable {
    let q, a: String
    let w: [String]
    let es: [String]
}
struct DuelPool: Decodable {
    let pv: Int
    let verses: [DuelPoolVerse]
    let quiz: [DuelPoolQuiz]
    let books: [String]
}

/// One derived round. Never stored and never sent: both phones derive the same ones from the code.
struct ChallengeRound: Equatable {
    var i: Int
    var kind: String
    var verseId: String?
    var blank: [Int]?
    var quizIndex: Int?
    var prompt: String?
    var options: [String]
    var answer: String

    init(i: Int = 0, kind: String, verseId: String? = nil, blank: [Int]? = nil, quizIndex: Int? = nil, prompt: String? = nil,
         options: [String], answer: String) {
        self.i = i; self.kind = kind; self.verseId = verseId; self.blank = blank; self.quizIndex = quizIndex
        self.prompt = prompt; self.options = options; self.answer = answer
    }
}

/// How one round went (kept on the phone so a killed app resumes at the next round).
struct ChallengeAnswer: Codable, Equatable {
    var points: Int
    var right: Int      // choice: 0 or 1; blanks: words right (0...3)
    var ms: Int         // elapsed, clamped to the round's limit
}

// MARK: - The challenge core

enum DuelChallenge {
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    static let codeLength = 12
    static let modes = ["blanks", "where", "finish", "quiz", "books", "mix"]
    static let poolVersion = 1
    /// SHA-256 of duel_pool_v1.json (143,274 bytes). A test checks it; never edit the file (a change is duel_pool_v2.json).
    static let poolSha256 = "ddd996317b4b6b7327b84c42b215a2fb0bb12076bc641dcdf527e6a6ec346f4d"
    static let choiceSeconds = 15
    static let blanksSeconds = 60
    static let days: TimeInterval = 7 * 86_400

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: Code

    /// Uppercase, with "-", spaces and "_" removed. Never "fixes" a letter (O, I, 0, 1 are simply invalid).
    static func normalize(_ typed: String) -> String {
        String(typed.uppercased().filter { $0 != "-" && $0 != "_" && !$0.isWhitespace })
    }
    static func isValid(_ code: String) -> Bool {
        code.count == codeLength && code.allSatisfy { alphabet.contains($0) }
    }
    /// The normalized code when it is valid, else nil.
    static func valid(_ typed: String) -> String? { let c = normalize(typed); return isValid(c) ? c : nil }
    /// "K7M2-QX9H-TW4P".
    static func display(_ code: String) -> String {
        let a = Array(code)
        return stride(from: 0, to: a.count, by: 4).map { String(a[$0..<min($0 + 4, a.count)]) }.joined(separator: "-")
    }
    /// 12 symbols from the CSPRNG (32 divides 256, so no bias).
    static func newCode() -> String {
        var g = SystemRandomNumberGenerator()
        return String((0..<codeLength).map { _ in alphabet[Int(g.next() % 32)] })
    }
    /// 32 random bytes as base64url with no padding (43 characters).
    static func newToken() -> String {
        var g = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: 0...255, using: &g) }
        return Data(bytes).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    // MARK: Derived values

    static func sha256(_ s: String) -> [UInt8] { Array(SHA256.hash(data: Data(s.utf8))) }
    static func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }

    /// The Firestore document id: the server never learns the code.
    static func cid(_ code: String) -> String { String(hex(sha256("hs-duel-id-v1|" + code)).prefix(20)) }
    /// The result document id: one token is one result.
    static func pid(cid: String, playerToken: String) -> String { String(hex(sha256("hs-duel-player-v1|" + cid + "|" + playerToken)).prefix(24)) }
    /// The creator-token hash stored on the challenge (64 hex).
    static func authorHash(_ creatorToken: String) -> String { hex(sha256(creatorToken)) }
    /// The first 8 bytes of SHA-256("hs-duel-seed-v1|pv|mode|code"), big-endian.
    static func seed(pv: Int, mode: String, code: String) -> UInt64 {
        sha256("hs-duel-seed-v1|\(pv)|\(mode)|\(code)").prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
    static func docPath(_ cid: String) -> String { "dc/" + cid }
    static func resultPath(_ cid: String, _ pid: String) -> String { "dc/\(cid)/results/\(pid)" }

    // MARK: Pool

    static func decodePool(_ data: Data) -> DuelPool? { try? JSONDecoder().decode(DuelPool.self, from: data) }

    /// The bundled pool, or nil when the file is missing (the feature then shows "Update HolySteps").
    static let pool: DuelPool? = {
        guard let u = Bundle.main.url(forResource: "duel_pool_v1", withExtension: "json"), let d = try? Data(contentsOf: u) else { return nil }
        return decodePool(d)
    }()

    static func roundCount(_ mode: String) -> Int { mode == "blanks" ? 3 : 5 }
    static func isBlanks(_ mode: String) -> Bool { mode == "blanks" }

    static let promptFirst = "Which of these books comes first in the Bible?"
    static let promptLast = "Which of these books comes last in the Bible?"
    static let promptNT = "Which of these books is in the New Testament?"
    static let promptOT = "Which of these books is in the Old Testament?"

    // MARK: Rounds (the exact order of RNG calls matters)

    static func rounds(pool P: DuelPool, mode: String, code: String) -> [ChallengeRound] {
        var rng = DuelSplitMix64(seed: seed(pv: P.pv, mode: mode, code: code))
        let V = P.verses, Q = P.quiz, B = P.books
        let kinds4 = ["where", "finish", "quiz", "books"]
        var usedV = Set<Int>(), usedQ = Set<Int>()
        var out: [ChallengeRound] = []

        func pick(_ list: [Int]) -> Int { list[rng.below(list.count)] }

        func whereRound() -> ChallengeRound {
            let all = Array(0..<V.count)
            var c = all.filter { !usedV.contains($0) }
            if c.isEmpty { c = all }
            let vi = pick(c)
            usedV.insert(vi)
            let same = all.filter { $0 != vi && V[$0].book == V[vi].book }
            let a = Array(rng.shuffle(same).prefix(1))
            let rest = all.filter { $0 != vi && !a.contains($0) }
            let b = Array(rng.shuffle(rest).prefix(3 - a.count))
            let opts = rng.shuffle(a + b + [vi])
            return ChallengeRound(kind: "where", verseId: V[vi].id, options: opts.map { V[$0].id }, answer: V[vi].id)
        }
        func finishRound() -> ChallengeRound {
            let all = Array(0..<V.count)
            var ok = all.filter { V[$0].ok }
            if ok.isEmpty { ok = all }
            var c = ok.filter { !usedV.contains($0) }
            if c.isEmpty { c = ok }
            let vi = pick(c)
            usedV.insert(vi)
            let others = Array(rng.shuffle(ok.filter { $0 != vi }).prefix(3))
            let opts = rng.shuffle(others + [vi])
            return ChallengeRound(kind: "finish", verseId: V[vi].id, options: opts.map { V[$0].id }, answer: V[vi].id)
        }
        func quizRound() -> ChallengeRound {
            let allQ = Array(0..<Q.count)
            var c = allQ.filter { !usedQ.contains($0) }
            if c.isEmpty { c = allQ }
            let qi = pick(c)
            usedQ.insert(qi)
            let q = Q[qi]
            let opts = rng.shuffle(q.w + [q.a])
            return ChallengeRound(kind: "quiz", quizIndex: qi, prompt: q.q, options: opts, answer: q.a)
        }
        func booksRound() -> ChallengeRound {
            let k = rng.below(4)
            switch k {
            case 0, 1:
                let f = Array(rng.shuffle(Array(0..<66)).prefix(4))
                let first = k == 0
                return ChallengeRound(kind: "books", prompt: first ? promptFirst : promptLast, options: f.map { B[$0] },
                                      answer: B[first ? f.min()! : f.max()!])
            case 2:
                let nt = 39 + rng.below(27)
                let ot = Array(rng.shuffle(Array(0..<39)).prefix(3))
                let o = rng.shuffle(ot + [nt])
                return ChallengeRound(kind: "books", prompt: promptNT, options: o.map { B[$0] }, answer: B[nt])
            default:
                let ot = rng.below(39)
                let nt = Array(rng.shuffle(Array(39..<66)).prefix(3))
                let o = rng.shuffle(nt + [ot])
                return ChallengeRound(kind: "books", prompt: promptOT, options: o.map { B[$0] }, answer: B[ot])
            }
        }

        if mode == "blanks" {
            let order = Array(rng.shuffle(Array(0..<V.count)).prefix(3))
            for vi in order {
                let e = Array(rng.shuffle(V[vi].elig).prefix(3))
                out.append(ChallengeRound(kind: "blanks", verseId: V[vi].id, blank: e.sorted(), options: [], answer: ""))
            }
        } else {
            var kinds: [String]
            if mode == "mix" {
                let first = rng.shuffle(kinds4)
                let extra = kinds4[rng.below(4)]
                kinds = first + [extra]
            } else {
                kinds = Array(repeating: mode, count: 5)
            }
            for k in kinds {
                switch k {
                case "where": out.append(whereRound())
                case "finish": out.append(finishRound())
                case "quiz": out.append(quizRound())
                default: out.append(booksRound())
                }
            }
        }
        for n in out.indices { out[n].i = n }
        return out
    }

    // MARK: Scoring (on the phone)

    /// Choice round: 0 when wrong, else (5 + clamp(5 - floor(ms/3000), 0, 5)) x (2 on the last round). Same as DuelContent.points.
    static func choicePoints(correct: Bool, ms: Int, last: Bool) -> Int {
        guard correct else { return 0 }
        let bonus = min(5, max(0, 5 - max(0, ms) / 3000))
        return (5 + bonus) * (last ? 2 : 1)
    }
    /// Blanks round: 3 per word right, plus up to 3 for speed when all three are right (3 - floor(ms/10000)).
    static func blanksPoints(wordsRight: Int, ms: Int) -> Int {
        let w = min(3, max(0, wordsRight))
        return 3 * w + (w == 3 ? min(3, max(0, 3 - max(0, ms) / 10_000)) : 0)
    }
    static func limitMs(_ mode: String) -> Int { (isBlanks(mode) ? blanksSeconds : choiceSeconds) * 1000 }
    static func maxScore(_ mode: String) -> Int { isBlanks(mode) ? 36 : 60 }
    static func maxRight(_ mode: String) -> Int { isBlanks(mode) ? 9 : 5 }

    /// The same bounds the Firestore rules enforce (section 9.2): stops absurd values, not a determined reader of the app.
    static func plausible(mode: String, s: Int, c: Int, ms: Int) -> Bool {
        guard c >= 0, c <= maxRight(mode), s >= 0, s <= maxScore(mode) else { return false }
        if isBlanks(mode) { return s >= 3 * c && s <= 4 * c && ms >= 8_000 && ms <= 180_000 }
        return s >= 5 * c && s <= 10 * c + 10 && ms >= 5_000 && ms <= 75_000
    }

    /// The totals of a finished challenge: score, right answers, time (each round's time clamped to its limit).
    static func totals(mode: String, answers: [ChallengeAnswer]) -> (s: Int, c: Int, ms: Int) {
        let lim = limitMs(mode)
        return (answers.reduce(0) { $0 + $1.points }, answers.reduce(0) { $0 + $1.right }, answers.reduce(0) { $0 + min(max($1.ms, 0), lim) })
    }

    /// Bounds a result so the rules accept it (a very fast total is raised to the floor the rules enforce).
    static func clampedMs(mode: String, ms: Int) -> Int {
        isBlanks(mode) ? min(180_000, max(8_000, ms)) : min(75_000, max(5_000, ms))
    }

    /// A word of a blanks round is right when, lowercased and trimmed of ",.;:'\"?!’‘", it equals the original.
    static let strip = CharacterSet(charactersIn: ",.;:'\"?!’‘")
    static func sameWord(_ typed: String, _ original: String) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: strip).lowercased()
            == original.trimmingCharacters(in: strip).lowercased()
    }
    /// A verse's English words, split like the pool's `elig` indexes (a single space, empties kept).
    static func words(_ en: String) -> [String] { en.components(separatedBy: " ") }

    // MARK: Leaderboard order

    /// s descending, then ms ascending, then at ascending.
    static func ranked<T>(_ rows: [T], s: (T) -> Int, ms: (T) -> Int, at: (T) -> Int64) -> [T] {
        rows.sorted { a, b in
            if s(a) != s(b) { return s(a) > s(b) }
            if ms(a) != ms(b) { return ms(a) < ms(b) }
            return at(a) < at(b)
        }
    }

    // MARK: Links

    static let host = "holysteps.org"

    /// https://holysteps.org/duel#d=CODE[&r=REF][&ft=TOKEN]: the code only ever sits after "#", which no server sees.
    /// `ft` is My Faith Family's token (TREE-CONTRACT 3.1), added for adults only.
    static func shareURL(code: String, ref: String?, ft: String? = nil) -> URL {
        var s = "https://\(host)/duel#d=\(code)"
        if let r = ref, cleanRef(r) != nil { s += "&r=" + r.uppercased() }
        return FaithFamily.appending(ft: ft, to: URL(string: s)!)
    }
    static func shareText(code: String, ref: String?, spanish: Bool, ft: String? = nil) -> String {
        let link = shareURL(code: code, ref: ref, ft: ft).absoluteString
        return spanish
            ? "Te reto a un Duelo de las Escrituras en HolySteps. Las mismas preguntas para todos, juega cuando quieras (abierto 7 días): \(link)"
            : "I challenge you to a Scripture Duel on HolySteps. Same questions for everyone, play whenever you like (open for 7 days): \(link)"
    }

    /// What a pasted or typed text names: the full link, holysteps://duel#d=..., or the bare code (with or without dashes).
    /// Only the fragment counts: a "?d=" in the query is not accepted. nil for anything else.
    static func parseLink(_ text: String) -> (code: String, ref: String?)? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t.count <= 600 else { return nil }
        if let hash = t.range(of: "#") {
            // The fragment runs to the first whitespace.
            let frag = t[hash.upperBound...].prefix { !$0.isWhitespace }
            var code: String?, ref: String?
            for part in frag.split(separator: "&") {
                let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
                guard kv.count == 2 else { continue }
                if kv[0].lowercased() == "d" { code = valid(kv[1].removingPercentEncoding ?? kv[1]) }
                if kv[0].lowercased() == "r" { ref = cleanRef(kv[1]) }
            }
            if let code { return (code, ref) }
            return nil
        }
        if let code = valid(t) { return (code, nil) }
        return nil
    }
    private static func cleanRef(_ s: String) -> String? {
        let r = s.uppercased()
        return r.count >= 4 && r.count <= 12 && r.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? r : nil
    }
    /// The code in a link the system opened (a Universal Link or holysteps://duel#d=...): the fragment only.
    static func code(inLink url: URL) -> String? {
        guard let f = url.fragment else { return nil }
        return parseLink("#" + f)?.code
    }

    // MARK: Teens (this version: no challenges for 13-17)

    /// Owner decision (Dec 9 2026): teens do not create, play, see or share challenges in this version; a challenge link
    /// shows the existing Teen Mode message. These are the single place the rule is written.
    static func canCreate(teen: Bool) -> Bool { !teen }
    static func canPlay(teen: Bool) -> Bool { !teen }
    static func canShare(teen: Bool) -> Bool { !teen }

    /// The fixed Bible nicknames of the contract (section 10.2), the same on both phones. Held for a later version that
    /// lets teens play; nothing in this version offers them.
    static let teenNicknames = ["Abigail", "Barnabas", "Caleb", "Deborah", "Elijah", "Esther", "Gideon", "Hannah", "Isaiah", "Jonah",
                                "Lydia", "Miriam", "Naomi", "Noah", "Phoebe", "Ruth", "Samuel", "Silas", "Timothy", "Tabitha"]

    // MARK: Names

    /// The rules' own impersonates() list (firestore.rules): "HolySteps" with look-alike letters, and the whole words admin,
    /// administrator, moderator, mods, staff, official, support, helpdesk, verified. Such a name is refused on the phone.
    private static let impersonation = try! NSRegularExpression(
        pattern: #"h[o0оοө][l1|iІ][yуү][\s._*-]*[sѕ$5][tт][eе3][pр][sѕ$5]|\b(?:admin|administrator|moderator|mods|staff|official|support|helpdesk|verified)\b"#,
        options: [.caseInsensitive])
    static func impersonates(_ name: String) -> Bool {
        impersonation.firstMatch(in: name, range: NSRange(location: 0, length: (name as NSString).length)) != nil
    }

    // MARK: Limits on this phone

    static let maxCreatedPer24h = 5
    static let maxOpenHosted = 10
    static let maxName = 20

    /// A name for the challenge or a result: trimmed, at most 20 Unicode scalars.
    static func cleanName(_ typed: String) -> String {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        var v = String.UnicodeScalarView()
        v.append(contentsOf: t.unicodeScalars.prefix(maxName))
        return String(v)
    }
}

// MARK: - Local store (the phone's copy; in the encrypted backup because it lives in UserDefaults)

struct DuelChallengeEntry: Codable, Identifiable, Equatable {
    var cid: String
    var code: String
    var mode: String
    var pv: Int
    var max: Int
    var exp: Int64              // ms; 0 while the challenge hasn't been read yet (status "pending")
    var host: Bool
    var creatorToken: String?
    var playerToken: String
    var myPid: String
    var name: String
    /// pending (code saved, challenge not read yet), open, playing, finished (played, result not posted yet), posted, notPosted
    var status: String
    var myS: Int?
    var myMs: Int?
    var myC: Int?
    var roundsDone: Int
    var answers: [ChallengeAnswer]
    var added: Int64
    var id: String { cid }

    static func make(code: String, mode: String = "blanks", max: Int = 0, exp: Int64 = 0, host: Bool = false, name: String = "",
                     status: String = "pending", now: Int64 = DuelChallenge.nowMs) -> DuelChallengeEntry {
        let cid = DuelChallenge.cid(code)
        let token = DuelChallenge.newToken()
        return DuelChallengeEntry(cid: cid, code: code, mode: mode, pv: DuelChallenge.poolVersion, max: max, exp: exp, host: host,
                                  creatorToken: host ? DuelChallenge.newToken() : nil, playerToken: token,
                                  myPid: DuelChallenge.pid(cid: cid, playerToken: token), name: name, status: status, myS: nil, myMs: nil,
                                  myC: nil, roundsDone: 0, answers: [], added: now)
    }
    var played: Bool { status == "finished" || status == "posted" || status == "notPosted" }
}

enum DuelChallengeStore {
    static let key = "duelChallenges.v1"
    static let createdKey = "duelChallenges.created"
    static let nameKey = "duelChallenges.lastName"
    static let limit = 30
    static let keepAfterExp: Int64 = 3 * 86_400_000

    enum Limit: Equatable { case open(Int), daily }

    static func load(_ d: UserDefaults = .standard) -> [DuelChallengeEntry] {
        guard let s = d.string(forKey: key), let data = s.data(using: .utf8),
              let list = try? JSONDecoder().decode([DuelChallengeEntry].self, from: data) else { return [] }
        return list
    }
    static func save(_ list: [DuelChallengeEntry], _ d: UserDefaults = .standard) {
        let kept = Array(list.prefix(limit))
        guard let data = try? JSONEncoder().encode(kept), let s = String(data: data, encoding: .utf8) else { return }
        d.set(s, forKey: key)
    }
    /// Entries are dropped 3 days after they closed (a pending one, 7 + 3 days after it was added).
    static func pruned(_ list: [DuelChallengeEntry], now: Int64 = DuelChallenge.nowMs) -> [DuelChallengeEntry] {
        list.filter { e in
            let end = e.exp > 0 ? e.exp : e.added + Int64(DuelChallenge.days * 1000)
            return end + keepAfterExp > now
        }
    }
    /// Newest first, at most 30, expired ones dropped.
    static func entries(_ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) -> [DuelChallengeEntry] {
        Array(pruned(load(d), now: now).sorted { $0.added > $1.added }.prefix(limit))
    }
    static func entry(_ cid: String, _ d: UserDefaults = .standard) -> DuelChallengeEntry? { load(d).first { $0.cid == cid } }
    static func upsert(_ e: DuelChallengeEntry, _ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) {
        var list = pruned(load(d), now: now).filter { $0.cid != e.cid }
        list.append(e)
        save(list.sorted { $0.added > $1.added }, d)
    }
    static func forget(_ cid: String, _ d: UserDefaults = .standard) { save(load(d).filter { $0.cid != cid }, d) }

    /// Hosted challenges still open (not past `exp`).
    static func openHosted(_ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) -> Int {
        load(d).filter { $0.host && $0.exp > now }.count
    }
    private static func recent(_ d: UserDefaults, _ now: Int64) -> [Int64] {
        ((d.array(forKey: createdKey) as? [NSNumber]) ?? []).map(\.int64Value).filter { now - $0 < 86_400_000 }
    }
    /// Creation times in the last 24 hours (kept apart so "Forget" can't be used to dodge the limit).
    static func createdLast24h(_ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) -> Int { recent(d, now).count }
    static func noteCreated(_ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) {
        d.set((recent(d, now) + [now]).map { NSNumber(value: $0) }, forKey: createdKey)
    }
    /// nil when another challenge may be made.
    static func limitReached(_ d: UserDefaults = .standard, now: Int64 = DuelChallenge.nowMs) -> Limit? {
        let open = openHosted(d, now: now)
        if open >= DuelChallenge.maxOpenHosted { return .open(open) }
        if createdLast24h(d, now: now) >= DuelChallenge.maxCreatedPer24h { return .daily }
        return nil
    }
}

// MARK: - The owner's switch and the first-launch sheet

enum DuelChallengeFlag {
    static let flag = "duel_challenges"
    static let key = "duelChallenges.flagOn"
    /// On until the app-config says otherwise (the server's default is on); off hides the buttons and shows "paused".
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static func set(fromFlags flags: [String], _ d: UserDefaults = .standard) { d.set(flags.contains(flag), forKey: key) }
}

enum DuelChallengeFirstLaunch {
    static let shownKey = "duelChallenges.firstSheetShown"
    /// Once, on a recent install only (so nobody who has used the app for a while gets a new sheet), for adults, with the
    /// switch on. Calling it records that it was shown.
    static func shouldShow(teen: Bool, flagOn: Bool, installAgeDays: Double, _ d: UserDefaults = .standard) -> Bool {
        guard !teen, flagOn, installAgeDays <= 3, !d.bool(forKey: shownKey) else { return false }
        d.set(true, forKey: shownKey)
        return true
    }
    static func dismissForever(_ d: UserDefaults = .standard) { d.set(true, forKey: shownKey) }
}
