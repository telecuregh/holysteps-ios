import StoreKit
import UIKit

/// The App Store rating prompt, asked only right after a good moment (a prayer marked answered, a sermon heard to the
/// end, the third prayer walk) and at most once every 90 days. Never behind a button and never after a question of our
/// own; iOS itself also limits how often the prompt really shows.
@MainActor
enum ReviewPrompt {
    private static let lastKey = "reviewPrompt.lastAt"
    nonisolated private static let firstSeenKey = "reviewPrompt.firstSeen"
    private static let minGap: TimeInterval = 90 * 86_400
    /// Not in the first two days: let the person get to know the app first.
    private static let settle: TimeInterval = 2 * 86_400

    static func positiveMoment() {
        let d = UserDefaults.standard
        let now = Date().timeIntervalSince1970
        let first = d.double(forKey: firstSeenKey)
        if first == 0 { d.set(now, forKey: firstSeenKey); return }
        guard now - first >= settle else { return }
        let last = d.double(forKey: lastKey)
        guard last == 0 || now - last >= minGap else { return }
        // UI tests never see it.
        guard !ProcessInfo.processInfo.arguments.contains("-uiTestReset") else { return }
        Task { @MainActor in
            // A moment later, so it doesn't cover the moment itself.
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            // Only while the app is on screen (a sermon can end with the phone locked): otherwise wait for the next one.
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) else { return }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
            StoreKit.AppStore.requestReview(in: scene)
        }
    }

    /// Called once at launch so the two-day settling time counts from the first run.
    nonisolated static func noteLaunch() {
        let d = UserDefaults.standard
        if d.double(forKey: firstSeenKey) == 0 { d.set(Date().timeIntervalSince1970, forKey: firstSeenKey) }
    }
}
