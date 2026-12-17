import Foundation
import CryptoKit

/// Key derivations and the sealed box of the end-to-end encrypted relay (audit/local-only/RELAY-API.md, shared with
/// Android). The server sees only hashes of `mb`, `w`, `r` and `rt`, and boxes it cannot open.
enum RelayCrypto {
    static let salt = Data("holysteps-relay-v1".utf8)
    static let magic: [UInt8] = [0x48, 0x53, 0x56, 0x01]   // "HSV" 1
    static let buckets = [1024, 2048, 4096, 8192, 16384, 32768, 65536]
    static let overhead = 32                                  // magic 4 + nonce 12 + tag 16
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    /// K(secret, label) = HKDF-SHA256(UTF8(secret), salt "holysteps-relay-v1", info label, 32 bytes).
    static func k(_ secret: String, _ label: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(secret.utf8)), salt: salt,
                               info: Data(label.utf8), outputByteCount: 32)
    }

    static func mac(_ key: SymmetricKey, _ label: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(label.utf8), using: key))
    }

    static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
    static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// 26 characters of the 32-letter alphabet (130 bits), for a new scope secret.
    static func newSecret() -> String {
        var g = SystemRandomNumberGenerator()
        return String((0..<26).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &g)] })
    }

    struct Caps: Equatable {
        let mb: String, w: String, r: String, sealKey: SymmetricKey, kg: SymmetricKey
        /// The reader cap the mailbox id is bound to (0 = a public board; groups 2, 50 or 200).
        var cap = 0
        static func == (a: Caps, b: Caps) -> Bool { a.mb == b.mb && a.w == b.w && a.r == b.r }
        func readerTag(seed: Data) -> String {
            RelayCrypto.b64url(Data(HMAC<SHA256>.authenticationCode(for: Data("reader|".utf8) + seed, using: kg)))
        }
    }

    /// The mailbox id the server knows (relayCore.ts mbFor): hex(SHA256("hs-mb-v1|cap|w|r|ch"))[0:32], ch = "" for
    /// every mailbox a member can compute from an invite (the owner's close cap `oc` is not part of the id).
    static func mailboxId(cap: Int, w: String, r: String) -> String {
        String(hex(Data(SHA256.hash(data: Data("hs-mb-v1|\(cap)|\(w)|\(r)|".utf8)))).prefix(32))
    }

    /// [cap]: the mailbox's reader cap (0 public; 2, 50 or 200 for groups); every member must use the same one.
    static func caps(secret: String, epoch: Int = 0, cap: Int = 0) -> Caps {
        let kg = k(secret, "relay/g@\(epoch)")
        let w = b64url(mac(kg, "write")), r = b64url(mac(kg, "read"))
        return Caps(mb: mailboxId(cap: cap, w: w, r: r), w: w, r: r, sealKey: SymmetricKey(data: mac(kg, "seal")), kg: kg, cap: cap)
    }

    /// The Dec 15 id, hex(HMAC(Kg, "mbox"))[0:32], which the server no longer opens: only the old vectors use it.
    static func legacyCaps(secret: String, epoch: Int = 0) -> Caps {
        let c = caps(secret: secret, epoch: epoch)
        return Caps(mb: String(hex(mac(c.kg, "mbox")).prefix(32)), w: c.w, r: c.r, sealKey: c.sealKey, kg: c.kg)
    }

    /// A new owner close cap: 32 random bytes, base64url (43 characters). Never derived from the group secret.
    static func newCloseCap() -> String {
        var b = [UInt8](repeating: 0, count: 32); _ = SecRandomCopyBytes(kSecRandomDefault, 32, &b)
        return b64url(Data(b))
    }

    /// The smallest bucket a JSON body of `n` bytes fits in, or nil when it's too big for one item.
    static func bucket(forJSON n: Int) -> Int? { buckets.first { $0 - overhead - 4 >= n } }

    /// Seals JSON into a bucket-sized box (standard base64).
    static func seal(_ json: Data, caps: Caps, nonce: AES.GCM.Nonce? = nil) -> String? {
        guard let size = bucket(forJSON: json.count) else { return nil }
        var plain = Data()
        var len = UInt32(json.count).bigEndian
        plain.append(Data(bytes: &len, count: 4))
        plain.append(json)
        plain.append(Data(count: size - overhead - plain.count))
        guard let box = try? AES.GCM.seal(plain, using: caps.sealKey, nonce: nonce ?? AES.GCM.Nonce(), authenticating: Data("relay|\(caps.mb)".utf8)) else { return nil }
        let out = Data(magic) + Data(box.nonce) + box.ciphertext + box.tag
        return out.count == size ? out.base64EncodedString() : nil
    }

    /// Opens a box; nil when it isn't this scope's.
    static func open(_ b64: String, caps: Caps) -> Data? {
        guard let d = Data(base64Encoded: b64), d.count >= overhead + 4, Array(d.prefix(4)) == magic,
              let nonce = try? AES.GCM.Nonce(data: d.subdata(in: 4..<16)),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: d.subdata(in: 16..<(d.count - 16)), tag: d.suffix(16)),
              let plain = try? AES.GCM.open(box, using: caps.sealKey, authenticating: Data("relay|\(caps.mb)".utf8)),
              plain.count >= 4 else { return nil }
        let n = Int(plain.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
        guard n <= plain.count - 4 else { return nil }
        return plain.subdata(in: 4..<(4 + n))
    }

    // MARK: Proof of work for opening a mailbox (relayCore.ts powOk)

    static func leadingZeroBits(_ d: Data) -> Int {
        var bits = 0
        for byte in d {
            if byte == 0 { bits += 8; continue }
            bits += byte.leadingZeroBitCount
            break
        }
        return bits
    }

    /// A nonce (base-36 counter, like the server's solvePow) giving `bits` leading zero bits.
    static func solvePow(mb: String, day: String, bits: Int) -> String {
        var i = 0
        while true {
            let n = String(i, radix: 36)
            let h = Data(SHA256.hash(data: Data("hs-relay-pow-v1|\(mb)|\(day)|\(n)".utf8)))
            if leadingZeroBits(h) >= bits { return n }
            i += 1
        }
    }

    /// Seals a report to the moderation team's P-256 public key (ephemeral ECDH + HKDF-SHA256 + AES-GCM), so only the
    /// team can read it (owner, Dec 15: reports go to a write-only mailbox sealed to the admin key).
    static func sealToAdmin(_ json: Data, adminPub: Data) -> String? {
        guard let pub = try? P256.KeyAgreement.PublicKey(x963Representation: adminPub) else { return nil }
        let eph = P256.KeyAgreement.PrivateKey()
        guard let shared = try? eph.sharedSecretFromKeyAgreement(with: pub) else { return nil }
        let key = shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("holysteps-report-v1".utf8),
                                                 sharedInfo: eph.publicKey.x963Representation, outputByteCount: 32)
        guard let box = try? AES.GCM.seal(json, using: key), let combined = box.combined else { return nil }
        return b64url(eph.publicKey.x963Representation + combined)
    }
}
