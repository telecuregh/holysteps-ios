import Foundation
import CryptoKit
import Security

// ═══════════════════════════════════════════════════════════════════════════════
// Encrypts the sensitive things people type into HolySteps — recovery notes, named
// stressors, Faith Chat history, check-ins, cycle symptoms and fertility signs — before
// they ever touch UserDefaults' plist. Plain UserDefaults values sit in this app's
// Library/Preferences as readable plist entries, which a free no-jailbreak backup-
// extraction tool (iMazing and the like) can pull out of an unencrypted device backup
// after getting the owner to unlock and trust a computer once. This doesn't stop that
// extraction, but it makes what comes out of it unreadable: the AES-GCM key lives only
// in this device's Keychain, tagged `AfterFirstUnlockThisDeviceOnly`, and Apple excludes
// ThisDeviceOnly Keychain items from every device backup, encrypted or not — so the
// extracted plist has ciphertext, and the one key that opens it never leaves this phone.
// Reuses Backup.swift's AES-GCM seal/open; this key has nothing to do with the separate,
// optional cloud-backup recovery code (that one has to leave the device, by design, so a
// new phone can use it — this one must never leave, so nothing outside this phone can).
// ═══════════════════════════════════════════════════════════════════════════════
enum SecureStore {
    private static let keychainKey = "localStoreKey_v1"

    private static let key: SymmetricKey = {
        if let b64 = Keychain.get(keychainKey), let data = Data(base64Encoded: b64) {
            return SymmetricKey(data: data)
        }
        let fresh = SymmetricKey(size: .bits256)
        // Only make and keep a new key when the Keychain says there is none. A launch before the first unlock after a
        // restart (location or background fetch) gets errSecInteractionNotAllowed: saving a new key then would
        // replace the real one and make everything sealed so far unreadable. That launch works with a throwaway key.
        if keychainStatus(keychainKey) == errSecItemNotFound {
            Keychain.set(fresh.withUnsafeBytes { Data($0) }.base64EncodedString(), for: keychainKey)
        }
        return fresh
    }()

    private static func keychainStatus(_ account: String) -> OSStatus {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                kSecAttrService as String: "com.holysteps.app", kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(q as CFDictionary, nil)
    }

    /// Encrypts `value` and stores it under `key` in UserDefaults (as opaque Data). Pass nil to remove it.
    static func set<T: Encodable>(_ value: T?, forKey key: String) {
        guard let value else { UserDefaults.standard.removeObject(forKey: key); return }
        guard let plain = try? JSONEncoder().encode(value),
              let sealed = Backup.seal(Self.key, plain, context: "holysteps-local-v1:\(key)") else { return }
        UserDefaults.standard.set(sealed, forKey: key)
    }

    /// Reads and decrypts a value this device's own key sealed. Returns nil if nothing is stored, or if what's
    /// stored isn't ours to open (an older plaintext save from before a field moved here, say) — callers migrate
    /// by falling back to the old plaintext read once and calling `set` to encrypt it going forward.
    static func get<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let sealed = UserDefaults.standard.data(forKey: key),
              let plain = Backup.open(Self.key, sealed, context: "holysteps-local-v1:\(key)") else { return nil }
        return try? JSONDecoder().decode(T.self, from: plain)
    }

    /// Reads a sealed value, or, the first time, an older plain one under the same key (a plist value such as an
    /// array, dictionary or number, or JSON bytes) and seals it in its place, so the readable copy is gone from
    /// UserDefaults. Every health store reads through this, so its plain copy is replaced on first launch.
    static func load<T: Codable>(_ type: T.Type, forKey key: String) -> T? {
        if let v = get(type, forKey: key) { return v }
        guard let raw = UserDefaults.standard.object(forKey: key) else { return nil }
        var legacy = raw as? T
        if legacy == nil, let d = raw as? Data { legacy = try? JSONDecoder().decode(T.self, from: d) }
        guard let legacy else { return nil }
        set(legacy, forKey: key)
        return legacy
    }

    /// Seals bytes for a file with this device's own key (MapPrivacyStore's map_privacy.hs). nil if sealing fails.
    static func sealData(_ plain: Data, context: String) -> Data? {
        Backup.seal(Self.key, plain, context: "holysteps-local-v1:file:\(context)")
    }

    /// Opens bytes sealData sealed on this phone; nil if they aren't ours to open (another phone, or the key isn't
    /// reachable yet before the first unlock).
    static func openData(_ sealed: Data, context: String) -> Data? {
        Backup.open(Self.key, sealed, context: "holysteps-local-v1:file:\(context)")
    }

    /// Every UserDefaults key this file encrypts at rest. Backup.swift uses this list so its own (separately,
    /// end-to-end sealed) cloud snapshot carries each one's plaintext across devices, since this layer's key is
    /// deliberately ThisDeviceOnly and never travels — the raw ciphertext from one iPhone can't be opened on another.
    static let managedKeys: Set<String> = [
        "freedom.streak", "freedom.startDay", "freedom.note", "checkIns", "faithChat",
        "cycleSymptoms", "cycleFlow", "signsBBT", "signsMucus", "signsLH", "pregnancyDue",
        "coachNote", "coachSleep", "coachStressors", "recoveryEmail", "signsSex", "freedom.vault", "npHelpers",
        // Period, cycle and health logs that used to sit in plain UserDefaults (sealed on first read since then).
        "periodStarts", "periodDays", "periodConfirmedStarts", "periodLegacyStarts", "cycleConditions", "cycleMood", "pregnancyTests", "pregKicks", "pregContractions", "pregAppointments",
        "severityLog", "bcMethod", "bcStart", "ppUsing", "ppChanges", "ppFlags", "loss_since_v1", "checkupMoods", "checkupPhq2", "herCycleCode", "herCycleKey", "headaches"
        // npMoods and npPlan are sealed here too, but they never leave this phone (Backup.isDeviceKey).
    ]

    /// The plain JSON bytes behind a managed key, exactly as `set` sealed them — for `Backup.snapshot()` to embed
    /// in its own sealed snapshot. nil if nothing is stored yet, or it's still an older plaintext save (snapshot()
    /// then falls back to whatever plain value `persistentDomain` already handed it, same as before this file existed).
    static func plainJSON(forKey key: String) -> Data? {
        guard let sealed = UserDefaults.standard.data(forKey: key) else { return nil }
        return Backup.open(Self.key, sealed, context: "holysteps-local-v1:\(key)")
    }

    /// Re-seals a managed key's value with THIS device's own key, right after `Backup.restore()` writes a
    /// snapshot into UserDefaults. A snapshot this file made holds plain JSON bytes already (see `plainJSON`), so
    /// this just seals them as-is; an older backup's native plist value (or a still-plain Data value, for the
    /// few keys that were already JSON before this file existed) is picked up and sealed the normal way the next
    /// time that feature loads, the same as any other plaintext save from before this file existed.
    static func resealAfterRestore(_ key: String) {
        guard let plain = UserDefaults.standard.data(forKey: key),
              // Already sealed with this phone's key (an older backup restored on the phone that made it): leave it.
              Backup.open(Self.key, plain, context: "holysteps-local-v1:\(key)") == nil,
              let sealed = Backup.seal(Self.key, plain, context: "holysteps-local-v1:\(key)") else { return }
        UserDefaults.standard.set(sealed, forKey: key)
    }
}
