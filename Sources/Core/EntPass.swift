import Foundation
import StoreKit

/// The plan pass for paid content downloads (LOCAL-ONLY-CONTRACT 4.3, owner decision 1). The server verifies an App Store
/// signed transaction live ("pass-through"), mints a short-lived pass that proves a plan and nothing else
/// ({v:2, plans[], teen, exp, n}: no account id, no transaction id), and keeps nothing. Content requests send it as
/// `X-HS-Pass` instead of a sign-in token. The pass is sealed on this phone. A Kids Profile never sends one.
///
/// API (written in /home/claude/audit/local-only/IOS-LOCAL-ONLY.md for the server agent):
///   POST /holysteps/api/v2/sub/apple  {"jws": "<signed transaction>"}  → {entitled, plans, expires, pass?, passExp?}
///   (server src/localOnly/subVerify.ts: asks Apple live, answers, forgets; no Authorization header, no cookie).
///   503 not_configured: the phone's own StoreKit 2 check alone decides (it always does for on-device features).
enum EntPass {
    static let url = URL(string: AppLinks.site + "/holysteps/api/v2/sub/apple")!
    static let key = "entPass.v2"
    static let header = "X-HS-Pass"

    /// The current pass, if it hasn't expired (by the plan clock).
    static var current: String? {
        guard !KidsMode.active, let d = UserDefaults.hs.dictionary(forKey: key), let pass = d["pass"] as? String,
              let exp = (d["exp"] as? NSNumber)?.int64Value, exp > PlanClock.nowMs() else { return nil }
        return pass
    }

    /// Adds the pass to a content request when there is one (nothing else identifies the phone).
    static func apply(to r: inout URLRequest) {
        if let p = current { r.setValue(p, forHTTPHeaderField: header) }
    }

    /// Pure (tested): the body sent. Only the signed transaction Apple made; nothing about the person or the phone.
    static func body(jws: String) -> [String: Any] { ["jws": jws] }

    /// Asks the server for a fresh pass from one signed transaction. Best effort: without it, free content still loads
    /// and on-device features still open (StoreKit decides those).
    static func refresh(jws: String) async {
        guard !KidsMode.active else { return }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body(jws: jws))
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return }
        PlanClock.observe(resp)
        guard (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let pass = j["pass"] as? String, let exp = (j["passExp"] as? NSNumber)?.int64Value else { return }
        UserDefaults.hs.set(["pass": pass, "exp": NSNumber(value: exp), "day": AppStore.dayKey()], forKey: key)
    }

    /// Once a day when online: a new pass from the newest App Store entitlement on this phone.
    @MainActor static func refreshFromStore() async {
        guard !KidsMode.active else { return }
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, StoreKitManager.allProductIds.contains(t.productID),
                  StoreKitManager.grantsAccess(t), t.revocationDate == nil else { continue }
            await refresh(jws: result.jwsRepresentation)
            return
        }
        UserDefaults.hs.removeObject(forKey: key)
    }

    @MainActor static func refreshIfDue() async {
        let day = UserDefaults.hs.dictionary(forKey: key)?["day"] as? String
        if day != AppStore.dayKey() || current == nil { await refreshFromStore() }
    }
}
