import SwiftUI
import LocalAuthentication

/// "Lock HolySteps" (LOCAL-ONLY-CONTRACT 2.2, like drip): off by default. When on, the app opens behind a cover that
/// only Face ID, Touch ID or the phone's passcode removes, at launch and whenever it comes back from the background.
/// The Cycle, Freedom and Kids locks stay as extra locks inside the app.
@MainActor
final class AppLock: ObservableObject {
    static let shared = AppLock()
    static let enabledKey = "appLock.enabled"

    @Published private(set) var locked = false
    private var authenticating = false

    /// Kept as a plain flag too ("the lock is on" says nothing personal): a sealed store that can't be opened right now
    /// (a Keychain error, the phone just restarted) must never turn the lock off (SECURITY-REVIEW).
    static let plainKey = "hs.appLock.on"
    static var enabled: Bool { UserDefaults.hs.bool(forKey: plainKey) || UserDefaults.hs.bool(forKey: enabledKey) }
    static func store(_ on: Bool) { UserDefaults.hs.set(on, forKey: plainKey); UserDefaults.hs.set(on, forKey: enabledKey) }

    /// At launch (HolyStepsApp.init): covered until the person unlocks. UI tests start unlocked.
    static func lockAtLaunch() {
        guard enabled, !ProcessInfo.processInfo.arguments.contains("-uiTestReset") else { return }
        shared.locked = true
    }

    /// The app left the screen: covered again.
    func didBackground() { if Self.enabled { locked = true } }

    /// Whether this phone can lock (a passcode is set).
    static var available: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func unlock() async {
        guard locked, !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        let ok = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: tr("Unlock HolySteps"))) ?? false
        if ok { locked = false }
    }

    /// Turns the lock on (after the phone confirms it's the owner) or off.
    func set(_ on: Bool) async -> Bool {
        if !on { Self.store(false); locked = false; return true }
        guard Self.available else { return false }
        let ok = (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: tr("Turn on the HolySteps lock"))) ?? false
        if ok { Self.store(true) }
        return ok
    }
}

struct AppLockCover: ViewModifier {
    @ObservedObject private var lock = AppLock.shared
    func body(content: Content) -> some View {
        content.overlay {
            if lock.locked {
                ZStack {
                    LinearGradient(colors: [HS.bgTop, HS.bgBottom], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                    VStack(spacing: 18) {
                        Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(HS.gold)
                        T("HolySteps is locked").font(.hs(22, .bold)).foregroundStyle(HS.text)
                        Button { Task { await lock.unlock() } } label: { T("Unlock").font(.hs(17, .semibold)).padding(.horizontal, 28).padding(.vertical, 12) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("appLockUnlock")
                    }
                }
                .task { await lock.unlock() }
            }
        }
    }
}

extension View {
    func appLockCover() -> some View { modifier(AppLockCover()) }
}

/// Settings → Privacy → "Lock HolySteps".
struct AppLockToggle: View {
    @State private var on = AppLock.enabled
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { on }, set: { want in
                Task {
                    let ok = await AppLock.shared.set(want)
                    on = AppLock.enabled
                    note = ok ? "" : tr("Set a passcode for this iPhone in Settings first.")
                }
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    T("Lock HolySteps").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T("Face ID or your passcode each time HolySteps opens.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
            .accessibilityIdentifier("appLockToggle")
            if !note.isEmpty { T(note).font(.hs(12)).foregroundStyle(HS.textMuted) }
        }
    }
}
