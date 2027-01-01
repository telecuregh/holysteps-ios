import Foundation
import CryptoKit
import DeviceCheck

/// App Attest tamper check for the relay and AI requests (owner, Dec 15; server `integrity.ts`). The phone proves it is
/// the real HolySteps app on a real iPhone and gets a 6-hour pass (`X-HS-Integrity`) that names no device and no key.
/// The App Attest key id stays on this phone (sealed); nothing about the person is sent. Where App Attest isn't
/// supported (simulator, some older phones) no header is sent, and the server decides.
actor Integrity {
    static let shared = Integrity()
    static let header = "X-HS-Integrity"
    private static let keyIdKey = "integrity.appAttestKeyId"
    private static let attestedKey = "integrity.appAttestAttested"
    private var pass: (value: String, exp: Int64)?
    private let base = AppLinks.site + "/holysteps/api/v2/integrity"

    /// The current pass, made or refreshed when needed. nil when App Attest can't be used here or the server refused.
    func current() async -> String? {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if let p = pass, p.exp - 300_000 > now { return p.value }
        guard !KidsMode.active else { return nil }
        guard DCAppAttestService.shared.isSupported else { Self.note("unsupported"); return nil }
        guard let nonce = await post("nonce", [:])?["nonce"] as? String else { Self.note("no_server"); return nil }
        let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
        let service = DCAppAttestService.shared
        var keyId = UserDefaults.hs.string(forKey: Self.keyIdKey)
        if keyId == nil {
            keyId = try? await service.generateKey()
            if let k = keyId { UserDefaults.hs.set(k, forKey: Self.keyIdKey); UserDefaults.hs.set(false, forKey: Self.attestedKey) }
        }
        guard let kid = keyId else { return nil }
        var answer: [String: Any]?
        if UserDefaults.hs.bool(forKey: Self.attestedKey) {
            if let a = try? await service.generateAssertion(kid, clientDataHash: hash) {
                answer = await post("ios/assert", ["keyId": kid, "assertion": a.base64EncodedString(), "nonce": nonce])
            }
        } else if let att = try? await service.attestKey(kid, clientDataHash: hash) {
            answer = await post("ios/attest", ["keyId": kid, "attestation": att.base64EncodedString(), "nonce": nonce])
            if answer?["ipass"] != nil { UserDefaults.hs.set(true, forKey: Self.attestedKey) }
        }
        guard let ip = answer?["ipass"] as? String, let exp = (answer?["exp"] as? NSNumber)?.int64Value else {
            // The server lost this key ("attest_first"): attest again next time.
            if answer?["code"] as? String == "attest_first" {
                UserDefaults.hs.removeObject(forKey: Self.keyIdKey)
                UserDefaults.hs.set(false, forKey: Self.attestedKey)
            }
            let code = (answer?["code"] as? String).map { FeatureUse.key($0) } ?? "failed"
            Self.note("refused_" + code)
            ErrorCodes.record("attest_" + code)
            return nil
        }
        Self.note("ok")
        pass = (ip, exp)
        return ip
    }

    /// The last App Attest result, for the diagnostic summary only ("ok", "unsupported", "refused_<code>"…).
    static let resultKey = "diag.attestResult"
    nonisolated static func note(_ r: String) {
        UserDefaults.hs.set(["r": r, "t": NSNumber(value: Int64(Date().timeIntervalSince1970 * 1000))], forKey: resultKey)
    }
    nonisolated static var lastResult: (result: String, at: Int64)? {
        guard let d = UserDefaults.hs.dictionary(forKey: resultKey), let r = d["r"] as? String else { return nil }
        return (r, (d["t"] as? NSNumber)?.int64Value ?? 0)
    }

    private func post(_ route: String, _ body: [String: Any], stamp: String? = nil) async -> [String: Any]? {
        guard let url = URL(string: "\(base)/\(route)") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // The server applies the minimum version and blocked builds to tamper checks too (RELAY-API.md "App control").
        r.setValue(ConfigGate.appVersion, forHTTPHeaderField: ContentKeys.versionHeader)
        if let stamp { r.setValue(stamp, forHTTPHeaderField: "X-HS-Pow") }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await UsageEvents.watch(r, { try await URLSession.shared.data(for: r) }) else { return nil }
        PlanClock.observe(resp)
        if route == "nonce", stamp == nil, !KidsMode.active,
           case .stamp(let bits, let slot) = UsageLogic.decide(status: (resp as? HTTPURLResponse)?.statusCode, body: data), slot > 0 {
            let reply = await Task.detached(priority: .utility) {
                UsageLogic.stamp(cls: "integrity-nonce", bits: bits, slot: slot)
            }.value
            guard !KidsMode.active else { return nil }
            return await post(route, body, stamp: reply)
        }
        if (resp as? HTTPURLResponse)?.statusCode == 403, String(data: data, encoding: .utf8)?.contains("update_required") == true {
            ConfigGate.setLocked(true)
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
