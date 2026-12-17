import Foundation
import CryptoKit
import SwiftUI

/// One group on the relay (Android SealedGroups.Group): this phone's copy, read from RelayGroups.
struct SGGroup: Identifiable, Equatable {
    let gid: String
    let memberUids: [String]
    let ownerUid: String
    let inviteCode: String
    let keyEpoch: Int
    let gate: Int
    /// The group's meta: {kind, name, emoji?, habit?, mission?, planId?, startDate?, …}. Empty until a member's
    /// snapshot reaches this phone (right after joining).
    let meta: [String: FSValue]
    var adminUids: [String] = []
    /// The feature this group belongs to (known before the meta arrives).
    var groupKind: String = ""
    var id: String { gid }
    var kind: String { meta["kind"]?.string ?? groupKind }
    var name: String { meta["name"]?.string ?? "" }
    /// The seed of the opaque ids (state ids, item ids): the keyset's seed for a group moved from an older version, else
    /// the group id, as Android's SealedGroups.tag does (SealedKeys.seed(gid) ?: gid).
    var tagSeed: String {
        if let s = SGKeys.get(gid)?.tagSeed, !s.isEmpty { return s }
        if let s = meta["tagSeed"]?.string, !s.isEmpty { return s }   // a moved group's seed travels in its meta
        return gid
    }
    var path: String { "sg/\(gid)" }

    func tag(_ labels: String...) -> String { SGCrypto.tag(tagSeed: tagSeed, gid: gid, labels) }
    func tag(_ labels: [String]) -> String { SGCrypto.tag(tagSeed: tagSeed, gid: gid, labels) }

    /// The invite (link and typed form) to share; nil when this phone has no key for the current epoch.
    var invite: SGInvite? {
        guard let s = SGKeys.get(gid)?.secret(keyEpoch) else { return nil }
        return SGInvite(code: inviteCode, secret: s, gid: gid, kid: keyEpoch)
    }

    /// A legacy-shaped view of the group, so screens that read `doc["name"]`, `doc["memberUids"]` keep working.
    var doc: FSDoc {
        var f = meta
        f["memberUids"] = .array(memberUids.map { .string($0) })
        f["ownerUid"] = .string(ownerUid)
        f["inviteCode"] = .string(invite?.typed ?? inviteCode)
        return FSDoc(path: path, fields: f)
    }

    init(gid: String, memberUids: [String], ownerUid: String, inviteCode: String, keyEpoch: Int, gate: Int,
         meta: [String: FSValue], adminUids: [String] = [], groupKind: String = "") {
        self.gid = gid; self.memberUids = memberUids; self.ownerUid = ownerUid; self.inviteCode = inviteCode
        self.keyEpoch = keyEpoch; self.gate = gate; self.meta = meta; self.adminUids = adminUids; self.groupKind = groupKind
    }

    init(_ g: LocalGroup) {
        self.init(gid: g.gid, memberUids: g.members, ownerUid: g.owner, inviteCode: g.inviteCode, keyEpoch: g.epoch, gate: g.gate,
                  meta: (g.meta ?? [:]).mapValues(SG.fs), adminUids: g.admins, groupKind: g.kind)
    }
}

/// One item (post, note, check-in, cheer, comment, baton entry).
struct SGItem: Identifiable, Equatable {
    let id: String
    let at: Int64
    /// "me" for this phone's own items, else the sender's member id (Android Item.ah).
    let ah: String
    let payload: [String: FSValue]
    var path: String
    /// When it was first written (a migrated item keeps its original time as `ot`).
    var time: Int64 { let ot = payload["ot"]?.int ?? 0; return ot > 0 ? ot : at }
    var from: String { payload["from"]?.string ?? "" }
    var mine: Bool { ah == "me" }
    subscript(_ k: String) -> FSValue { payload[k] ?? .null }
}

enum SGError: Error { case noKey, notMember, sealFailed, full, notFound }

/// Groups on the end-to-end encrypted relay (Android SealedGroups, local-only): the API the screens already used, with
/// RelayGroups doing the work in the message format both platforms share (RELAY-API.md "Message types v1").
@MainActor
enum SG {
    static let maxMembers = 50
    static var relay: RelayGroups { RelayGroups.shared }

    /// Group sizes (contract 6.3): churches 200, pairs 2, groups 50 (Android capFor).
    nonisolated static func capFor(_ kind: String) -> Int {
        switch kind { case "church": return 200; case "partner", "pair", "duel": return 2; default: return 50 }
    }

    /// The feature an invite's prefix belongs to.
    nonisolated static func kind(forCode code: String) -> String {
        switch code.prefix { $0 != "-" } {
        case "FAITH": return "faith"
        case "RELAY": return "family"
        case "CIRCLE": return "cycle"
        case "HABIT", "FRIEND": return "habit"
        case "READ": return "reading"
        case "CHURCH": return "church"
        default: return ""
        }
    }

    static func now() -> Int64 { RelayGroups.now() }
    static func exp(_ ttl: TimeInterval) -> Int64 { now() + Int64(min(max(ttl, 0.05 * 86_400), 399 * 86_400) * 1000) }

    // MARK: Reading

    /// Every group of [kind] this phone is in (groups waiting for their snapshot are kept, with no meta).
    static func mine(kind: String) async -> [SGGroup] {
        await relay.syncAll()
        return relay.groups.values.filter { $0.kind == kind && !$0.removed }.sorted { $0.at > $1.at }.map(SGGroup.init)
    }

    /// One group, fresh from the relay.
    static func refresh(_ gid: String) async -> SGGroup? {
        await relay.sync(gid)
        return relay.get(gid).map(SGGroup.init)
    }

    static func touch(_ g: SGGroup) async { await relay.sync(g.gid) }

    // MARK: Create, join, leave

    /// A new group made on this phone. [gate] is the paywall hint (0 free, 1 any plan, 2 Faith plan).
    static func create(kind: String, prefix: String, gate: Int, meta: [String: Any], card: [String: Any]) async throws -> SGGroup {
        guard RelayGroups.allowed else { throw SGError.notMember }
        let code = InviteCode.make(prefix)
        let r = try await relay.create(kind: kind, code: code, meta: meta, card: card, gate: gate, cap: capFor(kind))
        return SGGroup(r.group)
    }

    /// [inviteGone]: the invite's mailbox is closed or missing (the group changed its key, e.g. after removing someone,
    /// so the old invite no longer works). [notFound]: the invite led somewhere else (another kind of group).
    enum JoinResult: Equatable { case joined(SGGroup), notSealed, notFound, inviteGone, full, failed(String) }

    /// What a person sees when an invite's mailbox is closed or missing (shared spec "Invite revocation").
    static let inviteGoneText = "That invite no longer works. Ask the group for a new one."

    /// Joins with an invite (link or CODE-SECRET). `.notSealed` for a code without its secret.
    static func join(_ input: String, card: [String: Any]) async -> JoinResult {
        guard let inv = SGInvite.parse(input) else { return .notSealed }
        guard RelayGroups.allowed else { return .failed(tr("Groups aren't part of Teen Mode.")) }
        let kind = Self.kind(forCode: inv.code)
        do {
            guard let gid = try await relay.join(secret: inv.secret, code: inv.code, kind: kind, card: card, gid: inv.gid,
                                                 epoch: inv.kid, cap: capFor(kind)) else { return .inviteGone }
            guard let g = relay.get(gid) else { return .notFound }
            // A snapshot that says this is another kind of group: step back out.
            if g.meta != nil, !kind.isEmpty, g.kind != kind { await relay.leave(gid); return .notFound }
            return .joined(SGGroup(g))
        } catch let e as RelayAPI.Failure where e.code == 409 {
            return .full
        } catch {
            return .failed(tr("Couldn't join. Check your connection and try again."))
        }
    }

    static func leave(_ g: SGGroup) async throws { await relay.leave(g.gid) }

    /// The steward removes [member]; the key changes right away, so they can't read anything new.
    static func remove(_ member: String, from g: SGGroup) async throws {
        guard await relay.rekey(g.gid, removing: member) != nil else { throw SGError.notMember }
        relay.get(g.gid).map { var x = $0; x.inviteCode = InviteCode.make(String(g.inviteCode.prefix { $0 != "-" })); relay.save(x) }
    }

    /// A new key for the group (and so a new invite).
    static func rotate(_ g: SGGroup) async throws {
        guard await relay.rekey(g.gid) != nil else { throw SGError.notMember }
        relay.get(g.gid).map { var x = $0; x.inviteCode = InviteCode.make(String(g.inviteCode.prefix { $0 != "-" })); relay.save(x) }
    }

    /// Keys now arrive inside the mailbox (rekey messages): opening the group picks them up.
    static func pickUpKeys(_ gid: String, uid: String) async { await relay.sync(gid) }

    /// Changes the meta (rename, mission, habit…): a steward's change reaches everyone.
    static func updateMeta(_ g: SGGroup, _ changes: [String: Any]) async throws {
        guard let lg = relay.get(g.gid), var m = lg.meta else { throw SGError.notFound }
        for (k, v) in changes { m[k] = v }
        await relay.send(g.gid, ["t": "meta", "meta": m, "owner": lg.owner, "admins": lg.admins])
    }

    /// Sets who leads the group (owner only).
    static func setAdmins(_ g: SGGroup, _ admins: [String]) async {
        guard let lg = relay.get(g.gid) else { return }
        await relay.send(g.gid, ["t": "meta", "meta": lg.meta ?? [:], "owner": lg.owner, "admins": admins])
    }

    // MARK: Member cards

    /// Each member's card data ({name, figure?, role?, joinedAt}), by member id.
    static func cards(_ g: SGGroup) async -> [String: [String: FSValue]] {
        guard let lg = relay.get(g.gid) else { return [:] }
        var out: [String: [String: FSValue]] = [:]
        for (uid, c) in lg.cards where lg.members.contains(uid) { out[uid] = (RJ.obj(c["data"]) ?? [:]).mapValues(fs) }
        return out
    }

    static func writeCard(_ g: SGGroup, _ card: [String: Any]) async throws {
        await relay.send(g.gid, ["t": "card", "data": card, "pub": (RelaySign.myPub ?? "")])
    }

    // MARK: Items

    /// Both apps' spellings of who wrote it (Android SealedGroups.normalize), so either app reads the other's items.
    nonisolated static func normalize(_ o: [String: Any]) -> [String: Any] {
        var o = o
        let uidKeys = ["from", "uid", "authorUid", "fromUid"], nameKeys = ["name", "displayName", "authorName", "fromName"]
        let uid = uidKeys.lazy.compactMap { k in (o[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }.first
        let name = nameKeys.lazy.compactMap { k in (o[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }.first
        if let uid, o["pseudonym"] == nil { for k in uidKeys where o[k] == nil { o[k] = uid } }
        if let name { for k in nameKeys where o[k] == nil { o[k] = name } }
        return o
    }

    /// Android SealedGroups.withFrom: "from" and "name" filled from the other spellings before sending.
    nonisolated static func withFrom(_ o: [String: Any]) -> [String: Any] {
        var o = o
        if o["pseudonym"] != nil { return o }
        if o["from"] == nil, let u = ["uid", "authorUid", "fromUid"].lazy.compactMap({ (o[$0] as? String).flatMap { $0.isEmpty ? nil : $0 } }).first { o["from"] = u }
        if o["name"] == nil, let n = ["displayName", "authorName", "fromName"].lazy.compactMap({ (o[$0] as? String).flatMap { $0.isEmpty ? nil : $0 } }).first { o["name"] = n }
        return o
    }

    /// The channel name in messages: the labels joined with "|" (one label, as Android's channels: "post", "checkin").
    nonisolated static func channelName(_ labels: [String]) -> String { labels.joined(separator: "|") }

    /// A post, as a write the screens can batch: committed through Firestore.commit, which hands sg/ paths to RelayGroups.
    static func itemWrite(_ g: SGGroup, channel: [String], payload: [String: Any], ttl: TimeInterval, id: String = String(RelayGroups.newItemId().prefix(20)),
                          withToken: Bool = true) -> (write: FSWrite, path: String)? {
        guard relay.get(g.gid) != nil else { return nil }
        let path = "\(g.path)/items/\(id)"
        let f: [String: FSValue] = ["ch": .string(channelName(channel)), "data": fs(withFrom(payload)), "exp": .int(exp(ttl))]
        return (.set(path, f, mustNotExist: true), path)
    }

    @discardableResult
    static func post(_ g: SGGroup, channel: [String], payload: [String: Any], ttl: TimeInterval) async throws -> String {
        guard let w = itemWrite(g, channel: channel, payload: payload, ttl: ttl) else { throw SGError.noKey }
        try await Firestore.commit([w.write])
        return w.path
    }

    /// The newest items on one channel, newest first. The phone keeps them; the server only passed them along.
    static func items(_ g: SGGroup, channel: [String], limit: Int = 100) async -> [SGItem] {
        guard let lg = relay.get(g.gid)?.live(now()) else { return [] }
        let ch = channelName(channel)
        return lg.items.filter { RJ.str($0.value["ch"]) == ch }.map { id, v in
            SGItem(id: id, at: RJ.long(v["at"]), ah: RJ.bool(v["mine"]) ? "me" : RJ.str(v["from"]),
                   payload: normalize(RJ.obj(v["data"]) ?? [:]).mapValues(fs), path: "\(g.path)/items/\(id)")
        }.sorted { $0.time > $1.time }.prefix(limit).map { $0 }
    }

    /// Deletes an item: as its author, or as the group's steward.
    static func delete(_ g: SGGroup, _ item: SGItem) async throws {
        await relay.send(g.gid, ["t": "tomb", "id": item.id])
    }

    // MARK: State

    static func stateId(_ g: SGGroup, _ labels: [String]) -> String { g.tag(labels) }

    static func stateWrite(_ g: SGGroup, labels: [String], payload: [String: Any], ttl: TimeInterval) -> FSWrite? {
        stateWrite(g, id: stateId(g, labels), payload: payload, ttl: ttl)
    }

    /// A state entry by the id it already has (Android's setState(gid, sid, …)).
    static func stateWrite(_ g: SGGroup, id: String, payload: [String: Any], ttl: TimeInterval) -> FSWrite? {
        guard relay.get(g.gid) != nil else { return nil }
        return .set("\(g.path)/state/\(id)", ["data": fs(payload), "exp": .int(exp(ttl))])
    }

    static func setState(_ g: SGGroup, labels: [String], payload: [String: Any], ttl: TimeInterval) async throws {
        guard let w = stateWrite(g, labels: labels, payload: payload, ttl: ttl) else { throw SGError.noKey }
        try await Firestore.commit([w])
    }

    /// Every live state entry, by its id.
    static func states(_ g: SGGroup) async -> [String: [String: FSValue]] {
        guard let lg = relay.get(g.gid)?.live(now()) else { return [:] }
        return lg.state.mapValues { (RJ.obj($0["data"]) ?? [:]).mapValues(fs) }
    }

    /// Firestore.commit hands writes under sg/ here: items become "post", deletes "tomb"/"unstate", state "state".
    static func commit(_ writes: [FSWrite]) async throws {
        for w in writes {
            switch w {
            case .set(let path, let f, _), .merge(let path, let f):
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count == 4, parts[0] == "sg", relay.get(parts[1]) != nil else { throw SGError.notFound }
                let data = f["data"]?.any as? [String: Any] ?? [:], until = f["exp"]?.int ?? Self.exp(SGCrypto.days(400))
                if parts[2] == "items" {
                    await relay.send(parts[1], ["t": "post", "id": parts[3], "ch": f["ch"]?.string ?? "", "data": data, "exp": until])
                } else if parts[2] == "state" {
                    await relay.send(parts[1], ["t": "state", "sid": parts[3], "data": data, "exp": until])
                }
            case .delete(let path):
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count == 4, parts[0] == "sg" else { continue }
                await relay.send(parts[1], parts[2] == "state" ? ["t": "unstate", "sid": parts[3]] : ["t": "tomb", "id": parts[3]])
            default:
                continue
            }
        }
    }

    // MARK: Groups from before local-only

    enum MoveResult: Equatable { case moved(SGGroup), waiting, failed }

    struct LegacyCopy {
        var meta: [String: Any]
        var kind: String
        var prefix: String
        var gate: Int
        var card: [String: Any]
        var items: [(channel: [String], payload: [String: Any], ttl: TimeInterval)] = []
        var states: [(labels: [String], payload: [String: Any], ttl: TimeInterval)] = []
    }

    /// Server-held groups from before local-only were brought onto the phone by the one-time move
    /// (LegacyAccountMigration); there is nothing left on a server to move from.
    static func move(col: String, legacyId: String, copy: () async -> LegacyCopy) async -> MoveResult { .failed }
    static func admitWaiting(_ g: SGGroup) async {}
    static func movedKey(_ col: String, _ legacyId: String) -> String { "sgMoved.\(col).\(legacyId)" }

    /// Who may hand out keys (the steward, CONTRACT 2.1 and Android's stewardRule).
    nonisolated static func mayWrapKeys(_ g: SGGroup, me: String) -> Bool {
        guard g.memberUids.contains(me) else { return false }
        return g.ownerUid == me || g.adminUids.contains(me) || !g.memberUids.contains(g.ownerUid)
    }

    nonisolated static func moveGate(_ gate: Int, anyPlan: Bool, faith: Bool) -> Int {
        switch gate {
        case 1: return anyPlan ? 1 : 0
        case 2: return faith ? 2 : 0
        default: return gate
        }
    }

    static func legacyCleared(_ key: String) -> Bool { true }
    static func carryOwn(_ g: SGGroup, channel: [String], own: [(payload: [String: Any], archive: LegacyArchive.Entry)], ttl: TimeInterval) async -> Bool {
        guard !own.isEmpty else { return true }
        return LegacyArchive.keep(own.map(\.archive))
    }
    static func deleteOwnLegacy(_ key: String, _ paths: [String]) async {}

    static func loadWithMoves(kind: String, col: String, copy: @escaping (FSDoc, String) async -> LegacyCopy,
                              mine: @escaping (FSDoc, String) async -> [String],
                              keep: ((FSDoc, String, SGGroup) async -> Bool)? = nil) async -> (groups: [SGGroup], waiting: [FSDoc]) {
        (await self.mine(kind: kind), [])
    }

    // MARK: Walk Safety circles (still keyed by their own keyring documents)

    /// `{base}/keyring/{kid}_{to}`: the new secret sealed for one member with a fresh ephemeral ECDH key.
    static func keyringWrite(scope: String, base: String, kid: Int, to: String, pub: String, secret: String) -> FSWrite? {
        guard let theirs = SGCrypto.publicKey(pub) else { return nil }
        let eph = P256.KeyAgreement.PrivateKey()
        guard let wk = SGCrypto.wrapKey(mine: eph, theirs: theirs, scope: scope, kid: kid, uid: to) else { return nil }
        let path = "\(base)/keyring/\(kid)_\(to)"
        guard var f = SGCrypto.envelope(key: wk, kid: kid, payload: ["s": secret], path: path, ttl: SGCrypto.days(30)) else { return nil }
        f["to"] = .string(to); f["epk"] = .string(SGCrypto.publicKeyB64(eph))
        return .set(path, f)
    }

    static func pickUpKeys(scope: String, base: String, uid: String) async {
        let docs = (try? await Firestore.query("keyring", parent: base, filters: [.init(field: "to", op: "EQUAL", value: .string(uid))], limit: 20)) ?? []
        let mine = SGKeys.deviceKey()
        for d in docs {
            let kid = Int(d["kid"].int)
            guard let epk = SGCrypto.publicKey(d["epk"].string),
                  let wk = SGCrypto.wrapKey(mine: mine, theirs: epk, scope: scope, kid: kid, uid: uid),
                  let s = SGCrypto.open(key: wk, doc: d)?["s"] as? String else { continue }
            SGKeys.addEpoch(scope, kid: kid, secret: s)
            try? await Firestore.commit([.delete(d.path)])
        }
    }

    // MARK: Values

    /// JSON value → FSValue (numbers as ints when whole).
    nonisolated static func fs(_ v: Any) -> FSValue {
        switch v {
        case let s as String: return .string(s)
        case let n as NSNumber:
            if CFGetTypeID(n as CFTypeRef) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 9e15 ? .int(n.int64Value) : .double(d)
        case let a as [Any]: return .array(a.map(fs))
        case let m as [String: Any]: return .map(m.mapValues(fs))
        default: return .null
        }
    }
}

extension FSValue {
    /// FSValue → a JSON value (for re-sealing).
    var any: Any {
        switch self {
        case .string(let s): return s
        case .int(let i), .timestamp(let i): return i
        case .double(let d): return d
        case .bool(let b): return b
        case .null: return NSNull()
        case .map(let m): return m.mapValues(\.any)
        case .array(let a): return a.map(\.any)
        }
    }
}

/// A group from an earlier version that this phone can't open yet: another member with the new version lets it in.
struct SGWaitingCard: View {
    let name: String
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                D(name).font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("This group is moving to end-to-end encryption. It opens here once another member opens it in the updated HolySteps.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }
}
