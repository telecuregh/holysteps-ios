import SwiftUI
import Network
import Darwin

enum PhoneMoveWire {
    static let limit = 8 * 1024 * 1024
    static func local(_ ip: String) -> Bool {
        guard let address = IPv4Address(ip) else { return false }
        let a = Array(address.rawValue)
        guard a.map({ String($0) }).joined(separator: ".") == ip else { return false }
        return a[0] == 10 || (a[0] == 172 && (16...31).contains(a[1])) || (a[0] == 192 && a[1] == 168)
    }
    static func parse(_ text: String) -> (String, UInt16, Data)? {
        guard text.utf8.count < 128 else { return nil }
        let f = text.components(separatedBy: "|")
        guard f.count == 4, f[0] == "HS-MOVE1", local(f[1]), let port = UInt16(f[2]), port >= 1024,
              let key = HSLink.fromBase64url(f[3]), key.count == 32, HSLink.base64url(key) == f[3] else { return nil }
        return (f[1], port, key)
    }
    static func wifi() -> String? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let start = head else { return nil }
        defer { freeifaddrs(start) }
        var node: UnsafeMutablePointer<ifaddrs>? = start
        while let entry = node?.pointee {
            node = entry.ifa_next
            guard String(cString: entry.ifa_name) == "en0", let addr = entry.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: buf)
                if local(ip) { return ip }
            }
        }
        return nil
    }
    static func board(_ book: VisionBook) throws -> [String: Any] {
        let bytes = try JSONEncoder().encode(book)
        guard var raw = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let goals = raw["goals"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        raw["goals"] = goals.map { goal -> [String: Any] in
            var g = goal
            if g["origin"] == nil { g["origin"] = "" }
            if g["photo"] == nil { g["photo"] = "" }
            g["guideChecks"] = g.removeValue(forKey: "completedGuide") ?? [String]()
            return g
        }
        return raw
    }
    static func decodeBoard(_ raw: [String: Any]) throws -> VisionBook {
        guard let goals = raw["goals"] as? [[String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        var board = raw
        board["goals"] = goals.map { goal -> [String: Any] in
            var g = goal
            if (g["origin"] as? String) == "" { g.removeValue(forKey: "origin") }
            if (g["photo"] as? String) == "" { g.removeValue(forKey: "photo") }
            g["completedGuide"] = g.removeValue(forKey: "guideChecks")
            return g
        }
        return try JSONDecoder().decode(VisionBook.self, from: JSONSerialization.data(withJSONObject: board))
    }
    static func frame(_ box: String) -> Data {
        var length = UInt32(box.utf8.count).bigEndian
        return Data(bytes: &length, count: 4) + Data(box.utf8)
    }
}

@MainActor final class PhoneMoveSession: ObservableObject {
    @Published var note = ""
    @Published var qr = ""
    @Published var pending: [String: Any]?
    private var listener: NWListener?
    private var connection: NWConnection?
    private var expiry: DispatchWorkItem?
    private var identity = ""
    private var key = Data()
    private var active = false
    private var awaitingReceipt = false
    private var candidate: [String: Any]?
    private func owner() -> String? {
        guard !PhoneProfiles.switching, !TeenProfile.isTeen, !KidsMode.active, let uid = ServerAccount.shared.uid, !uid.isEmpty,
              let code = Backup.code, Account.ownsBackup(code) else { return nil }
        return "move1|\(uid)|\(AccountRules.codeFingerprint(code))"
    }
    func close() {
        active = false
        expiry?.cancel()
        listener?.cancel()
        connection?.cancel()
        listener = nil
        connection = nil
        qr = ""
        key = Data()
        candidate = nil
    }
    private func fail() {
        close()
        pending = nil
        note = "Couldn’t copy. Check the same account and backup key on both phones, allow Local Network, join the same Wi-Fi and reopen Transfer."
    }
    private func records() throws -> [String: Any] {
        let d = UserDefaults.hs
        guard (d as? SealedDefaults)?.openNow(.fg) == true else { throw CocoaError(.fileReadNoPermission) }
        let prayers = try d.data(forKey: "prayers").map { try JSONDecoder().decode([PrayerItem].self, from: $0) } ?? []
        let journal = try d.data(forKey: "journal").map { try JSONDecoder().decode([JournalEntry].self, from: $0) } ?? []
        let p: [[String: Any]] = prayers.map { item in
            ["id": item.id.uuidString, "text": item.text, "forWhom": item.forWhom, "created": item.created.timeIntervalSince1970 * 1000,
             "answered": item.answered, "answeredAt": (item.answeredAt ?? item.created).timeIntervalSince1970 * 1000,
             "testimony": item.testimony, "bed": item.bed, "lastPrayedDay": item.lastPrayedDay,
             "timesPrayed": item.timesPrayed, "daysPrayed": item.daysPrayed]
        }
        let j: [[String: Any]] = journal.map { item in
            ["id": item.id.uuidString, "text": item.text, "reflection": item.reflection ?? "", "at": item.created.timeIntervalSince1970 * 1000]
        }
        let vision = try d.data(forKey: "visionBoard.v1").map { try JSONDecoder().decode(VisionBook.self, from: $0) } ?? VisionBook()
        return ["vision": try PhoneMoveWire.board(vision), "t": "records", "prayers": p, "journal": j, "name": d.string(forKey: "name") ?? "",
                "gender": d.string(forKey: "gender") ?? "", "stepGoal": d.integer(forKey: "stepGoal"), "readDays": d.stringArray(forKey: "readDays") ?? []]
    }
    func start(_ input: String? = nil) {
        guard note.isEmpty, let id = owner(), let ip = PhoneMoveWire.wifi() else { fail(); return }
        active = true
        identity = id
        note = "Connecting…"
        let timer = DispatchWorkItem { [weak self] in if self?.active == true { self?.fail() } }
        expiry = timer
        DispatchQueue.main.asyncAfter(deadline: .now() + 180, execute: timer)
        let params = NWParameters.tcp
        params.requiredInterfaceType = .wifi
        if let input {
            guard let (host, port, secret) = PhoneMoveWire.parse(input), let endpoint = NWEndpoint.Port(rawValue: port) else { fail(); return }
            key = secret
            connect(NWConnection(host: NWEndpoint.Host(host), port: endpoint, using: params), sending: false)
            return
        }
        key = Data((0..<32).map { _ in UInt8.random(in: 0...255) })
        guard let server = try? NWListener(using: params) else { fail(); return }
        listener = server
        server.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async {
                guard let self, self.active else { return }
                if case .failed = state { self.fail() }
                if case .ready = state, let port = self.listener?.port {
                    self.qr = "HS-MOVE1|\(ip)|\(port.rawValue)|\(HSLink.base64url(self.key))"
                    self.note = "Scan on your new phone within 3 minutes. Keep this code private."
                }
            }
        }
        server.newConnectionHandler = { [weak self] peer in
            DispatchQueue.main.async {
                guard let self, self.active, self.connection == nil else { peer.cancel(); return }
                self.listener?.cancel()
                self.connect(peer, sending: true)
            }
        }
        server.start(queue: .main)
    }
    private func connect(_ peer: NWConnection, sending: Bool) {
        connection = peer
        peer.stateUpdateHandler = { [weak self] state in
            if case .failed = state { DispatchQueue.main.async { if self?.active == true { self?.fail() } } }
        }
        peer.start(queue: .main)
        if sending { read(peer, sending: true) }
        else { write(peer, ["t": "receive"], sending: false) }
    }
    private func write(_ peer: NWConnection, _ obj: [String: Any], sending: Bool) {
        guard owner() == identity, let box = try? HSLink.seal(obj, key: key, sid: identity, from: sending ? .phone : .web),
              box.utf8.count <= PhoneMoveWire.limit else { fail(); return }
        peer.send(content: PhoneMoveWire.frame(box), completion: .contentProcessed { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.active, let current = self.connection else { return }
                if error != nil { self.fail() }
                else if sending {
                    self.awaitingReceipt = true
                    self.read(current, sending: true)
                } else if let model = self.candidate {
                    self.close()
                    self.pending = model
                }
                else { self.read(current, sending: false) }
            }
        })
    }
    private func read(_ peer: NWConnection, sending: Bool, length: Int? = nil) {
        let count = length ?? 4
        peer.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
            DispatchQueue.main.async {
                guard let self, self.active, let current = self.connection else { return }
                guard let data, data.count == count, self.owner() == self.identity else { self.fail(); return }
                if length == nil {
                    let size = data.reduce(0) { $0 * 256 + Int($1) }
                    guard size >= 40, size <= (sending ? 512 : PhoneMoveWire.limit) else { self.fail(); return }
                    self.read(current, sending: sending, length: size)
                    return
                }
                guard let obj = HSLink.open(String(decoding: data, as: UTF8.self), key: self.key, sid: self.identity, from: sending ? .web : .phone) else { self.fail(); return }
                if sending {
                    if self.awaitingReceipt {
                        guard obj["t"] as? String == "received" else { self.fail(); return }
                        self.close()
                        self.note = "Received on your new phone. Confirm there to save. This phone is unchanged."
                        return
                    }
                    guard obj["t"] as? String == "receive", let model = try? self.records() else { self.fail(); return }
                    self.write(current, model, sending: true)
                } else {
                    guard obj["t"] as? String == "records", let p = obj["prayers"] as? [[String: Any]],
                          let j = obj["journal"] as? [[String: Any]], let days = obj["readDays"] as? [String] else { self.fail(); return }
                    guard let raw = obj["vision"] as? [String: Any], let vision = try? PhoneMoveWire.decodeBoard(raw) else { self.fail(); return }
                    self.candidate = obj
                    self.write(current, ["t": "received"], sending: false)
                    self.note = "\(vision.goals.count) goals, \(p.count) prayers, \(j.count) journal entries and \(days.count) reading days. Existing entries are kept."
                }
            }
        }
    }
    func save(into store: AppStore) {
        guard let model = pending, owner() == identity, (try? records()) != nil else { fail(); return }
        let d = UserDefaults.hs
        var prayers = store.prayers, journal = store.journal
        let ms: (Date) -> Int64 = { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
        var seenP = Set(prayers.map { "\(ms($0.created))|\($0.text)" })
        var seenJ = Set(journal.map { "\(ms($0.created))|\($0.text)" })
        var pids = Set(prayers.map { $0.id }), jids = Set(journal.map { $0.id })
        for p in model["prayers"] as? [[String: Any]] ?? [] {
            guard let text = p["text"] as? String, let at = p["created"] as? NSNumber else { fail(); return }
            var item = PrayerItem(text: text, forWhom: p["forWhom"] as? String ?? "")
            item.created = Date(timeIntervalSince1970: at.doubleValue / 1000)
            item.id = UUID(uuidString: p["id"] as? String ?? "") ?? item.id
            guard pids.insert(item.id).inserted, seenP.insert("\(ms(item.created))|\(text)").inserted else { continue }
            item.answered = p["answered"] as? Bool ?? false
            if item.answered, let a = p["answeredAt"] as? NSNumber { item.answeredAt = Date(timeIntervalSince1970: a.doubleValue / 1000) }
            item.timesPrayed = p["timesPrayed"] as? Int ?? 0
            item.daysPrayed = p["daysPrayed"] as? Int ?? 0
            item.lastPrayedDay = p["lastPrayedDay"] as? String ?? ""
            item.bed = p["bed"] as? Int ?? 0
            item.testimony = p["testimony"] as? String ?? ""
            prayers.append(item)
        }
        for j in model["journal"] as? [[String: Any]] ?? [] {
            guard let text = j["text"] as? String, let at = j["at"] as? NSNumber else { fail(); return }
            var entry = JournalEntry(text: text)
            entry.id = UUID(uuidString: j["id"] as? String ?? "") ?? entry.id
            entry.created = Date(timeIntervalSince1970: at.doubleValue / 1000)
            guard jids.insert(entry.id).inserted, seenJ.insert("\(ms(entry.created))|\(text)").inserted else { continue }
            entry.reflection = j["reflection"] as? String
            journal.append(entry)
        }
        do {
            guard let raw = model["vision"] as? [String: Any] else { fail(); return }
            let incoming = try PhoneMoveWire.decodeBoard(raw)
            var local = try d.data(forKey: "visionBoard.v1").map { try JSONDecoder().decode(VisionBook.self, from: $0) } ?? VisionBook()
            var ids = Set(local.goals.map { $0.id })
            local.goals.append(contentsOf: incoming.goals.filter { ids.insert($0.id).inserted })
            local.reflections.merge(incoming.reflections) { old, _ in old }
            let bytes = try JSONEncoder().encode(local)
            guard bytes.count <= 6_000_000 else { fail(); return }
            d.set(bytes, forKey: "visionBoard.v1")
            guard d.data(forKey: "visionBoard.v1") == bytes else { fail(); return }
        } catch { fail(); return }
        if store.name.isEmpty, let name = model["name"] as? String { store.name = String(name.prefix(80)) }
        if store.gender.isEmpty, let gender = model["gender"] as? String, ["male", "female"].contains(gender) { store.gender = gender }
        if d.integer(forKey: "stepGoal") <= 0, let goal = model["stepGoal"] as? Int, (1000...30000).contains(goal) { d.set(goal, forKey: "stepGoal") }
        store.prayers = prayers
        store.journal = journal.sorted { $0.created > $1.created }
        store.readDays.formUnion(model["readDays"] as? [String] ?? [])
        pending = nil
        (d as? SealedDefaults)?.flush()
        note = "Copy complete."
    }
}

struct PhoneMoveView: View {
    @EnvironmentObject private var store: AppStore
    @StateObject private var session = PhoneMoveSession()
    @State private var scan = false
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                T("Sign in to the same account on both phones and join the same Wi-Fi. Copy your Vision Board, prayers, faith journal, reading days and missing name, gender or step goal. Other data stays on the old phone.")
                if session.note.isEmpty {
                    Button(tr("Old phone · Show QR code")) { session.start() }.buttonStyle(.borderedProminent)
                    Button(tr("New phone · Scan code")) { scan = true }.buttonStyle(.bordered)
                }
                if !session.qr.isEmpty { QRImage(text: session.qr, size: 260) }
                T(session.note)
                if session.pending != nil {
                    Button(tr("Add to this phone")) { session.save(into: store) }.buttonStyle(.borderedProminent)
                }
            }.padding()
        }.navigationTitle(tr("Phone transfer"))
        .sheet(isPresented: $scan) {
            QRScanSheet(deniedHint: "Allow camera access in Settings to scan the old phone.", linkCodes: false) { text in
                if scan { scan = false; session.start(text) }
            }
        }.onDisappear { session.close() }
    }
}
