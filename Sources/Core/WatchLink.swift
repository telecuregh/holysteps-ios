import Foundation
import WatchConnectivity

/// Tells the Apple Watch app which plans are on (walks and breath prayer come with Fitness) and the Faith in Fitness
/// level that applies ("FULL", "LIGHT", "OFF"; "OFF" in Wellness mode), so the watch names the walk, the Apple Health
/// workout and its tools the same way (WatchWords).
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    private var pending: [String: Any]?

    /// `fitnessUntilMs`: when the walk tools' plan ends (ms, 0 = none). The watch compares it with its own clock, so the
    /// tools close when the plan ends even if the iPhone app isn't opened (plan-lapse M2). "fitness" stays for older watches.
    func send(fitnessUntilMs: Int64) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        let open = Double(fitnessUntilMs) / 1000 > Date().timeIntervalSince1970
        pending = ["fitness": open, "fitnessUntil": NSNumber(value: fitnessUntilMs), "faith": FitnessFaith.current.rawValue]
        if s.delegate == nil { s.delegate = self; s.activate() } else { flush() }
    }

    private func flush() {
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled, let p = pending else { return }
        try? s.updateApplicationContext(p)
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) { DispatchQueue.main.async { self.flush() } }
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
}
