import Foundation
import CryptoKit

/// The shared-document store behind groups, pairs, duels, Walk Safety, family growth and the Prayer Wall, after
/// local-only (owner decision 4; LOCAL-ONLY-CONTRACT 6; audit/local-only/RELAY-API.md).
///
/// The app's screens still read and write "documents" the way they did with Firestore (Firestore.get/query/commit),
/// but nothing goes to Google and nothing on HolySteps' server can be read: every write becomes an end-to-end
/// encrypted item in a relay mailbox, and every phone in the group rebuilds the same documents by applying the items in
/// the mailbox's order (a replica, kept sealed on this phone). There are no accounts: `memberUids` and the like hold
/// each phone's random member id, which never leaves a sealed item.
actor RelayDocs {
    static let shared = RelayDocs()

    // MARK: Scopes (RELAY-API.md "Scopes")

    /// Never sent anywhere: kept on this phone only (they used to describe the account on the server).
    static let localOnly: Set<String> = ["users", "publicProfiles", "consents", "deletionRequests", "trust", "trustDevices",
                                         "safetyDevices", "usage", "usageEvents", "supportCodes", "appProblems", "wallAuth",
                                         "testimonyOwners", "commentOwners", "testimonyPraying", "cupStandings", "meta"]
    /// One public mailbox per collection (readable by the operator, as the public Prayer Wall always was).
    static let publicCollections: Set<String> = ["testimonies", "duelQueue", "leagues", "liveRoomIndex"]
    /// Sealed to the moderation team's key and sent once: never kept in a mailbox anyone else reads.
    static let reportCollections: Set<String> = ["contentReports", "liveRoomReports"]
    /// Groups and pairs: a random secret made by the creator, shared only inside the invite.
    static let inviteGated: [String: Int] = ["sg": 50, "partnerLinks": 2, "accountabilityPairs": 2, "habitCircles": 50,
                                             "cycleCircles": 50, "readingGroups": 50, "faithLeagues": 50, "familyRelays": 50,
                                             "churches": 200, "safetyCircles": 50]
    /// The reader cap a scope's mailbox is opened with, and so part of its id: a group's 2, 50 or 200; 0 for every public one.
    static func cap(ofScope s: String) -> Int { kind(ofScope: s) == .group ? (inviteGated[collection(ofScope: s)] ?? 50) : 0 }
    /// The invite `type` → the collection of the group it opens.
    static let inviteTypes: [String: String] = ["sg": "sg", "habitCircle": "habitCircles", "faithLeague": "faithLeagues",
                                                "church": "churches", "accountabilityPair": "accountabilityPairs",
                                                "partnerLink": "partnerLinks", "cycleCircle": "cycleCircles",
                                                "familyRelay": "familyRelays", "readingGroup": "readingGroups",
                                                "safetyCircle": "safetyCircles"]

    enum Kind: String, Codable { case local, publicMode, group, report }

    /// The scope a document path belongs to ("sg/abc/items/x" → "sg/abc"; "testimonies/x" → "pub:testimonies").
    static func scope(of path: String) -> String? {
        let seg = path.split(separator: "/").map(String.init)
        guard let c = seg.first, !c.isEmpty else { return nil }
        if localOnly.contains(c) { return "local:" + c }
        if publicCollections.contains(c) { return "pub:" + c }
        if reportCollections.contains(c) { return "report:" + c }
        guard seg.count >= 2 else { return nil }
        return c + "/" + seg[1]
    }

    static func collection(ofScope s: String) -> String {
        if let i = s.firstIndex(of: ":") { return String(s[s.index(after: i)...]) }
        return String(s.split(separator: "/").first ?? "")
    }

    static func kind(ofScope s: String) -> Kind {
        if s.hasPrefix("local:") { return .local }
        if s.hasPrefix("report:") { return .report }
        if s.hasPrefix("pub:") { return .publicMode }
        return inviteGated[collection(ofScope: s)] != nil ? .group : .publicMode
    }

    /// The secret of a scope that needs none from an invite (public collections, invites, link ids).
    static func derivedSecret(_ s: String) -> String? {
        if s.hasPrefix("pub:") { return "holysteps-public-v1:" + collection(ofScope: s) }
        if s.hasPrefix("inviteCodes/") { return "invite:" + String(s.dropFirst("inviteCodes/".count)) }
        if kind(ofScope: s) == .publicMode { return "path:" + s }
        return nil
    }

    // MARK: State

    struct Info: Codable {
        var secret: String
        var joined = false
        var applied = 0
        /// A member waiting for a snapshot (joined a group mailbox, whose older items it can't see).
        var wanting = false
        var lastWant: Double = 0
        var lastPut: Double = 0
        var lastSnap: Double = 0
        var gone = false
    }

    private static let registryKey = "relay.scopes.v1"
    private static let seedKey = "relay.seed.v1"
    private var infos: [String: Info] = [:]
    private var replicas: [String: [String: [String: FSValue]]] = [:]
    private var lastSync: [String: Date] = [:]
    private var pendingSnaps: [String: [Int: [String: Any]]] = [:]
    private var bufferedOps: [String: [(seq: Int, item: [String: Any])]] = [:]
    /// Items from other phones applied since the last background check (for a generic local notification).
    private(set) var newFromOthers = 0
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.httpCookieAcceptPolicy = .never
        c.httpShouldSetCookies = false
        return URLSession(configuration: c)
    }()

    init() {
        if let d = UserDefaults.hs.data(forKey: Self.registryKey), let r = try? JSONDecoder().decode([String: Info].self, from: d) { infos = r }
    }

    private func saveRegistry() {
        if let d = try? JSONEncoder().encode(infos) { UserDefaults.hs.set(d, forKey: Self.registryKey) }
    }

    private var seed: Data {
        if let d = UserDefaults.hs.data(forKey: Self.seedKey), d.count == 32 { return d }
        let d = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        UserDefaults.hs.set(d, forKey: Self.seedKey)
        return d
    }

    private var me: String { UserDefaults.hs.string(forKey: "localMemberId") ?? "" }

    /// Registers a group's secret (from an invite or made by its creator). An existing one is kept.
    func register(scope s: String, secret: String) {
        guard infos[s] == nil || infos[s]?.gone == true else { return }
        infos[s] = Info(secret: secret)
        saveRegistry()
    }

    func secret(of s: String) -> String? { infos[s]?.secret ?? Self.derivedSecret(s) }

    func forget(scope s: String) async {
        if let info = infos[s], Self.kind(ofScope: s) == .group, info.joined {
            let c = RelayCrypto.caps(secret: info.secret, cap: Self.cap(ofScope: s))
            _ = await call("leave", ["mb": c.mb, "r": c.r, "rt": c.readerTag(seed: seed)])
        }
        infos[s] = nil
        replicas[s] = nil
        try? FileManager.default.removeItem(at: replicaURL(s))
        saveRegistry()
    }

    // MARK: Replica files (sealed on this phone with the background data key)

    private func replicaURL(_ s: String) -> URL {
        let lib = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let name = RelayCrypto.hex(Data(SHA256.hash(data: Data(s.utf8)))).prefix(32)
        return lib.appendingPathComponent("HolyStepsSealed/relay/\(name).hsr")
    }

    private func replica(_ s: String) -> [String: [String: FSValue]] {
        if let r = replicas[s] { return r }
        var out: [String: [String: FSValue]] = [:]
        if let key = SealedKeys.key(for: .bg), let data = try? Data(contentsOf: replicaURL(s)),
           let dict = SealedDefaults.open(data, key: key, .bg), let json = dict["docs"] as? Data,
           let docs = (try? JSONSerialization.jsonObject(with: json)) as? [String: [String: Any]] {
            for (p, f) in docs { out[p] = f.mapValues { FSValue.from($0) } }
        }
        replicas[s] = out
        return out
    }

    private func persist(_ s: String) {
        guard let docs = replicas[s], let key = SealedKeys.key(for: .bg) else { return }
        let json = docs.mapValues { $0.mapValues(\.json) }
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let sealed = SealedDefaults.seal(["docs": data], key: key, .bg) else { return }
        let url = replicaURL(s)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? sealed.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Who may use it

    /// Teen Mode and Kids Profiles have no relay (decision 8, contract 9a): only reading the public Prayer Wall.
    private func allowed(_ s: String, writing: Bool) -> Bool {
        if KidsMode.active { return false }
        if TeenProfile.isTeen { return !writing && s == "pub:testimonies" }
        return true
    }

    // MARK: Firestore-shaped API

    func get(_ path: String) async throws -> FSDoc? {
        guard let s = Self.scope(of: path) else { return nil }
        guard allowed(s, writing: false) else { throw FSError.notSignedIn }
        if Self.kind(ofScope: s) != .local { try await syncIfStale(s, wait: true) }
        guard let f = replica(s)[path], !RelayOps.expired(f, now: Firestore.nowMs) else { return nil }
        if path.hasPrefix("inviteCodes/") { adoptInvite(f) }
        return FSDoc(path: path, fields: f)
    }

    func query(_ collection: String, parent: String, filters: [Firestore.Filter], orderBy: String?, descending: Bool,
               thenBy: String?, thenDescending: Bool, limit: Int) async throws -> [FSDoc] {
        var scopes: [String] = []
        if !parent.isEmpty {
            guard let s = Self.scope(of: parent + "/" + collection + "/x") else { return [] }
            scopes = [s]
        } else if let s = Self.scope(of: collection + "/x"), s.contains(":") {
            scopes = [s]
        } else {
            scopes = infos.keys.filter { Self.collection(ofScope: $0) == collection && !(infos[$0]?.gone ?? false) }.sorted()
        }
        var out: [FSDoc] = []
        let prefix = parent.isEmpty ? collection + "/" : parent + "/" + collection + "/"
        let depth = prefix.split(separator: "/").count + 1
        for s in scopes {
            guard allowed(s, writing: false) else { if TeenProfile.isTeen || KidsMode.active { continue }; throw FSError.notSignedIn }
            if Self.kind(ofScope: s) != .local { try? await syncIfStale(s, wait: false) }
            let now = Firestore.nowMs
            // Like Firestore's TTL: a document past its `exp` is gone.
            for (p, f) in replica(s) where p.hasPrefix(prefix) && p.split(separator: "/").count == depth && !RelayOps.expired(f, now: now) {
                if filters.allSatisfy({ RelayQuery.matches(f, $0) }) { out.append(FSDoc(path: p, fields: f)) }
            }
        }
        return RelayQuery.sort(out, orderBy: orderBy, descending: descending, thenBy: thenBy, thenDescending: thenDescending, limit: limit)
    }

    func commit(_ writes: [FSWrite]) async throws {
        // Split by scope, keeping order (a batch spanning two mailboxes lands as one batch per mailbox).
        var order: [String] = []
        var byScope: [String: [FSWrite]] = [:]
        for w in writes {
            guard let s = Self.scope(of: RelayOps.path(of: w)) else { continue }
            if byScope[s] == nil { order.append(s) }
            byScope[s, default: []].append(w)
        }
        for s in order {
            guard allowed(s, writing: true) else { throw FSError.notSignedIn }
            var batch = byScope[s] ?? []
            switch Self.kind(ofScope: s) {
            case .local:
                var docs = replica(s)
                guard RelayOps.apply(batch.map(RelayOps.encode), to: &docs, at: Firestore.nowMs) else { throw FSError.denied }
                replicas[s] = docs
                persist(s)
            case .report:
                try await sendReports(batch)
            case .publicMode, .group:
                // A new group: its creator makes the secret. An invite carries the secret of the group it opens.
                if Self.kind(ofScope: s) == .group, infos[s] == nil { register(scope: s, secret: RelayCrypto.newSecret()) }
                batch = batch.map(embedInviteSecret)
                try await put(s, batch)
                // A new invite also carries the group as it is now, so whoever joins sees it at once.
                for case .set(let p, let f, _) in batch where p.hasPrefix("inviteCodes/") {
                    if let col = Self.inviteTypes[f["type"]?.string ?? ""], let t = f["targetId"]?.string, !t.isEmpty {
                        await putInviteSnapshot(group: col + "/" + t, code: String(p.dropFirst("inviteCodes/".count)))
                    }
                }
            }
        }
    }

    /// The group's documents without its posts (root, members, cards, keyring, state), for its invite's mailbox.
    private func inviteSnapshotDocs(_ group: String) -> [String: [String: Any]]? {
        var out: [String: [String: Any]] = [:]
        var size = 0
        for (p, f) in replica(group) where !p.contains("/items/") && !RelayOps.expired(f, now: Firestore.nowMs) {
            let j = RelayOps.fields(f)
            size += ((try? JSONSerialization.data(withJSONObject: j))?.count ?? 0) + p.utf8.count
            out[p] = j
        }
        return out.isEmpty || size > 58_000 ? nil : out
    }

    private func putInviteSnapshot(group: String, code: String) async {
        guard !code.isEmpty, let docs = inviteSnapshotDocs(group) else { return }
        let inv = "inviteCodes/" + code
        let caps = RelayCrypto.caps(secret: "invite:" + code, cap: Self.cap(ofScope: inv))
        let item: [String: Any] = ["t": "gsnap", "id": UUID().uuidString, "from": me, "at": Firestore.nowMs, "scope": group, "docs": docs]
        if await putItems(inv, caps: caps, [item]) != nil { infos[group]?.lastSnap = Date().timeIntervalSince1970; saveRegistry() }
    }

    private var inviteSnaps: [String: [String: [String: Any]]] = [:]

    // MARK: Invites carry the group's secret (only to someone who holds the code)

    private func embedInviteSecret(_ w: FSWrite) -> FSWrite {
        guard case .set(let p, var f, let x) = w, p.hasPrefix("inviteCodes/"),
              let col = Self.inviteTypes[f["type"]?.string ?? ""], let target = f["targetId"]?.string, !target.isEmpty else { return w }
        let s = col + "/" + target
        if infos[s] == nil, Self.inviteGated[col] != nil { register(scope: s, secret: RelayCrypto.newSecret()) }
        if let secret = infos[s]?.secret { f["_rs"] = .string(secret) }
        return .set(p, f, mustNotExist: x)
    }

    private func adoptInvite(_ f: [String: FSValue]) {
        guard let col = Self.inviteTypes[f["type"]?.string ?? ""], let target = f["targetId"]?.string, !target.isEmpty,
              let rs = f["_rs"]?.string, !rs.isEmpty else { return }
        let s = col + "/" + target
        register(scope: s, secret: rs)
        // Seen at once from the invite's copy; the exact state comes when a member answers this phone's "want".
        if replica(s).isEmpty, let docs = inviteSnaps[s] {
            replicas[s] = docs.mapValues { $0.mapValues { FSValue.from($0) } }
            persist(s)
        }
    }

    // MARK: Relay calls

    private func call(_ route: String, _ body: [String: Any]) async -> (code: Int, json: [String: Any])? {
        guard let url = URL(string: AppLinks.site + "/holysteps/api/v2/relay/" + route) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let ip = await Integrity.shared.current() { r.setValue(ip, forHTTPHeaderField: Integrity.header) }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await UsageEvents.watch(r, { try await session.data(for: r) }) else { ErrorCodes.record("relay_offline"); return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // Codes only, for the diagnostic summary (409 on open and 410 on a closed mailbox are normal answers).
        if code >= 500 || code == 401 || code == 403 || code == 429 || code == 413 { ErrorCodes.record("relay_\(route)_\(code)") }
        return (code, ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:])
    }

    private static func utcDay(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// Opens the mailbox (with the proof of work the server asks for). Returns 201 (made here), 409 (already there) or nil.
    private func open(_ s: String, caps: RelayCrypto.Caps) async -> Int? {
        let cap = Self.kind(ofScope: s) == .group ? (Self.inviteGated[Self.collection(ofScope: s)] ?? 50) : 0
        var bits = 20
        for _ in 0..<2 {
            let day = Self.utcDay()
            let pow = RelayCrypto.solvePow(mb: caps.mb, day: day, bits: bits)
            guard let r = await call("open", ["mb": caps.mb, "w": caps.w, "r": caps.r, "cap": cap, "day": day, "pow": pow]) else { return nil }
            if r.code == 201 || r.code == 409 { return r.code }
            if r.code == 403, let b = (r.json["bits"] as? NSNumber)?.intValue, b != bits, b <= 28 { bits = b; continue }
            return nil
        }
        return nil
    }

    /// Joins a group mailbox as a reader. A member that didn't make it waits for a snapshot from another member.
    private func join(_ s: String, caps: RelayCrypto.Caps, creator: Bool) async throws {
        guard var info = infos[s], !info.joined, Self.kind(ofScope: s) == .group else { return }
        guard let r = await call("join", ["mb": caps.mb, "r": caps.r, "rt": caps.readerTag(seed: seed)]) else { throw URLError(.notConnectedToInternet) }
        if r.code == 409 { throw FSError.denied }   // full
        guard r.code == 200 else { if r.code == 404 { return }; throw FSError.failed(r.code) }
        info.joined = true
        info.applied = (r.json["since"] as? NSNumber)?.intValue ?? 0
        info.wanting = !creator
        infos[s] = info
        saveRegistry()
        if info.wanting { await askForSnapshot(s, caps: caps) }
    }

    private func askForSnapshot(_ s: String, caps: RelayCrypto.Caps) async {
        guard var info = infos[s] else { return }
        info.lastWant = Date().timeIntervalSince1970
        infos[s] = info
        saveRegistry()
        let item: [String: Any] = ["t": "want", "id": UUID().uuidString, "from": me, "at": Firestore.nowMs]
        _ = await putItems(s, caps: caps, [item])
    }

    @discardableResult
    private func putItems(_ s: String, caps: RelayCrypto.Caps, _ items: [[String: Any]]) async -> [Int]? {
        var boxes: [[String: Any]] = []
        for it in items {
            guard let json = try? JSONSerialization.data(withJSONObject: it), let box = RelayCrypto.seal(json, caps: caps) else { return nil }
            boxes.append(["box": box, "ttl": 7 * 86400])
        }
        var seqs: [Int] = []
        var i = 0
        while i < boxes.count {
            let chunk = Array(boxes[i..<min(i + 16, boxes.count)])
            guard let r = await call("put", ["mb": caps.mb, "w": caps.w, "items": chunk]) else { return nil }
            guard r.code == 200 else { return nil }
            seqs += (r.json["seqs"] as? [NSNumber])?.map(\.intValue) ?? []
            i += 16
        }
        if var info = infos[s] { info.lastPut = Date().timeIntervalSince1970; infos[s] = info }
        return seqs
    }

    /// Puts one batch of writes, then reads the mailbox so this phone's replica includes it (and learns whether it held).
    private func put(_ s: String, _ batch: [FSWrite]) async throws {
        guard let secret = secret(of: s) else { throw FSError.denied }
        if infos[s] == nil { infos[s] = Info(secret: secret); saveRegistry() }
        let caps = RelayCrypto.caps(secret: secret, cap: Self.cap(ofScope: s))
        let encoded = batch.map(RelayOps.encode)
        let isGroup = Self.kind(ofScope: s) == .group
        // A group this phone is joining: become a reader first (a missing mailbox leaves it unjoined: a new group).
        if isGroup, !(infos[s]?.joined ?? false) { try await join(s, caps: caps, creator: false) }
        // A link's mailbox never read here yet: read it first, so the check below sees what's there.
        if !isGroup, lastSync[s] == nil { try? await sync(s, until: nil) }
        // Settle against what this phone knows first (the same rule every replica applies). A member still waiting for
        // its group's snapshot can't tell, so its batch goes and every replica decides.
        var probe = replica(s)
        if !(infos[s]?.wanting ?? false), !RelayOps.apply(encoded, to: &probe, at: Firestore.nowMs) { throw FSError.denied }
        let id = UUID().uuidString
        let item: [String: Any] = ["t": "ops", "id": id, "from": me, "at": Firestore.nowMs, "w": encoded]
        var seqs = await putItems(s, caps: caps, [item])
        if seqs == nil {
            // No mailbox yet (a new group, invite or challenge): open it, then put again. Only the phone that made the
            // mailbox starts with the full (empty) state; anyone else waits for a snapshot.
            guard let made = await open(s, caps: caps) else { throw URLError(.notConnectedToInternet) }
            if isGroup, !(infos[s]?.joined ?? false) { try await join(s, caps: caps, creator: made == 201) }
            seqs = await putItems(s, caps: caps, [item])
        }
        guard let seq = seqs?.first else { throw URLError(.notConnectedToInternet) }
        // Apply it (and anything before it) in mailbox order.
        try await sync(s, until: seq)
        if let rejected = rejectedItems[id] { rejectedItems[id] = nil; if rejected { throw FSError.denied } }
    }

    private var rejectedItems: [String: Bool] = [:]

    // MARK: Sync

    private func syncIfStale(_ s: String, wait: Bool) async throws {
        if let t = lastSync[s], Date().timeIntervalSince(t) < 15 { return }
        try await sync(s, until: nil)
        // A member waiting for its group: give another member a moment to answer.
        if wait, infos[s]?.wanting == true {
            for _ in 0..<8 where infos[s]?.wanting == true {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                try? await sync(s, until: nil)
            }
        }
    }

    /// Fetches and applies new items of one scope.
    func sync(_ s: String, until: Int? = nil) async throws {
        guard Self.kind(ofScope: s) == .group || Self.kind(ofScope: s) == .publicMode, let secret = secret(of: s) else { return }
        if infos[s] == nil { infos[s] = Info(secret: secret); saveRegistry() }
        let caps = RelayCrypto.caps(secret: secret, cap: Self.cap(ofScope: s))
        let isGroup = Self.kind(ofScope: s) == .group
        if isGroup, !(infos[s]?.joined ?? false) { try await join(s, caps: caps, creator: false) }
        if isGroup, !(infos[s]?.joined ?? false) { lastSync[s] = Date(); return }   // no mailbox (gone or never made)
        var docs = replica(s)
        var changed = false
        var maxSeq = infos[s]?.applied ?? 0
        var more = true
        while more {
            var body: [String: Any] = ["mb": caps.mb, "r": caps.r, "since": maxSeq]
            body["rt"] = caps.readerTag(seed: seed)
            guard let r = await call("get", body) else { throw URLError(.notConnectedToInternet) }
            if r.code == 404 { break }
            if r.code == 403, isGroup { infos[s]?.joined = false; saveRegistry(); break }
            guard r.code == 200 else { throw FSError.failed(r.code) }
            more = (r.json["more"] as? Bool) ?? false
            let items = (r.json["items"] as? [[String: Any]]) ?? []
            if items.isEmpty { more = false }
            for it in items {
                guard let seq = (it["seq"] as? NSNumber)?.intValue, seq > maxSeq else { continue }
                maxSeq = seq
                guard let box = it["box"] as? String, let json = RelayCrypto.open(box, caps: caps),
                      let item = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { continue }
                if handle(s, seq: seq, item: item, docs: &docs) { changed = true }
            }
            if let until, maxSeq >= until { more = false }
        }
        if infos[s] != nil { infos[s]?.applied = maxSeq }
        replicas[s] = docs
        if changed { persist(s) }
        saveRegistry()
        lastSync[s] = Date()
        if isGroup, maxSeq > 0 { _ = await call("ack", ["mb": caps.mb, "r": caps.r, "rt": caps.readerTag(seed: seed), "seq": maxSeq]) }
        await keepAlive(s, caps: caps)
        // A member who left (or was removed): stop reading it.
        if isGroup, !(infos[s]?.wanting ?? true), let root = docs[s], RelayOps.listsMembers(root), !RelayOps.lists(root, me) {
            await forget(scope: s)
        }
    }

    /// Applies one item. Returns whether the replica changed.
    private func handle(_ s: String, seq: Int, item: [String: Any], docs: inout [String: [String: FSValue]]) -> Bool {
        let from = item["from"] as? String ?? ""
        switch item["t"] as? String ?? "" {
        case "ops":
            let ops = item["w"] as? [[String: Any]] ?? []
            if infos[s]?.wanting == true { bufferedOps[s, default: []].append((seq, item)); return false }
            let ok = RelayOps.apply(ops, to: &docs, at: (item["at"] as? NSNumber)?.int64Value ?? Firestore.nowMs)
            if from == me, let id = item["id"] as? String { rejectedItems[id] = !ok }
            if from != me && ok { newFromOthers += 1 }
            return ok
        case "gsnap":
            if let scope = item["scope"] as? String, let docs = item["docs"] as? [String: [String: Any]] { inviteSnaps[scope] = docs }
            return false
        case "want":
            if from != me, !(infos[s]?.wanting ?? true) { wantedBy.insert(s) }
            return false
        case "snap":
            guard let id = item["id"] as? String, let part = (item["part"] as? NSNumber)?.intValue,
                  let parts = (item["parts"] as? NSNumber)?.intValue, parts > 0, parts <= 64 else { return false }
            pendingSnaps[id, default: [:]][part] = item
            guard pendingSnaps[id]?.count == parts, let upTo = (item["upTo"] as? NSNumber)?.intValue else { return false }
            let all = pendingSnaps.removeValue(forKey: id) ?? [:]
            // A waiting member (or a public mailbox reader with nothing yet) takes it; others already have the state.
            guard infos[s]?.wanting == true || (Self.kind(ofScope: s) == .publicMode && docs.isEmpty) || from == "" else { return false }
            var fresh: [String: [String: FSValue]] = [:]
            for (_, p) in all {
                for (path, f) in (p["docs"] as? [String: [String: Any]]) ?? [:] { fresh[path] = f.mapValues { FSValue.from($0) } }
            }
            for (bseq, b) in (bufferedOps.removeValue(forKey: s) ?? []) where bseq > upTo {
                _ = RelayOps.apply(b["w"] as? [[String: Any]] ?? [], to: &fresh, at: (b["at"] as? NSNumber)?.int64Value ?? Firestore.nowMs)
            }
            docs = fresh
            infos[s]?.wanting = false
            infos[s]?.lastSnap = Date().timeIntervalSince1970
            return true
        default:
            return false
        }
    }

    private var wantedBy: Set<String> = []

    /// Answers a waiting member with a snapshot, and re-puts one when the mailbox was quiet for 5 days (so its state
    /// outlives the 7-day item expiry).
    private func keepAlive(_ s: String, caps: RelayCrypto.Caps) async {
        guard let info = infos[s], !info.wanting else {
            if let info = infos[s], info.wanting, Date().timeIntervalSince1970 - info.lastWant > 600 { await askForSnapshot(s, caps: caps) }
            return
        }
        // Public collections (the Prayer Wall) are never kept alive: posts last 7 days at most (consent B4 v2).
        guard !s.hasPrefix("pub:") else { wantedBy.remove(s); return }
        let quiet = Date().timeIntervalSince1970 - max(info.lastPut, info.lastSnap) > 5 * 86400 + Double.random(in: 0...86400)
        // The invite's copy of the group: refreshed now and then by any member (it outlives the 7-day item limit).
        if Self.kind(ofScope: s) == .group, quiet, let code = replica(s)[s]?["inviteCode"]?.string, !code.isEmpty,
           !code.contains(" ") {
            let bare = code.split(separator: "-").count > 2 ? code.split(separator: "-").prefix(2).joined(separator: "-") : code
            await putInviteSnapshot(group: s, code: bare)
        }
        guard wantedBy.contains(s) || (quiet && !replica(s).isEmpty) else { return }
        wantedBy.remove(s)
        let items = RelayOps.snapshotItems(replica(s), upTo: info.applied, from: me)
        if await putItems(s, caps: caps, items) != nil { infos[s]?.lastSnap = Date().timeIntervalSince1970; saveRegistry() }
    }

    /// Every scope this phone follows (on opening the app and in the background). Returns how many items from others.
    func syncAll() async -> Int {
        guard !KidsMode.active, !TeenProfile.isTeen else { return 0 }
        newFromOthers = 0
        for s in infos.keys.sorted() where !(infos[s]?.gone ?? false) && Self.kind(ofScope: s) != .local && !s.hasPrefix("pub:") {
            try? await sync(s, until: nil)
        }
        return newFromOthers
    }

    // MARK: Reports (sealed to the moderation team)

    private func sendReports(_ batch: [FSWrite]) async throws {
        guard let url = URL(string: AppLinks.site + "/holysteps/api/v2/relay/admin-key"),
              let (data, _) = try? await session.data(from: url),
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let pubS = j["pub"] as? String,
              let pub = Data(base64Encoded: RelayOps.unB64url(pubS)) else { throw URLError(.notConnectedToInternet) }
        for w in batch {
            let report: [String: Any] = ["v": 1, "w": RelayOps.encode(w), "day": AppStore.dayKey()]
            guard let json = try? JSONSerialization.data(withJSONObject: report), let box = RelayCrypto.sealToAdmin(json, adminPub: pub),
                  let r = await call("report", ["box": box]), (200..<300).contains(r.code) else { throw URLError(.notConnectedToInternet) }
        }
    }

    // MARK: Erase

    /// Erase HolySteps on this phone / Teen sign-out: every replica and the list of scopes go (mailboxes are left).
    func eraseLocal() {
        for s in infos.keys { try? FileManager.default.removeItem(at: replicaURL(s)) }
        infos = [:]; replicas = [:]
        saveRegistry()
    }
}

/// One batch of writes as relay operations, and the rules every replica applies (RELAY-API.md "Item plaintext").
enum RelayOps {
    static func path(of w: FSWrite) -> String {
        switch w {
        case .set(let p, _, _), .update(let p, _, _, _, _, _), .delete(let p), .merge(let p, _), .createStamped(let p, _, _),
             .removeFromArray(let p, _, _): return p
        }
    }

    static func fields(_ f: [String: FSValue]) -> [String: Any] { f.mapValues(\.json) }

    static func encode(_ w: FSWrite) -> [String: Any] {
        switch w {
        case .set(let p, let f, let x): return ["o": "set", "p": p, "f": fields(f), "x": x]
        case .update(let p, let f, let inc, let uni, let rem, let del):
            return ["o": "upd", "p": p, "f": fields(f), "inc": inc.mapValues { NSNumber(value: $0) },
                    "uni": uni.mapValues { $0.map(\.json) }, "rem": rem.mapValues { $0.map(\.json) }, "del": del]
        case .delete(let p): return ["o": "del", "p": p]
        case .merge(let p, let f): return ["o": "mrg", "p": p, "f": fields(f)]
        case .createStamped(let p, let f, let st): return ["o": "cst", "p": p, "f": fields(f), "st": st]
        case .removeFromArray(let p, let field, let v): return ["o": "rfa", "p": p, "field": field, "v": v.map(\.json)]
        }
    }

    private static func decodeFields(_ any: Any?) -> [String: FSValue] {
        ((any as? [String: Any]) ?? [:]).mapValues { FSValue.from($0) }
    }

    /// Sets a field, following dotted paths into maps ("counts.amen").
    static func setField(_ doc: inout [String: FSValue], _ key: String, _ v: FSValue?) {
        let parts = key.split(separator: ".").map(String.init)
        guard parts.count > 1 else { doc[key] = v; return }
        var inner = doc[parts[0]]?.map ?? [:]
        setField(&inner, parts.dropFirst().joined(separator: "."), v)
        doc[parts[0]] = .map(inner)
    }

    static func getField(_ doc: [String: FSValue], _ key: String) -> FSValue? {
        let parts = key.split(separator: ".").map(String.init)
        guard parts.count > 1 else { return doc[key] }
        guard let inner = doc[parts[0]]?.map as [String: FSValue]? else { return nil }
        return getField(inner, parts.dropFirst().joined(separator: "."))
    }

    /// Applies a batch atomically: every operation or none (a precondition failed). Returns whether it held.
    static func apply(_ ops: [[String: Any]], to docs: inout [String: [String: FSValue]], at: Int64) -> Bool {
        var work = docs
        for op in ops {
            guard let p = op["p"] as? String else { return false }
            switch op["o"] as? String ?? "" {
            case "set":
                if (op["x"] as? Bool) == true, work[p] != nil { return false }
                work[p] = decodeFields(op["f"])
            case "cst":
                if work[p] != nil { return false }
                var f = decodeFields(op["f"])
                for k in (op["st"] as? [String]) ?? [] { f[k] = .int(at) }
                work[p] = f
            case "mrg":
                var d = work[p] ?? [:]
                for (k, v) in decodeFields(op["f"]) { setField(&d, k, v) }
                work[p] = d
            case "upd":
                guard var d = work[p] else { return false }
                for (k, v) in decodeFields(op["f"]) { setField(&d, k, v) }
                for (k, n) in (op["inc"] as? [String: Any]) ?? [:] {
                    let step = (n as? NSNumber)?.int64Value ?? 0
                    let cur = getField(d, k)
                    if case .double(let x)? = cur { setField(&d, k, .double(x + Double(step))) }
                    else { setField(&d, k, .int((cur?.int ?? 0) + step)) }
                }
                for (k, vals) in (op["uni"] as? [String: Any]) ?? [:] {
                    var arr = getField(d, k)?.array ?? []
                    for v in ((vals as? [Any]) ?? []).map({ FSValue.from($0) }) where !arr.contains(v) { arr.append(v) }
                    setField(&d, k, .array(arr))
                }
                for (k, vals) in (op["rem"] as? [String: Any]) ?? [:] {
                    let drop = ((vals as? [Any]) ?? []).map { FSValue.from($0) }
                    setField(&d, k, .array((getField(d, k)?.array ?? []).filter { !drop.contains($0) }))
                }
                for k in (op["del"] as? [String]) ?? [] where decodeFields(op["f"])[k] == nil { setField(&d, k, nil) }
                work[p] = d
            case "rfa":
                guard var d = work[p], let field = op["field"] as? String else { return false }
                let drop = ((op["v"] as? [Any]) ?? []).map { FSValue.from($0) }
                setField(&d, field, .array((getField(d, field)?.array ?? []).filter { !drop.contains($0) }))
                work[p] = d
            case "del":
                work[p] = nil
            default:
                return false
            }
        }
        docs = work
        return true
    }

    /// A document whose `exp` (a TTL time, ms) has passed.
    static func expired(_ f: [String: FSValue], now: Int64) -> Bool {
        guard let e = f["exp"] else { return false }
        let ms = e.int
        return ms > 0 && ms < now
    }

    /// Whether a group's top document lists its members, and whether `id` is one of them.
    static func listsMembers(_ d: [String: FSValue]) -> Bool { d["memberUids"] != nil || d["uids"] != nil }
    static func lists(_ d: [String: FSValue], _ id: String) -> Bool {
        let all = (d["memberUids"]?.array ?? []) + (d["uids"]?.array ?? [])
        return all.contains(.string(id)) || d["ownerUid"]?.string == id || d["partnerUid"]?.string == id
    }

    /// A replica as snapshot items of at most ~60 KB of JSON each.
    static func snapshotItems(_ docs: [String: [String: FSValue]], upTo: Int, from: String) -> [[String: Any]] {
        let id = UUID().uuidString
        var parts: [[String: [String: Any]]] = [[:]]
        var size = 0
        for (p, f) in docs.sorted(by: { $0.key < $1.key }) {
            let j = fields(f)
            let n = ((try? JSONSerialization.data(withJSONObject: j))?.count ?? 0) + p.utf8.count + 8
            if size + n > 58_000, !(parts.last ?? [:]).isEmpty { parts.append([:]); size = 0 }
            parts[parts.count - 1][p] = j
            size += n
        }
        return parts.enumerated().map { i, d in
            ["t": "snap", "id": id, "from": from, "at": Firestore.nowMs, "upTo": upTo, "part": i, "parts": parts.count, "docs": d]
        }
    }

    static func unB64url(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        return t
    }
}

/// Firestore query rules applied to a replica (filters, order, limit).
enum RelayQuery {
    static func compare(_ a: FSValue, _ b: FSValue) -> Int {
        switch (a, b) {
        case (.string(let x), .string(let y)): return x < y ? -1 : (x == y ? 0 : 1)
        case (.bool(let x), .bool(let y)): return x == y ? 0 : (x ? 1 : -1)
        default:
            let x = a.double, y = b.double
            return x < y ? -1 : (x == y ? 0 : 1)
        }
    }

    static func matches(_ f: [String: FSValue], _ filter: Firestore.Filter) -> Bool {
        let v = RelayOps.getField(f, filter.field)
        switch filter.op {
        case "EQUAL": return v == filter.value || (v != nil && compare(v!, filter.value) == 0 && sameKind(v!, filter.value))
        case "NOT_EQUAL": return v != nil && v != filter.value
        case "ARRAY_CONTAINS": return v?.array.contains(filter.value) ?? false
        case "ARRAY_CONTAINS_ANY": return !(Set((v?.array ?? []).map(\.json.description)).isDisjoint(with: filter.value.array.map(\.json.description)))
        case "IN": return v.map { filter.value.array.contains($0) } ?? false
        case "LESS_THAN": return v.map { sameKind($0, filter.value) && compare($0, filter.value) < 0 } ?? false
        case "LESS_THAN_OR_EQUAL": return v.map { sameKind($0, filter.value) && compare($0, filter.value) <= 0 } ?? false
        case "GREATER_THAN": return v.map { sameKind($0, filter.value) && compare($0, filter.value) > 0 } ?? false
        case "GREATER_THAN_OR_EQUAL": return v.map { sameKind($0, filter.value) && compare($0, filter.value) >= 0 } ?? false
        default: return false
        }
    }

    /// Numbers (int, double, timestamp) compare with each other; strings with strings; bools with bools.
    static func sameKind(_ a: FSValue, _ b: FSValue) -> Bool {
        func k(_ v: FSValue) -> Int {
            switch v { case .string: 1; case .bool: 2; case .int, .double, .timestamp: 3; default: 0 }
        }
        return k(a) == k(b)
    }

    static func sort(_ docs: [FSDoc], orderBy: String?, descending: Bool, thenBy: String?, thenDescending: Bool, limit: Int) -> [FSDoc] {
        var out = docs
        if let orderBy {
            // Like Firestore, a document without the ordering field is left out.
            out = out.filter { RelayOps.getField($0.fields, orderBy) != nil }
            out.sort { a, b in
                let c = compare(RelayOps.getField(a.fields, orderBy) ?? .null, RelayOps.getField(b.fields, orderBy) ?? .null)
                if c != 0 { return descending ? c > 0 : c < 0 }
                if let thenBy {
                    let d = compare(RelayOps.getField(a.fields, thenBy) ?? .null, RelayOps.getField(b.fields, thenBy) ?? .null)
                    if d != 0 { return thenDescending ? d > 0 : d < 0 }
                }
                return a.path < b.path
            }
        } else {
            out.sort { $0.path < $1.path }
        }
        return Array(out.prefix(max(0, limit)))
    }
}
