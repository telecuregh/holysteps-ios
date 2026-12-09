import Foundation
import CryptoKit
#if canImport(DeviceCheck)
import DeviceCheck
#endif

// ═════════════════════════════════════════════════════════════════════════════
// Firebase App Check without the Firebase SDK (FIXPLAN S14; security audit S4). The app talks to Firestore over REST
// (Firestore.swift), so it gets an App Check token from Firebase's exchange API itself and sends it as the
// X-Firebase-AppCheck header, the same header Firebase's own SDKs send. Monitor mode: Firestore isn't enforcing App
// Check yet, so a missing token changes nothing; Firebase's console shows how much traffic carries a valid one, and
// enforcement is turned on later by the owner.
//
// Providers, as Firebase's own (github.com/google/app-check, AppCheckCore):
//   Debug builds  the debug provider: a debug token from the AppCheckDebugToken / FIRAAppCheckDebugToken
//                 environment variable, or one made once on this phone and printed to the console to register.
//   Release       App Attest (iOS 14+ where supported): attest a key once (clientDataHash = SHA-256 of the
//                 challenge), keep the artifact, then assert (clientDataHash = SHA-256 of artifact + challenge).
//                 DeviceCheck where App Attest isn't supported.
// Exchange: POST https://firebaseappcheck.googleapis.com/v1/projects/{project}/apps/{GOOGLE_APP_ID}:<method>, with the
// X-Goog-Api-Key and X-Ios-Bundle-Identifier headers. Needs GOOGLE_APP_ID in GoogleService-Info.plist (until the owner
// adds it, App Check stays off and nothing else changes).
// ═════════════════════════════════════════════════════════════════════════════
actor AppCheck {
    static let shared = AppCheck()

    private static let base = "https://firebaseappcheck.googleapis.com/v1"
    private static let keyIdAccount = "appCheckAttestKeyId"       // Keychain, this device only
    private static let artifactAccount = "appCheckAttestArtifact"
    private static let attestTriedKey = "appCheck.attestTriedAt"

    private var cached: (token: String, expires: Date)?
    private var inFlight: Task<(token: String, ttl: TimeInterval)?, Never>?
    private var nextTry = Date.distantPast

    /// A current token, or nil (not set up, not reachable, or waiting after a failure). Waits at most [seconds] for a
    /// new one, so a Firestore request is never held up long; the exchange carries on and is ready for the next.
    func token(waitAtMost seconds: Double = 3) async -> String? {
        if let c = cached, c.expires.timeIntervalSinceNow > 5 * 60 { return c.token }
        let task: Task<(token: String, ttl: TimeInterval)?, Never>
        if let t = inFlight {
            task = t
        } else {
            guard Date() >= nextTry, let resource = Self.resourceName else { return nil }
            task = Task { await Self.fetch(resource: resource) }
            inFlight = task
            Task { await self.finish(task) }
        }
        return await withTaskGroup(of: String?.self) { g in
            g.addTask { await task.value?.token }
            g.addTask { try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    private func finish(_ task: Task<(token: String, ttl: TimeInterval)?, Never>) async {
        let got = await task.value
        inFlight = nil
        if let got {
            let expires = Date().addingTimeInterval(got.ttl)
            cached = (got.token, expires)
            Self.latestLock.lock(); Self.latestToken = (got.token, expires); Self.latestLock.unlock()
        } else { nextTry = Date().addingTimeInterval(30 * 60) }   // don't keep asking while it isn't set up
    }

    // For requests built without waiting (Identity Toolkit and Storage, AccountStore.request): the last token while
    // it is current, and a fresh one is asked for in the background.
    nonisolated(unsafe) private static var latestToken: (token: String, expires: Date)?
    private static let latestLock = NSLock()
    static var latest: String? {
        latestLock.lock(); let t = latestToken; latestLock.unlock()
        if t == nil || t!.expires.timeIntervalSinceNow < 5 * 60 { Task { _ = await AppCheck.shared.token(waitAtMost: 0) } }
        guard let t, t.expires.timeIntervalSinceNow > 60 else { return nil }
        return t.token
    }

    static var resourceName: String? {
        guard let project = FirebaseConfig.projectId, let app = FirebaseConfig.values?["GOOGLE_APP_ID"] as? String,
              !app.isEmpty, FirebaseConfig.apiKey != nil else { return nil }
        return "projects/\(project)/apps/\(app)"
    }

    // MARK: Providers

    private static func fetch(resource: String) async -> (token: String, ttl: TimeInterval)? {
        #if DEBUG
        return await post(resource, "exchangeDebugToken", ["debug_token": debugToken(), "limited_use": false]).flatMap(tokenOf)
        #else
        if let t = await appAttest(resource) { return t }
        return await deviceCheck(resource)
        #endif
    }

    #if DEBUG
    /// The debug token: from the environment, or made once here and printed so it can be added in the Firebase console.
    private static func debugToken() -> String {
        let env = ProcessInfo.processInfo.environment
        if let t = env["AppCheckDebugToken"] ?? env["FIRAAppCheckDebugToken"], !t.isEmpty { return t }
        let d = UserDefaults.standard
        if let t = d.string(forKey: "appCheck.debugToken") { return t }
        let t = UUID().uuidString
        d.set(t, forKey: "appCheck.debugToken")
        print("HolySteps App Check debug token (add it in Firebase console > App Check > Manage debug tokens): \(t)")
        return t
    }
    #endif

    private static func appAttest(_ resource: String) async -> (token: String, ttl: TimeInterval)? {
        #if canImport(DeviceCheck)
        let service = DCAppAttestService.shared
        guard service.isSupported else { return nil }
        guard let cj = await post(resource, "generateAppAttestChallenge", [:]),
              let cb = cj["challenge"] as? String, let challenge = Data(base64Encoded: cb) else { return nil }
        do {
            // A key Firebase already accepted: an assertion over artifact + challenge.
            if let keyId = Keychain.get(keyIdAccount), let ab = Keychain.get(artifactAccount), let artifact = Data(base64Encoded: ab) {
                let hash = Data(SHA256.hash(data: artifact + challenge))
                let assertion = try await service.generateAssertion(keyId, clientDataHash: hash)
                if let j = await post(resource, "exchangeAppAttestAssertion",
                                      ["artifact": ab, "challenge": challenge.base64EncodedString(),
                                       "assertion": assertion.base64EncodedString(), "limited_use": false]), let t = tokenOf(j) {
                    return t
                }
                // Refused: start over with a fresh attestation next time.
                Keychain.set(nil, for: artifactAccount)
                return nil
            }
            // Attesting asks Apple's servers: at most once a day.
            let d = UserDefaults.standard
            let tried = d.double(forKey: attestTriedKey)
            guard tried <= 0 || Date().timeIntervalSince1970 - tried >= 86_400 else { return nil }
            d.set(Date().timeIntervalSince1970, forKey: attestTriedKey)
            var keyId = Keychain.get(keyIdAccount)
            if keyId == nil { let k = try await service.generateKey(); Keychain.set(k, for: keyIdAccount); keyId = k }
            guard let keyId else { return nil }
            let attestation = try await service.attestKey(keyId, clientDataHash: Data(SHA256.hash(data: challenge)))
            guard let j = await post(resource, "exchangeAppAttestAttestation",
                                     ["key_id": keyId, "attestation_statement": attestation.base64EncodedString(),
                                      "challenge": challenge.base64EncodedString(), "limited_use": false]) else { return nil }
            if let artifact = j["artifact"] as? String, !artifact.isEmpty { Keychain.set(artifact, for: artifactAccount) }
            return (j["appCheckToken"] as? [String: Any]).flatMap(tokenOf)
        } catch let e as DCError where e.code == .invalidKey || e.code == .invalidInput {
            Keychain.set(nil, for: keyIdAccount); Keychain.set(nil, for: artifactAccount)
            return nil
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func deviceCheck(_ resource: String) async -> (token: String, ttl: TimeInterval)? {
        #if canImport(DeviceCheck)
        guard DCDevice.current.isSupported, let device = try? await DCDevice.current.generateToken() else { return nil }
        return await post(resource, "exchangeDeviceCheckToken", ["device_token": device.base64EncodedString(), "limited_use": false]).flatMap(tokenOf)
        #else
        return nil
        #endif
    }

    // MARK: Exchange

    /// { token, ttl: "3600s" } -> the token and seconds it lasts.
    static func tokenOf(_ j: [String: Any]) -> (token: String, ttl: TimeInterval)? {
        guard let t = j["token"] as? String, !t.isEmpty else { return nil }
        let ttl = (j["ttl"] as? String).flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "s"))) } ?? 3600
        return (t, min(max(ttl, 60), 7 * 86_400))
    }

    private static func post(_ resource: String, _ method: String, _ body: [String: Any]) async -> [String: Any]? {
        guard let key = FirebaseConfig.apiKey, let url = URL(string: "\(base)/\(resource):\(method)"),
              let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.httpBody = data
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        if let b = Bundle.main.bundleIdentifier { r.setValue(b, forHTTPHeaderField: "X-Ios-Bundle-Identifier") }
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
}
