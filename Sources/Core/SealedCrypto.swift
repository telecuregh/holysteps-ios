import Foundation
import CryptoKit

/// The crypto of the subpoena-free contract (CONTRACT.md sections 1, 2.3, 2.4), the same bytes as Android's PairCrypto
/// and Vault so an iPhone and an Android phone read each other's boxes. Nothing here talks to a server.
///
///  - Group key for epoch `kid`: PairCrypto.key(secret, "sg/{gid}@{kid}"); Walk Safety: PairCrypto.key(secret, "safety/{cid}@{kid}").
///  - Opaque ids and channel tags: PairCrypto.tag(PairCrypto.key(tagSeed, gid), labels joined by "|"), 12 hex characters.
///  - Boxes: PairCrypto.seal ("HSV" 1 ‖ nonce ‖ ciphertext ‖ tag, AES-256-GCM), the AAD (context) is the document path.
///  - Author token: 32 random bytes as base64url without padding (43 characters); the server keeps only its SHA-256 hex.
///  - Key rotation: P-256 ECDH. wrapKey = HMAC-SHA256(key: SHA-256("holysteps-wrap-v1|" ‖ shared secret bytes),
///    message: "wrap|{gid}|{kid}|{uid}"), the box under it holds {"s": newSecret}.
enum SGCrypto {
    static let version: Int64 = 2

    static func groupKey(secret: String, gid: String, kid: Int) -> SymmetricKey {
        PairCrypto.key(secret, docId: "sg/\(gid)@\(kid)")
    }
    static func safetyKey(secret: String, cid: String, kid: Int) -> SymmetricKey {
        PairCrypto.key(secret, docId: "safety/\(cid)@\(kid)")
    }
    static func tag(tagSeed: String, gid: String, _ labels: [String]) -> String {
        PairCrypto.tag(PairCrypto.key(tagSeed, docId: gid), labels.joined(separator: "|"))
    }

    // MARK: Author token (Prayer Wall, group items)

    static func newAuthorToken() -> String {
        var b = [UInt8](repeating: 0, count: 32)
        for i in b.indices { b[i] = UInt8.random(in: 0...255) }
        return base64url(Data(b))
    }
    static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    /// `ah`: lowercase hex SHA-256 of the token's UTF-8 bytes (64 characters).
    static func authorHash(_ token: String) -> String { hex(Data(SHA256.hash(data: Data(token.utf8)))) }
    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }

    // MARK: Key rotation (ECDH P-256)

    /// base64 of the uncompressed public key (65 bytes, 88 characters).
    static func publicKeyB64(_ k: P256.KeyAgreement.PrivateKey) -> String { k.publicKey.x963Representation.base64EncodedString() }

    static func publicKey(_ b64: String) -> P256.KeyAgreement.PublicKey? {
        guard let d = Data(base64Encoded: b64), d.count == 65 else { return nil }
        return try? P256.KeyAgreement.PublicKey(x963Representation: d)
    }

    /// The key a rotation's box for [uid] is sealed with. [scope] is the group id (or the safety circle id).
    static func wrapKey(mine: P256.KeyAgreement.PrivateKey, theirs: P256.KeyAgreement.PublicKey,
                        scope: String, kid: Int, uid: String) -> SymmetricKey? {
        guard let shared = try? mine.sharedSecretFromKeyAgreement(with: theirs) else { return nil }
        let raw = shared.withUnsafeBytes { Data($0) }
        return wrapKey(shared: raw, scope: scope, kid: kid, uid: uid)
    }
    static func wrapKey(shared: Data, scope: String, kid: Int, uid: String) -> SymmetricKey {
        let root = Data(SHA256.hash(data: Data("holysteps-wrap-v1|".utf8) + shared))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("wrap|\(scope)|\(kid)|\(uid)".utf8), using: SymmetricKey(data: root))
        return SymmetricKey(data: Data(mac))
    }

    // MARK: Envelope

    /// The sealed fields every v2 document carries: {v, kid, box, at, exp}. Nil if the payload can't be sealed.
    static func envelope(key: SymmetricKey, kid: Int, payload: [String: Any], path: String, ttl: TimeInterval,
                         now: Int64 = Firestore.nowMs) -> [String: FSValue]? {
        guard let box = PairCrypto.seal(key, payload, context: path) else { return nil }
        return ["v": .int(version), "kid": .int(Int64(kid)), "box": .string(box), "at": .int(now),
                "exp": .timestamp(Firestore.expMs(ttl, from: now))]
    }

    static func open(key: SymmetricKey, doc: FSDoc, context: String? = nil) -> [String: Any]? {
        PairCrypto.open(key, doc["box"].string, context: context ?? doc.path)
    }

    /// True once [exp] (ms) has passed: TTL deletion can lag a day, so readers skip expired documents themselves.
    static func expired(_ doc: FSDoc, now: Int64 = Firestore.nowMs) -> Bool {
        let e = doc["exp"].int
        return e > 0 && e < now
    }

    static func days(_ n: Double) -> TimeInterval { n * 86_400 }
}

/// What a sealed invite carries. Links: https://holysteps.org/join#c=CODE&g=GID&k=SECRET&e=KID (iOS puts everything
/// after "#", which no server or log sees); `?c=CODE#g=…&k=…&e=…` from Android is read too. Typed: CODE-SECRET.
struct SGInvite: Equatable {
    let code: String
    let secret: String
    var gid: String? = nil
    var kid: Int? = nil

    /// The typed form, which is also what the app passes around inside (InviteInbox, the join fields).
    var typed: String { PairCrypto.invite(code, secret) }

    /// Only sealed-group prefixes (partner and accountability invites keep their own PairCrypto form).
    static let prefixes = ["CIRCLE", "HABIT", "FRIEND", "READ", "FAITH", "RELAY", "CHURCH"]
    /// 26-character secrets (relay groups, 130 bits, both platforms) and older 16-character ones.
    static let pattern = "^((?:" + prefixes.joined(separator: "|") + ")-[A-Z2-9]{10})-?([A-Z2-9]{26}|[A-Z2-9]{16})$"

    /// From a link or a typed code. Nil for a code without a secret (an older group's invite).
    static func parse(_ input: String) -> SGInvite? {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let url = URL(string: t), url.scheme != nil {
            let items = fragmentAndQuery(url)
            guard let c = items["c"] ?? items["code"], let k = items["k"] else {
                return (items["c"] ?? items["code"]).flatMap { parse($0) }
            }
            guard let base = typedParts(c + "-" + k) else { return nil }
            let gid = items["g"].flatMap { $0.range(of: "^[A-Za-z0-9]{20}$", options: .regularExpression) != nil ? $0 : nil }
            return SGInvite(code: base.code, secret: base.secret, gid: gid, kid: items["e"].flatMap(Int.init))
        }
        guard let p = typedParts(t) else { return nil }
        return SGInvite(code: p.code, secret: p.secret)
    }

    private static func typedParts(_ s: String) -> (code: String, secret: String)? {
        let clean = String(s.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "-" })
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
              let a = Range(m.range(at: 1), in: clean), let b = Range(m.range(at: 2), in: clean) else { return nil }
        return (String(clean[a]), String(clean[b]))
    }

    /// The fragment's and the query's name=value pairs (the fragment wins).
    static func fragmentAndQuery(_ url: URL) -> [String: String] {
        var out: [String: String] = [:]
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        for i in comps?.queryItems ?? [] { if let v = i.value, !v.isEmpty { out[i.name.lowercased()] = v } }
        if let frag = comps?.percentEncodedFragment, !frag.isEmpty {
            var f = URLComponents(); f.percentEncodedQuery = frag
            for i in f.queryItems ?? [] { if let v = i.value, !v.isEmpty { out[i.name.lowercased()] = v } }
        }
        return out
    }

    /// The link to share (QR codes hold it too).
    func url(base: String = InviteLinks.base) -> URL {
        var f = URLComponents()
        var items = [URLQueryItem(name: "c", value: code)]
        if let gid { items.append(URLQueryItem(name: "g", value: gid)) }
        items.append(URLQueryItem(name: "k", value: secret))
        if let kid { items.append(URLQueryItem(name: "e", value: String(kid))) }
        f.queryItems = items
        return URL(string: base + "#" + (f.percentEncodedQuery ?? "")) ?? URL(string: base)!
    }
}

/// The Keychain for sealed-group keys and author tokens. Simulator builds made without signing (CI's test runs) carry no
/// Keychain entitlement, so nothing can be kept there: only on the simulator, and only when the Keychain refuses for that
/// reason, the value is kept in memory for the run (as SecureStore does with its key), so sealed groups still work in
/// tests. An iPhone always uses the Keychain and never this.
enum SealedKeychain {
    #if targetEnvironment(simulator)
    private static var runOnly: [String: String] = [:]
    private static let lock = NSLock()
    private static var keychainWorks: Bool {
        let probe = "sealedKeychainProbe"
        Keychain.set("1", for: probe)
        defer { Keychain.set(nil, for: probe) }
        return Keychain.get(probe) == "1"
    }
    private static let usable = keychainWorks
    #endif

    static func get(_ key: String) -> String? {
        #if targetEnvironment(simulator)
        if !usable { lock.lock(); defer { lock.unlock() }; return runOnly[key] }
        #endif
        return Keychain.get(key)
    }
    static func set(_ value: String?, for key: String) {
        #if targetEnvironment(simulator)
        if !usable { lock.lock(); runOnly[key] = value; lock.unlock(); return }
        #endif
        Keychain.set(value, for: key)
    }
}

/// The phone's own keys for sealed groups and safety circles, in the Keychain ("this device only"; Backup carries them
/// in the encrypted backup, Backup.isPairingItem). One item per group: {tagSeed, epochs {kid: secret}}.
enum SGKeys {
    struct Keyset: Codable, Equatable {
        var tagSeed: String = ""
        var epochs: [String: String] = [:]
        func secret(_ kid: Int) -> String? { epochs[String(kid)] }
        var newest: (kid: Int, secret: String)? {
            epochs.compactMap { k, v in Int(k).map { ($0, v) } }.max { $0.0 < $1.0 }.map { (kid: $0.0, secret: $0.1) }
        }
    }

    static let prefix = "sgKeys."
    static let deviceKeyName = "sgDeviceKey"

    static func get(_ scope: String) -> Keyset? {
        guard let s = SealedKeychain.get(prefix + scope), let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Keyset.self, from: d)
    }
    static func put(_ scope: String, _ k: Keyset) {
        guard let d = try? JSONEncoder().encode(k), let s = String(data: d, encoding: .utf8) else { return }
        SealedKeychain.set(s, for: prefix + scope)
    }
    static func addEpoch(_ scope: String, kid: Int, secret: String) {
        var k = get(scope) ?? Keyset()
        k.epochs[String(kid)] = secret
        put(scope, k)
    }
    static func setTagSeed(_ scope: String, _ seed: String) {
        var k = get(scope) ?? Keyset()
        guard k.tagSeed != seed, !seed.isEmpty else { return }
        k.tagSeed = seed
        put(scope, k)
    }
    static func remove(_ scope: String) { SealedKeychain.set(nil, for: prefix + scope) }

    /// This phone's P-256 key for receiving new group keys after a rotation (made once, kept in the backup).
    /// The phone's identity key (its member id is this key's hash, RelaySign). Never replaced once made: when the
    /// Keychain can't be read right now (locked, a Keychain error), nil, so the phone never silently becomes someone else.
    static let identityMadeKey = "hs.identityMade"
    static func identityKey() -> P256.KeyAgreement.PrivateKey? {
        if let s = SealedKeychain.get(deviceKeyName), let d = Data(base64Encoded: s),
           let k = try? P256.KeyAgreement.PrivateKey(rawRepresentation: d) {
            if !UserDefaults.hs.bool(forKey: identityMadeKey) { UserDefaults.hs.set(true, forKey: identityMadeKey) }
            return k
        }
        if UserDefaults.hs.bool(forKey: identityMadeKey) { return nil }
        let k = P256.KeyAgreement.PrivateKey()
        SealedKeychain.set(k.rawRepresentation.base64EncodedString(), for: deviceKeyName)
        guard SealedKeychain.get(deviceKeyName) != nil else { return nil }   // couldn't be kept: not used
        UserDefaults.hs.set(true, forKey: identityMadeKey)
        return k
    }

    /// The identity key, or (only while the Keychain can't be read) a one-off key that is never saved: whatever it
    /// opens or signs simply doesn't count, and the real key is untouched.
    static func deviceKey() -> P256.KeyAgreement.PrivateKey { identityKey() ?? P256.KeyAgreement.PrivateKey() }
}

/// Author tokens (CONTRACT 2.4) by document path, kept on the phone (Keychain, carried by the encrypted backup). The
/// server only ever sees the SHA-256 of a token; the token itself proves "I wrote this" to delete or edit it.
enum AuthorTokens {
    static let keyName = "authorTokens"
    private static func all() -> [String: String] {
        guard let s = SealedKeychain.get(keyName), let d = s.data(using: .utf8),
              let m = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return m
    }
    private static func save(_ m: [String: String]) {
        guard let d = try? JSONSerialization.data(withJSONObject: m), let s = String(data: d, encoding: .utf8) else { return }
        SealedKeychain.set(s, for: keyName)
    }
    /// A new token for [path]: returns the token and its hash (`ah`).
    static func make(for path: String) -> (token: String, ah: String) {
        let t = SGCrypto.newAuthorToken()
        var m = all(); m[path] = t; save(m)
        return (t, SGCrypto.authorHash(t))
    }
    static func token(for path: String) -> String? { all()[path] }
    static func forget(_ path: String) { var m = all(); m.removeValue(forKey: path); save(m) }
    /// Whether this phone wrote the document whose `ah` is [ah].
    static func isMine(path: String, ah: String) -> Bool {
        guard !ah.isEmpty, let t = token(for: path) else { return false }
        return SGCrypto.authorHash(t) == ah
    }
}
