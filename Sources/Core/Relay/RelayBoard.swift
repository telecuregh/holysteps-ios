import Foundation
import CryptoKit

/// A broadcast mailbox (Android `data/relay/RelayBoard.kt`, the same items): the Prayer Wall, the live-duel lobby, a
/// league cohort, the Church Cup. Anyone with the board's secret reads and writes it; the server holds only ciphertext,
/// each item until its ttl (7 days at most). History stays on the phone as long as each item's own expiry.
/// A board whose secret is built into the app (the Prayer Wall) is public to every HolySteps user: the ciphertext keeps
/// it out of server logs and backups, but it isn't private from HolySteps. The screens say so.
@MainActor
final class RelayBoard {
    let name: String
    private let caps: RelayCrypto.Caps
    private let keepMs: Int64
    private(set) var items: [String: RelayJSON] = [:]
    private var seq: Int64 = 0
    private var tombs: [String] = []
    private var loaded = false

    /// Built-in board secrets, as Android's.
    static let wallSecret = "HOLYSTEPS-PRAYER-WALL-V1"
    static let lobbySecret = "HOLYSTEPS-DUEL-LOBBY-V1"
    static let cupSecret = "HOLYSTEPS-CHURCH-CUP-V1"

    init(name: String, secret: String, keepDays: Int) {
        self.name = name
        caps = RelayCrypto.caps(secret: secret, epoch: 0)
        keepMs = Int64(keepDays) * 86_400_000
    }

    private var file: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("relay_boards", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        DeviceBackupExclusion.exclude(d)
        return d.appendingPathComponent(String(RelayCrypto.hex(Data(SHA256.hash(data: Data("board|\(name)".utf8)))).prefix(24)) + ".b")
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let d = SealedFile.read(file), let j = RJ.parse(d) else { return }
        seq = RJ.long(j["seq"]); items = RJ.objs(j["items"]); tombs = RJ.strs(j["tombs"])
    }

    private func persist() {
        let now = RelayGroups.now()
        items = items.filter { RJ.long($0.value["exp"], Int64.max) > now }
        let j: RelayJSON = ["seq": seq, "items": items, "tombs": Array(tombs.suffix(2000))]
        if let d = RJ.data(j) { try? SealedFile.write(d, to: file, .bg) }
    }

    /// How an incoming item changes the board: items replace by id (an edit, same author tag only), "tomb" removes
    /// (its author only), others are kept until their expiry. Pure on the board's state (tested).
    func applyItem(_ m: RelayJSON) {
        let id = RJ.str(m["id"])
        guard !id.isEmpty else { return }
        if RJ.str(m["t"]) == "tomb" {
            let target = items[id]
            if target == nil || RJ.str(target?["ah"]) == RJ.str(m["ah"]) { tombs.append(id); items.removeValue(forKey: id) }
            return
        }
        if tombs.contains(id) { return }
        if let prev = items[id], !RJ.str(prev["ah"]).isEmpty, RJ.str(prev["ah"]) != RJ.str(m["ah"]) { return }
        var x = m
        if x["exp"] == nil { x["exp"] = RJ.long(m["at"], RelayGroups.now()) + keepMs }
        items[id] = x
    }

    /// Puts one item (ttl on the server, 7 days at most); applied here first.
    @discardableResult
    func put(_ m: RelayJSON, ttlSec: Int = 7 * 86_400) async -> Bool {
        load()
        var x = m
        if x["at"] == nil { x["at"] = RelayGroups.now() }
        applyItem(x); persist()
        guard RelayGroups.allowed, let box = RelayCrypto.sealMessage(x, caps: caps) else { return false }
        let ttl = min(max(ttlSec, 60), 7 * 86_400)
        do { try await RelayAPI.put(caps, [(box, ttl)]); return true } catch let e as RelayAPI.Failure where e.code == 404 {
            do { try await RelayAPI.open(caps, cap: 0); try await RelayAPI.put(caps, [(box, ttl)]); return true } catch { return false }
        } catch { return false }
    }

    /// Fetches what's new; returns how many items arrived.
    @discardableResult
    func sync() async -> Int {
        load()
        guard RelayGroups.allowed else { return 0 }
        let rt = caps.readerTag(seedString: RelayGroups.readerSeed)
        let got: [RelayAPI.Got]
        do { got = try await RelayAPI.get(caps, rt: rt, since: seq).items } catch let e as RelayAPI.Failure {
            if e.code == 404 { try? await RelayAPI.open(caps, cap: 0) }
            if e.code == 403 || e.code == 404 { _ = try? await RelayAPI.join(caps, rt: rt) }
            return 0
        } catch { return 0 }
        guard !got.isEmpty else { return 0 }
        for g in got {
            seq = max(seq, g.seq)
            if let m = RelayCrypto.openMessage(g.box, caps: caps) { applyItem(m) }
        }
        persist()
        return got.count
    }

    var current: [String: RelayJSON] { load(); return items }

    /// Hides one item on this phone (a report or a block).
    func hideLocally(_ id: String) { load(); tombs.append(id); items.removeValue(forKey: id); persist() }

    private static var boards: [String: RelayBoard] = [:]
    static func get(_ name: String, secret: String, keepDays: Int) -> RelayBoard {
        if let b = boards[name] { return b }
        let b = RelayBoard(name: name, secret: secret, keepDays: keepDays)
        boards[name] = b
        return b
    }
    static var wall: RelayBoard { Self.get("prayer-wall", secret: wallSecret, keepDays: 7) }
}
