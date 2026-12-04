import XCTest
import CryptoKit
@testable import HolySteps

/// HolySteps Link (Sources/Link/LinkProtocol.swift, hs-webapp docs/SYNC_PROTOCOL.md v1): the pairing link, the sealed
/// envelope, gzip framing the browser's DecompressionStream("gzip") accepts, and the chunker.
/// Envelope vectors were made independently with Python's `cryptography` AESGCM.
final class LinkTests: XCTestCase {
    private let key = Data((0..<32).map { UInt8($0) })
    private let keyB64u = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
    private let sid = "AAAAAAAAAAAAAAAAAAAAAA"

    // MARK: CRC-32 and gzip

    func testCrc32KnownVectors() {
        XCTAssertEqual(CRC32.checksum(Data()), 0)
        XCTAssertEqual(CRC32.checksum(Data("a".utf8)), 0xE8B7_BE43)
        XCTAssertEqual(CRC32.checksum(Data("123456789".utf8)), 0xCBF4_3926)
        XCTAssertEqual(CRC32.checksum(Data("The quick brown fox jumps over the lazy dog".utf8)), 0x414F_A339)
    }

    func testGzipFraming() throws {
        let plain = Data(String(repeating: "HolySteps Link sends the backup straight to the browser. ", count: 400).utf8)
        let gz = try plain.gzipped()
        let b = [UInt8](gz)
        XCTAssertEqual(Array(b.prefix(10)), [0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF])
        let trailer = Array(b.suffix(8))
        let crc = UInt32(trailer[0]) | UInt32(trailer[1]) << 8 | UInt32(trailer[2]) << 16 | UInt32(trailer[3]) << 24
        let size = UInt32(trailer[4]) | UInt32(trailer[5]) << 8 | UInt32(trailer[6]) << 16 | UInt32(trailer[7]) << 24
        XCTAssertEqual(crc, CRC32.checksum(plain))
        XCTAssertEqual(size, UInt32(plain.count))
        XCTAssertLessThan(gz.count, plain.count / 4)
        XCTAssertEqual(try gz.gunzipped(), plain)
    }

    func testGzipRoundTripsBinaryAndLarge() throws {
        var rng = SystemRandomNumberGenerator()
        let random = Data((0..<200_000).map { _ in UInt8.random(in: 0...255, using: &rng) })
        XCTAssertEqual(try random.gzipped().gunzipped(), random)
        let json = try JSONSerialization.data(withJSONObject: ["v": 1, "platform": "ios", "files": ["a.json": String(repeating: "x", count: 70_000)]] as [String: Any])
        XCTAssertEqual(try json.gzipped().gunzipped(), json)
    }

    func testGzipOfEmptyMatchesReference() throws {
        // gzip of nothing, as Python writes it with mtime 0 and OS 255.
        let hex = try Data().gzipped().map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(hex, "1f8b08000000000000ff03000000000000000000")
    }

    // MARK: Envelope

    func testSealMatchesReferenceVector() throws {
        let iv = Data((100..<112).map { UInt8($0) })
        let box = try HSLink.seal(["t": "bye"], key: key, sid: sid, from: .phone, iv: iv)
        XCTAssertEqual(box, "ZGVmZ2hpamtsbW5vMzmqREPLNOdbQCI9Tlgsnj_Yxo3eYZhg71vG")
    }

    func testOpensWebBoxFromReference() {
        let box = "yMnKy8zNzs_Q0dLTaloV-bzukkMRHjOcfWeFcInjjdxhSZIGjshVhbP1yp2pthuGoz9fzkLfdpaCJTPW74Mpi6Q8ziI1KXCtj2NpCebKkHcXfAK19ZFzAIjsxfUoR-ZMSO0YRz6VisrZbAFpUhkg5yKJxjttWgLcDXZWFbZU21vFYFQf6-ccWFWCH94"
        let m = HSLink.open(box, key: key, sid: sid, from: .web)
        XCTAssertEqual(m?["t"] as? String, "ice")
        XCTAssertEqual(m?["candidate"] as? String, "candidate:1 1 udp 2122260223 192.168.1.5 54321 typ host")
        XCTAssertEqual(m?["sdpMid"] as? String, "0")
        XCTAssertEqual((m?["sdpMLineIndex"] as? NSNumber)?.intValue, 0)
        // The AAD binds the side and the session: the same box doesn't open as the phone's or for another session.
        XCTAssertNil(HSLink.open(box, key: key, sid: sid, from: .phone))
        XCTAssertNil(HSLink.open(box, key: key, sid: "BBBBBBBBBBBBBBBBBBBBBB", from: .web))
    }

    func testEnvelopeRoundTripAndTamper() throws {
        let sdp = "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\na=fingerprint:sha-256 AB:CD\r\nm=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\n"
        let box = try HSLink.seal(["t": "offer", "sdp": sdp], key: key, sid: sid, from: .phone)
        XCTAssertFalse(box.contains("=") || box.contains("+") || box.contains("/"))
        let m = HSLink.open(box, key: key, sid: sid, from: .phone)
        XCTAssertEqual(m?["t"] as? String, "offer")
        XCTAssertEqual(m?["sdp"] as? String, sdp)
        var raw = try XCTUnwrap(HSLink.fromBase64url(box))
        raw[raw.count - 20] ^= 0x01
        XCTAssertNil(HSLink.open(HSLink.base64url(raw), key: key, sid: sid, from: .phone))
        XCTAssertNil(HSLink.open(box, key: Data(repeating: 7, count: 32), sid: sid, from: .phone))
        // Two seals of the same message never repeat an IV.
        XCTAssertNotEqual(try HSLink.seal(["t": "bye"], key: key, sid: sid, from: .phone), try HSLink.seal(["t": "bye"], key: key, sid: sid, from: .phone))
    }

    // MARK: Pairing link

    func testParsesLinks() {
        let expected = HSLink.Pairing(sid: sid, key: key)
        XCTAssertEqual(HSLink.parse("https://holysteps.org/link#v=1&s=\(sid)&k=\(keyB64u)"), expected)
        XCTAssertEqual(HSLink.parse("holysteps://link#v=1&s=\(sid)&k=\(keyB64u)"), expected)
        XCTAssertEqual(HSLink.parse("https://www.holysteps.org/link/#k=\(keyB64u)&s=\(sid)&v=1"), expected)
        XCTAssertEqual(HSLink.parse("  https://holysteps.org/link#v=1&s=\(sid)&k=\(keyB64u)=\n"), expected)   // padded, spaces
        XCTAssertTrue(HSLink.isLinkURL(URL(string: "holysteps://link")!))
        XCTAssertFalse(HSLink.isLinkURL(URL(string: "holysteps://join?c=FAITH-ABC123")!))
    }

    func testRejectsBadLinks() {
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=2&s=\(sid)&k=\(keyB64u)"))            // other version
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=1&s=\(sid)"))                          // no key
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=1&s=\(sid)&k=AAECAwQFBgcICQoLDA0ODw")) // 16-byte key
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=1&s=short&k=\(keyB64u)"))              // bad sid
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=1&s=AAAAAAAAAAAAAAAAAAAA+A&k=\(keyB64u)"))
        XCTAssertNil(HSLink.parse("https://holysteps.org/link?v=1&s=\(sid)&k=\(keyB64u)"))             // query, not fragment
        XCTAssertNil(HSLink.parse("https://evil.example/link#v=1&s=\(sid)&k=\(keyB64u)"))              // other site
        XCTAssertNil(HSLink.parse("https://holysteps.org/join#v=1&s=\(sid)&k=\(keyB64u)"))
        XCTAssertNil(HSLink.parse("https://holysteps.org/link#v=1&s=\(sid)&k=\(keyB64u)&k=\(keyB64u)")) // repeated
        XCTAssertNil(HSLink.parse("FAITH-ABC123"))
    }

    // MARK: Chunks and frames

    func testChunker() throws {
        XCTAssertEqual(HSLink.chunks(Data()), [])
        let payload = Data((0..<(HSLink.chunkBytes * 2 + 5)).map { UInt8($0 % 251) })
        let chunks = HSLink.chunks(payload)
        XCTAssertEqual(chunks.count, 3)
        XCTAssertEqual(chunks[0].count, 12_288)   // 12 KB of base64
        XCTAssertEqual(Data(base64Encoded: chunks[2])?.count, 5)
        XCTAssertEqual(Data(chunks.compactMap { Data(base64Encoded: $0) }.joined()), payload)
        XCTAssertEqual(HSLink.chunks(Data(repeating: 1, count: HSLink.chunkBytes)).count, 1)
        // A full chunk frame stays under the 16 KB frame limit.
        XCTAssertLessThan(HSLink.chunkFrame(99_999, chunks[0]).utf8.count, 16_384)
    }

    func testMetaFrameAndFlowControl() throws {
        let payload = try Data("{\"v\":1}".utf8).gzipped()
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(HSLink.metaFrame(payload: payload, chunkCount: 1, sentAt: Date(timeIntervalSince1970: 1_700_000_000)).utf8)) as? [String: Any])
        XCTAssertEqual(meta["t"] as? String, "meta")
        XCTAssertEqual(meta["format"] as? String, "ios-backup-v1")
        XCTAssertEqual((meta["bytes"] as? NSNumber)?.intValue, payload.count)
        XCTAssertEqual((meta["chunks"] as? NSNumber)?.intValue, 1)
        XCTAssertEqual(meta["sha256"] as? String, SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined())
        XCTAssertEqual((meta["sentAt"] as? NSNumber)?.int64Value, 1_700_000_000_000)
        let chunk = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(HSLink.chunkFrame(3, "QUJD").utf8)) as? [String: Any])
        XCTAssertEqual(chunk["t"] as? String, "chunk"); XCTAssertEqual((chunk["i"] as? NSNumber)?.intValue, 3); XCTAssertEqual(chunk["d"] as? String, "QUJD")
        XCTAssertEqual(HSLink.doneFrame, #"{"t":"done"}"#)
        XCTAssertEqual(HSLink.unacked(sent: 0, lastAck: -1), 0)
        XCTAssertEqual(HSLink.unacked(sent: 64, lastAck: -1), 64)
        XCTAssertEqual(HSLink.unacked(sent: 64, lastAck: 31), 32)
        XCTAssertEqual(HSLink.unacked(sent: 96, lastAck: 95), 0)
    }

    func testLinkLeavesOutFreedomAndRoutes() throws {
        XCTAssertTrue(Backup.isLinkExcludedKey("freedom.vault"))
        XCTAssertTrue(Backup.isLinkExcludedKey("freedom.streak"))
        XCTAssertFalse(Backup.isLinkExcludedKey("journal"))
        let walks = #"[{"id":"w1","start":786000000,"end":786001800,"outdoor":true,"distanceM":2100,"steps":2900,"activeSec":1700,"kcal":120,"route":[{"lat":1.5,"lon":2.5,"band":2,"seg":0}]}]"#
        let out = try XCTUnwrap(Backup.withoutRoutes(Data(walks.utf8)))
        let list = try XCTUnwrap(JSONSerialization.jsonObject(with: out) as? [[String: Any]])
        XCTAssertEqual((list[0]["route"] as? [Any])?.count, 0)
        XCTAssertEqual((list[0]["distanceM"] as? NSNumber)?.intValue, 2100)
        XCTAssertEqual(list[0]["id"] as? String, "w1")
        XCTAssertNil(Backup.withoutRoutes(Data("{}".utf8)))
    }

    func testFreedomIsNeverBackedUp() {
        for k in ["freedom.vault", "freedom.streak", "freedom.note", "freedom.startDay", "freedom.checkInDay"] {
            XCTAssertTrue(Backup.isDeviceKey(k), k)
        }
        XCTAssertFalse(Backup.isDeviceKey("journal"))
        XCTAssertTrue(SecureStore.managedKeys.filter { $0.hasPrefix("freedom.") }.allSatisfy(Backup.isDeviceKey))
    }

    func testModelNames() {
        XCTAssertEqual(HSLink.modelName(machine: "iPhone14,3"), "iPhone 13 Pro Max")
        XCTAssertEqual(HSLink.modelName(machine: "iPhone99,1"), "iPhone")
        XCTAssertEqual(HSLink.modelName(machine: "iPad13,4"), "iPad")
        XCTAssertNil(HSLink.modelName(machine: "x86_64"))
    }

    /// What the web parses: the backup JSON, gzipped, and nothing that pairs phones.
    func testPayloadIsBackupJsonWithoutPairingKeys() throws {
        let json = try Backup.snapshot(forLink: true)
        let back = try HSLink.payload(from: json).gunzipped()
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: back) as? [String: Any])
        XCTAssertEqual(obj["platform"] as? String, "ios")
        XCTAssertEqual((obj["v"] as? NSNumber)?.intValue, 1)
        XCTAssertNotNil(obj["defaults"] as? String)
        XCTAssertNotNil(obj["files"] as? [String: Any])
        XCTAssertEqual((obj["keychain"] as? [String: Any])?.count, 0)
    }
}
