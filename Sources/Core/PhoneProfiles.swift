import Foundation
import CryptoKit
import UIKit
import SwiftUI
import WidgetKit
import UserNotifications

/// The login service supplies the UID. A username, a device identity or an unverified code never selects a slot.
enum PhoneProfiles {
    static func slot(_ uid: String) -> String {
        SHA256.hash(data: Data("profile-v1|\(uid)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
    private static var root: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("PrivateProfiles", isDirectory: true)
    }
    private static var marker: URL { root.appendingPathComponent("switch.pending") }
    static var switching: Bool { FileManager.default.fileExists(atPath: marker.path) }
    static var sharedPhone: Bool { FileManager.default.fileExists(atPath: root.path) }
    static func read(uid: String, code: String) -> Backup.Fetch? {
        let file = root.appendingPathComponent(slot(uid) + ".hsb")
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard let data = try? Data(contentsOf: file) else { return .failed("Unlock your phone and retry. Your saved profile has not been replaced.") }
        return validate(data, uid: uid, code: code)
    }

    static func validate(_ data: Data, uid: String, code: String) -> Backup.Fetch {
        guard !uid.isEmpty, case .found(let copy) = OwnBackup.open(file: data, code: code),
              copy.body["localProfile"] as? String == slot(uid) else {
            return .failed("This saved profile could not be verified. Your data hasn’t been replaced.")
        }
        return .found(copy)
    }

    static func stage(uid: String, code: String, bytes: Data) throws {
        guard !uid.isEmpty, case .found = validate(bytes, uid: uid, code: code) else { throw CocoaError(.fileReadCorruptFile) }
        var dir = root
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        let id = slot(uid)
        try bytes.write(to: dir.appendingPathComponent(id + ".hsb"), options: [.atomic, .completeFileProtection])
        guard case .found? = read(uid: uid, code: code) else { throw CocoaError(.fileReadCorruptFile) }
        try Data(id.utf8).write(to: marker, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // Run before any @StateObject or sealed preference is opened. A partial switch must stay locked.
    static let ready = prepare()
    private static func prepare() -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: marker.path) else { return true }
        do {
            let id = try String(contentsOf: marker, encoding: .utf8)
            guard id.utf8.count == 64, id.allSatisfy({ $0.isHexDigit }),
                  fm.fileExists(atPath: root.appendingPathComponent(id + ".hsb").path),
                  let domain = Bundle.main.bundleIdentifier else { return false }
            let previous = root.appendingPathComponent(id + ".previous", isDirectory: true)
            try fm.createDirectory(at: previous, withIntermediateDirectories: true)
            let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            for name in ["Library/HolyStepsSealed", "Library/Application Support", "Documents", "Library/Caches"] {
                let source = home.appendingPathComponent(name)
                guard fm.fileExists(atPath: source.path) else { continue }
                let dest = previous.appendingPathComponent(source.lastPathComponent)
                try fm.createDirectory(at: dest, withIntermediateDirectories: true)
                // Leave system-managed directories in place, including Documents and Caches.
                for child in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
                    let target = dest.appendingPathComponent(child.lastPathComponent)
                    if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                    try fm.moveItem(at: child, to: target)
                }
            }
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults(suiteName: SharedState.group)?.removePersistentDomain(forName: SharedState.group)
            for key in Array(Backup.pairingItems().keys) + ["backupCode", ServerAccount.refreshKey] {
                Keychain.set(nil, for: key)
                guard Keychain.get(key) == nil else { return false }
            }
            Backup.forgetPreviousInstallCode()
            guard UserDefaults.standard.synchronize() else { return false }
            try fm.removeItem(at: marker)
            return true
        } catch { return false }
    }

    @MainActor static func lockScreens() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UserDefaults(suiteName: SharedState.group)?.removePersistentDomain(forName: SharedState.group)
        WidgetCenter.shared.reloadAllTimelines()
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController = UIHostingController(rootView: VStack(spacing: 16) {
                    Text("You’re signed out").font(.title2)
                    Text("Your profile is locked. Close HolySteps from the app switcher, then reopen to sign in.").multilineTextAlignment(.center)
                }.padding())
            }
        }
    }
}
