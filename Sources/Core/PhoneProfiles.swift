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

    // Only called on an authenticated, decrypted local slot. Older slots stored the version in defaults.
    static func hasCurrentTerms(_ copy: Backup.Fetched, uid: String) -> Bool {
        guard !uid.isEmpty, copy.body["localProfile"] as? String == slot(uid) else { return false }
        let saved = copy.body["localTerms"] ?? copy.defaults["legalAcceptedVersion"]
        return saved as? String == Legal.version
    }

    private static func ageFile(_ name: String) -> URL {
        root.appendingPathComponent(slot("age-v1|" + AccountRules.normalizeUsername(name)) + ".age")
    }

    // The name can defer a question but cannot set the band. Require the authenticated profile too.
    static func returningAdult(_ name: String) -> Bool {
        !AgeGate.blocked && AgeGate.band == nil && FileManager.default.fileExists(atPath: ageFile(name).path)
    }

    static func restoreAge(name: String, uid: String) {
        guard !uid.isEmpty, returningAdult(name),
              let saved = try? Data(contentsOf: ageFile(name)), saved == Data(slot(uid).utf8),
              FileManager.default.fileExists(atPath: root.appendingPathComponent(slot(uid) + ".hsb").path)
        else { return }
        _ = AgeGate.record(.adult, source: .earlier)
    }

    static func stage(uid: String, code: String, bytes: Data, username: String? = nil) throws {
        guard !uid.isEmpty, case .found = validate(bytes, uid: uid, code: code) else { throw CocoaError(.fileReadCorruptFile) }
        var dir = root
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        let id = slot(uid)
        try bytes.write(to: dir.appendingPathComponent(id + ".hsb"), options: [.atomic, .completeFileProtection])
        guard case .found? = read(uid: uid, code: code) else { throw CocoaError(.fileReadCorruptFile) }
        if let username, !username.isEmpty {
            let age = ageFile(username)
            if AgeGate.band == .adult && !AgeGate.blocked {
                try Data(id.utf8).write(to: age, options: [.atomic, .completeFileProtection])
            } else if FileManager.default.fileExists(atPath: age.path) {
                try FileManager.default.removeItem(at: age)
            }
        }
        try Data(id.utf8).write(to: marker, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // Run before any @StateObject or sealed preference is opened. A partial switch must stay locked.
    /// Only archive the app's personal records. Never relocate system caches or live
    /// database directories. Preserve any files left by an interrupted older switch.
    static func isolate(home: URL, previous: URL, manager fm: FileManager = .default) throws {
        let support = "Library/Application Support/"
        let personal = Backup.backedUpFiles + ["privacy", "own-backup", "skin", "relay_groups", "relay_boards", "sermon-audio"]
        for path in ["Library/HolyStepsSealed"] + personal.map({ support + $0 }) {
            let source = home.appendingPathComponent(path)
            guard fm.fileExists(atPath: source.path) else { continue }
            var dest = previous.appendingPathComponent(path)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) { dest = dest.appendingPathExtension(UUID().uuidString) }
            try fm.moveItem(at: source, to: dest)
        }
    }

    static let preparationError: String? = prepare()
    static var ready: Bool { preparationError == nil }
    private static func prepare() -> String? {
        let fm = FileManager.default
        guard switching else { return nil }
        var step = "profile"
        do {
            let id = try String(contentsOf: marker, encoding: .utf8)
            guard id.utf8.count == 64, id.allSatisfy({ $0.isHexDigit }),
                  fm.fileExists(atPath: root.appendingPathComponent(id + ".hsb").path),
                  let domain = Bundle.main.bundleIdentifier else { return "profile" }
            step = "records"
            try isolate(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                        previous: root.appendingPathComponent(id + ".previous", isDirectory: true))
            step = "account"
            for key in Array(Backup.pairingItems().keys) + ["backupCode", Account.profileKey, ServerAccount.refreshKey] {
                Keychain.set(nil, for: key)
                guard Keychain.get(key) == nil else { return step }
            }
            Backup.forgetPreviousInstallCode()
            // Open the sealed store only after isolating the old files. Its reset also clears the app's plain domain.
            UserDefaults.hs.removePersistentDomain(forName: domain)
            UserDefaults(suiteName: SharedState.group)?.removePersistentDomain(forName: SharedState.group)
            step = "finish"
            try fm.removeItem(at: marker)
            return nil
        } catch { return "\(step) (\((error as NSError).code))" }
    }

    @MainActor static func lockScreens() {
        // SwiftUI owns each scene. Replacing UIKit window controllers here tears down
        // views while their sign-out action is still executing.
        ProfileCurtain.shared.signedOut = true
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UserDefaults(suiteName: SharedState.group)?.removePersistentDomain(forName: SharedState.group)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

@MainActor final class ProfileCurtain: ObservableObject {
    static let shared = ProfileCurtain()
    @Published var signedOut = false
}

struct ProfileClosedView: View {
    let issue: String?
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield").font(.largeTitle)
            if let issue {
                T("Your profile is locked").font(.title2)
                T("We couldn’t finish switching profiles. Keep HolySteps installed. Close it from the app switcher and reopen to retry.")
                D(tr("Support reference") + " · " + issue).font(.footnote)
            } else {
                T("You’re signed out").font(.title2)
                T("Your saved profile is locked. Swipe up in the app switcher to close HolySteps, then reopen to sign in.")
            }
        }.multilineTextAlignment(.center).padding(24)
    }
}
