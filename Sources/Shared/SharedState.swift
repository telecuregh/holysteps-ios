import Foundation
import CryptoKit
import Security

/// The few things the widgets show from the app: today's steps, whether you prayed, your prayer streak, and
/// whether the Faith plan is on (StandBy's Night Watch comes with Faith). Kept in the app group on this phone only.
///
/// Sealed like the app's own settings (SealedDefaults): the values are one AES-256-GCM box under "w.sealed" in the app
/// group's UserDefaults. Its 256-bit key is in the Keychain, AfterFirstUnlockThisDeviceOnly (never in a backup, never on
/// another phone), shared with the widget through the app group used as a Keychain access group, so the widget can open
/// it after the first unlock (it draws on the Lock Screen and in StandBy) and nothing else can. The app makes the key;
/// the widget only reads it. Values written by older versions in plain keys are read once and removed on the next save.
enum SharedState {
    static let group = "group.com.holysteps.app"
    static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static var steps: Int { (values()["w.steps"] as? NSNumber)?.intValue ?? 0 }
    static var stepGoal: Int { max(1, (values()["w.goal"] as? NSNumber)?.intValue ?? 0) }
    static var prayedToday: Bool { values()["w.prayedDay"] as? String == dayKey(Date()) }
    static var streak: Int { (values()["w.streak"] as? NSNumber)?.intValue ?? 0 }
    /// Whether the Faith plan is on now: the plan's end time (ms) is compared with the clock here, so the widget closes
    /// Night Watch when the plan ends even if the app isn't opened (plan-lapse M2). Older saves kept only a flag.
    static var faith: Bool { faith(at: Date()) }
    static func faith(at date: Date) -> Bool { faithOpen(untilMs: (values()["w.faithUntil"] as? NSNumber)?.int64Value, now: date) }
    static var faithUntil: Date? {
        guard let ms = (values()["w.faithUntil"] as? NSNumber)?.int64Value, ms > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }
    static func faithOpen(untilMs: Int64?, now: Date) -> Bool {
        guard let ms = untilMs, ms > 0 else { return false }
        return Double(ms) / 1000 > now.timeIntervalSince1970
    }
    /// Wellness mode: no verse, prayer or other faith content in the widgets either.
    static var wellness: Bool { (values()["w.wellness"] as? NSNumber)?.boolValue ?? false }
    /// Teen Mode: the verse widget uses the teen pool (only the band's yes/no is here, nothing else).
    static var teen: Bool { (values()["w.teen"] as? NSNumber)?.boolValue ?? false }

    /// The plain keys older versions wrote; read until the first sealed save, then removed.
    static let legacyKeys = ["w.steps", "w.goal", "w.streak", "w.faith", "w.faithUntil", "w.wellness", "w.teen", "w.prayedDay"]
    static let sealedKey = "w.sealed"

    /// Called from the app. Only what the widgets show is written here (the app's own settings are sealed and the widget
    /// can't open them): steps, goal, prayed today, the streak (none in Teen Mode), when the Faith plan ends (ms, 0 = none),
    /// Wellness mode and whether this is Teen Mode.
    static func save(steps: Int, goal: Int, prayedToday: Bool, streak: Int, faithUntilMs: Int64, wellness: Bool, teen: Bool) {
        var v = values()
        v["w.steps"] = NSNumber(value: steps); v["w.goal"] = NSNumber(value: goal); v["w.streak"] = NSNumber(value: streak)
        v["w.faithUntil"] = NSNumber(value: wellness ? 0 : faithUntilMs)
        v["w.faith"] = nil
        v["w.wellness"] = NSNumber(value: wellness)
        v["w.teen"] = NSNumber(value: teen)
        if prayedToday { v["w.prayedDay"] = dayKey(Date()) }
        write(v, to: defaults, key: SharedKey.key(create: true))
    }

    /// Seals `v` into `d` with `key` and removes the older plain keys. Without a key (the Keychain can't be reached)
    /// nothing personal is written in the clear: the plain keys are removed and the widget shows its empty state.
    static func write(_ v: [String: Any], to d: UserDefaults, key: SymmetricKey?) {
        if let key, let sealed = seal(v, key: key) { d.set(sealed, forKey: sealedKey) } else { d.removeObject(forKey: sealedKey) }
        for k in legacyKeys { d.removeObject(forKey: k) }
    }

    /// What the app last handed over: opened from "w.sealed", or an older version's plain keys.
    static func values() -> [String: Any] { read(from: defaults, key: SharedKey.key(create: false)) }

    static func read(from d: UserDefaults, key: SymmetricKey?) -> [String: Any] {
        if let data = d.data(forKey: sealedKey) {
            guard let key, let v = open(data, key: key) else { return [:] }
            return v
        }
        var out: [String: Any] = [:]
        for k in legacyKeys { if let o = d.object(forKey: k) { out[k] = o } }
        // The oldest saves kept only a flag for the Faith plan.
        if out["w.faithUntil"] == nil, (out["w.faith"] as? NSNumber)?.boolValue == true {
            out["w.faithUntil"] = NSNumber(value: Int64((Date().timeIntervalSince1970 + 86_400) * 1000))
        }
        return out
    }

    static let aad = Data("holysteps-widget-state-v1".utf8)
    static func seal(_ v: [String: Any], key: SymmetricKey) -> Data? {
        guard let plist = try? PropertyListSerialization.data(fromPropertyList: v, format: .binary, options: 0) else { return nil }
        return try? AES.GCM.seal(plist, using: key, authenticating: aad).combined
    }
    static func open(_ data: Data, key: SymmetricKey) -> [String: Any]? {
        guard let box = try? AES.GCM.SealedBox(combined: data), let plain = try? AES.GCM.open(box, using: key, authenticating: aad) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: plain, format: nil)) as? [String: Any]
    }

    static func dayKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// The app group's key (SharedState): Keychain, AfterFirstUnlockThisDeviceOnly, in the app group's access group so the
/// app and its widget share it.
enum SharedKey {
    private static let service = "com.holysteps.app.group"
    private static let account = "widgetState.v1"
    private static let lock = NSLock()
    private static var cached: SymmetricKey?

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account,
         kSecAttrAccessGroup as String: SharedState.group]
    }

    /// The key, or nil while the Keychain can't be read (before the first unlock). `create`: the app makes it the first time.
    static func key(create: Bool) -> SymmetricKey? {
        lock.lock(); defer { lock.unlock() }
        if let k = cached { return k }
        var q = base
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecSuccess, let d = out as? Data, d.count == 32 { cached = SymmetricKey(data: d); return cached }
        guard status == errSecItemNotFound, create else { return simulatorKey() }
        let fresh = SymmetricKey(size: .bits256)
        var add = base
        add[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { return simulatorKey() }
        cached = fresh
        return fresh
    }

    /// Unsigned simulator builds (CI) have no Keychain: a key of the run's own, on the simulator only.
    private static func simulatorKey() -> SymmetricKey? {
        #if targetEnvironment(simulator)
        let k = SymmetricKey(size: .bits256)
        cached = k
        return k
        #else
        return nil
        #endif
    }
}
