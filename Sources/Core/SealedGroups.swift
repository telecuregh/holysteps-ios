import Foundation
import CryptoKit
import SwiftUI

/// One sealed group (CONTRACT 2.1): what this phone opened from `sg/{gid}`.
struct SGGroup: Identifiable, Equatable {
    let gid: String
    let memberUids: [String]
    let ownerUid: String
    let inviteCode: String
    let keyEpoch: Int
    let gate: Int
    /// The opened `meta` box: {kind, name, emoji?, habit?, mission?, planId?, startDate?, tagSeed, legacy?, …}.
    let meta: [String: FSValue]
    /// Members the owner named as stewards (CONTRACT 2.1 keyring, review fix S6): they may hand out keys too.
    var adminUids: [String] = []
    var id: String { gid }
    var kind: String { meta["kind"]?.string ?? "" }
    var name: String { meta["name"]?.string ?? "" }
    var tagSeed: String { meta["tagSeed"]?.string ?? "" }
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
        // The invite to share is the typed form with the key (CODE-SECRET); the bare code alone opens nothing.
        f["inviteCode"] = .string(invite?.typed ?? inviteCode)
        return FSDoc(path: path, fields: f)
    }
}

/// One opened item (post, note, check-in, cheer, comment, baton log entry).
struct SGItem: Identifiable, Equatable {
    let id: String
    let at: Int64
    let ah: String
    let payload: [String: FSValue]
    var path: String
    /// When it was first written (a migrated item keeps its original time as `ot`).
    var time: Int64 { let ot = payload["ot"]?.int ?? 0; return ot > 0 ? ot : at }
    var from: String { payload["from"]?.string ?? "" }
    var mine: Bool { AuthorTokens.isMine(path: path, ah: ah) }
    subscript(_ k: String) -> FSValue { payload[k] ?? .null }
}

enum SGError: Error { case noKey, notMember, sealFailed, full, notFound }

/// The client side of sealed groups (CONTRACT 2.1-2.3, 5): create, join, leave, key rotation, items, state, member
/// cards and the move of a legacy group. The server and Firestore hold only ciphertext, opaque tags and member uids.
@MainActor
enum SG {
    static let groupTTL = SGCrypto.days(400)
    static let cardTTL = SGCrypto.days(400)
    static let keyringTTL = SGCrypto.days(30)
    static let inviteTTL = SGCrypto.days(30)
    static let maxMembers = 50

    // MARK: Keys

    static func key(_ gid: String, _ kid: Int) -> SymmetricKey? {
        SGKeys.get(gid)?.secret(kid).map { SGCrypto.groupKey(secret: $0, gid: gid, kid: kid) }
    }

    // MARK: Opening

    /// Opens a `sg/{gid}` document with this phone's keys. Nil without a key for its `meta`.
    static func open(_ d: FSDoc) -> SGGroup? {
        let meta = d["meta"].map
        let kid = Int(meta["kid"]?.int ?? 0)
        guard let k = key(d.id, kid), let box = meta["box"]?.string,
              let m = PairCrypto.open(k, box, context: "sg/\(d.id)#meta") else { return nil }
        let fields = m.mapValues(fs)
        if let seed = fields["tagSeed"]?.string { SGKeys.setTagSeed(d.id, seed) }
        return SGGroup(gid: d.id, memberUids: d["memberUids"].array.map(\.string), ownerUid: d["ownerUid"].string,
                       inviteCode: d["inviteCode"].string, keyEpoch: Int(d["keyEpoch"].int), gate: Int(d["gate"].int), meta: fields,
                       adminUids: d["adminUids"].array.map(\.string))
    }

    /// Every sealed group of [kind] this account is in, after picking up new keys and pushing `exp` forward.
    static func mine(kind: String) async -> [SGGroup] {
        guard let uid = await AccountStore.shared.ensureUid() else { return [] }
        let docs = (try? await Firestore.query("sg", filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 100)) ?? []
        var out: [SGGroup] = []
        for d in docs where !SGCrypto.expired(d) {
            if SGKeys.get(d.id)?.secret(Int(d["keyEpoch"].int)) == nil { await pickUpKeys(d.id, uid: uid) }
            guard let g = open(d), g.kind == kind else { continue }
            out.append(g)
        }
        return out
    }

    /// One group, fresh: new keys picked up, `exp` pushed forward, departed members' access cut by a rotation (owner),
    /// legacy members waiting to be let in admitted.
    static func refresh(_ gid: String) async -> SGGroup? {
        guard let uid = await AccountStore.shared.ensureUid(), let d = try? await Firestore.get("sg/\(gid)") else { return nil }
        if SGKeys.get(gid)?.secret(Int(d["keyEpoch"].int)) == nil { await pickUpKeys(gid, uid: uid) }
        guard let g = open(d) else { return nil }
        await touch(g)
        // Let in by a member after waiting with a key-only card: now write the full (sealed) card.
        if let mine = try? await Firestore.get("\(g.path)/members/\(uid)"), mine["box"].string.isEmpty,
           let w = cardWrite(gid: g.gid, uid: uid, kid: g.keyEpoch, card: ["name": UserDefaults.standard.string(forKey: "name") ?? ""]) {
            try? await Firestore.commit([w])
        }
        if g.ownerUid == uid { await rotateIfSomeoneLeft(g, me: uid) }
        await admitWaiting(g)
        return g
    }

    /// Pushes the group's `exp` forward (at most once a day from this phone), so only abandoned groups expire.
    static func touch(_ g: SGGroup) async {
        let k = "sgTouched.\(g.gid)", today = AppStore.dayKey()
        guard UserDefaults.standard.string(forKey: k) != today else { return }
        let now = Firestore.nowMs
        if (try? await Firestore.commit([.update(g.path, ["at": .int(now), "exp": .timestamp(Firestore.expMs(groupTTL, from: now))])])) != nil {
            UserDefaults.standard.set(today, forKey: k)
        }
    }

    // MARK: Create, join, leave

    /// Makes a new sealed group. [meta] holds everything personal (name, habit, mission …); [card] is this member's
    /// own card ({name, figure?, role?}). Returns the group and its invite.
    static func create(kind: String, prefix: String, gate: Int, meta: [String: Any], card: [String: Any]) async throws -> SGGroup {
        guard let uid = await AccountStore.shared.ensureUid() else { throw FSError.notSignedIn }
        let gid = Firestore.newId(), secret = PairCrypto.newSecret(), seed = PairCrypto.newSecret()
        let code = InviteCode.make(prefix)
        SGKeys.put(gid, SGKeys.Keyset(tagSeed: seed, epochs: ["0": secret]))
        var m = meta; m["kind"] = kind; m["tagSeed"] = seed
        guard let writes = createWrites(gid: gid, uid: uid, code: code, gate: gate, meta: m, card: card) else { throw SGError.sealFailed }
        do { try await Firestore.commit(writes) } catch { SGKeys.remove(gid); throw error }
        rememberMembers(gid, [uid])
        return SGGroup(gid: gid, memberUids: [uid], ownerUid: uid, inviteCode: code, keyEpoch: 0, gate: gate, meta: m.mapValues(fs))
    }

    /// The writes that make a group: the group doc, its invite and the creator's card.
    static func createWrites(gid: String, uid: String, code: String, gate: Int, meta: [String: Any], card: [String: Any],
                             now: Int64 = Firestore.nowMs) -> [FSWrite]? {
        guard let k = key(gid, 0), let metaBox = PairCrypto.seal(k, meta, context: "sg/\(gid)#meta"),
              let cardW = cardWrite(gid: gid, uid: uid, kid: 0, card: card) else { return nil }
        let exp = FSValue.timestamp(Firestore.expMs(groupTTL, from: now))
        return [
            .set("sg/\(gid)", ["v": .int(2), "memberUids": .array([.string(uid)]), "ownerUid": .string(uid), "inviteCode": .string(code),
                               "gate": .int(Int64(gate)), "keyEpoch": .int(0),
                               "meta": .map(["v": .int(2), "kid": .int(0), "box": .string(metaBox)]), "at": .int(now), "exp": exp],
                 mustNotExist: true),
            .set("inviteCodes/\(code)", ["type": .string("sg"), "targetId": .string(gid), "createdAt": .int(now),
                                         "exp": .timestamp(Firestore.expMs(inviteTTL, from: now))], mustNotExist: true),
            cardW,
        ]
    }

    static func cardWrite(gid: String, uid: String, kid: Int, card: [String: Any]) -> FSWrite? {
        guard let k = key(gid, kid) else { return nil }
        var c = card; if c["joinedAt"] == nil { c["joinedAt"] = Firestore.nowMs }
        let path = "sg/\(gid)/members/\(uid)"
        guard var f = SGCrypto.envelope(key: k, kid: kid, payload: c, path: path, ttl: cardTTL) else { return nil }
        f["pub"] = .string(SGCrypto.publicKeyB64(SGKeys.deviceKey()))
        return .set(path, f)
    }

    enum JoinResult: Equatable { case joined(SGGroup), notSealed, notFound, full, failed(String) }

    /// Joins with a sealed invite (link or CODE-SECRET). `.notSealed` for an older group's code: the caller joins
    /// the legacy group the old way, and its move to a sealed group follows.
    static func join(_ input: String, card: [String: Any]) async -> JoinResult {
        guard let inv = SGInvite.parse(input) else { return .notSealed }
        guard let uid = await AccountStore.shared.ensureUid() else { return .failed(AccountStore.shared.notConnectedMessage) }
        guard let res = await InviteCode.resolve(inv.code) else { return .notFound }
        guard res.type == "sg" else { return .notSealed }
        let gid = inv.gid ?? res.target
        guard gid == res.target else { return .notFound }
        // The epoch the invite was made for: assumed to be the current one (a rotation makes a new invite).
        let kid = inv.kid ?? 0
        SGKeys.addEpoch(gid, kid: kid, secret: inv.secret)
        do {
            try await Firestore.commit([.update("sg/\(gid)", ["joinCode": .string(inv.code), "at": .int(Firestore.nowMs)],
                                                unions: ["memberUids": [.string(uid)]])])
        } catch FSError.denied { return .full }
        catch { return .failed(error.togetherText(tr("Couldn't join. Check your connection and try again."), denied: TogetherText.codeRefused)) }
        guard let d = try? await Firestore.get("sg/\(gid)") else { return .notFound }
        let current = Int(d["keyEpoch"].int)
        if inv.kid == nil, current != kid {
            // A typed code: the key is for the group's current epoch.
            var ks = SGKeys.get(gid) ?? SGKeys.Keyset(); ks.epochs.removeValue(forKey: String(kid)); ks.epochs[String(current)] = inv.secret
            SGKeys.put(gid, ks)
        }
        guard let g = open(d) else { return .failed(tr("That invite's key doesn't open this group. Ask for a new invite.")) }
        if let w = cardWrite(gid: gid, uid: uid, kid: g.keyEpoch, card: card) { try? await Firestore.commit([w]) }
        rememberMembers(gid, g.memberUids)
        return .joined(g)
    }

    /// Leaves the group: an owner hands it to another member first; the last one out deletes it.
    static func leave(_ g: SGGroup) async throws {
        guard let uid = await AccountStore.shared.ensureUid() else { throw FSError.notSignedIn }
        let others = g.memberUids.filter { $0 != uid }
        if others.isEmpty {
            try await Firestore.commit([.delete("sg/\(g.gid)/members/\(uid)"), .delete(g.path)])
        } else {
            var fields: [String: FSValue] = ["at": .int(Firestore.nowMs)]
            if g.ownerUid == uid { fields["ownerUid"] = .string(others[0]) }
            try await Firestore.commit([.update(g.path, fields, removals: ["memberUids": [.string(uid)]]),
                                        .delete("sg/\(g.gid)/members/\(uid)")])
        }
        SGKeys.remove(g.gid)
        UserDefaults.standard.removeObject(forKey: "sgMembers.\(g.gid)")
    }

    /// The owner removes one member, then rotates the key so they can't read anything new.
    static func remove(_ member: String, from g: SGGroup) async throws {
        try await Firestore.commit([.update(g.path, ["at": .int(Firestore.nowMs)], removals: ["memberUids": [.string(member)]])])
        if let fresh = try? await Firestore.get(g.path), let g2 = open(fresh) { try await rotate(g2) }
    }

    // MARK: Rotation

    private static func rememberMembers(_ gid: String, _ uids: [String]) {
        UserDefaults.standard.set(uids.sorted(), forKey: "sgMembers.\(gid)")
    }

    /// The owner rotates when a member this phone saw before is gone.
    static func rotateIfSomeoneLeft(_ g: SGGroup, me: String) async {
        let seen = Set(UserDefaults.standard.stringArray(forKey: "sgMembers.\(g.gid)") ?? g.memberUids)
        rememberMembers(g.gid, g.memberUids)
        guard !seen.subtracting(g.memberUids).isEmpty else { return }
        try? await rotate(g)
    }

    /// A new key epoch: new secret, `meta` re-sealed, a new invite, and the new secret wrapped for every remaining
    /// member who has a public key on their card (CONTRACT 2.3 step 4).
    static func rotate(_ g: SGGroup) async throws {
        guard let uid = await AccountStore.shared.ensureUid() else { throw FSError.notSignedIn }
        let next = g.keyEpoch + 1, secret = PairCrypto.newSecret()
        SGKeys.addEpoch(g.gid, kid: next, secret: secret)
        guard let k = key(g.gid, next) else { throw SGError.noKey }
        var meta = g.meta.mapValues(\.any)
        meta["tagSeed"] = g.tagSeed
        guard let metaBox = PairCrypto.seal(k, meta, context: "sg/\(g.gid)#meta") else { throw SGError.sealFailed }
        let code = InviteCode.make(String(g.inviteCode.prefix { $0 != "-" }))
        let now = Firestore.nowMs
        var writes: [FSWrite] = [
            .update(g.path, ["keyEpoch": .int(Int64(next)), "meta": .map(["v": .int(2), "kid": .int(Int64(next)), "box": .string(metaBox)]),
                             "inviteCode": .string(code), "at": .int(now)]),
            .set("inviteCodes/\(code)", ["type": .string("sg"), "targetId": .string(g.gid), "createdAt": .int(now),
                                         "exp": .timestamp(Firestore.expMs(inviteTTL, from: now))], mustNotExist: true),
        ]
        let cards = (try? await Firestore.query("members", parent: g.path, limit: 100)) ?? []
        // Only members who already held the key (a sealed card); a key-only card waits for admitWaiting's check.
        for c in cards where c.id != uid && g.memberUids.contains(c.id) && !c["box"].string.isEmpty {
            if let w = keyringWrite(scope: g.gid, base: g.path, kid: next, to: c.id, pub: c["pub"].string, secret: secret) { writes.append(w) }
        }
        try await Firestore.commit(writes)
        let legacy = g.meta["legacy"]?.map ?? [:]
        if let col = legacy["col"]?.string, let lid = legacy["id"]?.string, !col.isEmpty {
            try? await Firestore.commit([.update("sgMove/\(col)/groups/\(lid)", ["code": .string(code), "at": .int(now),
                                                                               "exp": .timestamp(Firestore.expMs(moveTTL, from: now))])])
        }
        // My own card under the new epoch, so others can still read my name.
        if let mineDoc = cards.first(where: { $0.id == uid }), let oldK = key(g.gid, Int(mineDoc["kid"].int)),
           let card = SGCrypto.open(key: oldK, doc: mineDoc), let w = cardWrite(gid: g.gid, uid: uid, kid: next, card: card) {
            try? await Firestore.commit([w])
        }
    }

    /// `{base}/keyring/{kid}_{to}`: the new secret sealed for one member with a fresh ephemeral ECDH key.
    static func keyringWrite(scope: String, base: String, kid: Int, to: String, pub: String, secret: String) -> FSWrite? {
        guard let theirs = SGCrypto.publicKey(pub) else { return nil }
        let eph = P256.KeyAgreement.PrivateKey()
        guard let wk = SGCrypto.wrapKey(mine: eph, theirs: theirs, scope: scope, kid: kid, uid: to) else { return nil }
        let path = "\(base)/keyring/\(kid)_\(to)"
        guard var f = SGCrypto.envelope(key: wk, kid: kid, payload: ["s": secret], path: path, ttl: keyringTTL) else { return nil }
        f["to"] = .string(to); f["epk"] = .string(SGCrypto.publicKeyB64(eph))
        return .set(path, f)
    }

    /// Picks up the keys other members wrapped for this phone, then deletes them.
    static func pickUpKeys(_ gid: String, uid: String) async {
        await pickUpKeys(scope: gid, base: "sg/\(gid)", uid: uid)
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

    /// Changes fields inside `meta` (re-sealed under the current epoch, the same tagSeed). The rules decide who may.
    static func updateMeta(_ g: SGGroup, _ changes: [String: Any]) async throws {
        guard let k = key(g.gid, g.keyEpoch) else { throw SGError.noKey }
        var m = g.meta.mapValues(\.any)
        for (key, v) in changes { m[key] = v }
        m["tagSeed"] = g.tagSeed
        guard let box = PairCrypto.seal(k, m, context: "sg/\(g.gid)#meta") else { throw SGError.sealFailed }
        try await Firestore.commit([.update(g.path, ["meta": .map(["v": .int(2), "kid": .int(Int64(g.keyEpoch)), "box": .string(box)]),
                                                     "at": .int(Firestore.nowMs)])])
    }

    // MARK: Member cards

    /// Each member's opened card ({name, figure?, role?, joinedAt}), by uid.
    static func cards(_ g: SGGroup) async -> [String: [String: FSValue]] {
        let docs = (try? await Firestore.query("members", parent: g.path, limit: 100)) ?? []
        var out: [String: [String: FSValue]] = [:]
        for d in docs where g.memberUids.contains(d.id) {
            guard let k = key(g.gid, Int(d["kid"].int)), let c = SGCrypto.open(key: k, doc: d) else { continue }
            out[d.id] = c.mapValues(fs)
        }
        return out
    }

    static func writeCard(_ g: SGGroup, _ card: [String: Any]) async throws {
        guard let uid = await AccountStore.shared.ensureUid(), let w = cardWrite(gid: g.gid, uid: uid, kid: g.keyEpoch, card: card) else { throw SGError.noKey }
        try await Firestore.commit([w])
    }

    // MARK: Items

    static func itemWrite(_ g: SGGroup, channel: [String], payload: [String: Any], ttl: TimeInterval, id: String = Firestore.newId(),
                          withToken: Bool = true) -> (write: FSWrite, path: String)? {
        guard let k = key(g.gid, g.keyEpoch) else { return nil }
        let path = "\(g.path)/items/\(id)"
        guard var f = SGCrypto.envelope(key: k, kid: g.keyEpoch, payload: payload, path: path, ttl: ttl) else { return nil }
        f["ch"] = .string(g.tag(channel))
        if withToken { f["ah"] = .string(AuthorTokens.make(for: path).ah) }
        return (.set(path, f, mustNotExist: true), path)
    }

    @discardableResult
    static func post(_ g: SGGroup, channel: [String], payload: [String: Any], ttl: TimeInterval) async throws -> String {
        guard let w = itemWrite(g, channel: channel, payload: payload, ttl: ttl) else { throw SGError.noKey }
        do { try await Firestore.commit([w.write]) } catch { AuthorTokens.forget(w.path); throw error }
        return w.path
    }

    /// The newest items on one channel (opened; expired and unreadable ones skipped), newest first.
    static func items(_ g: SGGroup, channel: [String], limit: Int = 100) async -> [SGItem] {
        let docs = (try? await Firestore.query("items", parent: g.path, filters: [.init(field: "ch", op: "EQUAL", value: .string(g.tag(channel)))],
                                               orderBy: "at", limit: limit)) ?? []
        return docs.compactMap { d in
            guard !SGCrypto.expired(d), let k = key(g.gid, Int(d["kid"].int)), let p = SGCrypto.open(key: k, doc: d) else { return nil }
            return SGItem(id: d.id, at: d["at"].int, ah: d["ah"].string, payload: p.mapValues(fs), path: d.path)
        }.sorted { $0.time > $1.time }
    }

    /// Deletes an item: the author proves it with the token (same batch), the owner just deletes.
    static func delete(_ g: SGGroup, _ item: SGItem) async throws {
        if let t = AuthorTokens.token(for: item.path), SGCrypto.authorHash(t) == item.ah {
            try await Firestore.commit([.set("\(g.path)/proofs/\(item.id)", ["t": .string(t)], mustNotExist: true), .delete(item.path)])
            AuthorTokens.forget(item.path)
        } else {
            try await Firestore.commit([.delete(item.path)])
        }
    }

    // MARK: State

    static func stateId(_ g: SGGroup, _ labels: [String]) -> String { g.tag(labels) }

    static func stateWrite(_ g: SGGroup, labels: [String], payload: [String: Any], ttl: TimeInterval) -> FSWrite? {
        guard let k = key(g.gid, g.keyEpoch) else { return nil }
        let path = "\(g.path)/state/\(stateId(g, labels))"
        guard let f = SGCrypto.envelope(key: k, kid: g.keyEpoch, payload: payload, path: path, ttl: ttl) else { return nil }
        return .set(path, f)
    }

    /// A state document by the id it already has (a pairing made with a random label, as Android's setState(gid, sid, …)).
    static func stateWrite(_ g: SGGroup, id: String, payload: [String: Any], ttl: TimeInterval) -> FSWrite? {
        guard let k = key(g.gid, g.keyEpoch) else { return nil }
        let path = "\(g.path)/state/\(id)"
        guard let f = SGCrypto.envelope(key: k, kid: g.keyEpoch, payload: payload, path: path, ttl: ttl) else { return nil }
        return .set(path, f)
    }

    static func setState(_ g: SGGroup, labels: [String], payload: [String: Any], ttl: TimeInterval) async throws {
        guard let w = stateWrite(g, labels: labels, payload: payload, ttl: ttl) else { throw SGError.noKey }
        try await Firestore.commit([w])
    }

    /// Every readable state document, by its id.
    static func states(_ g: SGGroup) async -> [String: [String: FSValue]] {
        let docs = (try? await Firestore.query("state", parent: g.path, limit: 300)) ?? []
        var out: [String: [String: FSValue]] = [:]
        for d in docs where !SGCrypto.expired(d) {
            guard let k = key(g.gid, Int(d["kid"].int)), let p = SGCrypto.open(key: k, doc: d) else { continue }
            out[d.id] = p.mapValues(fs)
        }
        return out
    }

    // MARK: Moving a legacy group (CONTRACT 5)

    enum MoveResult: Equatable { case moved(SGGroup), waiting, failed }

    struct LegacyCopy {
        var meta: [String: Any]
        var kind: String
        var prefix: String
        var gate: Int
        var card: [String: Any]
        /// Items to copy: (channel labels, payload with `ot` = original time, ttl).
        var items: [(channel: [String], payload: [String: Any], ttl: TimeInterval)] = []
        /// State to copy: (labels, payload, ttl).
        var states: [(labels: [String], payload: [String: Any], ttl: TimeInterval)] = []
    }

    static let moveTTL = SGCrypto.days(120)

    /// The legacy group [legacyId] in [col] as a sealed group (CONTRACT 5): the one another member already made, or a
    /// new one made from [copy]. Not let in yet: this phone joins with the code from `sgMove`, puts its public key on
    /// its member card, and answers `.waiting` until a member who holds the key wraps it for this phone.
    static func move(col: String, legacyId: String, copy: () async -> LegacyCopy) async -> MoveResult {
        guard let uid = await AccountStore.shared.ensureUid() else { return .failed }
        let movePath = "sgMove/\(col)/groups/\(legacyId)"
        let existing: FSDoc?
        do { existing = try await Firestore.get(movePath) } catch { return .failed }
        // The pointer's TTL removed it, but this phone already moved here: point it at the same sealed group again, so
        // the next member never makes a second one (a church's sealed side would split; REVIEW 5, must-fix 3).
        if existing == nil, let known = UserDefaults.standard.string(forKey: movedKey(col, legacyId)), let g = await refresh(known) {
            await keepPointer(g, col: col, legacyId: legacyId)
            return .moved(g)
        }
        if let mv = existing {
            let gid = mv["to"].string
            if let g = await refresh(gid) { UserDefaults.standard.set(gid, forKey: movedKey(col, legacyId)); return .moved(g) }
            // Not in it yet: join with the code from sgMove and publish a key-only card.
            let code = mv["code"].string
            if !code.isEmpty {
                _ = try? await Firestore.commit([.update("sg/\(gid)", ["joinCode": .string(code), "at": .int(Firestore.nowMs)],
                                                         unions: ["memberUids": [.string(uid)]])])
            }
            let now = Firestore.nowMs
            try? await Firestore.commit([.set("sg/\(gid)/members/\(uid)", ["v": .int(2), "pub": .string(SGCrypto.publicKeyB64(SGKeys.deviceKey())),
                                                                          "at": .int(now), "exp": .timestamp(Firestore.expMs(cardTTL, from: now))])])
            await pickUpKeys(gid, uid: uid)
            if let g = await refresh(gid) { UserDefaults.standard.set(gid, forKey: movedKey(col, legacyId)); return .moved(g) }
            return .waiting
        }
        var c = await copy()
        let acct = AccountStore.shared
        // The same test as the rules' sfGateOk: any plan for gate 1; full access or the Faith plan for gate 2.
        let fullAccess = (acct.doc?.runningTier(now: acct.now) ?? 0) > 0
        c.gate = moveGate(c.gate, anyPlan: acct.hasAnyPlan, faith: fullAccess || acct.runningPlans.contains(.faith))
        let gid = Firestore.newId(), secret = PairCrypto.newSecret(), seed = PairCrypto.newSecret()
        SGKeys.put(gid, SGKeys.Keyset(tagSeed: seed, epochs: ["0": secret]))
        c.meta["kind"] = c.kind; c.meta["tagSeed"] = seed; c.meta["legacy"] = ["col": col, "id": legacyId]
        let code = InviteCode.make(c.prefix)
        guard var writes = createWrites(gid: gid, uid: uid, code: code, gate: c.gate, meta: c.meta, card: c.card) else { return .failed }
        let now = Firestore.nowMs
        writes.append(.set(movePath, ["to": .string(gid), "code": .string(code), "at": .int(now), "exp": .timestamp(Firestore.expMs(moveTTL, from: now))],
                           mustNotExist: true))
        do { try await Firestore.commit(writes) } catch {
            SGKeys.remove(gid)
            // Another member moved it at the same moment: use theirs.
            if (try? await Firestore.get(movePath)) != nil { return await move(col: col, legacyId: legacyId, copy: copy) }
            return .failed
        }
        let g = SGGroup(gid: gid, memberUids: [uid], ownerUid: uid, inviteCode: code, keyEpoch: 0, gate: c.gate, meta: c.meta.mapValues(fs))
        rememberMembers(gid, [uid])
        UserDefaults.standard.set(gid, forKey: movedKey(col, legacyId))
        var batch: [FSWrite] = []
        for it in c.items { if let w = itemWrite(g, channel: it.channel, payload: it.payload, ttl: it.ttl, withToken: false) { batch.append(w.write) } }
        for st in c.states { if let w = stateWrite(g, labels: st.labels, payload: st.payload, ttl: st.ttl) { batch.append(w) } }
        for chunk in stride(from: 0, to: batch.count, by: 400) { try? await Firestore.commit(Array(batch[chunk..<min(chunk + 400, batch.count)])) }
        return .moved(g)
    }

    /// Lets in members of the legacy group who joined with the sgMove code and published only a public key: a member
    /// holding the key wraps it for them, but only for uids in the legacy doc's member list (checked here, on the phone;
    /// someone who only has the code must not get the key). Also keeps sgMove's code current after a rotation.
    static func admitWaiting(_ g: SGGroup) async {
        let legacy = g.meta["legacy"]?.map ?? [:]
        let col = legacy["col"]?.string ?? "", lid = legacy["id"]?.string ?? ""
        guard !col.isEmpty, !lid.isEmpty else { return }
        await keepPointer(g, col: col, legacyId: lid)
        guard let s = SGKeys.get(g.gid)?.secret(g.keyEpoch), let me = AccountStore.shared.uid else { return }
        let cards = (try? await Firestore.query("members", parent: g.path, limit: 100)) ?? []
        let keyless = cards.filter { $0["box"].string.isEmpty && !$0["pub"].string.isEmpty && g.memberUids.contains($0.id) }
        guard !keyless.isEmpty, let legacyDoc = try? await Firestore.get("\(col)/\(lid)") else { return }
        // Only the group's steward hands out the key (REVIEW 3.5, S6; the rules refuse anyone else): a member can't slip
        // a bogus key in first and lock someone out.
        guard mayWrapKeys(g, me: me) else { return }
        let allowed = Set(legacyDoc["memberUids"].array.map(\.string))
        let have = Set(((try? await Firestore.query("keyring", parent: g.path, limit: 100)) ?? []).map(\.id))
        var writes: [FSWrite] = []
        for c in keyless where allowed.contains(c.id) && !have.contains("\(g.keyEpoch)_\(c.id)") {
            if let w = keyringWrite(scope: g.gid, base: g.path, kid: g.keyEpoch, to: c.id, pub: c["pub"].string, secret: s) { writes.append(w) }
        }
        if !writes.isEmpty { try? await Firestore.commit(writes) }
    }

    static func movedKey(_ col: String, _ legacyId: String) -> String { "sgMoved.\(col).\(legacyId)" }

    /// Who may write keyring entries for a group (its steward, CONTRACT 2.1): the owner, a member in `adminUids`, or any
    /// member once the owner has left. Everyone else waits for one of them.
    nonisolated static func mayWrapKeys(_ g: SGGroup, me: String) -> Bool {
        guard g.memberUids.contains(me) else { return false }
        return g.ownerUid == me || g.adminUids.contains(me) || !g.memberUids.contains(g.ownerUid)
    }

    /// The paywall hint a moved group is made with: the feature's own gate when the mover has that plan, else 0 (the old
    /// group was paid for when it was made, and its members must not be locked out; CONTRACT "Review fixes").
    nonisolated static func moveGate(_ gate: Int, anyPlan: Bool, faith: Bool) -> Int {
        switch gate {
        case 1: return anyPlan ? 1 : 0
        case 2: return faith ? 2 : 0
        default: return gate
        }
    }

    /// Keeps `sgMove/{col}/groups/{id}` alive and current: every open pushes `exp` forward (TTL would otherwise remove it
    /// after 120 days, and the next member would start a second sealed group) and carries the current invite code. If the
    /// TTL already removed it, it is made again, pointing at this same group (CONTRACT "Review fixes").
    static func keepPointer(_ g: SGGroup, col: String, legacyId: String) async {
        let movePath = "sgMove/\(col)/groups/\(legacyId)"
        let existing: FSDoc?
        do { existing = try await Firestore.get(movePath) } catch { return }
        let now = Firestore.nowMs
        let fields: [String: FSValue] = ["code": .string(g.inviteCode), "at": .int(now), "exp": .timestamp(Firestore.expMs(moveTTL, from: now))]
        let w: FSWrite
        if let mv = existing {
            guard mv["to"].string == g.gid else { return }   // it points at another group: never move it
            w = .update(movePath, fields)
        } else {
            var f = fields; f["to"] = .string(g.gid)
            w = .set(movePath, f, mustNotExist: true)
        }
        try? await Firestore.commit([w])
    }

    // MARK: Legacy clean-up

    static func legacyCleared(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: "sgLegacyCleared.\(key)") }

    /// Before this member's own legacy items go: each one is kept on the phone (LegacyArchive) and, when the sealed
    /// group doesn't have it yet (written after the group moved, so the first mover couldn't copy it), posted there
    /// with its original time. Matched by author and original time. Returns false if the phone copy couldn't be saved.
    static func carryOwn(_ g: SGGroup, channel: [String], own: [(payload: [String: Any], archive: LegacyArchive.Entry)], ttl: TimeInterval) async -> Bool {
        guard !own.isEmpty else { return true }
        guard LegacyArchive.keep(own.map(\.archive)) else { return false }
        let present = await items(g, channel: channel, limit: 500)
        let have = Set(present.map { "\($0.from)|\($0["ot"].int)" })
        var batch: [FSWrite] = []
        for o in own {
            let from = o.payload["from"] as? String ?? "", ot = (o.payload["ot"] as? Int64) ?? Int64(o.payload["ot"] as? Int ?? 0)
            guard !have.contains("\(from)|\(ot)") else { continue }
            if let w = itemWrite(g, channel: channel, payload: o.payload, ttl: ttl, withToken: false) { batch.append(w.write) }
        }
        for chunk in stride(from: 0, to: batch.count, by: 400) { try? await Firestore.commit(Array(batch[chunk..<min(chunk + 400, batch.count)])) }
        return true
    }

    /// Deletes this member's own documents in a moved legacy group (once): [docs] are already filtered to theirs.
    static func deleteOwnLegacy(_ key: String, _ paths: [String]) async {
        let doneKey = "sgLegacyCleared.\(key)"
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        var ok = true
        for chunk in stride(from: 0, to: paths.count, by: 400) {
            if (try? await Firestore.commit(paths[chunk..<min(chunk + 400, paths.count)].map { FSWrite.delete($0) })) == nil { ok = false }
        }
        if ok { UserDefaults.standard.set(true, forKey: doneKey) }
    }

    /// Loads the sealed groups of [kind] and moves every legacy group in [col] this account is in. Returns the groups
    /// and the legacy docs still waiting to be let in. [copy] builds a legacy group's sealed copy; [mine] lists this
    /// member's own legacy documents to delete once moved.
    static func loadWithMoves(kind: String, col: String, copy: @escaping (FSDoc, String) async -> LegacyCopy,
                              mine: @escaping (FSDoc, String) async -> [String],
                              keep: ((FSDoc, String, SGGroup) async -> Bool)? = nil) async -> (groups: [SGGroup], waiting: [FSDoc]) {
        guard let uid = await AccountStore.shared.ensureUid() else { return ([], []) }
        var found = await self.mine(kind: kind)
        var wait: [FSDoc] = []
        let legacy = (try? await Firestore.query(col, filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 50)) ?? []
        for old in legacy {
            let movedKey = "sgMoved.\(col).\(old.id)"
            if let moved = UserDefaults.standard.string(forKey: movedKey), found.contains(where: { $0.gid == moved }) { continue }
            switch await move(col: col, legacyId: old.id, copy: { await copy(old, uid) }) {
            case .moved(let g):
                UserDefaults.standard.set(g.gid, forKey: movedKey)
                if !found.contains(where: { $0.gid == g.gid }) { found.append(g) }
                // Their own words are kept (phone and sealed group) before the plain copies go; if that fails, they wait.
                if !legacyCleared("\(col).\(old.id)"), let keep, !(await keep(old, uid, g)) { continue }
                await deleteOwnLegacy("\(col).\(old.id)", await mine(old, uid))
            case .waiting: wait.append(old)
            case .failed: break
            }
        }
        return (found, wait)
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
