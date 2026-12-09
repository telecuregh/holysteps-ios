import SwiftUI
import CryptoKit
import CoreLocation
import UserNotifications

/// Android's Walk Safety (Safety.kt, SafetyManager.kt, SafetyScreens.kt), on the same server (holysteps.org/holysteps/api/
/// safety) and Firestore documents, so iPhones and Android phones can share one circle. A circle is a few people who see
/// each other's live walks, get each other's SOS, and are told when a safe-walk timer runs out unanswered. Who is in a
/// circle is only changed by the server. The location is sent only while you choose to share, and SOS is never a
/// replacement for calling emergency services. There's no default emergency number (HolySteps is used worldwide): the
/// person adds their own, and until then the app says "your local emergency number".
///
/// Subpoena-free (Dec 9 2026, CONTRACT 2.6): names, the live location and the SOS location are sealed with the circle's
/// key, which the creating phone makes and shares only in the invite (CODE-SECRET, or the link's #k=). The server keeps
/// member ids and when to fire the timer; it relays sealed alerts and never learns where anyone is. A live walk
/// expires with its sharing window (TTL on `exp`) even if the phone goes offline.
@MainActor
final class SafetyModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = SafetyModel()
    @AppStorage("safetyCircleId") var circleId = ""
    @AppStorage("safetyOwner") var owner = ""
    @AppStorage("safetySharing") var sharing = false
    @AppStorage("safetyShareStarted") var startedAt = 0.0
    @AppStorage("safetyShareUntil") var shareUntil = 0.0
    @AppStorage("safetyDueAt") var dueAt = 0.0
    @AppStorage("safetySos") var sosActive = false
    @AppStorage("safetyEmergency") var emergency = ""
    @Published var members: [FSDoc] = []
    @Published var walks: [FSDoc] = []
    @Published var alerts: [FSDoc] = []
    @Published var message = ""
    @Published var inviteCode = ""
    @Published var sosCountdown: Int?
    private let loc = CLLocationManager()
    private var last: CLLocation?, lastSent = 0.0, distance = 0.0, seenAlerts = Set<String>()
    /// Request ids of sealed alerts already shown, and the alert id each first came in (one request id shows once).
    private var seenAlertRids: [String: String] = [:]
    /// The newest server alert time of the previous refresh (0 before the first): what counts as "arrived just now".
    private var newestAlertAt: Int64 = 0
    private let api = URL(string: "https://holysteps.org/holysteps/api/safety")!
    var uid: String? { AccountStore.shared.uid }
    /// The emergency number the person saved, digits only (a typo with a space must not break the call button).
    var emergencyDigits: String { SafetyModel.digits(emergency) }
    nonisolated static func digits(_ n: String) -> String { n.filter { $0.isNumber || $0 == "+" } }
    var inCircle: Bool { !circleId.isEmpty }

    override private init() {
        super.init()
        loc.delegate = self; loc.desiredAccuracy = kCLLocationAccuracyNearestTenMeters; loc.distanceFilter = 6
        loc.activityType = .fitness; loc.pausesLocationUpdatesAutomatically = false
    }

    // MARK: Server

    @discardableResult
    func call(_ body: [String: Any]) async -> [String: Any]? {
        // Every phone has a HolySteps account made for it quietly (no sign-in): make it now if it isn't there yet.
        _ = await AccountStore.shared.ensureUid()
        var result: (Data, URLResponse)?
        for attempt in 0..<2 {
            guard let tok = await AccountStore.shared.token(force: attempt == 1) else { break }
            var r = URLRequest(url: api, timeoutInterval: 20); r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let got = try? await URLSession.shared.data(for: r) else { message = tr("You're offline. Try again when you're back online."); return nil }
            result = got
            if (got.1 as? HTTPURLResponse)?.statusCode != 401 { break }   // a stale token: refresh once
        }
        guard let (d, resp) = result else { message = tr("Walk Safety is getting ready. Try again in a moment."); return nil }
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        guard let st = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(st) else { message = j["error"] as? String ?? tr("Something went wrong. Try again."); return nil }
        return j
    }

    // MARK: Circle key

    static func scope(_ cid: String) -> String { "safety-\(cid)" }
    /// The newest key epoch this phone holds for the circle, and its key.
    var circleKey: (kid: Int, key: SymmetricKey)? {
        guard inCircle, let n = SGKeys.get(Self.scope(circleId))?.newest else { return nil }
        return (n.kid, SGCrypto.safetyKey(secret: n.secret, cid: circleId, kid: n.kid))
    }
    private func key(_ kid: Int) -> SymmetricKey? {
        SGKeys.get(Self.scope(circleId))?.secret(kid).map { SGCrypto.safetyKey(secret: $0, cid: circleId, kid: kid) }
    }
    /// Opens a sealed doc of this circle (nil for a legacy plaintext doc or one this phone can't open).
    func opened(_ d: FSDoc, context: String? = nil) -> [String: FSValue]? {
        guard !d["box"].string.isEmpty, let k = key(Int(d["kid"].int)), let p = SGCrypto.open(key: k, doc: d, context: context) else { return nil }
        return p.mapValues(SG.fs)
    }
    @Published var needsKey = false

    func refresh() async {
        guard let uid else { return }
        let c = (try? await Firestore.query("safetyCircles", filters: [.init(field: "memberUids", op: "ARRAY_CONTAINS", value: .string(uid))], limit: 1))?.first
        circleId = c?.id ?? ""; owner = c?["ownerUid"].string ?? ""
        await SafetyPushRegistry.setNeeded(c != nil)
        guard let c else { members = []; walks = []; alerts = []; if sharing { stopLocal() }; return }
        let base = "safetyCircles/\(c.id)", scope = Self.scope(c.id)
        await SG.pickUpKeys(scope: scope, base: base, uid: uid)
        // A circle from an earlier version has no key yet: its starter makes one (others get it wrapped to their card).
        if SGKeys.get(scope)?.newest == nil, owner == uid { SGKeys.addEpoch(scope, kid: 0, secret: PairCrypto.newSecret()) }
        needsKey = circleKey == nil
        let memberUids = c["memberUids"].array.map(\.string)
        let cards = (try? await Firestore.query("cards", parent: base, limit: 20)) ?? []
        if let ck = circleKey, !cards.contains(where: { $0.id == uid && Int($0["kid"].int) == ck.kid }) { await writeCard(uid: uid, kid: ck.kid) }
        if owner == uid { await shareKey(cards: cards, members: memberUids, uid: uid) }
        let legacyMembers = (try? await Firestore.query("members", parent: base, limit: 12)) ?? []
        members = memberUids.map { u in
            let name = cards.first { $0.id == u }.flatMap { opened($0) }?["name"]?.string
                ?? legacyMembers.first { $0.id == u }?["displayName"].string ?? ""
            return FSDoc(path: "\(base)/members/\(u)", fields: ["displayName": .string(name)])
        }
        let rawWalks = ((try? await Firestore.query("walks", parent: base, limit: 12)) ?? []).filter { $0.id != uid && !SGCrypto.expired($0) }
        walks = rawWalks.compactMap { w in
            if w["box"].string.isEmpty { return w }   // an older app's walk (plaintext until it updates)
            guard var f = opened(w) else { return nil }
            f["updatedAt"] = .int(w["at"].int)
            if (f["displayName"]?.string ?? "").isEmpty { f["displayName"] = f["name"] ?? .string("") }
            return FSDoc(path: w.path, fields: f)
        }
        // The feed window is anchored to the server's own alert times as well as this phone's clock: a phone clock
        // running ahead must not push a real alert out of the window.
        let rawAlerts = (try? await Firestore.query("alerts", parent: base, limit: 40)) ?? []
        let newestAt = rawAlerts.map { $0["at"].int }.max() ?? 0
        let ref = newestAt > 0 ? min(Firestore.nowMs, newestAt) : Firestore.nowMs
        let since = ref - 3 * 86_400_000
        var seenRids = seenAlertRids
        alerts = rawAlerts
            .filter { $0["at"].int > since }.sorted { $0["at"].int < $1["at"].int }
            .compactMap { a -> FSDoc? in
                guard let p = opened(a, context: "\(base)/alerts") else { return a }
                // The kind, time and request id are sealed inside the box: a box re-posted as a new alert, or relabeled
                // (SAFE shown as SOS), doesn't match and is not shown (REVIEW 3.4, S2). One request id shows once.
                // The sealed time is judged only against the server's alert time; a clock gap alone never hides it.
                let binding = Self.alertBinding(kind: a["kind"].string, at: a["at"].int, sealed: p, id: a.id, now: ref, seen: seenRids)
                if binding == .mismatch { return nil }
                if let rid = p["rid"]?.string, !rid.isEmpty, seenRids[rid] == nil { seenRids[rid] = a.id }
                var f = a.fields
                if binding == .unverified { f["unverified"] = .bool(true) }
                if binding == .timeOff { f["timeOff"] = .bool(true) }
                for (k, v) in p where !["kind", "at", "rid"].contains(k) { f[k] = v }
                if let from = p["from"]?.string { f["fromUid"] = .string(from) }
                return FSDoc(path: a.path, fields: f)
            }
            .sorted { $0["at"].int > $1["at"].int }
        seenAlertRids = seenRids
        let previousNewest = newestAlertAt
        newestAlertAt = max(newestAlertAt, newestAt)
        // An SOS or missed check-in from someone else that arrived while HolySteps is open: say so right away.
        for a in alerts where a["fromUid"].string != uid && ["SOS", "OVERDUE"].contains(a["kind"].string) && !seenAlerts.contains(a.id) {
            seenAlerts.insert(a.id)
            // Just arrived: within 10 minutes by this phone's clock, or (whatever this phone's clock says) newer than
            // anything the previous refresh had.
            if Firestore.nowMs - a["at"].int < 10 * 60_000 || (previousNewest > 0 && a["at"].int > previousNewest) {
                let who = a["name"].string.isEmpty ? tr("Someone in your circle") : a["name"].string
                let n = UNMutableNotificationContent()
                n.title = a["kind"].string == "SOS" ? tr("\(who) sent an SOS") : tr("\(who) hasn't checked in")
                n.body = emergencyDigits.isEmpty ? tr("Open HolySteps to see where they are. If they may be in danger, call your local emergency number.")
                    : tr("Open HolySteps to see where they are. If they may be in danger, call \(emergency).")
                n.sound = .default; n.interruptionLevel = .timeSensitive
                n.userInfo = ["route": "feature:Safety circle"]
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.id, content: n, trigger: nil))
            }
        }
    }

    /// This member's sealed card ({name}) with the public key others wrap new circle keys to.
    private func writeCard(uid: String, kid: Int) async {
        guard let k = key(kid) else { return }
        let path = "safetyCircles/\(circleId)/cards/\(uid)"
        guard var f = SGCrypto.envelope(key: k, kid: kid, payload: ["name": String(myCardName.prefix(80))], path: path, ttl: SGCrypto.days(400)) else { return }
        f["pub"] = .string(SGCrypto.publicKeyB64(SGKeys.deviceKey()))
        try? await Firestore.commit([.set(path, f)])
    }
    private var myCardName: String { myName.isEmpty ? (UserDefaults.standard.string(forKey: "name") ?? "") : myName }

    /// The starter wraps the circle key for every member whose card is under an older (or no) epoch, and rotates the
    /// key when someone this phone saw before has left.
    private func shareKey(cards: [FSDoc], members: [String], uid: String) async {
        let seenKey = "safetySeen.\(circleId)"
        let seen = Set(UserDefaults.standard.stringArray(forKey: seenKey) ?? members)
        UserDefaults.standard.set(members, forKey: seenKey)
        guard var ck = SGKeys.get(Self.scope(circleId))?.newest else { return }
        if !seen.subtracting(members).isEmpty {
            let next = ck.kid + 1, s = PairCrypto.newSecret()
            SGKeys.addEpoch(Self.scope(circleId), kid: next, secret: s)
            ck = (next, s)
            await writeCard(uid: uid, kid: next)
        }
        var writes: [FSWrite] = []
        for c in cards where c.id != uid && members.contains(c.id) && Int(c["kid"].int) < ck.kid {
            if let w = SG.keyringWrite(scope: Self.scope(circleId), base: "safetyCircles/\(circleId)", kid: ck.kid, to: c.id, pub: c["pub"].string, secret: ck.secret) {
                writes.append(w)
            }
        }
        if !writes.isEmpty { try? await Firestore.commit(writes) }
    }

    /// The server never gets a real name: "Member" (names travel sealed on the cards).
    func create(name: String) async {
        myName = name
        if let r = await call(["action": "create", "name": "Member"]), let cid = r["circleId"] as? String {
            SGKeys.addEpoch(Self.scope(cid), kid: 0, secret: PairCrypto.newSecret())
            await refresh()
        }
    }
    /// The code from the server plus the circle key: CODE-SECRET (the link carries it after "#").
    func invite() async {
        guard let r = await call(["action": "invite"]), let code = r["code"] as? String else { return }
        // After a key rotation the epoch goes along ("-3"), as Android does, so the joiner files the key under it.
        if let ck = SGKeys.get(Self.scope(circleId))?.newest { inviteCode = code + "-" + ck.secret + (ck.kid > 0 ? "-\(ck.kid)" : "") } else { inviteCode = code }
    }
    /// Splits a typed or scanned safety invite into the server's code, the circle key (nil for an older invite) and the
    /// key's epoch (0 unless the invite ends in "-<kid>", made after a rotation). Same form as Android's
    /// SafetyLogic.parseSealedInvite: CODE-SECRET or CODE-SECRET-KID.
    nonisolated static func splitInvite(_ input: String) -> (code: String, secret: String?, kid: Int) {
        let up = input.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        // The epoch, when present, is the last dash-separated part of 1 to 4 digits after the 24 code+key characters.
        var body = up, kid = 0
        if let r = up.range(of: "-[0-9]{1,4}$", options: .regularExpression) {
            let head = String(up[..<r.lowerBound])
            if head.filter({ $0.isASCII && ($0.isLetter || $0.isNumber) }).count == 8 + PairCrypto.secretChars {
                body = head; kid = Int(up[r].dropFirst()) ?? 0
            }
        }
        // The server's code is 8 characters (dashes and spaces optional); the circle key is the 16 after it.
        let t = String(body.filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
        if t.count == 8 + PairCrypto.secretChars {
            return (String(t.prefix(8)), String(t.suffix(PairCrypto.secretChars)), kid)
        }
        return (input.trimmingCharacters(in: .whitespaces).uppercased(), nil, 0)
    }
    func join(_ code: String, name: String) async {
        myName = name
        let parts = Self.splitInvite(code)
        if await call(["action": "join", "code": parts.code, "name": "Member"]) != nil {
            await refresh()
            if let s = parts.secret, inCircle {
                // The invite's key is for the epoch it names (0 unless rotated); a later rotation comes by keyring.
                SGKeys.addEpoch(Self.scope(circleId), kid: parts.kid, secret: s)
                await refresh()
            }
        }
    }
    func leave() async {
        if sharing { await stop(tell: false) }
        let old = circleId
        if await call(["action": "leave"]) != nil {
            try? await Firestore.commit([.delete("safetyCircles/\(old)/cards/\(uid ?? "")")])
            SGKeys.remove(Self.scope(old)); circleId = ""; owner = ""; await refresh()
        }
    }
    func remove(_ uid: String) async { if await call(["action": "remove", "uid": uid]) != nil { await refresh() } }

    enum AlertBinding: Equatable { case bound, timeOff, unverified, mismatch }

    /// How far the box's sealed time may be from the server's alert time and still count as in step. The sealed time
    /// comes from the sender's phone clock, which can be hours off, so this is wide; a bigger gap still shows the alert,
    /// marked "Time may be off".
    nonisolated static let alertSkewMs: Int64 = 12 * 3_600_000
    nonisolated static let alertTtlMs: Int64 = 72 * 3_600_000

    /// Whether an opened alert box belongs to the alert it came in (CONTRACT 2.6, the same test as Android's
    /// SafetyLogic.checkAlertBox). The sealed time is judged only against the server's alert time [at], never this
    /// phone's clock, and a clock gap on its own never hides an alert: an SOS must not vanish because two clocks disagree.
    /// `.mismatch` (dropped) only when it is clearly not this alert:
    /// - another kind (a SAFE relabeled as an SOS), or no request id / one that isn't the alert id's `_rid` suffix;
    /// - a replay: the request id was already seen on another alert ([seen]: rid → the alert id it first came in), or the
    ///   box was sealed more than 72 hours before the server's alert time.
    /// `.timeOff` (shown, "Time may be off") for a gap over 12 hours either way or no sealed time. A box from an older app
    /// carries none of kind/at/rid: `.unverified` (shown, marked) only while the alert itself is under 72 hours old.
    nonisolated static func alertBinding(kind: String, at: Int64, sealed p: [String: FSValue], id: String = "",
                                         now: Int64 = Firestore.nowMs, seen: [String: String] = [:]) -> AlertBinding {
        if p["kind"] == nil && p["at"] == nil && p["rid"] == nil { return now - at < alertTtlMs ? .unverified : .mismatch }
        guard let k = p["kind"]?.string, k == kind, let rid = p["rid"]?.string, !rid.isEmpty else { return .mismatch }
        if let us = id.lastIndex(of: "_"), String(id[id.index(after: us)...]) != rid { return .mismatch }
        if let first = seen[rid], first != id { return .mismatch }
        guard let t = p["at"]?.int, t > 0 else { return .timeOff }
        if at - t > alertTtlMs { return .mismatch }
        return abs(t - at) > alertSkewMs ? .timeOff : .bound
    }

    /// What goes inside an alert's box: who and where, plus the kind, time and request id it is bound to.
    nonisolated static func alertPayload(kind: String, rid: String, at: Int64, from: String, name: String,
                                         lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil) -> [String: Any] {
        var p: [String: Any] = ["kind": kind, "rid": rid, "at": at, "from": from, "name": name]
        if let lat, let lng { p["lat"] = lat; p["lng"] = lng; p["accuracy"] = max(0, accuracy ?? 0) }
        return p
    }

    /// An alert for the circle: the kind in the clear (the server needs it to push), everything else sealed, with the
    /// kind, time and request id repeated inside the box so the phones can check them.
    private func alert(_ kind: String, extra: [String: Any] = [:], location: CLLocation? = nil) async -> [String: Any]? {
        let rid = UUID().uuidString
        var body: [String: Any] = ["action": "alert", "kind": kind, "rid": rid, "circleId": circleId]
        body.merge(extra) { $1 }
        if let ck = circleKey {
            let p = Self.alertPayload(kind: kind, rid: rid, at: Firestore.nowMs, from: uid ?? "", name: String(myCardName.prefix(80)),
                                      lat: location?.coordinate.latitude, lng: location?.coordinate.longitude,
                                      accuracy: location?.horizontalAccuracy)
            if let box = PairCrypto.seal(ck.key, p, context: "safetyCircles/\(circleId)/alerts") { body["kid"] = ck.kid; body["box"] = box }
        }
        return await call(body)
    }

    // MARK: Live walk

    func start(hours: Int, dueMinutes: Int, name: String) async {
        guard inCircle, !sharing else { return }
        let now = Date().timeIntervalSince1970 * 1000
        sharing = true; startedAt = now; shareUntil = now + Double(min(max(hours, 1), 8)) * 3_600_000
        dueAt = dueMinutes > 0 ? now + Double(dueMinutes) * 60_000 : 0; distance = 0; last = nil; lastSent = 0
        myName = name
        loc.requestWhenInUseAuthorization(); loc.allowsBackgroundLocationUpdates = true; loc.showsBackgroundLocationIndicator = true
        loc.startUpdatingLocation()
        if dueAt > 0 { await call(["action": "due", "dueAt": Int64(dueAt)]); scheduleCheckIn() }
        _ = await alert("START")
    }
    private var myName = ""

    func stop(tell: Bool, checkin: Bool = false) async {
        let hadDue = dueAt > 0
        stopLocal()
        if let uid, inCircle { try? await Firestore.commit([.delete("safetyCircles/\(circleId)/walks/\(uid)")]) }
        if hadDue || checkin { var b: [String: Any] = ["action": "due", "dueAt": 0]; if checkin { b["checkin"] = true }; await call(b) }
        if tell && !sosActive { _ = await alert("ARRIVED") }
    }
    private func stopLocal() {
        loc.stopUpdatingLocation(); loc.allowsBackgroundLocationUpdates = false
        sharing = false; startedAt = 0; shareUntil = 0; dueAt = 0
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["safetyCheckIn"])
    }

    /// The safe-walk timer: a reminder on this phone when it's up. The server tells the circle 3 minutes later if no answer.
    private func scheduleCheckIn() {
        guard dueAt > 0 else { return }
        let n = UNMutableNotificationContent()
        n.title = tr("Are you OK?"); n.body = tr("Your safe-walk timer is up. Open HolySteps and tap I'm OK, or your circle is told in 3 minutes.")
        n.sound = .default; n.interruptionLevel = .timeSensitive
        n.userInfo = ["route": "feature:Safety circle"]
        let t = max(1, dueAt / 1000 - Date().timeIntervalSince1970)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "safetyCheckIn", content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: t, repeats: false)))
    }
    func extend(_ minutes: Int) async {
        dueAt = max(dueAt, Date().timeIntervalSince1970 * 1000) + Double(minutes) * 60_000
        await call(["action": "due", "dueAt": Int64(dueAt), "checkin": true]); scheduleCheckIn()
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations ls: [CLLocation]) {
        guard let l = ls.last, l.horizontalAccuracy >= 0, l.horizontalAccuracy < 200 else { return }
        Task { @MainActor in await self.publish(l) }
    }

    private func publish(_ l: CLLocation, force: Bool = false) async {
        guard sharing, inCircle, let uid else { return }
        let now = Date().timeIntervalSince1970 * 1000
        if shareUntil > 0, now > shareUntil { await stop(tell: true); return }
        if let p = last { distance += l.distance(from: p) }
        let moved = last.map { l.distance(from: $0) } ?? .infinity
        last = l
        guard force || now - lastSent >= 30_000 || (now - lastSent >= 8_000 && moved >= 6) else { return }
        lastSent = now
        // Sealed with the circle key; without it nothing is shared (the location never goes out in the clear).
        guard let ck = circleKey else { needsKey = true; return }
        let name = myCardName.isEmpty ? (members.first { $0.id == uid }?["displayName"].string ?? "Me") : myCardName
        let path = "safetyCircles/\(circleId)/walks/\(uid)"
        let payload: [String: Any] = [
            "name": String(name.prefix(80)), "activity": "WALK", "lat": l.coordinate.latitude, "lng": l.coordinate.longitude,
            "accuracy": max(0, l.horizontalAccuracy), "speedMps": min(120, max(0, l.speed)), "distanceM": min(1_000_000, distance),
            "startedAt": Int64(startedAt), "shareUntil": Int64(shareUntil), "dueAt": Int64(dueAt), "sos": sosActive]
        // Expires with the sharing window (at most 25 hours ahead), so a phone that went offline doesn't leave it behind.
        let ttl = min(max(shareUntil - now, 60_000), 25 * 3_600_000) / 1000
        guard let f = SGCrypto.envelope(key: ck.key, kid: ck.kid, payload: payload, path: path, ttl: ttl) else { return }
        try? await Firestore.commit([.set(path, f)])
    }

    // MARK: SOS

    func beginSos() {
        guard inCircle, sosCountdown == nil else { if !inCircle { message = tr("Make or join a circle first, so someone gets your SOS.") }; return }
        Task {
            for s in stride(from: 5, through: 1, by: -1) { sosCountdown = s; try? await Task.sleep(nanoseconds: 1_000_000_000); if sosCountdown == nil { return } }
            sosCountdown = nil; sosActive = true
            if dueAt > 0 { dueAt = 0; UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["safetyCheckIn"]) }
            loc.requestWhenInUseAuthorization()
            let p = loc.location
            // The location goes inside the sealed box only (the server relays it without being able to read it).
            if let r = await alert("SOS", location: p) {
                let n = r["members"] as? Int ?? 0
                let who = n == 1 ? "person" : "people"
                message = emergencyDigits.isEmpty ? tr("SOS sent to \(n) \(who) in your circle. If you're in danger, call your local emergency number now.")
                    : tr("SOS sent to \(n) \(who) in your circle. If you're in danger, call \(emergency) now.")
            } else {
                message = tr("Your SOS couldn't be sent: ") + message + " "
                    + (emergencyDigits.isEmpty ? tr("Call your local emergency number if you're in danger.") : tr("Call \(emergency) if you're in danger."))
            }
            if let p { await publish(p, force: true) }
        }
    }
    func cancelSos() { sosCountdown = nil }
    func imSafe() async {
        sosActive = false
        _ = await alert("SAFE", extra: ["checkin": true])
        if let p = last { await publish(p, force: true) }
    }
}

struct SafetyCircleView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var s = SafetyModel.shared
    @Environment(\.openURL) private var openURL
    /// The person's own emergency number (no default: HolySteps is used worldwide).
    @AppStorage("safetyEmergency") private var emergency = ""
    @State private var joining = false
    /// Filled in when this screen was opened from an invite link (JoinInviteView).
    @State private var code = InviteInbox.take("safety")
    @State private var hours = 2
    @State private var due = 0
    @State private var leaving = false
    private let tick = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("🛡️ SAFETY CIRCLE").font(.hs(12, .bold)).foregroundStyle(HS.readable(0x60A5FA))
                    T("Walk with people watching out for you").font(.hs(22)).foregroundStyle(HS.text)
                    T("A few people you trust see your live walk while you share it, get your SOS, and are told if you don't check in on time. Nothing is shared unless you start it.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    sosButton
                    if s.sosActive {
                        GoldButton(title: "I'm safe now") { Task { await s.imSafe() } }
                    }
                    // A call button only for the number the person saved (an iPhone can't open the dialer without one).
                    if let u = URL(string: "tel://" + SafetyModel.digits(emergency)), !SafetyModel.digits(emergency).isEmpty {
                        Button { openURL(u) } label: { Label(tr("Call \(emergency)"), systemImage: "phone.fill") }.buttonStyle(.bordered).tint(.red)
                    } else {
                        T("In an emergency, call your local emergency number.").font(.hs(13, .semibold)).foregroundStyle(HS.readable(0xF43F5E))
                    }
                    HStack(spacing: 10) {
                        T("Your emergency number").font(.hs(13)).foregroundStyle(HS.textSecondary)
                        TextField(tr("Add yours"), text: $emergency).keyboardType(.phonePad).textFieldStyle(.roundedBorder).frame(maxWidth: 150)
                    }
                    if !s.message.isEmpty { D(s.message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    if s.inCircle { circle } else {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                T("Start a circle, or join one with a code someone sent you.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                HStack {
                                    GoldButton(title: "Start a circle") { Task { await s.create(name: store.name) } }
                                    Button(tr("Join with code")) { joining = true }.buttonStyle(.bordered)
                                    ScanQRButton(label: "Scan") { c in Task { await s.join(c, name: store.name) } }
                                }
                            }
                        }
                    }
                    T("Allow notifications so your circle's SOS and missed check-in alerts can reach you even when HolySteps is closed. For an emergency, always call your local emergency number.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                }.padding(20)
            }.refreshable { await s.refresh() }
        }
        .task { await s.refresh() }
        .onReceive(tick) { _ in Task { await s.refresh() } }
        .alert(tr("Join a safety circle"), isPresented: $joining) {
            TextField(tr("Code"), text: $code).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Join")) { let c = code; code = ""; Task { await s.join(c, name: store.name) } }
            Button(tr("Cancel"), role: .cancel) { code = "" }
        }
        .alert(tr("Leave your circle?"), isPresented: $leaving) {
            Button(tr("Leave"), role: .destructive) { Task { await s.leave() } }
            Button(tr("Stay"), role: .cancel) {}
        }
    }

    @ViewBuilder private var sosButton: some View {
        if let c = s.sosCountdown {
            Button { s.cancelSos() } label: {
                D(tr("Sending SOS in \(c)… tap to cancel")).font(.hs(17, .bold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(18)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.orange))
            }.buttonStyle(.plain)
        } else {
            Button { s.beginSos() } label: {
                T("🆘 SOS").font(.hs(22, .bold)).foregroundStyle(.white).frame(maxWidth: .infinity).padding(18)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.red))
            }.buttonStyle(.plain)
            .accessibilityHint(tr("Sends an SOS with your location to your circle after 5 seconds"))
        }
    }

    @ViewBuilder private var circle: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                if s.sharing {
                    T("📍 Sharing your walk").font(.hs(15, .bold)).foregroundStyle(HS.gold)
                    if s.dueAt > 0 {
                        D(tr("Check in by \(Date(timeIntervalSince1970: s.dueAt / 1000).formatted(date: .omitted, time: .shortened))")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                        HStack {
                            Button(tr("I'm OK, 15 more min")) { Task { await s.extend(15) } }.buttonStyle(.bordered)
                        }
                    }
                    GoldButton(title: "I've arrived, stop sharing") { Task { await s.stop(tell: true, checkin: s.dueAt > 0) } }
                } else {
                    T("Share a walk").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    Picker(tr("Share for"), selection: $hours) { ForEach([1, 2, 4, 8], id: \.self) { Text(tr("\($0) h")).tag($0) } }.pickerStyle(.segmented)
                    Picker(tr("Safe-walk timer"), selection: $due) {
                        ForEach([0, 30, 45, 60, 90, 120], id: \.self) { Text($0 == 0 ? tr("No timer") : tr("\($0) min")).tag($0) }
                    }
                    GoldButton(title: "Start sharing") { Task { await s.start(hours: hours, dueMinutes: due, name: store.name) } }
                }
            }
        }
        if !s.walks.isEmpty {
            T("Walking now").font(.hs(13, .bold)).foregroundStyle(HS.textMuted)
            ForEach(s.walks) { w in
                let age = Firestore.nowMs - w["updatedAt"].int, ended = w["shareUntil"].int > 0 && w["shareUntil"].int < Firestore.nowMs
                Button {
                    // Built with URLComponents so a name with & or # can't change the map link.
                    var map = URLComponents(string: "https://maps.apple.com/")!
                    map.queryItems = [URLQueryItem(name: "ll", value: "\(w["lat"].double),\(w["lng"].double)"), URLQueryItem(name: "q", value: w["displayName"].string)]
                    if let u = map.url { openURL(u) }
                } label: {
                    HStack {
                        D(w["sos"].bool ? "🆘" : "🚶")
                        VStack(alignment: .leading) {
                            D(w["displayName"].string).font(.hs(14, .bold)).foregroundStyle(HS.text)
                            D(ended ? tr("Stopped sharing") : age < 90_000 ? tr("Live · \(String(format: "%.1f", w["distanceM"].double / 1000)) km") : tr("Last seen \(age / 60_000) min ago"))
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer(); Image(systemName: "map").foregroundStyle(HS.textMuted)
                    }.padding(12).background(RoundedRectangle(cornerRadius: 12).fill(w["sos"].bool ? Color.red.opacity(0.15) : HS.text.opacity(0.04)))
                }.buttonStyle(.plain)
            }
        }
        if !s.alerts.isEmpty {
            T("Recent").font(.hs(13, .bold)).foregroundStyle(HS.textMuted)
            ForEach(s.alerts.prefix(10)) { a in
                let k = a["kind"].string
                let what = ["SOS": "sent an SOS", "SAFE": "is safe now", "OVERDUE": "didn't check in on time", "START": "started a walk", "ARRIVED": "finished their walk", "CHECKIN": "checked in", "JOINED": "joined the circle"][k] ?? k
                HStack {
                    D(tr("\(a["name"].string) \(tr(what))")).font(.hs(13, k == "SOS" || k == "OVERDUE" ? .bold : .regular)).foregroundStyle(k == "SOS" ? Color.red : HS.text)
                    if a["unverified"].bool { T("Unverified").font(.hs(11)).foregroundStyle(HS.textMuted) }
                    if a["timeOff"].bool { T("Time may be off").font(.hs(11)).foregroundStyle(HS.textMuted) }
                    Spacer()
                    D(Date(timeIntervalSince1970: Double(a["at"].int) / 1000).formatted(date: .omitted, time: .shortened)).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
        }
        if s.needsKey {
            T("Your circle is moving to end-to-end encryption. Your live walk is shared once the person who started the circle opens the updated HolySteps, or after you join again with a new invite.")
                .font(.hs(12)).foregroundStyle(HS.readable(0xF59E0B))
        } else {
            T("🔒 Names and locations are end-to-end encrypted: only your circle can see them. HolySteps can't.")
                .font(.hs(11)).foregroundStyle(HS.textMuted)
        }
        T(tr("Your circle · \(s.members.count)")).font(.hs(13, .bold)).foregroundStyle(HS.textMuted)
        ForEach(s.members) { mem in
            HStack {
                D(mem.id == s.uid ? tr("You") : mem["displayName"].string).font(.hs(14)).foregroundStyle(HS.text)
                if mem.id == s.owner { T("· started it").font(.hs(11)).foregroundStyle(HS.textMuted) }
                Spacer()
                if s.owner == s.uid && mem.id != s.uid { Button(tr("Remove")) { Task { await s.remove(mem.id) } }.font(.hs(12)) }
            }
        }
        HStack {
            Button(tr("Invite someone")) { Task { await s.invite() } }.buttonStyle(.bordered)
            Button(tr("Leave circle"), role: .destructive) { leaving = true }.font(.hs(12))
        }
        if !s.inviteCode.isEmpty {
            HStack {
                D(s.inviteCode).font(.system(.title3, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                ShareLink(item: s.inviteCode, message: Text(tr("Join my HolySteps safety circle: open Profile, then Safety circle, tap Join with code and enter it.") + "\n" + ShareLinks.text(.invite))) { Image(systemName: "square.and.arrow.up") }
            }
            ShowQRButton(code: s.inviteCode, kind: "safety", label: "Show QR code to scan")
            T("The code works once and expires soon.").font(.hs(11)).foregroundStyle(HS.textMuted)
        }
    }
}
