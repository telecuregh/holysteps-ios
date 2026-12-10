import Foundation
import Combine

/// My Faith Family's sealed mailbox (TREE-CONTRACT.md 3.6, 3.7, 4.2): reads the boxes of this phone's invites, writes
/// this phone's one slot in the box of the person who brought it, and sends the weekly size bucket.
///
/// Every call goes to https://holysteps.org/holysteps/api/family/… with a JSON body on an ephemeral session: no sign-in
/// header, no cookies, no app or device id headers, nothing about the account. Errors are silent (the phone keeps
/// what it knows) and the next app open tries again. Teens, Kids Mode and the switch off: no calls at all.
enum FaithFamilySync {
    static let base = "https://holysteps.org/holysteps/api/family"
    static let timeout: TimeInterval = 15
    static let maxIdsPerRead = 64

    /// Ephemeral, cookie-free, cache-free, no extra headers.
    static let configuration: URLSessionConfiguration = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.urlCredentialStorage = nil
        c.httpAdditionalHeaders = [:]
        c.timeoutIntervalForRequest = FaithFamilySync.timeout
        c.timeoutIntervalForResource = FaithFamilySync.timeout
        return c
    }()
    static let session = URLSession(configuration: FaithFamilySync.configuration)

    /// Whether this phone may call the mailbox at all.
    static func canCall(teen: Bool = TeenProfile.isTeen, kids: Bool = KidsMode.active, flagOn: Bool = FaithFamilyFlag.isOn) -> Bool {
        flagOn && !teen && !kids
    }

    // MARK: Requests (built here so the tests can see exactly what is sent)

    static func request(_ path: String, body: [String: Any], timeout: TimeInterval = FaithFamilySync.timeout) -> URLRequest {
        var r = URLRequest(url: URL(string: base + path)!, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        r.httpMethod = "POST"
        r.httpShouldHandleCookies = false
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }

    static func slotBody(b: String, w: String, box: String) -> [String: Any] { ["v": 1, "b": b, "w": w, "box": box] }
    static func deleteBody(b: String, w: String) -> [String: Any] { ["v": 1, "b": b, "w": w] }
    static func readBody(ids: [String]) -> [String: Any] { ["v": 1, "ids": ids] }
    static func tallyBody(week: String, bucket: String) -> [String: Any] { ["v": 1, "week": week, "bucket": bucket] }

    static func randomHex64() -> String {
        var g = SystemRandomNumberGenerator()
        return (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }

    /// The read requests' id lists: at most 64 per request, each padded with random decoy ids to a multiple of 8
    /// (at least 8), in random order. Decoys get no answer (nothing is stored under them).
    static func paddedIdLists(_ real: [String], decoy: () -> String = FaithFamilySync.randomHex64) -> [[String]] {
        var unique: [String] = []
        for id in real where FaithFamily.isHex64(id) && !unique.contains(id) { unique.append(id) }
        guard !unique.isEmpty else { return [] }
        return stride(from: 0, to: unique.count, by: maxIdsPerRead).map { i in
            var ids = Array(unique[i..<min(i + maxIdsPerRead, unique.count)])
            let target = max(8, Int((Double(ids.count) / 8).rounded(.up)) * 8)
            while ids.count < target { ids.append(decoy()) }
            return ids.shuffled()
        }
    }

    // MARK: Calls

    private static func send(_ r: URLRequest) async -> (Int, Data)? {
        guard let (data, resp) = try? await session.data(for: r) else { return nil }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    /// Reads every box this phone made an invite for. False when any request failed (the screen then says so).
    @discardableResult
    static func readAll(today: String = AppStore.dayKey()) async -> Bool {
        guard canCall(), let state = FaithFamilyStore.load() else { return true }
        let real = Set(FaithFamily.readIds(state, today: today))
        var ok = true
        for ids in paddedIdLists(Array(real)) {
            guard let (code, data) = await send(request("/read", body: readBody(ids: ids))), code == 200,
                  let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let boxes = o["boxes"] as? [String: Any] else { ok = false; continue }
            var rows: [String: [(s: String, box: String)]] = [:]
            for (b, list) in boxes where real.contains(b) {
                rows[b] = ((list as? [[String: Any]]) ?? []).compactMap { (r: [String: Any]) -> (s: String, box: String)? in
                    guard let s = r["s"] as? String, let box = r["box"] as? String else { return nil }
                    return (s, box)
                }
            }
            let asked = Set(ids).intersection(real)
            FaithFamilyStore.update { FaithFamily.applyRead(&$0, rows: rows, asked: asked, today: today) }
        }
        return ok
    }

    /// Writes this phone's slot in its parent's box when (n, k) changed or the last write is 30+ days old.
    @discardableResult
    static func putIfNeeded(today: String = AppStore.dayKey()) async -> Bool {
        guard canCall(), let s = FaithFamilyStore.load(), let p = s.parent, let nk = FaithFamily.pendingPut(s, today: today),
              let box = FaithFamily.sealSlot(t: p.t, n: nk.n, k: nk.k, jw: p.jw) else { return true }
        guard let (code, _) = await send(request("/slot", body: slotBody(b: p.b, w: p.w, box: box))), (200..<300).contains(code) else { return false }
        FaithFamilyStore.update { (st: inout FFState) in
            guard st.parent?.w == p.w else { return }
            st.parent?.lastPut = today; st.parent?.lastN = nk.n; st.parent?.lastK = nk.k
        }
        return true
    }

    /// Once per ISO week, only with direct >= 1: the size bucket. Nothing else.
    static func tallyIfDue(now: Date = Date()) async {
        let week = FaithFamily.isoWeek(now)
        guard canCall(), let s = FaithFamilyStore.load(), let bucket = FaithFamily.pendingTally(s, week: week) else { return }
        guard let (code, _) = await send(request("/tally", body: tallyBody(week: week, bucket: bucket))), (200..<300).contains(code) else { return }
        FaithFamilyStore.update { $0.lastTallyWeek = week }
    }

    /// "Remove who brought me": the slot is deleted, then the parent is forgotten (also when the call fails: the row then
    /// expires by itself). Returns whether the server confirmed.
    @discardableResult
    static func removeParent(timeout: TimeInterval = FaithFamilySync.timeout) async -> Bool {
        guard let p = FaithFamilyStore.load()?.parent else { return true }
        let r = await send(request("/slot/delete", body: deleteBody(b: p.b, w: p.w), timeout: timeout))
        FaithFamilyStore.update { (st: inout FFState) in if st.parent?.w == p.w { st.parent = nil } }
        return r.map { (200..<300).contains($0.0) } ?? false
    }

    /// Account deletion and "Erase all my data": the parent slot is deleted (best effort, 5 s), then the whole state.
    static func leaveAndForget() async {
        if let p = FaithFamilyStore.load()?.parent, FaithFamilyFlag.isOn {
            _ = await send(request("/slot/delete", body: deleteBody(b: p.b, w: p.w), timeout: 5))
        }
        FaithFamilyStore.erase()
    }
}

/// When the mailbox is used: on app foreground, at most once per calendar day for the read (after the first 5 seconds),
/// then the parent slot after a random 2–20 minute pause while the app runs (never in the same burst as the read), and
/// the tally once per ISO week. A pause cut short by the app closing simply happens at a later open.
@MainActor
final class FaithFamilyRunner: ObservableObject {
    static let shared = FaithFamilyRunner()
    static let readDayKey = "faithFamily.lastSyncDay"

    /// The last read failed: the screen shows "Couldn't update counts right now…".
    @Published private(set) var lastReadFailed = false
    private var running = false
    private var putTask: Task<Void, Never>?

    static var uiTest: Bool { ProcessInfo.processInfo.arguments.contains("-uiTestReset") }

    /// Makes the state once (firstOpenDay), then syncs if it's due.
    func appForeground() {
        guard !Self.uiTest, !TeenProfile.isTeen, !KidsMode.active else { return }
        FaithFamilyStore.state()
        guard FaithFamilySync.canCall(), !running else { return }
        running = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            await self?.run()
            self?.running = false
        }
    }

    private func run() async {
        guard FaithFamilySync.canCall() else { return }
        let today = AppStore.dayKey(), d = UserDefaults.standard
        if d.string(forKey: Self.readDayKey) != today {
            d.set(today, forKey: Self.readDayKey)
            lastReadFailed = !(await FaithFamilySync.readAll(today: today))
            await FaithFamilySync.tallyIfDue()
        }
        schedulePut()
    }

    /// The parent slot, after a random pause of 2 to 20 minutes.
    func schedulePut() {
        guard putTask == nil, let s = FaithFamilyStore.load(), FaithFamily.pendingPut(s, today: AppStore.dayKey()) != nil else { return }
        let delay = UInt64.random(in: 120...1200) * 1_000_000_000
        putTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delay)
            if !Task.isCancelled { await FaithFamilySync.putIfNeeded() }
            self?.putTask = nil
        }
    }

    /// The screen's pull to refresh: a read now (same rules: no account, decoys), at most once a minute.
    private var lastManual = Date.distantPast
    func refreshNow() async {
        guard FaithFamilySync.canCall(), Date().timeIntervalSince(lastManual) > 60 else { return }
        lastManual = Date()
        lastReadFailed = !(await FaithFamilySync.readAll())
    }
}
