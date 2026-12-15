import Foundation
import Security

/// Every Keychain item HolySteps keeps is "this device only" (never in a device backup, never on another phone), except
/// the two that exist to travel: the recovery code's iCloud Keychain copy (ICloudCode, service com.holysteps.app.recovery)
/// and the cycle section's key (CycleBackupKey, com.holysteps.app.cyclebackup), which opens the cycle part of the
/// person's own encrypted backup on their next phone. Items an earlier version saved with a class that could move
/// (WhenUnlocked, AfterFirstUnlock, Always) are moved to the matching ThisDeviceOnly class at launch. Run at every
/// launch: it is one Keychain query, and does nothing before the first unlock or once every item is right.
enum KeychainAudit {
    /// Services whose items may stay synchronizable / movable, by design.
    static let travelingServices: Set<String> = ["com.holysteps.app.recovery", "com.holysteps.app.cyclebackup"]

    /// The ThisDeviceOnly class for an item's current class (`kSecAttrAccessible` value), or nil if it is already one.
    static func thisDeviceOnly(for accessible: String) -> String? {
        if accessible == (kSecAttrAccessibleWhenUnlocked as String) { return kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String }
        if accessible == (kSecAttrAccessibleAfterFirstUnlock as String) { return kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String }
        // The retired "Always" classes ("dk", "dku").
        if accessible == "dk" || accessible == "dku" { return kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String }
        return nil
    }

    /// Whether an item (its service, class and synchronizable flag) has to change.
    static func needsFix(service: String, accessible: String, synchronizable: Bool) -> Bool {
        guard !travelingServices.contains(service) else { return false }
        return synchronizable || thisDeviceOnly(for: accessible) != nil
    }

    static func run() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecMatchLimit as String: kSecMatchLimitAll,
                                kSecReturnAttributes as String: true, kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let items = out as? [[String: Any]] else { return }
        for item in items {
            let service = item[kSecAttrService as String] as? String ?? ""
            let account = item[kSecAttrAccount as String] as? String ?? ""
            let accessible = item[kSecAttrAccessible as String] as? String ?? ""
            let sync = (item[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue ?? false
            guard needsFix(service: service, accessible: accessible, synchronizable: sync) else { continue }
            fix(service: service, account: account, accessible: accessible, synchronizable: sync)
        }
    }

    /// Re-saves one item this device only: read, add the copy, and only then remove the old one (never lost).
    private static func fix(service: String, account: String, accessible: String, synchronizable: Bool) {
        let target = (thisDeviceOnly(for: accessible) ?? (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)) as CFString
        var match: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecAttrSynchronizable as String: synchronizable]
        if !synchronizable {
            // Same item, new class: an update in place.
            SecItemUpdate(match as CFDictionary, [kSecAttrAccessible as String: target] as CFDictionary)
            return
        }
        // A synchronizable item can't become ThisDeviceOnly in place: copy it to a local item, then delete the synced one.
        match[kSecReturnData as String] = true
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        var data: AnyObject?
        guard SecItemCopyMatching(match as CFDictionary, &data) == errSecSuccess, let value = data as? Data else { return }
        let local: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false,
                                    kSecValueData as String: value, kSecAttrAccessible as String: target]
        let added = SecItemAdd(local as CFDictionary, nil)
        guard added == errSecSuccess || added == errSecDuplicateItem else { return }
        let synced: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                     kSecAttrAccount as String: account, kSecAttrSynchronizable as String: true]
        SecItemDelete(synced as CFDictionary)
    }
}
