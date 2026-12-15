import Foundation
import UIKit
import CryptoKit
#if canImport(DeviceCheck)
import DeviceCheck
#endif

// ═════════════════════════════════════════════════════════════════════════════
// Step trust on iPhone (iOS audit X1; Android's TrustReporter.kt). From 15 December 2026 firestore.rules give an
// account the server knows nothing current about 15,000 steps a day for leagues and group missions. This keeps the
// server's record for the account current, so people who walk more keep counting in full:
//
//   GET  /holysteps/api/trust/nonce   -> { nonce, appAttest? }   a one-time challenge (trust.ts)
//   POST /holysteps/api/trust/report  <- { platform: "ios", store, appVersion, device, unverifiedDaily?, flags, nonce?, appAttest? }
//   (Subpoena-free, Dec 9 2026: one rounded number, never the day-by-day step history `days`; as Android.)
//                                     -> { ok, cap, tier, key?, appAttest? }
//
// Only for someone in a league or a group (StepSharing; FIXPLAN S15): nobody else's step totals leave the phone.
//
// App Attest: once the server says it checks App Attest (appAttest: true with the nonce), the report carries proof
// that this is the real HolySteps on a real iPhone, bound to the nonce (clientDataHash = SHA-256 of the nonce's
// UTF-8 bytes): the key's attestation the first time, an assertion after the server has accepted the key
// ({ keyId, attestation } or { keyId, assertion }, base64). The server answers appAttest "ok" (key accepted),
// "attest" (send a fresh attestation) or "rejected" (drop the key). Until the server checks it, nothing is asked of
// Apple, so no attestation is wasted. Today's server ignores the field and keeps iPhone records at the full
// allowance (trustCore.ts IOS_UNATTESTED_EXEMPT); the report still keeps the record current and its numbers known.
// Nothing here can slow the app: it is best-effort and tried again later.
// ═════════════════════════════════════════════════════════════════════════════

/// What the server last said about this account, kept on this phone only (never in a backup: Backup.isDeviceKey).
enum TrustState {
    private static let capKey = "trust.cap", tierKey = "trust.tier", atKey = "trust.at", platformKey = "trust.ios"
    private static let keychainKey = "trustSigningKey"

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    static func save(cap: Int, tier: String, key: String?, at: Int64 = nowMs) {
        let d = UserDefaults.hs
        d.set(min(max(cap, 0), StepTrust.full), forKey: capKey)
        d.set(String(tier.prefix(12)), forKey: tierKey)
        d.set(Double(at), forKey: atKey)
        d.set(true, forKey: platformKey)   // the report came from this iPhone, so the server's record is an iPhone one
        if let key, key.range(of: "^[A-Za-z0-9_-]{32,64}$", options: .regularExpression) != nil { Keychain.set(key, for: keychainKey) }
        if tier == "blocked" { Keychain.set(nil, for: keychainKey) }
    }

    static var stored: Int? { UserDefaults.hs.object(forKey: capKey) as? Int }
    static var at: Int64 { Int64(UserDefaults.hs.double(forKey: atKey)) }
    static func fresh(_ now: Int64 = nowMs) -> Bool { at > 0 && (0...StepTrust.freshMs).contains(now - at) }
    /// The server's signing key, while its answer is current.
    static func key(_ now: Int64 = nowMs) -> String? { fresh(now) ? Keychain.get(keychainKey).flatMap { $0.count >= 32 ? $0 : nil } : nil }

    /// The allowance a write gets: [best] the most the rules should take from this phone now (signed when it holds a
    /// key, or as an iPhone record), otherwise the safe one (what an unsigned write from anywhere gets).
    static func allowance(best: Bool, now: Int64 = nowMs) -> Int {
        StepTrust.allowance(stored: stored, fresh: fresh(now), signed: best && key(now) != nil,
                            iosRecord: best && UserDefaults.hs.bool(forKey: platformKey), nowMs: now)
    }

    /// The signature the rules check: SHA-256 of "key:payload", lower-case hex (Android StepTrust.signature).
    static func sign(_ payload: String, key: String) -> String {
        SHA256.hash(data: Data("\(key):\(payload)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Sends step totals so the rules take them: first at the best allowance (signed if this phone holds the server's
/// key); if refused (the server's record changed, or older rules), again unsigned at the safe allowance. [make] builds
/// the writes for an allowance and an optional signer.
@MainActor
enum StepWrites {
    static func send(_ make: (_ allowance: Int, _ sign: ((String) -> String)?) -> [FSWrite]) async throws {
        let now = TrustState.nowMs
        let best = TrustState.allowance(best: true, now: now), safe = TrustState.allowance(best: false, now: now)
        let key = TrustState.key(now)
        if best > safe || key != nil {
            do {
                let signer: ((String) -> String)? = key.map { k in { (payload: String) in TrustState.sign(payload, key: k) } }
                try await Firestore.commit(make(best, signer))
                return
            } catch FSError.denied { /* fall through to the safe try */ }
        }
        try await Firestore.commit(make(safe, nil))
    }
}

@MainActor
enum TrustReporter {
    private static let base = "https://holysteps.org/holysteps/api/trust"
    private static let sentKey = "trust.sentAt"
    private static let attestKeyIdKey = "appAttestKeyId"          // Keychain, this device only
    private static let attestAcceptedKey = "trust.attestAccepted"
    private static let attestTriedKey = "trust.attestTriedAt"
    /// With nothing new to tell, twice a day; the server keeps its answer a week.
    private static let everyMs: Int64 = 12 * 3_600_000
    private static var running = false

    /// Whether this person's step totals leave the phone at all (league opted in, or in a group).
    static var needed: Bool {
        let d = UserDefaults.hs
        return StepSharing.needed(leagueOptIn: LeagueOptIn.inLeague,
                                  inGroup: d.bool(forKey: GroupMembership.key) && ShareConsent.groupsAllowed(stored: d.object(forKey: ShareConsent.groupsKey) as? Bool))
    }

    /// Reports if it is due (or [force]) and the person is in a league or group. Quiet; never throws.
    static func reportIfDue(force: Bool = false) async {
        // Retired (local-only): no account, no device id, no step-trust report. Fair play is a per-submit App Attest check.
        return
        guard needed, !running else { return }
        let now = TrustState.nowMs
        let last = Int64(UserDefaults.hs.double(forKey: sentKey))
        guard force || last <= 0 || now - last >= everyMs || now < last else { return }
        running = true
        defer { running = false }
        guard let token = await AccountStore.shared.token() else { return }

        var body: [String: Any] = [
            "platform": "ios", "store": "appstore",
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
            "device": deviceId(), "flags": [String](), "rejectedSteps": 0,
        ]
        if let u = StepTrust.unverifiedDaily(recentDays(), today: AppStore.dayKey()) { body["unverifiedDaily"] = u }
        // A challenge, and whether the server checks App Attest yet.
        let (nonceCode, nonceBody) = await call("GET", "/nonce", token: token, body: nil)
        let nj = nonceCode == 200 ? (try? JSONSerialization.jsonObject(with: nonceBody)) as? [String: Any] : nil
        if let nonce = nj?["nonce"] as? String, nonce.range(of: "^[A-Za-z0-9_-]{32,128}$", options: .regularExpression) != nil,
           (nj?["appAttest"] as? Bool) == true, let proof = await appAttestProof(nonce: nonce, now: now) {
            body["nonce"] = nonce
            body["appAttest"] = proof
        }
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return }
        let (code, reply) = await call("POST", "/report", token: token, body: data)
        guard code == 200, let j = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] else { return }
        if let cap = j["cap"] as? Int { TrustState.save(cap: cap, tier: j["tier"] as? String ?? "", key: j["key"] as? String, at: now) }
        switch j["appAttest"] as? String {
        case "ok": UserDefaults.hs.set(true, forKey: attestAcceptedKey)
        case "attest": UserDefaults.hs.set(false, forKey: attestAcceptedKey)
        case "rejected": dropAttestKey()
        default: break
        }
        UserDefaults.hs.set(Double(now), forKey: sentKey)
    }

    // MARK: App Attest

    private static func dropAttestKey() {
        Keychain.set(nil, for: attestKeyIdKey)
        UserDefaults.hs.set(false, forKey: attestAcceptedKey)
    }

    /// The proof for this report, or nil (not supported, Apple unreachable, or an attestation already tried today).
    private static func appAttestProof(nonce: String, now: Int64) async -> [String: Any]? {
        #if canImport(DeviceCheck)
        let service = DCAppAttestService.shared
        guard service.isSupported else { return nil }
        let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
        let d = UserDefaults.hs
        do {
            if let keyId = Keychain.get(attestKeyIdKey), d.bool(forKey: attestAcceptedKey) {
                let assertion = try await service.generateAssertion(keyId, clientDataHash: hash)
                return ["keyId": keyId, "assertion": assertion.base64EncodedString()]
            }
            // Attesting asks Apple's servers: at most once a day while the server hasn't accepted a key.
            let tried = Int64(d.double(forKey: attestTriedKey))
            guard tried <= 0 || now - tried >= 86_400_000 || now < tried else { return nil }
            d.set(Double(now), forKey: attestTriedKey)
            var keyId = Keychain.get(attestKeyIdKey)
            if keyId == nil {
                let fresh = try await service.generateKey()
                Keychain.set(fresh, for: attestKeyIdKey)
                keyId = fresh
            }
            guard let keyId else { return nil }
            let attestation = try await service.attestKey(keyId, clientDataHash: hash)
            return ["keyId": keyId, "attestation": attestation.base64EncodedString()]
        } catch let e as DCError where e.code == .invalidKey || e.code == .invalidInput {
            dropAttestKey()     // a new key next time (Apple: discard a key that can't be used)
            return nil
        } catch {
            return nil          // Apple unreachable and the like: the same key is tried again later
        }
        #else
        return nil
        #endif
    }

    // MARK: Report contents

    /// The last eight days: steps that count (not typed in) and how many of them were on recorded GPS walks.
    private static func recentDays() -> [String: [Int]] {
        let today = AppStore.dayKey()
        let days = (0..<8).reversed().map { DayMath.plus(today, -$0) }
        var walked: [String: Int] = [:]
        for w in WalkStore.shared.walks where w.outdoor && w.route.count >= 2 { walked[AppStore.dayKey(w.start), default: 0] += w.steps }
        let manual = UserDefaults.hs.dictionary(forKey: "manualSteps") as? [String: Int] ?? [:]
        return StepTrust.reportDays(stepsByDay: StepsModel.shared.stepsByDay, manualByDay: manual, walkStepsByDay: walked, days: days)
    }

    /// The same one-way phone id the security log sends (SHA-256 of the app's vendor id; it can't be turned back).
    private static func deviceId() -> String {
        guard let id = UIDevice.current.identifierForVendor?.uuidString else { return "" }
        return SHA256.hash(data: Data("holysteps-device|\(id)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func call(_ method: String, _ path: String, token: String, body: Data?) async -> (Int, Data) {
        guard let url = URL(string: base + path) else { return (0, Data()) }
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body { r.httpBody = body; r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return (0, Data()) }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }
}

/// Whether this person is in at least one group (FaithGroups, where missions and prayer counts are shared). Kept
/// up to date when the groups screen loads.
enum GroupMembership {
    static let key = "community.inGroup"
    static func set(_ inGroup: Bool) { UserDefaults.hs.set(inGroup, forKey: key) }
}
