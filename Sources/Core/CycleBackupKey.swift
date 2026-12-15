import Foundation
import Security
import CryptoKit

/// Android's CycleBackupKey: while email recovery is on, HolySteps keeps a sealed copy of the recovery code, so the
/// server could open the main backup. From then on cycle, pregnancy and pregnancy-loss records leave the main backup
/// and go in a separate section sealed with this key: made on this phone, kept only here and in the person's iCloud
/// Keychain (end-to-end encrypted by Apple, synced only to their own devices), and never sent to HolySteps.
enum CycleBackupKey {
    static let context = "holysteps-cycle-section-v1"
    static let newKeysRetired = true
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.holysteps.app.cyclebackup",
         kSecAttrAccount as String: "cycleSectionKey", kSecAttrSynchronizable as String: kCFBooleanTrue as Any]
    }

    /// The key on this phone or from iCloud Keychain, or nil.
    static func find() -> SymmetricKey? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, d.count == 32 else { return nil }
        return SymmetricKey(data: d)
    }

    /// The key to seal with: the one already here, or a new one saved to iCloud Keychain. nil if it can't be saved
    /// (then the cycle records stay on this phone only and the backup leaves them out).
    static func forSealing() -> SymmetricKey? {
        if let k = find() { return k }
        // Local-only (owner decision 3): no new health-data key goes to iCloud Keychain.
        if newKeysRetired { return nil }
        let fresh = SymmetricKey(size: .bits256)
        var add = query
        add[kSecValueData as String] = fresh.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { return nil }
        return fresh
    }

    static func seal(_ key: SymmetricKey, _ plain: Data) -> String? { Backup.seal(key, plain, context: context)?.base64EncodedString() }
    static func open(_ key: SymmetricKey, _ sealed: String) -> Data? { Data(base64Encoded: sealed).flatMap { Backup.open(key, $0, context: context) } }
    /// A fingerprint of the section's content, so an unchanged section doesn't make a new upload. Never uploaded.
    static func tag(_ key: SymmetricKey, _ plain: Data) -> String {
        HMAC<SHA256>.authenticationCode(for: plain, using: key).map { String(format: "%02x", $0) }.joined()
    }
}
