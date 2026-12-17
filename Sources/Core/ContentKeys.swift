import CryptoKit
import Foundation

/// Paid content that can be locked again (owner, Dec 15: "if a cracked app comes online we must be able to re-lock").
/// Server: src/localOnly/contentKeys.ts.
///
///   GET /holysteps/api/v2/content/keys   X-HS-Pass (a plan) + X-HS-Integrity (App Attest) + X-HS-App-Version
///     → {v:1, keys:[{kid, plan, key (base64url, 32 bytes)}], current, rotatesAt}   only for the plans the pass carries
///     401 pass_expired / 402 plan_required / 403 integrity_* → keys dropped; 426 update_required → ConfigGate locks.
///   GET /holysteps/paid/index.json and /holysteps/paid/<kid>/<plan>/<path>.hse (ciphertext, public)
///   file = "HSE1" ‖ kid (7 ASCII) ‖ nonce (12) ‖ AES-256-GCM ciphertext ‖ tag (16),
///   AAD = "hs-content-v1|" + kid + "|" + plan + "|" + path
///
/// Keys are kept sealed on this phone (SealedDefaults), replaced at every answer (a rotated month's key goes), dropped
/// when the plan ends, when the server says "not entitled", or when this build must update. Files stay encrypted on
/// disk and are opened in memory only while EntitlementGate keeps their plan open. Nothing about the person is sent.
enum ContentKeys {
    static let url = URL(string: AppLinks.site + "/holysteps/api/v2/content/keys")!
    static let storeKey = "contentKeys.v1"
    static let versionHeader = "X-HS-App-Version"

    struct KeySet: Equatable {
        var keys: [String: Data]      // "kid|plan" → 32 bytes
        var current: String
        var rotatesAt: Int64
        var plans: Set<String> { Set(keys.keys.compactMap { $0.split(separator: "|").last.map(String.init) }) }
    }

    enum OpenError: Error { case notContent, noKey, locked }

    // MARK: Pure (tested)

    static func parse(_ j: [String: Any]) -> KeySet? {
        guard let list = j["keys"] as? [[String: Any]] else { return nil }
        var keys: [String: Data] = [:]
        for k in list {
            guard let kid = k["kid"] as? String, let plan = k["plan"] as? String, Plan(rawValue: plan) != nil,
                  let raw = k["key"] as? String, let key = base64url(raw), key.count == 32 else { continue }
            keys["\(kid)|\(plan)"] = key
        }
        return KeySet(keys: keys, current: j["current"] as? String ?? "", rotatesAt: (j["rotatesAt"] as? NSNumber)?.int64Value ?? 0)
    }

    static func base64url(_ s: String) -> Data? {
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        return Data(base64Encoded: b)
    }

    /// The kid a content file was sealed under.
    static func kid(of file: Data) -> String? {
        guard file.count > 4 + 7 + 12 + 16, file.prefix(4) == Data("HSE1".utf8) else { return nil }
        return String(data: file.subdata(in: file.startIndex + 4 ..< file.startIndex + 11), encoding: .ascii)
    }

    /// Opens one content file with its key (the reference is openFile in contentKeys.ts).
    static func decrypt(_ file: Data, key: Data, plan: String, path: String) throws -> Data {
        guard let kid = kid(of: file) else { throw OpenError.notContent }
        let s = file.startIndex
        let nonce = try AES.GCM.Nonce(data: file.subdata(in: s + 11 ..< s + 23))
        let ct = file.subdata(in: s + 23 ..< file.endIndex - 16), tag = file.suffix(16)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag)
        return try AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: Data("hs-content-v1|\(kid)|\(plan)|\(path)".utf8))
    }

    /// Pure: whether the stored keys need a new answer (none, a new month, or plans the pass carries changed).
    static func needsFetch(_ set: KeySet?, now: Int64, running: Set<Plan>) -> Bool {
        guard let set, !set.keys.isEmpty else { return !running.isEmpty }
        return now >= set.rotatesAt || !Set(running.map(\.rawValue)).isSubset(of: set.plans)
    }

    // MARK: Stored keys (sealed)

    static var stored: KeySet? {
        guard let d = UserDefaults.hs.dictionary(forKey: storeKey), let k = d["keys"] as? [String: Data] else { return nil }
        return KeySet(keys: k, current: d["current"] as? String ?? "", rotatesAt: (d["rotatesAt"] as? NSNumber)?.int64Value ?? 0)
    }
    private static func save(_ set: KeySet?) {
        guard let set, !set.keys.isEmpty else { UserDefaults.hs.removeObject(forKey: storeKey); return }
        UserDefaults.hs.set(["keys": set.keys, "current": set.current, "rotatesAt": NSNumber(value: set.rotatesAt)], forKey: storeKey)
    }

    static func drop() { UserDefaults.hs.removeObject(forKey: storeKey) }

    /// Keeps only the keys of plans still open (called whenever the plans are read again).
    static func keepOnly(_ running: Set<Plan>) {
        guard var set = stored else { return }
        let names = Set(running.map(\.rawValue))
        let kept = set.keys.filter { names.contains(String($0.key.split(separator: "|").last ?? "")) }
        guard kept.count != set.keys.count else { return }
        set.keys = kept
        save(set)
    }

    // MARK: Network

    /// After the plan pass is refreshed: fetches keys when the month turned or the plans changed. Kids Profiles,
    /// Teen Mode without a plan and builds that must update never ask.
    @MainActor static func refreshIfNeeded() async {
        guard !KidsMode.active else { return }
        let running = AccountStore.shared.runningPlans
        guard !ConfigGate.locked, !running.isEmpty else { drop(); return }
        guard needsFetch(stored, now: PlanClock.nowMs(), running: running), let pass = EntPass.current else { return }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(pass, forHTTPHeaderField: EntPass.header)
        r.setValue(ConfigGate.appVersion, forHTTPHeaderField: versionHeader)
        if let ip = await Integrity.shared.current() { r.setValue(ip, forHTTPHeaderField: Integrity.header) }
        guard let (data, resp) = try? await UsageEvents.watch(r, { try await URLSession(configuration: .ephemeral).data(for: r) }) else { return }
        PlanClock.observe(resp)
        switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            guard let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], var set = parse(j) else { return }
            // Only plans open on this phone, whatever the pass carried.
            let names = Set(running.map(\.rawValue))
            set.keys = set.keys.filter { names.contains(String($0.key.split(separator: "|").last ?? "")) }
            save(set)
        case 401, 402, 403: drop(); ErrorCodes.record("content_keys_\((resp as? HTTPURLResponse)?.statusCode ?? 0)")
        case 426: drop(); ConfigGate.setLocked(true)
        default: break
        }
    }

    /// Opens a downloaded content file, in memory, only while its plan is open.
    @MainActor static func open(_ file: Data, plan: Plan, path: String) throws -> Data {
        guard AccountStore.shared.canUsePlan(plan) else { throw OpenError.locked }
        guard let kid = kid(of: file) else { throw OpenError.notContent }
        guard let key = stored?.keys["\(kid)|\(plan.rawValue)"] else { throw OpenError.noKey }
        return try decrypt(file, key: key, plan: plan.rawValue, path: path)
    }

    /// Downloads one paid file (ciphertext, public) for the current month and opens it. Nil when locked or offline.
    @MainActor static func fetch(plan: Plan, path: String) async -> Data? {
        await refreshIfNeeded()
        guard let kid = stored?.current, !kid.isEmpty,
              let u = URL(string: AppLinks.site + "/holysteps/paid/\(kid)/\(plan.rawValue)/\(path).hse"),
              let (data, resp) = try? await URLSession.shared.data(from: u), (resp as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return try? open(data, plan: plan, path: path)
    }
}

extension AccountStore {
    /// Whether one plan is open now (through EntitlementGate; a Debug build without the store setup opens everything).
    func canUsePlan(_ p: Plan) -> Bool { !configured || runningPlans.contains(p) }
}
