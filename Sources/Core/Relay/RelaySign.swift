import Foundation
import CryptoKit

/// Signed group messages (RELAY-API.md "Message types v1 / signing"; SECURITY-REVIEW finding 1; Android RelaySign.kt).
///  - Member id = hex(SHA256(65-byte uncompressed P-256 point))[0:20]: a message's `from` is its signer's key.
///  - Envelope (the sealed item's plaintext): {"v":1,"m":"<message JSON text>","k":"<pub, std base64>","s":"<raw r‖s, base64url>"}.
///  - Signature: ECDSA P-256 SHA-256 over UTF8("hs-relay-sig-v1|" + mb + "|" + m).
/// An unsigned or badly signed item is dropped; there is no unsigned fallback.
enum RelaySign {
    static let prefix = "hs-relay-sig-v1"

    enum Result: Equatable {
        case ok(String, String)        // the message text, the signer's pub
        case bad(String)               // unsigned, bad_signature, id_mismatch, card_pub_mismatch
        static func == (a: Result, b: Result) -> Bool {
            switch (a, b) { case (.ok(let x, let y), .ok(let u, let v)): return x == u && y == v; case (.bad(let x), .bad(let y)): return x == y; default: return false }
        }
    }

    static func raw(_ pub: String) -> Data? {
        guard let d = Data(base64Encoded: pub), d.count == 65, d.first == 4 else { return nil }
        return d
    }

    /// The member id for a public key (standard base64 of the 65-byte point), or nil when it isn't one.
    static func idOf(_ pub: String) -> String? {
        raw(pub).map { String(RelayCrypto.hex(Data(SHA256.hash(data: $0))).prefix(20)) }
    }

    /// True when [pub] is a real P-256 point whose hash is [id] (a "verified card").
    static func verifiedCard(_ id: String, _ pub: String?) -> Bool {
        guard let pub, let r = raw(pub), idOf(pub) == id else { return false }
        return (try? P256.Signing.PublicKey(x963Representation: r)) != nil
    }

    static func input(_ mb: String, _ m: String) -> Data { Data("\(prefix)|\(mb)|\(m)".utf8) }

    static func b64url(_ d: Data) -> String { RelayCrypto.b64url(d) }
    static func fromB64url(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }

    /// The envelope for [msg] put in mailbox [mb], signed with [key].
    static func sign(_ key: P256.Signing.PrivateKey, mb: String, msg: RelayJSON) -> RelayJSON? {
        guard let d = try? JSONSerialization.data(withJSONObject: msg), let m = String(data: d, encoding: .utf8),
              let sig = try? key.signature(for: input(mb, m)) else { return nil }
        return ["v": 1, "m": m, "k": key.publicKey.x963Representation.base64EncodedString(), "s": b64url(sig.rawRepresentation)]
    }

    /// Checks an item's plaintext in the order the spec gives.
    static func open(mb: String, env: RelayJSON) -> Result {
        guard RJ.int(env["v"]) == 1, let m = env["m"] as? String, let k = env["k"] as? String, let s = env["s"] as? String else { return .bad("unsigned") }
        guard let r = raw(k), let pub = try? P256.Signing.PublicKey(x963Representation: r),
              let sigRaw = fromB64url(s), sigRaw.count == 64,
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: sigRaw),
              pub.isValidSignature(sig, for: input(mb, m)) else { return .bad("bad_signature") }
        guard let msg = RJ.parse(Data(m.utf8)) else { return .bad("bad_signature") }
        if RJ.str(msg["from"]) != idOf(k) { return .bad("id_mismatch") }
        if RJ.str(msg["t"]) == "card" && RJ.str(msg["pub"]) != k { return .bad("card_pub_mismatch") }
        return .ok(m, k)
    }

    /// The message of a verified envelope, or nil.
    static func verified(mb: String, env: RelayJSON) -> RelayJSON? {
        if case .ok(let m, _) = open(mb: mb, env: env) { return RJ.parse(Data(m.utf8)) }
        return nil
    }

    // MARK: This phone's identity

    /// This phone's identity key for signing: the same P-256 scalar as its key-agreement key (SGKeys.identityKey), so
    /// the card's `pub` is both the key rekeys are wrapped to and the key that signs. Nil while the Keychain can't be read.
    static var signingKey: P256.Signing.PrivateKey? {
        SGKeys.identityKey().flatMap { try? P256.Signing.PrivateKey(rawRepresentation: $0.rawRepresentation) }
    }
    static var myPub: String? { SGKeys.identityKey().map(SGCrypto.publicKeyB64) }
    /// This phone's member id in every group: the hash of its identity key.
    static var myId: String? { myPub.flatMap(idOf) }
}

/// Board author caps (RELAY-API.md "Boards v1 / author cap"; Android BoardCap). H(s) = hex(SHA256(UTF8(s))). The author
/// keeps cap0 (sealed); version k of an item carries ah = H^(N-k)(cap0). Readers hold the last ah and accept a new one
/// only if hashing it 1..WINDOW times gives the held one.
enum BoardCap {
    static let n = 1024
    static let window = 512

    struct Version: Equatable { let ah: String; let k: Int; let n: Int; let unputAc: String }

    static func h(_ s: String) -> String { RelayCrypto.hex(Data(SHA256.hash(data: Data(s.utf8)))) }
    static func hn(_ s: String, _ times: Int) -> String { var x = s; for _ in 0..<max(0, times) { x = h(x) }; return x }

    /// True when [proof] walks up to [held] in 1..window steps. Nothing held: nothing to prove.
    static func accepts(held: String, proof: String) -> Bool {
        if held.isEmpty { return true }
        if proof.isEmpty { return false }
        var x = proof
        for _ in 0..<window { x = h(x); if x == held { return true } }
        return false
    }

    static func version(cap0: String, n: Int, k: Int) -> Version {
        Version(ah: hn(cap0, n - k), k: k, n: n, unputAc: n - k - 1 >= 0 ? hn(cap0, n - k - 1) : "")
    }

    private static func key(_ board: String, _ id: String) -> String { "bcap.\(board)|\(id)" }
    static func has(_ board: String, _ id: String) -> Bool { UserDefaults.hs.dictionary(forKey: key(board, id)) != nil }

    /// Sets up a cap for an item that already published H^n(cap0) another way (older posts: n = 1, cap0 = the token).
    static func adopt(_ board: String, _ id: String, cap0: String, n: Int) {
        if !has(board, id) { UserDefaults.hs.set(["c": cap0, "n": n, "k": 0], forKey: key(board, id)) }
    }

    /// The next version of this phone's item (the first makes the cap); nil when used up, or [mustExist] and none.
    static func next(_ board: String, _ id: String, n: Int = BoardCap.n, mustExist: Bool = false) -> Version? {
        var o = UserDefaults.hs.dictionary(forKey: key(board, id))
        if o == nil {
            if mustExist { return nil }
            var b = [UInt8](repeating: 0, count: 32); _ = SecRandomCopyBytes(kSecRandomDefault, 32, &b)
            o = ["c": RelayCrypto.hex(Data(b)), "n": n, "k": -1]
        }
        guard var cur = o, let c = cur["c"] as? String else { return nil }
        let total = RJ.int(cur["n"]), k = RJ.int(cur["k"], -1) + 1
        guard k <= total else { return nil }
        cur["k"] = k
        UserDefaults.hs.set(cur, forKey: key(board, id))
        return version(cap0: c, n: total, k: k)
    }

    static func rememberSeq(_ board: String, _ id: String, seq: Int64, ac: String) {
        guard !ac.isEmpty, var o = UserDefaults.hs.dictionary(forKey: key(board, id)) else { return }
        var s = (o["s"] as? [[Any]]) ?? []
        s.append([NSNumber(value: seq), ac])
        o["s"] = Array(s.suffix(64))
        UserDefaults.hs.set(o, forKey: key(board, id))
    }

    static func seqs(_ board: String, _ id: String) -> [(seq: Int64, ac: String)] {
        ((UserDefaults.hs.dictionary(forKey: key(board, id))?["s"] as? [[Any]]) ?? []).compactMap { a in
            a.count == 2 ? (RJ.long(a[0]), RJ.str(a[1])) : nil
        }
    }

    static func forget(_ board: String, _ id: String) { UserDefaults.hs.removeObject(forKey: key(board, id)) }
}
