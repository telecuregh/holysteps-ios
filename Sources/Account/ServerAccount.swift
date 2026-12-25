import Combine
import Foundation
import CryptoKit

// Server user accounts are back (owner decision, Dec 17; it retires the Dec 15 "no accounts" part of local-only).
// Every install signs in to Firebase anonymously (REST, no SDK), so it has one account id the admin console can give
// access to. License codes are redeemed onto that account. The plans an account holds come back from the server as an
// account pass (/v2/sub/account), kept apart from the App Store pass (EntPass): neither one ever changes the other.
//
// The refresh token has its own Keychain name. "refreshToken" is the older sign-in that LegacyAccountMigration moves
// off the server, so this account must never be stored under it.

/// This install's HolySteps account (Firebase anonymous sign-in). Never in a Kids Profile.
@MainActor
final class ServerAccount: ObservableObject {
    static let shared = ServerAccount()

    nonisolated static let refreshKey = "serverAccount.refresh.v2"
    nonisolated static let uidKey = "serverAccount.uid.v2"
    private static let profileVersionKey = "serverAccount.profileVersion"

    /// The account id the admin console shows and grants access to. nil until the first sign-in has worked.
    @Published private(set) var uid: String? = UserDefaults.hs.string(forKey: ServerAccount.uidKey)
    private var idToken: String?
    private var idTokenExpires = Date.distantPast
    private var signingUp: Task<Void, Never>?
    private var identityVersion = 0
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// A build with the Firebase setup, outside a Kids Profile.
    var available: Bool { FirebaseConfig.isConfigured && !KidsMode.active }

    /// Pure (tested): the anonymous sign-up body. Nothing about the person or the phone.
    nonisolated static func signUpBody() -> [String: Any] { ["returnSecureToken": true] }

    /// The account id, signing in first when there isn't one yet (first launch, no connection last time, reinstall).
    @discardableResult
    func ensureSignedIn() async -> String? {
        guard available else { return nil }
        if Keychain.get(Self.refreshKey) == nil { await signUp() }
        else if uid == nil { _ = await token(force: true) }
        if uid != nil { await writeProfileIfNeeded() }
        return uid
    }

    /// A fresh Firebase ID token for HolySteps' server (refreshed two minutes before it runs out). nil offline.
    func token(force: Bool = false) async -> String? {
        guard available else { return nil }
        if !force, let idToken, Date() < idTokenExpires { return idToken }
        guard let refresh = Keychain.get(Self.refreshKey) else {
            await signUp()
            return idToken
        }
        guard let url = endpoint("https://securetoken.googleapis.com/v1/token") else { return nil }
        let enc = refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh
        let version = identityVersion
        var r = request(url)
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("grant_type=refresh_token&refresh_token=\(enc)".utf8)
        guard let (data, resp) = try? await session.data(for: r),
              version == identityVersion, Keychain.get(Self.refreshKey) == refresh else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 400 {
            // The account was deleted on the server: start a fresh one (its account pass goes with it).
            forget()
            await signUp()
            return idToken
        }
        guard code == 200, let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = j["id_token"] as? String else { return nil }
        setToken(id, expiresIn: j["expires_in"] as? String)
        if let r = j["refresh_token"] as? String { Keychain.set(r, for: Self.refreshKey) }
        if let u = j["user_id"] as? String, u != uid { setUid(u) }
        return idToken
    }

    /// After "Erase HolySteps on this phone": the sign-in, the id and the account pass are forgotten. The next launch
    /// signs in as a new account.
    func forget() {
        SharedCounts.shared.end()
        identityVersion += 1
        Keychain.set(nil, for: Self.refreshKey)
        idToken = nil
        idTokenExpires = .distantPast
        uid = nil
        UserDefaults.hs.removeObject(forKey: Self.uidKey)
        UserDefaults.hs.removeObject(forKey: Self.profileVersionKey)
        AccountPass.resetIdentity()
    }

    // MARK: Plumbing

    private func endpoint(_ base: String) -> URL? {
        guard let key = FirebaseConfig.apiKey else { return nil }
        return URL(string: "\(base)?key=\(key)")
    }

    private func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        return r
    }

    private func setToken(_ t: String, expiresIn: String?) {
        idToken = t
        idTokenExpires = Date().addingTimeInterval((Double(expiresIn ?? "3600") ?? 3600) - 120)
    }

    private func setUid(_ u: String) {
        if uid != u {
            UserDefaults.hs.removeObject(forKey: Self.profileVersionKey)
            AccountPass.resetIdentity()
        }
        uid = u
        UserDefaults.hs.set(u, forKey: Self.uidKey)
    }

    /// Switch this install to the Firebase identity created by the username/password account flow.
    /// The username account and the anonymous install account use the same server identity format.
    func adoptIdentity(uid newUid: String, idToken: String, refreshToken: String, expiresIn: String?) {
        identityVersion += 1
        setUid(newUid)
        setToken(idToken, expiresIn: expiresIn)
        Keychain.set(refreshToken, for: Self.refreshKey)
    }

    /// One sign-up at a time: launch and a code redemption can ask together, and two would make two accounts.
    private func signUp() async {
        if let running = signingUp { await running.value; return }
        let task = Task { @MainActor in await self.signUpNow() }
        signingUp = task
        await task.value
        signingUp = nil
    }

    private func signUpNow() async {
        let version = identityVersion
        guard available, Keychain.get(Self.refreshKey) == nil,
              let url = endpoint("https://identitytoolkit.googleapis.com/v1/accounts:signUp") else { return }
        var r = request(url)
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: Self.signUpBody())
        guard let (data, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = j["idToken"] as? String, let refresh = j["refreshToken"] as? String,
              let local = j["localId"] as? String else { return }
        guard version == identityVersion, Keychain.get(Self.refreshKey) == nil else { return }
        Keychain.set(refresh, for: Self.refreshKey)
        setToken(id, expiresIn: j["expiresIn"] as? String)
        setUid(local)
    }

    /// The account's own record on the server (users/{uid}), so the admin console lists it: the app version only,
    /// once per version. Teen Mode keeps no profile on the server (TEEN-CONTRACT 1.1); its account id alone is enough.
    private func writeProfileIfNeeded() async {
        let version = "iOS " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        guard !TeenProfile.isTeen, UserDefaults.hs.string(forKey: Self.profileVersionKey) != version,
              let uid, let project = FirebaseConfig.projectId, let tok = await token(),
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/users/\(uid)?updateMask.fieldPaths=appVersion")
        else { return }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "PATCH"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["fields": ["appVersion": ["stringValue": String(version.prefix(32))]]])
        if let (_, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 {
            UserDefaults.hs.set(version, forKey: Self.profileVersionKey)
        }
    }
}

// MARK: - Account pass

/// The plans this account holds on HolySteps' server (an admin gift or a redeemed code), from
/// POST /holysteps/api/v2/sub/account with the account's ID token:
///   200 {pass, passes, exp, plans, until}  (the same pass kind as /v2/sub/apple)
///   200 {plans: []}                         nothing on the account
///   401 {code: "auth"} · 403 {code: "banned"}
/// Kept apart from the App Store pass: an empty or refused answer ends only the account pass, the App Store purchase
/// pass is never read or changed here, and without an answer (offline, server busy) the current account pass stays
/// until it expires. Stored MAC-protected, like the cached plan state, so editing it can't open a plan.
enum AccountPass {
    static let url = URL(string: AppLinks.site + "/holysteps/api/v2/sub/account")!
    static let key = "accountPass.v1"
    private static let macKey = "accountPassMacKey"
    private static let lastCheckKey = "accountPass.lastCheckMs"
    static let recheckMs: Int64 = 10 * 60_000
    @MainActor private static var revision = ""
    @MainActor private static var revisionOwner: String?
    @MainActor private static var generation = 0
    @MainActor private static var forcedRefreshes = 0
    /// The server uses until=0 for an admin grant with no end date.
    private static let noEnd: Int64 = .max

    struct Stored: Codable, Equatable {
        var pass: String
        var passes: [String]
        /// When the pass itself stops being accepted for content (ms).
        var exp: Int64
        var plans: [String]
        /// When the account's plans end (ms).
        var until: Int64
        var planEnds: [String: Int64]? = nil
        var trialUsedAt: Int64? = nil

        /// The plans this pass opens.
        var planSet: Set<Plan> {
            var out: Set<Plan> = []
            for raw in plans {
                let p = raw.lowercased()
                if ["complete", "all", "family"].contains(p) { return Set(Plan.allCases) }
                if let plan = Plan(rawValue: p) { out.insert(plan) }
            }
            return out
        }
        /// The plans' end: `until`, or the pass's own expiry when the server sent no `until`.
        var endMs: Int64 { until > 0 ? until : exp }
    }

    enum Outcome: Equatable {
        case granted(Stored)
        /// The server answered: nothing on this account (empty plans, sign-in refused, banned). Only the account pass ends.
        case empty
        /// No answer worth acting on (offline, server busy, an unknown reply): the current account pass stays.
        case keep
    }

    /// Pure (tested): a time in ms from a number (seconds or ms) or an ISO 8601 date.
    static func ms(_ any: Any?) -> Int64 {
        if let n = any as? NSNumber {
            let v = n.doubleValue
            guard v > 0 else { return 0 }
            return v < 100_000_000_000 ? Int64(v * 1000) : Int64(v)
        }
        if let s = any as? String {
            if let d = Double(s) { return ms(NSNumber(value: d)) }
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
            f.formatOptions = [.withInternetDateTime]
            if let d = f.date(from: s) { return Int64(d.timeIntervalSince1970 * 1000) }
        }
        return 0
    }

    /// Pure (tested): the pass from a 200 answer, or nil when it holds no plans.
    static func parse(_ j: [String: Any]) -> Stored? {
        let plans = (j["plans"] as? [Any] ?? []).compactMap { $0 as? String }
        guard !plans.isEmpty, let pass = j["pass"] as? String, !pass.isEmpty else { return nil }
        var passes: [String] = []
        if let a = j["passes"] as? [String] { passes = a }
        else if let d = j["passes"] as? [String: String] { passes = d.keys.sorted().compactMap { d[$0] } }
        else if let a = j["passes"] as? [[String: Any]] { passes = a.compactMap { $0["pass"] as? String } }
        // A missing until is tolerated for older responses and falls back to the pass expiry. An explicit until=0 is
        // the current API's lifetime-grant marker and must stay open locally.
        let rawUntil = ms(j["until"])
        guard j["entitled"] as? Bool != false else { return nil }
        let lifetime = (j["until"] as? NSNumber)?.doubleValue == 0 && !(j["until"] is NSNull)
        guard j["until"] == nil || lifetime || rawUntil > 0 else { return nil }
        let s = Stored(pass: pass, passes: passes, exp: ms(j["exp"]), plans: plans, until: lifetime ? noEnd : rawUntil,
                       planEnds: j["ends"] as? [String: Int64], trialUsedAt: (j["trialUsedAt"] as? NSNumber)?.int64Value)
        return s.planSet.isEmpty ? nil : s
    }

    /// Pure (tested): what an answer from /v2/sub/account means for the account pass.
    static func outcome(code: Int, json: [String: Any]?) -> Outcome {
        switch code {
        case 200:
            guard let json else { return .keep }
            if let s = parse(json) { return .granted(s) }
            return json["plans"] is [Any] ? .empty : .keep
        case 401, 403: return .empty
        default: return .keep
        }
    }

    /// Pure (tested): the request. The account's ID token is the only thing that says whose plans these are.
    static func request(token: String) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("{}".utf8)
        return r
    }

    // MARK: Stored on this phone

    private static func hmacKey() -> SymmetricKey {
        if let existing = Keychain.get(macKey), let data = Data(base64Encoded: existing) { return SymmetricKey(data: data) }
        let fresh = SymmetricKey(size: .bits256)
        Keychain.set(fresh.withUnsafeBytes { Data($0) }.base64EncodedString(), for: macKey)
        return fresh
    }

    static var stored: Stored? {
        guard let d = UserDefaults.hs.dictionary(forKey: key), let data = d["data"] as? Data,
              let tagB64 = d["mac"] as? String, let tag = Data(base64Encoded: tagB64),
              Data(HMAC<SHA256>.authenticationCode(for: data, using: hmacKey())) == tag else { return nil }
        return try? JSONDecoder().decode(Stored.self, from: data)
    }

    static func save(_ s: Stored) {
        guard let data = try? JSONEncoder().encode(s) else { return }
        let tag = HMAC<SHA256>.authenticationCode(for: data, using: hmacKey())
        UserDefaults.hs.set(["data": data, "mac": Data(tag).base64EncodedString()], forKey: key)
    }

    static func clear() { UserDefaults.hs.removeObject(forKey: key) }

    @MainActor static func resetIdentity() {
        generation += 1
        revisionOwner = nil
        revision = ""
        UserDefaults.hs.removeObject(forKey: lastCheckKey)
        clear()
    }

    /// Pure (tested): what an outcome does to the stored account pass. Only `.granted` and `.empty` change it.
    static func applied(_ o: Outcome, to old: Stored?) -> Stored? {
        switch o {
        case .granted(let s): s
        case .empty: nil
        case .keep: old
        }
    }

    /// The account pass for content requests, while it hasn't expired. Never in a Kids Profile.
    static var current: String? {
        guard !KidsMode.active, let s = stored, s.exp > PlanClock.nowMs() else { return nil }
        return s.pass
    }

    /// Pure (tested): the plan ends the account pass gives, for EntitlementGate.
    static func ends(of s: Stored?, now: Int64 = PlanClock.nowMs()) -> [Plan: Int64] {
        guard let s else { return [:] }
        var out: [Plan: Int64] = [:]
        for p in s.planSet {
            let end = s.planEnds.map { $0[p.rawValue] ?? 0 } ?? s.endMs
            // A free week has a fixed end. Never give it the offline renewal grace of a purchase.
            if let start = s.trialUsedAt, start > 0, end > start, end - start == 7 * 86_400_000, now >= end { continue }
            out[p] = end
        }
        return out
    }

    static var ends: [Plan: Int64] { KidsMode.active ? [:] : ends(of: stored) }

    /// The gift's end while it's running (for "Gift" in Profile and Plan and account).
    static func giftUntil(now: Int64) -> Int64? {
        guard !KidsMode.active, let s = stored, s.endMs > now else { return nil }
        return s.endMs
    }

    // MARK: Asking the server

    /// At launch, after a code is redeemed, and on the App Store pass's schedule (EntPass.refreshFromStore: launch,
    /// return to the app, the 24-hour check), at most every 10 minutes unless forced.
    @MainActor
    @discardableResult
    static func refresh(force: Bool = false, watch: Bool = false) async -> Outcome {
        guard !KidsMode.active, ServerAccount.shared.available else { return .keep }
        let now = PlanClock.nowMs(), last = Int64(UserDefaults.hs.double(forKey: lastCheckKey))
        guard watch || force || now - last >= recheckMs else { return .keep }
        guard let owner = await ServerAccount.shared.ensureSignedIn() else { return .keep }
        // A background revision poll must never supersede a pending manual refresh.
        if watch && forcedRefreshes > 0 { return .keep }
        if force { forcedRefreshes += 1 }
        defer { if force { forcedRefreshes -= 1 } }
        generation += 1
        let ticket = generation
        let since = watch && revisionOwner == owner && now >= last && now - last < recheckMs ? revision : ""
        var result = Outcome.keep
        for attempt in 0..<2 {
            guard let tok = await ServerAccount.shared.token(force: attempt == 1) else { return .keep }
            var r = request(token: tok)
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["watch": since])
            guard let (data, resp) = try? await URLSession(configuration: .ephemeral).data(for: r) else {
                ErrorCodes.record("acct_offline"); return .keep
            }
            PlanClock.observe(resp)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            // A token that ran out between asking and sending: once more with a fresh one.
            if code == 401 && attempt == 0 { continue }
            guard ticket == generation, owner == ServerAccount.shared.uid, !KidsMode.active, code != 204 else { return .keep }
            if code != 200 { ErrorCodes.record("acct_http_\(code)") }
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            result = outcome(code: code, json: json)
            if result != .keep {
                revisionOwner = owner
                revision = json?["revision"] as? String ?? ""
            }
            break
        }
        let before = stored
        if let s = applied(result, to: before) { save(s) } else { clear() }
        if result != .keep { UserDefaults.hs.set(Double(now), forKey: lastCheckKey) }
        if stored != before {
            // The account gate reads the pass directly. Publish before StoreKit network calls.
            AccountStore.shared.objectWillChange.send()
            await AccountStore.shared.refreshAccount()
        }
        return result
    }
}

// MARK: - License codes

/// "Have a code?" on the plans screen: a code redeemed onto this account (POST /holysteps/api/license/redeem with the
/// account's ID token, body {code}), then the account pass is asked for again.
enum LicenseCode {
    static let url = URL(string: AppLinks.site + "/holysteps/api/license/redeem")!

    /// Pure (tested): the code as the server checks it, from what was typed or pasted. Accepts a link carrying
    /// `?code=` (or `&code=`), trims spaces, upper-cases. nil when it can't be a code (the server's own pattern).
    static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // A link: the value of its `code` query item (any case), up to the next & or #.
        if let r = s.range(of: "[?&]code=", options: [.regularExpression, .caseInsensitive]) {
            let rest = s[r.upperBound...]
            let value = rest.prefix { $0 != "&" && $0 != "#" }
            s = String(value).removingPercentEncoding ?? String(value)
        }
        s = s.components(separatedBy: .whitespacesAndNewlines).joined().uppercased()
        guard s.range(of: "^[A-Z0-9][A-Z0-9-]{3,39}$", options: .regularExpression) != nil else { return nil }
        return s
    }

    /// Pure (tested): the request body.
    static func body(code: String) -> [String: Any] { ["code": code] }

    enum Result: Equatable {
        case applied(activeUntil: Int64, sponsor: String, already: Bool)
        case refused(String)
        case offline
        case failed
    }

    /// Pure (tested): the server's answer.
    static func result(code: Int, json: [String: Any]?) -> Result {
        if code == 200, (json?["applied"] as? Bool) == true {
            return .applied(activeUntil: AccountPass.ms(json?["activeUntil"]), sponsor: json?["sponsorName"] as? String ?? "",
                            already: (json?["already"] as? Bool) == true)
        }
        if code == 401 { return .refused("auth") }
        if code == 429 { return .refused("rate") }
        if (400..<500).contains(code) { return .refused(json?["reason"] as? String ?? json?["code"] as? String ?? "not_found") }
        return .failed
    }

    /// Pure (tested): the words for a refusal. Never names a price, a website or buying anywhere.
    static func message(for reason: String) -> String {
        switch reason {
        case "not_found", "malformed": "That code wasn't found. Check it and try again."
        case "expired": "That code has expired."
        case "revoked": "That code is no longer active."
        case "full": "That code has already been used as many times as it allows."
        case "wrong_account": "That code is already on another account."
        case "lifetime": "Your account already has lifetime access."
        case "higher_plan": "Your account already has more plans for longer."
        case "no_plans": "That code doesn't open any plans."
        case "not_for_teens": "That kind of code isn't for Teen Mode. Ask your parent for a Family plan seat code."
        case "banned": "This account can't use codes. Contact HolySteps support."
        case "auth", "no_account": "Couldn't sign in to your account. Try again in a moment."
        case "rate": "Too many tries. Wait a few minutes and try again."
        case "offline": "Couldn't reach HolySteps. Check your connection and try again."
        default: "Couldn't redeem right now. Try again in a moment."
        }
    }

    /// Redeems `code` onto this account, then asks for the account pass again.
    @MainActor
    static func redeem(_ code: String) async -> Result {
        guard ServerAccount.shared.available else { return .failed }
        guard await ServerAccount.shared.ensureSignedIn() != nil else { return .offline }
        var out = Result.offline
        for attempt in 0..<2 {
            guard let tok = await ServerAccount.shared.token(force: attempt == 1) else { return .offline }
            var r = URLRequest(url: url, timeoutInterval: 20)
            r.httpMethod = "POST"
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body(code: code))
            guard let (data, resp) = try? await URLSession(configuration: .ephemeral).data(for: r) else { return .offline }
            PlanClock.observe(resp)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 { continue }
            out = result(code: status, json: (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
            break
        }
        if case .applied = out { await AccountPass.refresh(force: true) }
        return out
    }
}
