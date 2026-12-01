import Foundation
import UIKit
import CryptoKit

/// Android's SecurityLog.kt: the security and fraud log. Tells HolySteps' server each time the app is opened or closed,
/// with a one-way id for this iPhone (SHA-256 of the app's vendor id, which can't be turned back), the model, iOS and app
/// version; the server adds the network address. It catches shared, sold or stolen accounts and phones farming free
/// trials (sessionLog.ts). Every account, as the privacy policy says; never which features are used.
@MainActor
enum SecurityLog {
    private static var lastOpenAt = Date.distantPast

    /// The app came to the front. Coming back within 15 seconds is the same visit.
    static func opened() {
        guard Date().timeIntervalSince(lastOpenAt) >= 15 else { return }
        lastOpenAt = Date()
        send("open")
    }

    /// The app went to the background.
    static func closed() { send("close") }

    private static func send(_ event: String) {
        let body: [String: Any] = [
            "event": event, "device": phoneId(), "model": modelId(), "os": "iOS " + UIDevice.current.systemVersion,
            "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "platform": "ios", "store": "appstore", "tampered": AppIntegrity.tampered,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body),
              let url = URL(string: AppLinks.site + "/holysteps/api/session") else { return }
        Task {
            guard let token = await AccountStore.shared.token() else { return }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.httpBody = data
            _ = try? await URLSession.shared.data(for: req)
        }
    }

    private static func phoneId() -> String {
        guard let id = UIDevice.current.identifierForVendor?.uuidString else { return "" }
        return SHA256.hash(data: Data("holysteps-device|\(id)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// "iPhone14,3" and the like.
    private static func modelId() -> String {
        var sys = utsname()
        uname(&sys)
        let machine = withUnsafeBytes(of: &sys.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.isEmpty ? UIDevice.current.model : machine
    }
}
