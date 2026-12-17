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
    private var pendingTombs: [String: String] = [:]
    private var loaded = false

    /// Built-in board secrets, as Android's.
    static let wallSecret = "HOLYSTEPS-PRAYER-WALL-V1"
    static let lobbySecret = "HOLYSTEPS-DUEL-LOBBY-V1"
    static let cupSecret = "HOLYSTEPS-CHURCH-CUP-V1"

    init(name: String, secret: String, keepDays: Int) {
        self.name = name
        caps = RelayCrypto.caps(secret: secret, epoch: 0, cap: 0)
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
    /// Edits and tombs of an item with an author hash must prove the author cap (BoardCap.accepts); the value they carry
    /// becomes the new hash, so a value readers saw never works twice (RELAY-API "Boards v1 / author cap").
    func applyItem(_ m: RelayJSON) {
        let id = RJ.str(m["id"])
        guard !id.isEmpty else { return }
        if RJ.str(m["t"]) == "tomb" {
            guard let target = items[id] else {
                if !tombs.contains(id), !RJ.str(m["ah"]).isEmpty { pendingTombs[id] = RJ.str(m["ah"]) }
                return
            }
            if BoardCap.accepts(held: RJ.str(target["ah"]), proof: RJ.str(m["ah"])) { tombs.append(id); items.removeValue(forKey: id) }
            return
        }
        if tombs.contains(id) { return }
        if let prev = items[id] {
            let held = RJ.str(prev["ah"])
            if !held.isEmpty && !BoardCap.accepts(held: held, proof: RJ.str(m["ah"])) { return }
        }
        // A tomb that came before its item: applied now, if it proves the author cap.
        if let t = pendingTombs.removeValue(forKey: id), BoardCap.accepts(held: RJ.str(m["ah"]), proof: t) {
            tombs.append(id); items.removeValue(forKey: id); return
        }
        var x = m
        if x["exp"] == nil { x["exp"] = RJ.long(m["at"], RelayGroups.now()) + keepMs }
        items[id] = x
    }

    /// Puts one item (ttl on the server, 7 days at most); applied here first.
    /// Puts this phone's own item [m] under its author cap: the first version publishes H^N(cap0), each later version
    /// (an edit, a re-put or a tomb) the next value down the chain. The server keeps `ah` to delete it early on request.
    @discardableResult
    func putMine(_ m: RelayJSON, ttlSec: Int = 7 * 86_400, n: Int = BoardCap.n) async -> Bool {
        let id = RJ.str(m["id"])
        guard let v = BoardCap.next(name, id, n: n) else { return false }
        var x = m
        x["ah"] = v.ah
        if v.k == 0 { x["n"] = v.n }
        return await put(x, ttlSec: ttlSec, serverAh: v.ah) { [name] seq in BoardCap.rememberSeq(name, id, seq: seq, ac: v.unputAc) }
    }

    /// Removes this phone's own item [id] on every phone, and asks the server to delete its copies now.
    @discardableResult
    func tombMine(_ id: String, ttlSec: Int = 7 * 86_400) async -> Bool {
        guard let v = BoardCap.next(name, id, mustExist: true) else { return false }
        let ok = await put(["t": "tomb", "id": id, "ah": v.ah], ttlSec: ttlSec)
        if RelayGroups.allowed { for s in BoardCap.seqs(name, id) { try? await RelayAPI.unput(caps, seq: s.seq, ac: s.ac) } }
        BoardCap.forget(name, id)
        return ok
    }

    func ownsCap(_ id: String) -> Bool { BoardCap.has(name, id) }

    /// A league's board secret for one week: from the secret league code only (RELAY-API "Leagues v1 / league code").
    nonisolated static func leagueSecret(code: String, weekStart: String) -> String { "holysteps-league-v1|\(code)|\(weekStart)" }

    @discardableResult
    func put(_ m: RelayJSON, ttlSec: Int = 7 * 86_400, serverAh: String? = nil, onSeq: (Int64) -> Void = { _ in }) async -> Bool {
        load()
        var x = m
        if x["at"] == nil { x["at"] = RelayGroups.now() }
        applyItem(x); persist()
        guard RelayGroups.allowed, let box = RelayCrypto.sealMessage(x, caps: caps) else { return false }
        let ttl = min(max(ttlSec, 60), 7 * 86_400)
        do { try await RelayAPI.put(caps, [(box, ttl)], ah: [serverAh]).first.map(onSeq); return true } catch let e as RelayAPI.Failure where e.code == 404 {
            do { try await RelayAPI.open(caps, cap: 0); try await RelayAPI.put(caps, [(box, ttl)], ah: [serverAh]).first.map(onSeq); return true } catch { return false }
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
