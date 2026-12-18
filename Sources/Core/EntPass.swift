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

    /// The App Store purchase pass, if it hasn't expired (by the plan clock).
    static var applePass: String? {
        guard !KidsMode.active, let d = UserDefaults.hs.dictionary(forKey: key), let pass = d["pass"] as? String,
              let exp = (d["exp"] as? NSNumber)?.int64Value, exp > PlanClock.nowMs() else { return nil }
        return pass
    }

    /// The pass content requests send: the App Store pass, else the account pass (a gift or a redeemed code,
    /// AccountPass). The two are stored apart and neither changes the other.
    static var current: String? { applePass ?? AccountPass.current }

    /// Adds the pass to a content request when there is one (nothing else identifies the phone).
    static func apply(to r: inout URLRequest) {
        if let p = current { r.setValue(p, forHTTPHeaderField: header) }
    }

    /// Pure (tested): the body sent. Only the signed transaction Apple made (and, for Choose 2, the two plans chosen on
    /// this phone); nothing about the person or the phone.
    static func body(jws: String, pair: [String]? = nil) -> [String: Any] {
        guard let pair, pair.count == 2 else { return ["jws": jws] }
        return ["jws": jws, "pair": pair]
    }

    /// What the server's live check says about one App Store purchase.
    enum Verdict: Equatable { case entitled, notEntitled, unknown }

    /// Pure (tested): the online answer. "Not entitled" (Apple says it lapsed, was refunded, or doesn't know it) and a
    /// signed transaction the server can't verify (a forged one) both lock; anything else (offline, the server not set
    /// up, slow down, a sandbox purchase in TestFlight) leaves the phone's own StoreKit check in charge.
    static func verdict(code: Int, json: [String: Any]?) -> Verdict {
        if code == 200, let e = json?["entitled"] as? Bool { return e ? .entitled : .notEntitled }
        if code == 400, let c = json?["code"] as? String, ["not_verified", "other_app"].contains(c) { return .notEntitled }
        return .unknown
    }

    /// Asks the server about one signed transaction (owner, Dec 15: "the online answer always overrides the cache").
    /// "Not entitled" puts the product on the sealed deny list and locks its plans at once; "entitled" clears it and
    /// brings a fresh pass for paid content. Without an answer, StoreKit on the phone alone decides.
    @discardableResult
    static func refresh(jws: String, productId: String = "") async -> Verdict {
        guard !KidsMode.active else { return .unknown }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let pair = productId.contains("choose2") ? UserDefaults.hs.stringArray(forKey: StoreKitManager.chooseTwoKey) : nil
        r.httpBody = try? JSONSerialization.data(withJSONObject: body(jws: jws, pair: pair))
        guard let (data, resp) = try? await UsageEvents.watch(r, { try await URLSession(configuration: .ephemeral).data(for: r) }) else { ErrorCodes.record("sub_offline"); return .unknown }
        PlanClock.observe(resp)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 { ErrorCodes.record("sub_http_\(code)") }
        let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let v = verdict(code: code, json: j)
        if !productId.isEmpty, v != .unknown { EntitlementGate.setDenied(productId, v == .notEntitled) }
        switch v {
        case .entitled:
            if let pass = j?["pass"] as? String, let exp = (j?["passExp"] as? NSNumber)?.int64Value {
                UserDefaults.hs.set(["pass": pass, "exp": NSNumber(value: exp), "day": AppStore.dayKey()], forKey: key)
            }
        case .notEntitled:
            UserDefaults.hs.removeObject(forKey: key)
            ContentKeys.drop()
        case .unknown: break
        }
        return v
    }

    private static let lastCheckKey = "entPass.lastCheckMs"
    static let recheckMs: Int64 = 10 * 60_000

    /// Every time the app is online (launch, foreground, Transaction.updates, the 24-hour check): each App Store purchase
    /// on this phone is checked live again, at most every 10 minutes. A verdict changes the plans at once.
    @MainActor static func refreshFromStore(force: Bool = false) async {
        guard !KidsMode.active else { return }
        // The account pass on the same schedule, kept apart (it never touches the App Store pass below).
        await AccountPass.refresh(force: force)
        let now = PlanClock.nowMs(), last = Int64(UserDefaults.hs.double(forKey: lastCheckKey))
        guard force || now - last >= recheckMs || applePass == nil else { return }
        var any = false, changed = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, StoreKitManager.allProductIds.contains(t.productID),
                  StoreKitManager.grantsAccess(t), t.revocationDate == nil else { continue }
            any = true
            let wasDenied = EntitlementGate.deniedProducts.contains(t.productID)
            let v = await refresh(jws: result.jwsRepresentation, productId: t.productID)
            if v != .unknown { UserDefaults.hs.set(Double(now), forKey: lastCheckKey) }
            if (v == .notEntitled) != wasDenied && v != .unknown { changed = true }
        }
        if !any { UserDefaults.hs.removeObject(forKey: key) }
        if changed { await AccountStore.shared.refreshAccount() }
        await ContentKeys.refreshIfNeeded()
    }

    @MainActor static func refreshIfDue() async { await refreshFromStore() }
}
