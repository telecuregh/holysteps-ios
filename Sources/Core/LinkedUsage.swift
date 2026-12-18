import Foundation
import Security
import SwiftUI

extension Notification.Name {
    /// Posted on the main queue when the server switch, the notice state or the install ID changed (so the Privacy and Help rows redraw).
    static let linkedUsageChanged = Notification.Name("holysteps.linkedUsageChanged")
}

/// "Screens and features I use": the screens and features the person opens, when, and any errors, tied to a random install
/// ID, to improve the app experience. OFF unless the server's config says `linked_analytics: true` (the owner's switch), and
/// then only for an adult who has "Share anonymous usage counts" on and tapped OK on the one-time notice. Never in Teen Mode,
/// a Kids Profile or before the age group is known. Never anything the person wrote or logged; wellness areas are only ever
/// `health_area`. Rules and tests: LinkedUsageLogic.swift. Server: /holysteps/api/v2/la/events and /la/delete.
///
/// The ID is 16 bytes from SecRandomCopyBytes (32 hex characters), made only when the person taps OK, kept sealed with the
/// app's other settings (not the Keychain, so a reinstall makes a new one), and left out of backups and "My data" exports.
final class LinkedUsage: @unchecked Sendable {
    static let shared = LinkedUsage()

    static let stateKey = "linked.state"
    static let offKey = "linked.off"
    static let serverKey = "linked.serverOn"
    static let daysKey = "linked.days"
    static let checkedKey = "linked.checkedAt"
    static let eventsURL = URL(string: AppLinks.site + LinkedLogic.eventsPath)!
    static let deleteURL = URL(string: AppLinks.site + LinkedLogic.deletePath)!
    static let nameURL = URL(string: AppLinks.site + LinkedLogic.namePath)!
    static let configURL = URL(string: AppLinks.site + LinkedLogic.configPath)!

    private let lock = NSLock()
    private let d: UserDefaults
    private var cache: LinkedState??
    private var dirty = false
    private var persisting = false
    private var sending = false
    private var waitUntil = Date.distantPast
    private var lastFlush = Date.distantPast

    init(defaults: UserDefaults = .hs) { d = defaults }

    // MARK: Switches

    /// The owner's switch, from the last config answer (a failure to read it keeps it off).
    var serverOn: Bool { d.bool(forKey: Self.serverKey) }
    /// Days the server keeps events (14 to 90), for the notice.
    var keepDays: Int { let v = d.integer(forKey: Self.daysKey); return (14...90).contains(v) ? v : 90 }
    /// "No thanks", or the Privacy switch turned off.
    var off: Bool { d.bool(forKey: Self.offKey) }

    private var adult: Bool { AgeGate.band == .adult && !TeenProfile.isTeen && !KidsMode.active }
    private var countsOn: Bool { UsageCounts.shared.enabled }
    private var countsNoticeSeen: Bool { d.bool(forKey: UsageCounts.noticeKey) }

    /// Any state, the notice answered or not.
    private func read() -> LinkedState? {
        lock.lock(); defer { lock.unlock() }
        return loadLocked()
    }
    private func loadLocked() -> LinkedState? {
        if let c = cache { return c }
        let s = d.data(forKey: Self.stateKey).flatMap { try? JSONDecoder().decode(LinkedState.self, from: $0) }.flatMap { LinkedLogic.isID($0.id) ? $0 : nil }
        cache = .some(s)
        return s
    }

    var noticeSeen: Bool { read()?.noticeSeen == true }
    /// The install ID, or nil until the person said OK.
    var installID: String? { read()?.id }
    /// "Support ID" as the person reads it (groups of four), nil when there is none.
    var supportID: String? { LinkedLogic.supportID(installID) }

    /// The linked switch as the Privacy screen shows it: on once the person said OK and nothing turned it off.
    var isOn: Bool { allowed }

    var allowed: Bool {
        LinkedLogic.allowed(serverOn: serverOn, adult: adult, countsOn: countsOn, countsNoticeSeen: countsNoticeSeen, linkedOff: off, linkedNoticeSeen: noticeSeen)
    }

    /// The one-time notice should be on screen now.
    var needsNotice: Bool {
        LinkedLogic.needsNotice(serverOn: serverOn, adult: adult, countsOn: countsOn, countsNoticeSeen: countsNoticeSeen, linkedOff: off, linkedNoticeSeen: noticeSeen)
    }

    /// The Privacy switch is shown only while the server has the feature on, for an adult, with counts on.
    var switchShown: Bool { serverOn && adult && countsOn }

    /// The optional "Name for support" field is shown only when linked usage is allowed right now (the server has it on, an adult,
    /// usage counts on, the person tapped OK, the switch is on) and the ID exists.
    var nameFieldShown: Bool { allowed && installID != nil }
    /// The name the person saved, if any (kept with the ID, cleared with it).
    var savedName: String? { read()?.name }

    /// What saving a name did, for the screen.
    enum NameOutcome: Equatable {
        case saved, cleared, rejected(LinkedNameProblem), serverRefused, unavailable, failed
    }

    /// Checks the typed name, sends it (an empty one clears it) and keeps it here only after the server said 204. A 404 means the
    /// owner's switch is off: the field goes away and the local name is dropped.
    func saveName(_ raw: String) async -> NameOutcome {
        guard nameFieldShown, let id = installID else { return .unavailable }
        let clean: String
        switch LinkedName.check(raw) {
        case .empty: clean = ""
        case .ok(let n): clean = n
        case .rejected(let why): return .rejected(why)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: LinkedName.body(id: id, name: clean)) else { return .failed }
        var r = URLRequest(url: Self.nameURL, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(ConfigGate.appVersion, forHTTPHeaderField: "X-HS-App-Version")
        r.httpBody = data
        let (status, _) = await UsageCounts.perform(r)
        switch LinkedName.decide(status: status) {
        case .saved:
            setLocalName(clean.isEmpty ? nil : clean, forID: id)
            changed()
            return clean.isEmpty ? .cleared : .saved
        case .invalid: return .serverRefused
        case .off:
            d.set(false, forKey: Self.serverKey)
            setLocalName(nil, forID: id)
            dropQueue(); changed()
            return .unavailable
        case .failed: return .failed
        }
    }

    private func setLocalName(_ name: String?, forID id: String) {
        lock.lock()
        if var s = loadLocked(), s.id == id { s.name = name; cache = .some(s); dirty = true }
        lock.unlock()
        persistNow()
    }

    private func changed() {
        DispatchQueue.main.async { NotificationCenter.default.post(name: .linkedUsageChanged, object: nil) }
    }

    // MARK: The person's answers

    /// "OK" on the notice, or the Privacy switch turned on: this phone gets its random ID.
    func accept() {
        guard serverOn, adult, countsOn else { return }
        lock.lock()
        var s = loadLocked()
        if s == nil || !LinkedLogic.isID(s!.id), let id = Self.randomID() { s = LinkedState(id: id, noticeSeen: true) }
        s?.noticeSeen = true
        cache = .some(s)
        dirty = true
        lock.unlock()
        d.removeObject(forKey: Self.offKey)
        persistNow()
        changed()
    }

    /// "No thanks", closing the notice, or the Privacy switch turned off: the linked layer stops; the anonymous counts go on.
    func decline() {
        d.set(true, forKey: Self.offKey)
        forgetEverywhere()
        changed()
    }

    /// Usage counts were turned off: the ID is deleted on the server and here.
    func countsTurnedOff() { forgetEverywhere(); changed() }

    /// The age band changed to a teen's: same (a Kids Profile being open only pauses it, via the gate).
    func ageOrModeChanged() { if TeenProfile.isTeen || AgeGate.band == .teen { forgetEverywhere(); changed() } }

    /// "Erase all my data on this phone": the server is asked first (up to 4 seconds), then the phone forgets. A later setup makes a new ID.
    func eraseData() async {
        let id = read()?.id
        if let id { _ = await Self.deleteRemote(id) }
        clearLocal()
        changed()
    }

    private func clearLocal() {
        lock.withLock { cache = .some(nil); dirty = false }
        d.removeObject(forKey: Self.stateKey); d.removeObject(forKey: Self.offKey)
    }

    /// Forgets the ID and the queue here, and asks the server to delete everything kept for the ID (best effort).
    private func forgetEverywhere() {
        lock.lock()
        let id = loadLocked()?.id
        cache = .some(nil); dirty = false
        lock.unlock()
        d.removeObject(forKey: Self.stateKey)
        if let id { Task { _ = await Self.deleteRemote(id) } }
    }

    // MARK: Recording (called from the same places that feed the anonymous counts)

    /// New aggregate-analytics events in a day's dictionary ("e:<kind>.<id>") become linked events under the same names.
    func observe(before: [String: Int], after: [String: Int], screen: String?) {
        guard allowed else { return }
        var pending: [(String, String)] = []
        for (k, v) in after where k.hasPrefix(UsageLogic.evPrefix) {
            let grew = v - (before[k] ?? 0)
            guard grew > 0 else { continue }
            let rest = k.dropFirst(UsageLogic.evPrefix.count)
            guard let dot = rest.firstIndex(of: ".") else { continue }
            for _ in 0..<min(grew, 3) { pending.append((String(rest[..<dot]), String(rest[rest.index(after: dot)...]))) }
        }
        guard !pending.isEmpty else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        lock.lock()
        guard var s = loadLocked() else { lock.unlock(); return }
        for (kind, id) in pending {
            if let e = LinkedLogic.fromFeatureEvent(kind: kind, id: id, screen: screen, nowMs: Int(nowMs)) {
                LinkedLogic.record(&s, e.n, e.p ?? [:], nowMs: nowMs)
            }
        }
        cache = .some(s); dirty = true
        lock.unlock()
        persistSoon()
    }

    /// A screen was opened, by the feature it is (never a route's arguments, never anything typed).
    func screenOpened(_ feature: String) {
        guard allowed else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        lock.lock()
        guard var s = loadLocked() else { lock.unlock(); return }
        let changedState = LinkedLogic.screen(&s, feature, nowMs: nowMs)
        if changedState { cache = .some(s); dirty = true }
        lock.unlock()
        if changedState { persistSoon() }
    }

    /// One of the Today card's fixed ids (TodayEvent), with no properties: a name and a time, never any content.
    func named(_ name: String) {
        guard allowed, TodayEvent(rawValue: name) != nil else { return }
        let nowMs = Date().timeIntervalSince1970 * 1000
        lock.lock()
        guard var s = loadLocked() else { lock.unlock(); return }
        let queued = LinkedLogic.record(&s, name, nowMs: nowMs)
        if queued { cache = .some(s); dirty = true }
        lock.unlock()
        if queued { persistSoon() }
    }

    // MARK: Saving

    private func persistSoon() {
        lock.lock()
        if persisting { lock.unlock(); return }
        persisting = true
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { [weak self] in self?.persistNow() }
    }

    func persistNow() {
        lock.lock()
        persisting = false
        guard dirty, let s = cache ?? nil, let data = try? JSONEncoder().encode(s) else { lock.unlock(); return }
        dirty = false
        lock.unlock()
        d.set(data, forKey: Self.stateKey)
    }

    // MARK: The server

    /// Reads the owner's switch from the app config (at most every 6 hours; a failure keeps the last answer, and no answer ever means off).
    func checkServer(force: Bool = false) async {
        let last = d.double(forKey: Self.checkedKey)
        let now = Date().timeIntervalSince1970
        guard force || now - last >= LinkedLogic.configEverySeconds || last == 0 || last > now else { return }
        d.set(now, forKey: Self.checkedKey)
        var r = URLRequest(url: Self.configURL, timeoutInterval: 15)
        r.cachePolicy = .reloadIgnoringLocalCacheData
        let (status, data) = await UsageCounts.perform(r)
        guard status == 200, let data, let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            if d.bool(forKey: Self.serverKey) == false { return }
            d.set(false, forKey: Self.serverKey)   // can't be read: treated as off
            changed(); return
        }
        let says = LinkedLogic.serverSays(j)
        let was = d.bool(forKey: Self.serverKey)
        d.set(says.on, forKey: Self.serverKey)
        d.set(says.days, forKey: Self.daysKey)
        if !says.on { dropQueue() }
        if was != says.on { changed() }
    }

    private func dropQueue() {
        lock.lock()
        if var s = loadLocked(), !s.q.isEmpty { s.q = []; cache = .some(s); dirty = true }
        lock.unlock()
        persistSoon()
    }

    /// Sends what is waiting (up to 3 batches): when 40 or more events are waiting, every 5 minutes, and when the app goes to the
    /// background (`force`). 204 and other 4xx drop the batch; 404 "off" drops the queue and stops; 429 drops it and waits; 5xx and
    /// network errors keep it for later.
    func flush(force: Bool = false) async {
        guard beginFlush(force: force) else { return }
        defer { endFlush() }
        let version = ConfigGate.appVersion
        let paid = await MainActor.run { AccountStore.shared.hasAnyPlan }
        let lang = LinkedUsage.langLabel(I18n.shared.language)
        for _ in 0..<LinkedLogic.maxBatchesPerFlush {
            guard let data = nextBatch(version: version, paid: paid, lang: lang) else { return }
            var r = URLRequest(url: Self.eventsURL, timeoutInterval: 20)
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue(version, forHTTPHeaderField: "X-HS-App-Version")
            r.httpBody = data
            let (status, _) = await UsageCounts.perform(r)
            switch LinkedLogic.decide(status: status) {
            case .keep:
                persistSoon(); return
            case .off:
                d.set(false, forKey: Self.serverKey)
                dropQueue(); changed(); return
            case .dropAndWait:
                removeSent(); lock.withLock { waitUntil = Date().addingTimeInterval(3600) }; return
            case .drop:
                removeSent()
            }
        }
    }

    /// True when a send may start now (allowed, not waiting after a 429, something queued and due).
    private func beginFlush(force: Bool) -> Bool {
        guard allowed else { return false }
        return lock.withLock {
            guard Date() >= waitUntil, !sending else { return false }
            let waiting = loadLocked()?.q.count ?? 0
            let due = force || waiting >= LinkedLogic.flushAt || Date().timeIntervalSince(lastFlush) >= LinkedLogic.flushEverySeconds
            guard waiting > 0, due else { return false }
            sending = true; lastFlush = Date()
            return true
        }
    }
    private func endFlush() { lock.withLock { sending = false } }

    /// The next batch's JSON, or nil when nothing is left or the gate closed.
    private func nextBatch(version: String, paid: Bool, lang: String) -> Data? {
        guard allowed else { return nil }
        let nowDate = Date(), nowMs = nowDate.timeIntervalSince1970 * 1000
        let first = UsageCounts.shared.firstDay.flatMap { UsageLogic.ordinal($0) }
        let today = UsageLogic.ordinal(AppStore.dayKey(nowDate))
        let days = (first != nil && today != nil) ? Double(max(0, today! - first!)) : 0
        let camp = AttributionLogic.linkedCamp(InstallCampaign.load(d), now: nowDate.timeIntervalSince1970)
        let body: [String: Any]? = lock.withLock {
            guard var s = loadLocked() else { return nil }
            let b = LinkedLogic.payload(&s, version: version, plan: paid ? "paid" : "free", lang: lang, tenureDays: days, camp: camp, nowMs: nowMs)
            cache = .some(s); dirty = true
            return b
        }
        guard let body else { persistSoon(); return nil }
        return try? JSONSerialization.data(withJSONObject: body)
    }

    private func removeSent() {
        lock.lock()
        if var s = loadLocked() { s.q.removeFirst(min(LinkedLogic.batch, s.q.count)); cache = .some(s); dirty = true }
        lock.unlock()
        persistSoon()
    }

    /// The segment language: es for Spanish, en for everything else (the server's list is en and es).
    static func langLabel(_ tag: String) -> String { UsageLogic.lang(tag) == "es" ? "es" : "en" }

    /// POST /la/delete {"id"}: 204 whether or not anything was kept. Best effort, at most 4 seconds.
    static func deleteRemote(_ id: String) async -> Bool {
        guard LinkedLogic.isID(id), let data = try? JSONSerialization.data(withJSONObject: ["id": id]) else { return false }
        var r = URLRequest(url: deleteURL, timeoutInterval: 4)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = data
        let (status, _) = await UsageCounts.perform(r)
        return status == 204
    }

    /// 16 bytes from the system's secure random source as 32 hex characters. Never made from anything about the phone or person.
    static func randomID() -> String? {
        var b = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, b.count, &b) == errSecSuccess else { return nil }
        return LinkedLogic.newID(from: b)
    }
}
