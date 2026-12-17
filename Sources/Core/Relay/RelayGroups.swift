import Foundation
import CryptoKit
import Security

/// Groups on the end-to-end encrypted relay, in the one message format iPhone and Android share (RELAY-API.md "Message
/// types v1"; Android `data/relay/RelayGroups.kt`, field for field). Each phone keeps its own copy of every group it is
/// in ([LocalGroup]) and changes it only by applying sealed messages in mailbox order ([RelayGroupModel], pure and tested), so
/// every phone, on either platform, ends with the same group. The server holds ciphertext until every member has it.
typealias RelayJSON = [String: Any]

/// org.json-like readers, so the Swift port reads values exactly as Android's optString/optLong/optInt do.
enum RJ {
    static func str(_ v: Any?) -> String {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return ""
        }
    }
    static func long(_ v: Any?, _ def: Int64 = 0) -> Int64 {
        switch v {
        case let n as NSNumber: return n.int64Value
        case let s as String: return Int64(s) ?? Int64(Double(s) ?? Double(def))
        default: return def
        }
    }
    static func int(_ v: Any?, _ def: Int = 0) -> Int { Int(long(v, Int64(def))) }
    static func bool(_ v: Any?) -> Bool {
        if let n = v as? NSNumber { return n.boolValue }
        if let s = v as? String { return s.lowercased() == "true" }
        return false
    }
    static func obj(_ v: Any?) -> RelayJSON? { v as? RelayJSON }
    static func objs(_ v: Any?) -> [String: RelayJSON] { (v as? RelayJSON)?.compactMapValues { $0 as? RelayJSON } ?? [:] }
    static func strs(_ v: Any?) -> [String] { ((v as? [Any]) ?? []).map { str($0) }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    /// Distinct, first occurrence kept (Kotlin's distinct()).
    static func distinct(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { seen.insert($0).inserted } }
    static func data(_ j: RelayJSON) -> Data? { try? JSONSerialization.data(withJSONObject: j, options: [.sortedKeys]) }
    static func parse(_ d: Data) -> RelayJSON? { (try? JSONSerialization.jsonObject(with: d)) as? RelayJSON }
    /// A deep copy (JSON values are value types in Swift already; kept for symmetry with Android's JSONObject(toString())).
    static func copy(_ j: RelayJSON) -> RelayJSON { data(j).flatMap(parse) ?? j }
}

/// This phone's copy of one group (Android `LocalGroup`, same JSON field names in its sealed file).
struct LocalGroup {
    var gid: String
    var kind: String
    var epoch: Int
    var owner: String
    var admins: [String]
    var members: [String]
    var inviteCode: String
    var gate: Int
    var meta: RelayJSON?
    var at: Int64
    var cap: Int
    var cards: [String: RelayJSON]      // uid → {data, pub, kid}
    var items: [String: RelayJSON]      // id → {ch, data, at, from, exp, mine}
    var state: [String: RelayJSON]      // sid → {data, at, from, exp}
    var tombs: Set<String> = []
    var lastSeq: Int64 = 0
    var closed = false
    var removed = false
    var snapFor: Set<String> = []
    /// The `at` of the last meta this phone accepted (SECURITY-REVIEW: a meta that isn't newer is a replay).
    var metaAt: Int64 = 0

    func toJSON() -> RelayJSON {
        ["gid": gid, "kind": kind, "epoch": epoch, "owner": owner, "admins": admins, "members": members, "code": inviteCode,
         "gate": gate, "meta": meta ?? NSNull(), "at": at, "cap": cap, "cards": cards, "items": items, "state": state,
         "tombs": Array(tombs).sorted(), "seq": lastSeq, "closed": closed, "removed": removed, "snapFor": Array(snapFor).sorted(),
         "metaAt": metaAt]
    }

    static func from(_ j: RelayJSON) -> LocalGroup {
        LocalGroup(gid: RJ.str(j["gid"]), kind: RJ.str(j["kind"]), epoch: RJ.int(j["epoch"]), owner: RJ.str(j["owner"]),
                   admins: RJ.strs(j["admins"]), members: RJ.strs(j["members"]), inviteCode: RJ.str(j["code"]), gate: RJ.int(j["gate"]),
                   meta: RJ.obj(j["meta"]), at: RJ.long(j["at"]), cap: RJ.int(j["cap"], 50), cards: RJ.objs(j["cards"]),
                   items: RJ.objs(j["items"]), state: RJ.objs(j["state"]), tombs: Set(RJ.strs(j["tombs"])), lastSeq: RJ.long(j["seq"]),
                   closed: RJ.bool(j["closed"]), removed: RJ.bool(j["removed"]), snapFor: Set(RJ.strs(j["snapFor"])),
                   metaAt: RJ.long(j["metaAt"]))
    }

    func isSteward(_ uid: String) -> Bool { members.contains(uid) && (uid == owner || admins.contains(uid) || !members.contains(owner)) }

    func live(_ now: Int64) -> LocalGroup {
        var g = self
        g.items = items.filter { RJ.long($0.value["exp"], Int64.max) > now }
        g.state = state.filter { RJ.long($0.value["exp"], Int64.max) > now }
        return g
    }
}

/// How a group changes when a message arrives (Android `RelayModel`; renamed here because FamilyRelay.swift has its own RelayModel). Pure and deterministic.
/// Message types: card, meta, post, tomb, state, unstate, leave, remove, rekey, snap. "from" is the sender's member id.
enum RelayGroupModel {
    static let maxSnapshotItems = 40
    static let defaultKeepMs: Int64 = 400 * 86_400_000

    struct Effect { var group: LocalGroup?; var rekey: RelayJSON? = nil; var sendSnapshotFor: String? = nil }

    /// post/state: the item's author is the proven sender, not whatever the payload claims. Overwrites `from` (always)
    /// and `uid`/`authorUid`/`fromUid` (only when present) with it, so a forged author field never sticks.
    private static func withProvenAuthor(_ data: RelayJSON, _ from: String) -> RelayJSON {
        var d = data
        d["from"] = from
        for f in ["uid", "authorUid", "fromUid"] where d[f] != nil { d[f] = from }
        return d
    }

    static func apply(_ g: LocalGroup, _ m: RelayJSON, me: String, now: Int64) -> Effect {
        let from = RJ.str(m["from"])
        let at = RJ.long(m["at"], now)
        switch RJ.str(m["t"]) {
        case "card":
            let pub = RJ.str(m["pub"])
            // A member's key never changes: the id is the key's hash (checked here too, not only at the signing
            // layer, since this is the pure model Android and the tests call directly).
            guard RelaySign.verifiedCard(from, pub) else { return Effect(group: g) }
            let existingPub = RJ.str(g.cards[from]?["pub"])
            if !existingPub.isEmpty && existingPub != pub { return Effect(group: g) }
            let card: RelayJSON = ["data": RJ.obj(m["data"]) ?? [:], "pub": pub, "kid": g.epoch]
            // A member who moved from an old account names their old id once ("was"): honoured only when the old
            // id's stored card holds the very same key (otherwise it's a takeover attempt, ignored).
            let was = RJ.str(m["was"])
            if !was.isEmpty, was != from, g.members.contains(was), RJ.str(g.cards[was]?["pub"]) == pub {
                let swap = { (u: String) in u == was ? from : u }
                var ng = g
                ng.members = RJ.distinct(g.members.map(swap)); ng.owner = swap(g.owner); ng.admins = g.admins.map(swap)
                ng.cards.removeValue(forKey: was); ng.cards[from] = card
                return Effect(group: ng)
            }
            let isNew = !g.members.contains(from)
            if isNew && g.members.count >= g.cap { return Effect(group: g) }
            var ng = g
            ng.cards[from] = card
            if isNew { ng.members.append(from) }
            if ng.owner.isEmpty { ng.owner = from }
            ng.at = max(g.at, at)
            // Someone new: a member who holds the group's state sends a snapshot (once per newcomer per phone).
            let snap = (from != me && !g.snapFor.contains(from) && g.meta != nil && g.members.contains(me)) ? from : nil
            return Effect(group: ng, sendSnapshotFor: snap)
        case "meta":
            // Only a steward (or the very first meta, from the creator) may change the name, owner and leaders.
            if g.meta != nil && !g.isSteward(from) { return Effect(group: g) }
            // A meta that isn't newer than the last one this phone applied is a replay; dropped.
            if g.meta != nil && at <= g.metaAt { return Effect(group: g) }
            guard let meta = RJ.obj(m["meta"]) else { return Effect(group: g) }
            var ng = g
            ng.meta = meta
            // Changing the owner or the admin list needs from == the current owner (or no owner yet): an admin
            // may rename the group but can't hand it to themselves or anyone else.
            if g.owner.isEmpty || from == g.owner {
                let owner = RJ.str(m["owner"])
                ng.owner = owner.isEmpty ? g.owner : owner
                if let a = m["admins"] as? [Any] { ng.admins = a.map { RJ.str($0) } }
            }
            let kind = RJ.str(meta["kind"])
            ng.kind = kind.isEmpty ? g.kind : kind
            ng.at = max(g.at, at)
            ng.metaAt = at
            return Effect(group: ng)
        case "post":
            let id = RJ.str(m["id"])
            if id.isEmpty || g.tombs.contains(id) { return Effect(group: g) }
            let item: RelayJSON = ["ch": RJ.str(m["ch"]), "data": Self.withProvenAuthor(RJ.obj(m["data"]) ?? [:], from), "at": at, "from": from,
                                   "exp": RJ.long(m["exp"], at + defaultKeepMs), "mine": from == me]
            var ng = g
            ng.items[id] = item
            ng.at = max(g.at, at)
            return Effect(group: ng)
        case "tomb":
            let id = RJ.str(m["id"])
            let item = g.items[id]
            let allowed = item == nil || RJ.str(item?["from"]) == from || g.isSteward(from)
            if !allowed { return Effect(group: g) }
            var ng = g
            ng.items.removeValue(forKey: id); ng.tombs.insert(id)
            return Effect(group: ng)
        case "state":
            let sid = RJ.str(m["sid"])
            if sid.isEmpty { return Effect(group: g) }
            if let prev = g.state[sid], RJ.long(prev["at"]) > at { return Effect(group: g) }   // last writer wins
            var ng = g
            ng.state[sid] = ["data": Self.withProvenAuthor(RJ.obj(m["data"]) ?? [:], from), "at": at, "from": from, "exp": RJ.long(m["exp"], at + defaultKeepMs)]
            return Effect(group: ng)
        case "unstate":
            let sid = RJ.str(m["sid"])
            guard let cur = g.state[sid] else { return Effect(group: g) }
            guard RJ.str(cur["from"]) == from || g.isSteward(from) else { return Effect(group: g) }
            var ng = g
            ng.state.removeValue(forKey: sid)
            return Effect(group: ng)
        case "leave":
            var ng = g
            let rest = g.members.filter { $0 != from }
            ng.members = rest
            if rest.isEmpty { return Effect(group: ng) }
            ng.cards.removeValue(forKey: from)
            if g.owner == from { ng.owner = rest[0] }
            ng.admins = g.admins.filter { $0 != from }
            return Effect(group: ng)
        case "remove":
            let who = RJ.str(m["member"])
            if !g.isSteward(from) || who.isEmpty { return Effect(group: g) }
            // Removing the owner or an admin needs from == the owner; another admin can't do it.
            if (who == g.owner || g.admins.contains(who)) && from != g.owner { return Effect(group: g) }
            var ng = g
            ng.members = g.members.filter { $0 != who }
            if who == me { ng.removed = true; return Effect(group: ng) }
            ng.cards.removeValue(forKey: who); ng.admins = g.admins.filter { $0 != who }
            return Effect(group: ng)
        case "rekey":
            return RJ.str(m["to"]) == me && g.isSteward(from) ? Effect(group: g, rekey: m) : Effect(group: g)
        case "snap":
            return Effect(group: mergeSnapshot(g, m, me: me))
        default:
            return Effect(group: g)
        }
    }

    /// A snapshot fills in what this phone is missing; what it already holds wins unless the snapshot is newer.
    static func mergeSnapshot(_ g: LocalGroup, _ s: RelayJSON, me: String) -> LocalGroup {
        let meta = RJ.obj(s["meta"])
        let roster = RJ.obj(s["roster"])
        let members = (roster?["members"] as? [Any])?.map { RJ.str($0) }
        let cards = RJ.objs(s["cards"])
        let state = RJ.objs(s["state"])
        var items = RJ.objs(s["items"])
        for (k, v) in items { var x = v; x["mine"] = RJ.str(v["from"]) == me; items[k] = x }
        let takeMeta = g.meta == nil && meta != nil
        let newMembers = RJ.distinct((members ?? []) + g.members).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var ng = g
        ng.meta = takeMeta ? meta : g.meta
        if takeMeta, let k = meta.map({ RJ.str($0["kind"]) }), !k.isEmpty { ng.kind = k }
        if takeMeta || g.owner.isEmpty {
            let o = RJ.str(roster?["owner"])
            ng.owner = o.isEmpty ? g.owner : o
        }
        if takeMeta, let a = roster?["admins"] as? [Any] { ng.admins = a.map { RJ.str($0) } }
        ng.members = Array(newMembers.prefix(g.cap))
        // A 20-character id's card is taken only when it verifies (its id is the key's hash); an older, longer
        // (migrated) id's card is kept as-is, only so a later signed `was` can match it. What this phone already
        // holds is never replaced.
        let verifiedCards = cards.filter { k, v in k.count != 20 || RelaySign.verifiedCard(k, RJ.str(v["pub"])) }
        ng.cards = verifiedCards.merging(g.cards) { _, mine in mine }
        for (k, v) in state where g.state[k] == nil || RJ.long(v["at"]) > RJ.long(g.state[k]?["at"]) { ng.state[k] = v }
        ng.items = items.filter { !g.tombs.contains($0.key) }.merging(g.items) { _, mine in mine }
        return ng
    }

    /// The snapshot this phone sends for a newcomer: roster, meta, cards, state and the latest items, under 64 KB.
    static func snapshot(_ g: LocalGroup, from: String, now: Int64) -> RelayJSON {
        var n = maxSnapshotItems
        while true {
            let recent = g.items.sorted { RJ.long($0.value["at"]) > RJ.long($1.value["at"]) }.prefix(n)
            var items: RelayJSON = [:]
            for (k, v) in recent { var x = v; x.removeValue(forKey: "mine"); items[k] = x }
            let o: RelayJSON = ["t": "snap", "from": from, "at": now, "gid": g.gid, "meta": g.meta ?? NSNull(),
                                "roster": ["owner": g.owner, "admins": g.admins, "members": g.members] as RelayJSON,
                                "cards": g.cards, "state": g.state, "items": items]
            if (RJ.data(o)?.count ?? 0) < RelayGroups.maxSnapshot - 1024 || n == 0 { return o }
            n /= 2
        }
    }
}

/// The relay's HTTP calls for groups and boards (server relay.ts). No account, no cookie; caps only in the body.
enum RelayAPI {
    struct Failure: Error { let code: Int; let message: String }
    struct Got { let seq: Int64; let box: String }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil; c.httpCookieStorage = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()
    private static var powNeed = 20

    @discardableResult
    static func call(_ route: String, _ body: RelayJSON) async throws -> RelayJSON {
        guard let url = URL(string: AppLinks.site + "/holysteps/api/v2/relay/" + route) else { throw Failure(code: 0, message: "url") }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let ip = await Integrity.shared.current() { r.setValue(ip, forHTTPHeaderField: Integrity.header) }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let data: Data, resp: URLResponse
        do { (data, resp) = try await UsageEvents.watch(r, { try await session.data(for: r) }) } catch { ErrorCodes.record("relay_offline"); throw Failure(code: 0, message: "offline") }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let j = RJ.parse(data) ?? [:]
        guard (200..<300).contains(code) else {
            ErrorCodes.record("relay_\(route)_\(code)")
            throw Failure(code: code, message: RJ.str(j["code"]).isEmpty ? "http \(code)" : RJ.str(j["code"]))
        }
        return j
    }

    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// Opens a mailbox (cap 2-200 readers; 0 = a public board). Already open is fine.
    /// [oc]: the owner's close cap (groups only): the server keeps its hash, and `close {mb, c: oc}` then works.
    static func open(_ c: RelayCrypto.Caps, cap: Int, live: Bool = false, oc: String? = nil) async throws {
        let day = today(), need = powNeed
        let pow = await Task.detached(priority: .utility) { RelayCrypto.solvePow(mb: c.mb, day: day, bits: need) }.value
        var body: RelayJSON = ["mb": c.mb, "w": c.w, "r": c.r, "cap": cap, "day": day, "pow": pow]
        if live { body["l"] = c.live }
        if let oc { body["oc"] = oc }
        do { try await call("open", body) } catch let e as Failure {
            if e.code == 409 { return }
            if e.code == 403 && e.message == "pow_required" && powNeed < 28 { powNeed += 2; try await open(c, cap: cap, live: live, oc: oc); return }
            throw e
        }
    }

    @discardableResult
    static func join(_ c: RelayCrypto.Caps, rt: String) async throws -> Int64 {
        RJ.long(try await call("join", ["mb": c.mb, "r": c.r, "rt": rt])["since"])
    }

    /// Puts sealed boxes (16 per call). [ah]: a board item's author-cap hash, kept by the server so only its author can
    /// delete it early (`unput`); a server that doesn't know the field ignores it.
    @discardableResult
    static func put(_ c: RelayCrypto.Caps, _ boxes: [(box: String, ttl: Int)], ah: [String?]? = nil) async throws -> [Int64] {
        var out: [Int64] = []
        for start in stride(from: 0, to: boxes.count, by: 16) {
            let chunk = boxes[start..<min(start + 16, boxes.count)]
            let items: [RelayJSON] = chunk.enumerated().map { i, b in
                var o: RelayJSON = ["box": b.box, "ttl": b.ttl]
                if let a = ah, start + i < a.count, let h = a[start + i] { o["ah"] = h }
                return o
            }
            let j = try await call("put", ["mb": c.mb, "w": c.w, "items": items])
            out += ((j["seqs"] as? [Any]) ?? []).map { RJ.long($0) }
        }
        return out
    }

    static func get(_ c: RelayCrypto.Caps, rt: String, since: Int64) async throws -> (items: [Got], closed: Bool) {
        var out: [Got] = [], from = since, closed = false
        for _ in 0..<20 {
            let j = try await call("get", ["mb": c.mb, "r": c.r, "rt": rt, "since": from])
            let arr = (j["items"] as? [RelayJSON]) ?? []
            for o in arr { let s = RJ.long(o["seq"]); out.append(Got(seq: s, box: RJ.str(o["box"]))); from = max(from, s) }
            closed = RJ.bool(j["closed"])
            if !RJ.bool(j["more"]) || arr.isEmpty { break }
        }
        return (out, closed)
    }

    /// Deletes one board item early with its author cap ([ac] hashes to the `ah` it was put with).
    static func unput(_ c: RelayCrypto.Caps, seq: Int64, ac: String) async throws { try await call("unput", ["mb": c.mb, "seq": seq, "ac": ac]) }
    static func ack(_ c: RelayCrypto.Caps, rt: String, seq: Int64) async throws { try await call("ack", ["mb": c.mb, "r": c.r, "rt": rt, "seq": seq]) }
    static func leave(_ c: RelayCrypto.Caps, rt: String) async throws { try await call("leave", ["mb": c.mb, "r": c.r, "rt": rt]) }
    /// Closes a mailbox with its owner close cap (the relay answers 404 to anything else).
    static func close(_ c: RelayCrypto.Caps, oc: String) async throws { try await call("close", ["mb": c.mb, "c": oc]) }
}

extension RelayCrypto.Caps {
    /// The live capability (`l` on open), as Android's Box.live.
    var live: String { RelayCrypto.b64url(RelayCrypto.mac(kg, "live")) }
    /// The group id every member uses for a group made from this secret (Android Box.groupId()).
    var groupId: String { String(RelayCrypto.hex(RelayCrypto.mac(kg, "gid")).prefix(20)) }
    /// Android's reader tag form: HMAC(Kg, "reader|" + seed string).
    func readerTag(seedString: String) -> String { RelayCrypto.b64url(RelayCrypto.mac(kg, "reader|" + seedString)) }
}

extension RelayCrypto {
    /// Seals one message JSON into the smallest bucket that fits, refusing anything above `max` (Android RelayCrypto.seal).
    static func sealMessage(_ m: RelayJSON, caps: Caps, max: Int = RelayGroups.maxItem) -> String? {
        guard let d = try? JSONSerialization.data(withJSONObject: m), let b = bucket(forJSON: d.count), b <= max else { return nil }
        return seal(d, caps: caps)
    }
    static func openMessage(_ box: String, caps: Caps) -> RelayJSON? { open(box, caps: caps).flatMap(RJ.parse) }
}

/// The relay client for groups (Android `RelayGroups`): keeps [LocalGroup]s sealed on this phone and moves sealed
/// messages through the server's mailboxes.
@MainActor
final class RelayGroups: ObservableObject {
    static let shared = RelayGroups()
    nonisolated static let maxItem = 8192
    nonisolated static let maxSnapshot = 65536

    @Published private(set) var groups: [String: LocalGroup] = [:]
    private var loaded = false

    /// Teen Mode and a Kids Profile never fetch or send (decisions 8 and 9).
    static var allowed: Bool { !TeenProfile.isTeen && !KidsMode.active && !ConfigGate.locked }

    static func now() -> Int64 { PlanClock.nowMs() }
    var me: String { AccountStore.shared.uid ?? "" }

    private static let seedKey = "relayGroups.readerSeed"
    static var readerSeed: String {
        if let s = UserDefaults.hs.string(forKey: seedKey), !s.isEmpty { return s }
        var b = [UInt8](repeating: 0, count: 32); _ = SecRandomCopyBytes(kSecRandomDefault, 32, &b)
        let s = RelayCrypto.hex(Data(b)); UserDefaults.hs.set(s, forKey: seedKey); return s
    }

    // MARK: Storage (sealed files, one per group)

    private var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("relay_groups", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        DeviceBackupExclusion.exclude(d)
        return d
    }
    private func file(_ gid: String) -> URL {
        dir.appendingPathComponent(String(RelayCrypto.hex(Data(SHA256.hash(data: Data(gid.utf8)))).prefix(24)) + ".g")
    }

    func load() {
        guard !loaded else { return }
        loaded = true
        var m: [String: LocalGroup] = [:]
        for u in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where u.pathExtension == "g" {
            guard let d = SealedFile.read(u), let j = RJ.parse(d) else { continue }   // locked now: kept for later
            let g = LocalGroup.from(j)
            if !g.removed { m[g.gid] = g }
        }
        groups = m
    }

    func get(_ gid: String) -> LocalGroup? { load(); return groups[gid] }

    func save(_ g: LocalGroup) {
        load()
        if g.removed { forget(g.gid); return }
        if let d = RJ.data(g.toJSON()) { try? SealedFile.write(d, to: file(g.gid), .bg) }
        groups[g.gid] = g
    }

    func forget(_ gid: String) {
        load()
        try? FileManager.default.removeItem(at: file(gid))
        SGKeys.remove(gid)
        Outbox.clear(gid)
        PendingCloses.clear(gid)
        if let e = groups[gid]?.epoch { for i in 0...e { CloseCaps.remove(gid, i) } }
        groups.removeValue(forKey: gid)
    }

    func caps(_ g: LocalGroup) -> RelayCrypto.Caps? {
        SGKeys.get(g.gid)?.secret(g.epoch).map { RelayCrypto.caps(secret: $0, epoch: g.epoch, cap: g.cap) }
    }
    private func rt(_ c: RelayCrypto.Caps) -> String { c.readerTag(seedString: Self.readerSeed) }

    // MARK: Sending

    /// Applies one message here first (the person sees it at once), queues it sealed, and sends what's waiting.
    @discardableResult
    func send(_ gid: String, _ msg: RelayJSON, max: Int = RelayGroups.maxItem) async -> Bool {
        var m = msg
        m["from"] = me
        if m["at"] == nil { m["at"] = Self.now() }
        guard let g = get(gid) else { return false }
        if let ng = RelayGroupModel.apply(g, m, me: me, now: Self.now()).group { save(ng) }
        Outbox.add(gid, m)
        guard Self.allowed else { return true }
        return await flush(gid, max: max)
    }

    @discardableResult
    func flush(_ gid: String, max: Int = RelayGroups.maxSnapshot) async -> Bool {
        // Every outgoing item is signed with this phone's identity key first (RELAY-API "Message types v1 /
        // signing"); with no readable key, nothing goes out (the Outbox keeps it for later, never sent in the clear).
        guard Self.allowed, let g = get(gid), let c = caps(g), let key = RelaySign.signingKey else { return false }
        let pending = Outbox.list(gid)
        if pending.isEmpty { return true }
        let sealed: [(box: String, ttl: Int)] = pending.compactMap { id, m in
            var x = m; x["_id"] = id
            let limit = RJ.str(m["t"]) == "snap" ? RelayGroups.maxSnapshot : max
            guard let env = RelaySign.sign(key, mb: c.mb, msg: x) else { return nil }
            return RelayCrypto.sealMessage(env, caps: c, max: limit).map { ($0, 7 * 86_400) }
        }
        do {
            try await RelayAPI.put(c, sealed)
            Outbox.remove(gid, Set(pending.map(\.id)))
            return true
        } catch let e as RelayAPI.Failure {
            if e.code == 404 { try? await RelayAPI.open(c, cap: g.cap) }
            else if e.code == 410 { markClosed(gid) }
            return false
        } catch { return false }
    }

    private func markClosed(_ gid: String) { if var g = get(gid) { g.closed = true; save(g) } }

    // MARK: Creating and joining

    /// Makes a group: its mailbox, this phone's card and the first meta.
    func create(kind: String, code: String, meta: RelayJSON, card: RelayJSON, gate: Int, cap: Int,
                secret secretIn: String? = nil, gid gidIn: String? = nil, epoch: Int = 0) async throws -> (group: LocalGroup, secret: String) {
        let secret = secretIn ?? RelayCrypto.newSecret()
        let c = RelayCrypto.caps(secret: secret, epoch: epoch, cap: cap)
        let gid = gidIn ?? c.groupId
        if Self.allowed {
            let oc = CloseCaps.make(gid, epoch)
            try await RelayAPI.open(c, cap: cap, live: true, oc: oc)
            _ = try? await RelayAPI.join(c, rt: rt(c))
        }
        SGKeys.addEpoch(gid, kid: epoch, secret: secret)
        var m = meta; m["kind"] = kind; m["gid"] = gid
        let pub = (RelaySign.myPub ?? "")
        let g = LocalGroup(gid: gid, kind: kind, epoch: epoch, owner: me, admins: [], members: [me], inviteCode: code, gate: gate,
                           meta: m, at: Self.now(), cap: cap, cards: [me: ["data": card, "pub": pub, "kid": epoch]], items: [:], state: [:])
        save(g)
        await send(gid, ["t": "meta", "meta": m, "owner": me, "admins": [String]()])
        await send(gid, ["t": "card", "data": card, "pub": pub])
        return (g, secret)
    }

    /// Joins with an invite. A typed invite has no gid or epoch, so the epochs are tried in turn. The group's name
    /// arrives with the next snapshot a member sends.
    func join(secret: String, code: String, kind: String, card: RelayJSON, gid gidIn: String?, epoch epochIn: Int?, cap: Int) async throws -> String? {
        guard Self.allowed else { return nil }
        let epochs = epochIn.map { [$0] } ?? Array(0...12)
        for e in epochs {
            let c = RelayCrypto.caps(secret: secret, epoch: e, cap: cap)
            do { try await RelayAPI.join(c, rt: rt(c)) } catch let x as RelayAPI.Failure where x.code == 404 { continue }
            let gid = gidIn ?? c.groupId
            SGKeys.addEpoch(gid, kid: e, secret: secret)
            var g = get(gid) ?? LocalGroup(gid: gid, kind: kind, epoch: e, owner: "", admins: [], members: [], inviteCode: code, gate: 0,
                                           meta: nil, at: Self.now(), cap: cap, cards: [:], items: [:], state: [:])
            g.epoch = e; g.removed = false
            if !g.members.contains(me) { g.members.append(me) }
            save(g)
            await send(gid, ["t": "card", "data": card, "pub": (RelaySign.myPub ?? "")])
            // A member may be online: look for the snapshot a couple of times before giving the screen back.
            for _ in 0..<2 where get(gid)?.meta == nil {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                _ = await sync(gid)
            }
            return groups[gid] != nil ? gid : groups.first { $0.value.inviteCode == code }?.key ?? gid
        }
        return nil
    }

    func leave(_ gid: String) async {
        guard let g = get(gid) else { return }
        await send(gid, ["t": "leave"])
        if let c = caps(g) {
            try? await RelayAPI.leave(c, rt: rt(c))
            if g.members.count <= 1, let oc = CloseCaps.get(gid, g.epoch) { try? await RelayAPI.close(c, oc: oc); CloseCaps.remove(gid, g.epoch) }
        }
        forget(gid)
    }

    /// Rekey (contract 6.3): a new secret for the next epoch, wrapped to every remaining member's public key and put in
    /// the old mailbox; the new mailbox is opened and the meta and a snapshot go there. Returns the new secret.
    func rekey(_ gid: String, removing: String? = nil) async -> String? {
        guard let g = get(gid), g.isSteward(me) else { return nil }
        if let removing { await send(gid, ["t": "remove", "member": removing]) }
        guard let cur = get(gid) else { return nil }
        let kid = cur.epoch + 1
        let secret = RelayCrypto.newSecret()
        // Wraps only to verified cards: the member's card key hashes to their id. The removed member and anyone
        // without such a card are skipped; they need a new invite (SECURITY-REVIEW finding 1).
        var wrappedTo: [String] = []
        for m in cur.members where m != me {
            guard let pub = RJ.obj(cur.cards[m]).map({ RJ.str($0["pub"]) }), RelaySign.verifiedCard(m, pub),
                  let w = Self.wrap(secret: secret, toPub: pub, gid: gid, kid: kid, uid: m) else { continue }
            await send(gid, ["t": "rekey", "to": m, "kid": kid, "epk": w.epk, "box": w.box])
            wrappedTo.append(m)
        }
        let nc = RelayCrypto.caps(secret: secret, epoch: kid, cap: cur.cap)
        let newOC = CloseCaps.make(gid, kid)
        do { try await RelayAPI.open(nc, cap: cur.cap, live: true, oc: newOC) } catch { return nil }
        _ = try? await RelayAPI.join(nc, rt: rt(nc))
        SGKeys.addEpoch(gid, kid: kid, secret: secret)
        var ng = cur; ng.epoch = kid; ng.lastSeq = 0; ng.snapFor = []
        save(ng)
        // The old mailbox (and so the old invite) closes once everyone the new key went to has moved, or after 7 days.
        // Only the phone that opened it holds its close cap; an admin's phone leaves it to the owner's (takeRekey).
        if CloseCaps.get(gid, cur.epoch) != nil { PendingCloses.add(PendingClose(gid: gid, epoch: cur.epoch, at: Self.now(), waitingFor: Set(wrappedTo))) }
        await send(gid, ["t": "meta", "meta": cur.meta ?? [:], "owner": cur.owner, "admins": cur.admins])
        if let g2 = get(gid) { await send(gid, RelayGroupModel.snapshot(g2, from: me, now: Self.now()), max: Self.maxSnapshot) }
        return secret
    }

    /// The keyring box Android's SealedCrypto.wrap makes: an ephemeral P-256 key, wrapKey(shared, gid, kid, uid), and
    /// {"s": secret} sealed with PairCrypto under the context "relay/{gid}/rekey/{kid}".
    nonisolated static func wrap(secret: String, toPub: String, gid: String, kid: Int, uid: String) -> (epk: String, box: String)? {
        guard let theirs = SGCrypto.publicKey(toPub) else { return nil }
        let eph = P256.KeyAgreement.PrivateKey()
        guard let wk = SGCrypto.wrapKey(mine: eph, theirs: theirs, scope: gid, kid: kid, uid: uid),
              let box = PairCrypto.seal(wk, ["s": secret], context: "relay/\(gid)/rekey/\(kid)") else { return nil }
        return (SGCrypto.publicKeyB64(eph), box)
    }

    nonisolated static func unwrap(_ m: RelayJSON, gid: String, me: String) -> String? {
        let kid = RJ.int(m["kid"])
        guard let epk = SGCrypto.publicKey(RJ.str(m["epk"])),
              let wk = SGCrypto.wrapKey(mine: SGKeys.deviceKey(), theirs: epk, scope: gid, kid: kid, uid: me),
              let o = PairCrypto.open(wk, RJ.str(m["box"]), context: "relay/\(gid)/rekey/\(kid)") else { return nil }
        let s = o["s"] as? String ?? ""
        return s.isEmpty ? nil : s
    }

    // MARK: Receiving

    /// Fetches and applies new messages for one group; returns how many arrived.
    @discardableResult
    func sync(_ gid: String) async -> Int {
        guard Self.allowed else { return 0 }
        await flush(gid)
        guard let g0 = get(gid), let c = caps(g0) else { return 0 }
        let tag = rt(c)
        let got: [RelayAPI.Got], closed: Bool
        do { (got, closed) = try await RelayAPI.get(c, rt: tag, since: g0.lastSeq) } catch let e as RelayAPI.Failure {
            if e.code == 410 { markClosed(gid) }
            if e.code == 403 || e.code == 404 { _ = try? await RelayAPI.join(c, rt: tag) }
            return 0
        } catch { return 0 }
        var n = 0, maxSeq = g0.lastSeq
        var snapshotsFor: [String] = [], rekeys: [RelayJSON] = []
        var renameTo: String?
        guard var g = get(gid) else { return 0 }
        for it in got {
            maxSeq = Swift.max(maxSeq, it.seq)
            // Dropped, not applied, unless its envelope verifies for this mailbox (RELAY-API "Message types v1 /
            // signing"): an unsigned or badly signed item never reaches the group model.
            guard let env = RelayCrypto.openMessage(it.box, caps: c), let msg = RelaySign.verified(mb: c.mb, env: env) else { continue }
            let t = RJ.str(msg["t"])
            if RJ.str(msg["from"]) == me && t != "snap" { continue }   // my own, applied when sent
            if t == "snap" && g.meta == nil { let sg = RJ.str(msg["gid"]); if !sg.isEmpty && sg != gid { renameTo = sg } }
            let eff = RelayGroupModel.apply(g, msg, me: me, now: Self.now())
            g = eff.group ?? g
            if let who = eff.sendSnapshotFor { snapshotsFor.append(who); g.snapFor.insert(who) }
            if let r = eff.rekey { rekeys.append(r) }
            n += 1
        }
        g.lastSeq = maxSeq; g.closed = g.closed || closed
        save(g)
        if maxSeq > g0.lastSeq { try? await RelayAPI.ack(c, rt: tag, seq: maxSeq) }
        if let to = renameTo { rename(gid, to: to); return n }
        if !snapshotsFor.isEmpty, let g2 = get(gid) { await send(gid, RelayGroupModel.snapshot(g2, from: me, now: Self.now()), max: Self.maxSnapshot) }
        for r in rekeys { await takeRekey(gid, r) }
        if get(gid)?.removed == true { forget(gid); return n }
        await closeOldMailboxes(gid)
        return n
    }

    /// Closes this group's old mailboxes whose time has come (PendingClose), retrying on every sync when it fails.
    /// A member counts as moved once their card in the new mailbox is on the new epoch (taking the rekey sends one).
    private func closeOldMailboxes(_ gid: String) async {
        guard let g = get(gid) else { return }
        for var p in PendingCloses.list(gid) {
            for m in p.waitingFor where RJ.int(g.cards[m]?["kid"], -1) > p.epoch { p.heard(from: m) }
            guard p.due(now: Self.now(), members: g.members) else { PendingCloses.add(p); continue }
            guard let s = SGKeys.get(gid)?.secret(p.epoch), let oc = CloseCaps.get(gid, p.epoch) else { PendingCloses.remove(p); continue }
            do {
                try await RelayAPI.close(RelayCrypto.caps(secret: s, epoch: p.epoch, cap: g.cap), oc: oc)
                PendingCloses.remove(p); CloseCaps.remove(gid, p.epoch)
            } catch let e as RelayAPI.Failure where e.code == 404 || e.code == 410 {
                PendingCloses.remove(p); CloseCaps.remove(gid, p.epoch)        // already gone
            } catch {
                ErrorCodes.record("relay_close_failed")
                PendingCloses.add(p)                                           // tried again at the next sync
            }
        }
    }

    /// The owner close caps this phone made when it opened a group's mailbox, one per group and epoch (Keychain, this
    /// device only; never derived from the secret and never sent anywhere but `open` and `close`).
    enum CloseCaps {
        private static func key(_ gid: String, _ epoch: Int) -> String { "relayOC.\(gid).\(epoch)" }
        static func make(_ gid: String, _ epoch: Int) -> String {
            let oc = RelayCrypto.newCloseCap(); Keychain.set(oc, for: key(gid, epoch)); return oc
        }
        static func get(_ gid: String, _ epoch: Int) -> String? { Keychain.get(key(gid, epoch)) }
        static func remove(_ gid: String, _ epoch: Int) { Keychain.set(nil, for: key(gid, epoch)) }
    }

    /// Old mailboxes waiting to close after a rekey, one per group and old epoch (kept like the Outbox).
    enum PendingCloses {
        static let key = "relayPendingClose.v1"
        private static var all: [[String: Any]] {
            get { (UserDefaults.hs.array(forKey: key) as? [[String: Any]]) ?? [] }
            set { UserDefaults.hs.set(newValue, forKey: key) }
        }
        /// Adds or replaces the entry for the same group and epoch.
        static func add(_ p: PendingClose) {
            all = all.filter { PendingClose.from($0).map { $0.gid != p.gid || $0.epoch != p.epoch } ?? false } + [p.toJSON()]
        }
        static func remove(_ p: PendingClose) {
            all = all.filter { PendingClose.from($0).map { $0.gid != p.gid || $0.epoch != p.epoch } ?? false }
        }
        static func list(_ gid: String) -> [PendingClose] { all.compactMap(PendingClose.from).filter { $0.gid == gid } }
        static func clear(_ gid: String) { all = all.filter { PendingClose.from($0).map { $0.gid != gid } ?? false } }
    }

    /// A typed invite gave this phone a stand-in id; the group's real id came with its snapshot.
    private func rename(_ from: String, to: String) {
        guard var g = get(from) else { return }
        if let ks = SGKeys.get(from) { SGKeys.put(to, ks) }
        for (_, m) in Outbox.list(from) { Outbox.add(to, m) }
        Outbox.clear(from)
        try? FileManager.default.removeItem(at: file(from))
        groups.removeValue(forKey: from)
        SGKeys.remove(from)
        g.gid = to
        save(g)
    }

    private func takeRekey(_ gid: String, _ r: RelayJSON) async {
        let kid = RJ.int(r["kid"])
        guard let g = get(gid), kid > g.epoch, let secret = Self.unwrap(r, gid: gid, me: me) else { return }
        SGKeys.addEpoch(gid, kid: kid, secret: secret)
        let nc = RelayCrypto.caps(secret: secret, epoch: kid, cap: g.cap)
        _ = try? await RelayAPI.join(nc, rt: rt(nc))
        var ng = g; ng.epoch = kid; ng.lastSeq = 0
        save(ng)
        // The owner's phone (an admin made this rekey) holds the old mailbox's close cap: same rule from now on.
        if CloseCaps.get(gid, g.epoch) != nil, PendingCloses.list(gid).allSatisfy({ $0.epoch != g.epoch }) {
            let others = g.members.filter { m in m != me && RelaySign.verifiedCard(m, RJ.str(g.cards[m]?["pub"])) }
            PendingCloses.add(PendingClose(gid: gid, epoch: g.epoch, at: Self.now(), waitingFor: Set(others)))
        }
        await send(gid, ["t": "card", "data": RJ.obj(g.cards[me]?["data"]) ?? [:], "pub": (RelaySign.myPub ?? "")])
    }

    private var lastAll = Date.distantPast
    /// Every group: on app open, the foreground loop and the background refresh. Returns messages from others.
    @discardableResult
    func syncAll(force: Bool = false) async -> Int {
        load()
        guard Self.allowed, force || Date().timeIntervalSince(lastAll) > 15 else { return 0 }
        lastAll = Date()
        var n = 0
        for gid in Array(groups.keys) { n += await sync(gid) }
        return n
    }

    /// Messages waiting for each group, kept sealed until the server has them, so nothing written offline is lost.
    enum Outbox {
        static let key = "relayOutbox.v1"
        private static var all: [String: [RelayJSON]] {
            get { (UserDefaults.hs.dictionary(forKey: key) as? [String: [RelayJSON]]) ?? [:] }
            set { UserDefaults.hs.set(newValue, forKey: key) }
        }
        static func add(_ gid: String, _ m: RelayJSON) {
            var a = all
            a[gid, default: []].append(["id": RelayGroups.newItemId(), "m": m])
            all = a
        }
        static func list(_ gid: String) -> [(id: String, m: RelayJSON)] {
            (all[gid] ?? []).compactMap { e in RJ.obj(e["m"]).map { (RJ.str(e["id"]), $0) } }
        }
        static func remove(_ gid: String, _ ids: Set<String>) {
            var a = all
            a[gid] = (a[gid] ?? []).filter { !ids.contains(RJ.str($0["id"])) }
            if a[gid]?.isEmpty == true { a.removeValue(forKey: gid) }
            all = a
        }
        static func clear(_ gid: String) { var a = all; a.removeValue(forKey: gid); all = a }
    }

    /// A random item id (inside the box) for dedupe and deletes: 32 hex characters.
    nonisolated static func newItemId() -> String {
        var b = [UInt8](repeating: 0, count: 16); _ = SecRandomCopyBytes(kSecRandomDefault, 16, &b)
        return RelayCrypto.hex(Data(b))
    }
}
