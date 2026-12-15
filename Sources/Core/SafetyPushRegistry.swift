import Foundation

/// Walk Safety used to register an APNs push token on the server. Local-only (owner decision 5): no push tokens at
/// all. Circle alerts arrive through the encrypted relay when the app opens or refreshes in the background, and an SOS
/// also goes out at once through the walker's own Messages app (SafetyAlertShare). Kept so callers compile.
@MainActor
enum SafetyPushRegistry {
    static func resume() async {}
    static func setNeeded(_ on: Bool) async {}
    static func didRegister(deviceToken: Data) async {}
    static func didFail(_ error: Error) {}
    static func sync(force: Bool = false) async {}
}
