import Foundation
import UIKit
import UserNotifications

/// Native APNs registration for Walk Safety. The device token is written to the same private Firestore address used by
/// Android, tagged as iOS so the server sends it through Apple's provider API. HolySteps asks for notification access
/// only after the person joins a safety circle; leaving removes this phone's address.
@MainActor
enum SafetyPushRegistry {
    private static let neededKey = "safetyRemotePushNeeded"
    private static let tokenKey = "safetyApnsDeviceToken"
    private static let syncedTokenKey = "safetyApnsSyncedToken"
    private static let syncedUidKey = "safetyApnsSyncedUid"
    private static let syncedAtKey = "safetyApnsSyncedAt"
    private static let refreshMs = 7.0 * 86_400_000
    private static var needed: Bool { UserDefaults.standard.bool(forKey: neededKey) }

    static func resume() async {
        guard needed else { return }
        await requestAndRegister()
        await sync()
    }

    static func setNeeded(_ on: Bool) async {
        let wasNeeded = needed
        if on == wasNeeded {
            if on { await sync() }
            return
        }
        UserDefaults.standard.set(on, forKey: neededKey)
        if on {
            await requestAndRegister()
            await sync()
        } else {
            if let uid = AccountStore.shared.uid { try? await Firestore.commit([.delete("safetyDevices/\(uid)")]) }
            UserDefaults.standard.removeObject(forKey: tokenKey)
            UserDefaults.standard.removeObject(forKey: syncedTokenKey)
            UserDefaults.standard.removeObject(forKey: syncedUidKey)
            UserDefaults.standard.removeObject(forKey: syncedAtKey)
        }
    }

    private static func requestAndRegister() async {
        let center = UNUserNotificationCenter.current()
        let state = await center.notificationSettings().authorizationStatus
        let allowed: Bool
        switch state {
        case .notDetermined:
            allowed = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .authorized, .provisional, .ephemeral:
            allowed = true
        case .denied:
            allowed = false
        @unknown default:
            allowed = false
        }
        if allowed { UIApplication.shared.registerForRemoteNotifications() }
    }

    static func didRegister(deviceToken: Data) async {
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        guard !token.isEmpty else { return }
        UserDefaults.standard.set(token, forKey: tokenKey)
        await sync(force: true)
    }

    static func didFail(_ error: Error) {
        // There is intentionally no token or account information in this diagnostic.
        print("Walk Safety push registration unavailable: \(type(of: error))")
    }

    static func sync(force: Bool = false) async {
        guard needed,
              let token = UserDefaults.standard.string(forKey: tokenKey), !token.isEmpty,
              let uid = AccountStore.shared.uid else { return }
        let defaults = UserDefaults.standard
        let fresh = defaults.string(forKey: syncedTokenKey) == token
            && defaults.string(forKey: syncedUidKey) == uid
            && Date().timeIntervalSince1970 * 1000 - defaults.double(forKey: syncedAtKey) < refreshMs
        if fresh && !force { return }
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        do {
            try await Firestore.commit([.merge("safetyDevices/\(uid)", [
            "token": .string(token),
            "platform": .string("ios"),
            "sandbox": .bool(sandbox),
            "updatedAt": .int(Firestore.nowMs),
            "appVersion": .string(version),
            ])])
            defaults.set(token, forKey: syncedTokenKey)
            defaults.set(uid, forKey: syncedUidKey)
            defaults.set(Date().timeIntervalSince1970 * 1000, forKey: syncedAtKey)
        } catch { /* the next foreground or Safety refresh retries */ }
    }
}
