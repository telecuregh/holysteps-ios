import Foundation
import CryptoKit

/// HolySteps Link, protocol v1 (hs-webapp docs/SYNC_PROTOCOL.md): the phone sends its own data straight to the
/// person's browser over a WebRTC data channel; HolySteps' server only relays sealed signaling messages. This file is
/// the wire format only (no networking), so the unit tests can check it byte for byte:
///  - the pairing link the browser shows as a QR code: https://holysteps.org/link#v=1&s=<sid>&k=<base64url(K)>
///  - the sealed envelope ("box"): base64url(iv(12) || AES-256-GCM ciphertext || tag(16)), AAD "hs-link-v1|<sid>|<from>"
///  - the data channel frames: meta, chunk (base64 of at most 12 KB of text), done.
enum HSLink {
    static let version = "1"
    static let channelLabel = "hs-link"
    /// The payload format id: this app's Backup.snapshot() JSON (its own "v" is 1), gzipped.
    static let format = "ios-backup-v1"
    /// Raw bytes per chunk: 9,216 bytes are exactly 12,288 base64 characters (12 KB), so a chunk frame stays far
    /// under the 16 KB frame limit.
    static let chunkBytes = 9216
    /// The web acks every 32 chunks; the phone stops when more than this many are waiting for an ack.
    static let maxUnacked = 64
    static let stunServers = ["stun:stun.l.google.com:19302", "stun:stun1.l.google.com:19302"]
    static let api = "https://holysteps.org/holysteps/api/sync"

    struct Pairing: Hashable {
        let sid: String
        let key: Data   // 32 bytes
    }

    // MARK: base64url

    static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Accepts base64url with or without padding (and plain base64 too).
    static func fromBase64url(_ s: String) -> Data? {
        var b = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.hasSuffix("=") { b.removeLast() }
        guard b.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/") }) else { return nil }
        if b.count % 4 == 1 { return nil }
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }

    // MARK: Pairing link

    /// Whether a URL is meant for HolySteps Link (whether or not it's complete), so the app can route it here.
    static func isLinkURL(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased(), host = url.host?.lowercased()
        if scheme == "holysteps" { return host == "link" }
        if scheme == "https" || scheme == "http" {
            return (host == "holysteps.org" || host == "www.holysteps.org") && (url.path == "/link" || url.path == "/link/")
        }
        return false
    }

    /// The pairing inside a scanned QR code or an opened link, or nil when it isn't a complete v1 HolySteps Link.
    static func parse(_ text: String) -> Pairing? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t) else { return nil }
        return parse(url: url)
    }

    static func parse(url: URL) -> Pairing? {
        guard isLinkURL(url), let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedFragment,
              !fragment.isEmpty else { return nil }
        var fields: [String: String] = [:]
        for part in fragment.split(separator: "&") {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard kv.count == 2 else { continue }
            let name = String(kv[0]).lowercased()
            guard fields[name] == nil else { return nil }   // a repeated field is not a link we made
            fields[name] = String(kv[1]).removingPercentEncoding ?? String(kv[1])
        }
        guard fields["v"] == version, let sid = fields["s"], isSid(sid),
              let k = fields["k"], let key = fromBase64url(k), key.count == 32 else { return nil }
        return Pairing(sid: sid, key: key)
    }

    /// 22 characters of base64url (16 random bytes).
    static func isSid(_ s: String) -> Bool {
        s.count == 22 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    // MARK: Envelope

    enum Side: String { case web, phone }

    static func aad(sid: String, from: Side) -> Data { Data("hs-link-v1|\(sid)|\(from.rawValue)".utf8) }

    /// Seals one signaling message. [iv] is only for tests; a fresh random 12-byte IV is used otherwise.
    static func seal(_ message: [String: Any], key: Data, sid: String, from: Side, iv: Data? = nil) throws -> String {
        let json = try JSONSerialization.data(withJSONObject: message, options: [.withoutEscapingSlashes])
        let nonce = try AES.GCM.Nonce(data: iv ?? Data((0..<12).map { _ in UInt8.random(in: 0...255) }))
        let box = try AES.GCM.seal(json, using: SymmetricKey(data: key), nonce: nonce, authenticating: aad(sid: sid, from: from))
        return base64url(Data(nonce) + box.ciphertext + box.tag)
    }

    /// Opens a box sealed by [from]; nil when it doesn't open (wrong key, wrong session or side, tampered) or isn't
    /// a message object with a "t".
    static func open(_ box: String, key: Data, sid: String, from: Side) -> [String: Any]? {
        guard let raw = fromBase64url(box), raw.count >= 12 + 16, let nonce = try? AES.GCM.Nonce(data: raw.prefix(12)),
              let sealed = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: raw.dropFirst(12).dropLast(16), tag: raw.suffix(16)),
              let plain = try? AES.GCM.open(sealed, using: SymmetricKey(data: key), authenticating: aad(sid: sid, from: from)),
              let obj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any], obj["t"] is String else { return nil }
        return obj
    }

    // MARK: Payload

    /// The phone's relay credential (no sign-in), as the server's relay defines it (server-fix src/sync.ts v2, CONTRACT
    /// "HolySteps Link without sign-in"): base64url without padding of HMAC-SHA256(key = the QR's 32 raw bytes,
    /// message = ASCII "hs-link-phone-v2"). The browser registers SHA-256 (hex) of it when it opens the session, and
    /// the phone sends it as X-HS-Link-Token. The relay never learns an account. Same as Android's LinkCode.phoneToken;
    /// the shared test vector is in SubpoenaFreeTests.
    /// The relay takes the QR-derived token and no account (the subpoena-free relay). On: no sign-in screen.
    static let relayWithoutAccount = true

    static func relayToken(key: Data) -> String { linkToken(key: key, label: "hs-link-phone-v2") }
    /// The browser's token (only the web page uses it; here for the shared test vector).
    static func webToken(key: Data) -> String { linkToken(key: key, label: "hs-link-web-v2") }
    private static func linkToken(key: Data, label: String) -> String {
        base64url(Data(HMAC<SHA256>.authenticationCode(for: Data(label.utf8), using: SymmetricKey(data: key))))
    }

    static func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// The payload cut into chunks of at most chunkBytes, each as standard base64 (with padding).
    static func chunks(_ payload: Data, size: Int = chunkBytes) -> [String] {
        guard !payload.isEmpty else { return [] }
        var out: [String] = []
        out.reserveCapacity((payload.count + size - 1) / size)
        var i = payload.startIndex
        while i < payload.endIndex {
            let end = payload.index(i, offsetBy: size, limitedBy: payload.endIndex) ?? payload.endIndex
            out.append(payload[i..<end].base64EncodedString())
            i = end
        }
        return out
    }

    /// The compressed payload, ready to chunk: the backup JSON, gzipped.
    static func payload(from backupJSON: Data) throws -> Data { try backupJSON.gzipped() }

    static func frame(_ obj: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes]) else { return "{}" }
        return String(decoding: d, as: UTF8.self)
    }

    static func metaFrame(payload: Data, chunkCount: Int, sentAt: Date = Date()) -> String {
        frame(["t": "meta", "format": format, "bytes": payload.count, "chunks": chunkCount,
               "sha256": sha256Hex(payload), "sentAt": Int64(sentAt.timeIntervalSince1970 * 1000)])
    }
    static func chunkFrame(_ i: Int, _ d: String) -> String { frame(["t": "chunk", "i": i, "d": d]) }
    static let doneFrame = #"{"t":"done"}"#

    /// The marketing name for a hardware identifier, for hello.device; nil for one this list doesn't know (the app
    /// then says "iPhone" or "iPad").
    static func modelName(machine: String) -> String? {
        let names: [String: String] = [
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2nd generation)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,6": "iPhone SE (3rd generation)", "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max", "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max", "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max", "iPhone17,5": "iPhone 16e",
            "iPhone18,3": "iPhone 17", "iPhone18,1": "iPhone 17 Pro", "iPhone18,2": "iPhone 17 Pro Max", "iPhone18,4": "iPhone Air",
        ]
        if let n = names[machine] { return n }
        if machine.hasPrefix("iPhone") { return "iPhone" }
        if machine.hasPrefix("iPad") { return "iPad" }
        return nil
    }

    /// How many chunks have been sent but not acked yet, given the last acked index (-1 for none).
    static func unacked(sent: Int, lastAck: Int) -> Int { max(0, sent - (lastAck + 1)) }
}
