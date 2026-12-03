import Foundation
import CryptoKit
import Network

/// Opt-in email recovery, matching Android's Recovery.kt and the server's /holysteps/api/recovery/* (vault.ts).
///
/// Normally a backup opens only with the recovery code the person holds, and the server keeps unreadable bytes — we
/// can't open it, and can't help if the code is lost. If someone adds a recovery email, the app sends the recovery
/// code once, and the server keeps a sealed copy of it that HolySteps uses only to help that person restore. Email
/// ownership is the proof — to enroll, and to restore on a new phone. People who never add one stay fully
/// zero-knowledge.
///
///   PUT  /recovery/enroll  { email, code: recovery code }  → emails a 6-digit code (15 minutes, 5 tries)
///   POST /recovery/verify  { email, code: 6 digits }
///   POST /recovery/disable { email, code: recovery code }  → { ok }
///   POST /recovery/request { email }                        → always { ok } (no hint whether the email is enrolled)
///   POST /recovery/redeem  { email, code: 6 digits }        → { recoveryCode }
/// Every call needs a Firebase ID token (any identity, the anonymous one on a fresh install too).
enum Recovery {
    /// [email] is the address this phone enrolled (confirmed or not). [verified]: the 6-digit code was entered.
    /// [stale]: the recovery code changed after enrolling (backup turned off and on, or another backup restored),
    /// so the copy HolySteps keeps no longer opens this phone's backup: the email needs confirming again.
    struct State {
        let email: String?
        let verified: Bool
        let stale: Bool
        /// A 6-digit code went out for [email] (false: saved on this phone, but the email couldn't be sent yet).
        var sent: Bool = true
        var on: Bool { email != nil && verified && !stale }
        /// Started but not finished (or needs redoing): show the "verify your email" reminder.
        var pending: Bool { email != nil && !on }
    }

    private static let emailKey = "recoveryEmail", verifiedKey = "recoveryVerified", fpKey = "recoveryCodeFp", sentKey = "recoverySent"
    /// Set once the person has given an email (sign-up, onboarding or the one-time "Add your email" step).
    static let askedKey = "recoveryEmailAsked"

    /// The email, kept only on this phone and sealed at rest by SecureStore (its key never leaves the Keychain).
    /// Earlier versions kept it as a plain UserDefaults string: read that once and seal it.
    private static var storedEmail: String? {
        get {
            if let e = SecureStore.get(String.self, forKey: emailKey) { return e }
            guard let legacy = UserDefaults.standard.string(forKey: emailKey) else { return nil }
            SecureStore.set(legacy, forKey: emailKey)
            return legacy
        }
        set { SecureStore.set(newValue, forKey: emailKey) }
    }

    /// Whether this phone has an email saved (confirmed or not), without touching the recovery code.
    static var hasEmail: Bool { storedEmail != nil }

    static var state: State {
        let d = UserDefaults.standard
        let email = storedEmail
        let fp = d.string(forKey: fpKey)
        // Enrollments from before the fingerprint was kept count as current.
        let stale = email != nil && fp != nil && Backup.code.map(fingerprint) != fp
        // Enrollments from before "sent" was kept had their code sent.
        let sent = d.object(forKey: sentKey) == nil ? true : d.bool(forKey: sentKey)
        return State(email: email, verified: d.bool(forKey: verifiedKey), stale: stale, sent: sent)
    }

    private static func setLocal(_ email: String?, verified: Bool, code: String?, sent: Bool = true) {
        let d = UserDefaults.standard
        if let email {
            storedEmail = email; d.set(verified, forKey: verifiedKey); d.set(sent, forKey: sentKey)
            d.set(true, forKey: askedKey)
            if let code { d.set(fingerprint(code), forKey: fpKey) }
        } else {
            storedEmail = nil
            d.removeObject(forKey: verifiedKey); d.removeObject(forKey: fpKey); d.removeObject(forKey: sentKey)
        }
    }

    /// Keep the email on this phone before (or without) reaching the server, so it's never lost to a bad connection.
    /// The reminder in Account and Backup then sends the code.
    static func saveEmail(_ emailInput: String) {
        let email = cleanEmail(emailInput)
        guard validEmail(email) else { return }
        if let cur = storedEmail, cur == email { UserDefaults.standard.set(true, forKey: askedKey); return }
        UserDefaults.standard.removeObject(forKey: fpKey)
        setLocal(email, verified: false, code: nil, sent: false)
    }

    private static func fingerprint(_ code: String) -> String {
        SHA256.hash(data: Data("holysteps-recovery|\(Backup.normalize(code) ?? code)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Input

    /// Trimmed and lowercased, the way the server keys it.
    static func cleanEmail(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// Basic shape check, the same rule as the server's.
    static func validEmail(_ s: String) -> Bool {
        let e = cleanEmail(s)
        return e.count <= 254 && e.range(of: #"^[^\s@]{1,64}@[^\s@]{1,255}\.[^\s@]{2,}$"#, options: .regularExpression) != nil
    }

    /// Digits only, at most 6 (what people paste from an email often has spaces or a trailing dot).
    static func cleanPin(_ s: String) -> String { String(s.filter(\.isNumber).prefix(6)) }

    // MARK: Server

    private static func call(_ method: String, _ path: String, _ body: [String: String]) async -> (Int, [String: Any]) {
        guard let url = URL(string: "\(Backup.api)\(path)") else { return (0, [:]) }
        guard let tok = await AccountStore.shared.serverToken() else {
            return (0, ["error": "Couldn't connect — check your internet connection and try again."])
        }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return (0, [:]) }
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, obj)
    }
    private static func err(_ o: [String: Any], _ st: Int) -> String {
        if let e = o["error"] as? String { return e }
        if st == 0 { return "Couldn't reach HolySteps. Check your connection and try again." }
        if st == 429 { return "Too many tries. Wait an hour and try again." }
        return "Something went wrong. Try again in a moment."
    }

    /// Enroll this phone's recovery code under the email; the server emails a 6-digit code. Also "Resend": enrolling
    /// again sends a fresh code. Returns an error, or nil on success.
    static func enroll(_ emailInput: String) async -> String? {
        let email = cleanEmail(emailInput)
        guard validEmail(email) else { return "Enter a valid email address." }
        guard let code = Backup.code else { return "Turn on backup first, so there's a code to protect." }
        let (st, o) = await call("PUT", "/recovery/enroll", ["email": email, "code": code])
        if (200..<300).contains(st) { setLocal(email, verified: false, code: code); return nil }
        if st == 503 {
            // The server saved the enrollment but couldn't send the email: keep it pending so the reminder can resend.
            setLocal(email, verified: false, code: code, sent: false)
            return "We couldn't send the email right now. Try again later."
        }
        return err(o, st)
    }

    static func verify(_ emailInput: String, _ pin: String) async -> String? {
        let email = cleanEmail(emailInput), p = cleanPin(pin)
        guard p.count == 6 else { return "Enter the 6-digit code from the email." }
        let (st, o) = await call("POST", "/recovery/verify", ["email": email, "code": p])
        if (200..<300).contains(st) { setLocal(email, verified: true, code: Backup.code); return nil }
        if st == 404 { return "That code has expired. Send a new one." }   // "Start email recovery first": no enrollment on the server
        return err(o, st)
    }

    /// Turn email recovery off. The server erases its copy of the code; only the code itself opens backups again.
    static func disable(_ emailInput: String) async -> String? {
        let email = cleanEmail(emailInput)
        guard let code = Backup.code else { setLocal(nil, verified: false, code: nil); return nil }
        let (st, o) = await call("POST", "/recovery/disable", ["email": email, "code": code])
        // { ok: false } also means there was nothing (or an older code) stored for this email: nothing left to erase.
        if (200..<300).contains(st), o["ok"] is Bool { setLocal(nil, verified: false, code: nil); return nil }
        return "Couldn't turn it off. Check your connection and try again."
    }

    /// The recovery code changed (a restore, or the account's code adopted) while email recovery was on: move the
    /// server's sealed copy to the new code (POST /recovery/rotate, proof is the old code). If it can't, the
    /// reminder asks to confirm the email again (State.stale).
    static func rotateLater(email: String, old: String, new: String) {
        Task {
            let (st, o) = await call("POST", "/recovery/rotate", ["email": cleanEmail(email), "code": old, "newCode": new])
            if (200..<300).contains(st), (o["ok"] as? Bool) == true, Backup.code == new { setLocal(cleanEmail(email), verified: true, code: new) }
        }
    }

    /// After a restore wiped this phone's settings: keep its enrollment (still tied to [old] until the server moves
    /// the copy, so it reads as "confirm again" if that fails) and rotate it to [new].
    static func carryOver(email: String, old: String, new: String) {
        setLocal(cleanEmail(email), verified: true, code: old)
        rotateLater(email: email, old: old, new: new)
    }

    /// Forget this phone's enrollment without asking the server (used when backup itself is turned off).
    static func forgetLocal() { setLocal(nil, verified: false, code: nil) }

    /// New phone: ask the server to email a one-time code. Always succeeds (so outsiders can't learn which emails are enrolled).
    static func requestCode(_ emailInput: String) async -> String? {
        let email = cleanEmail(emailInput)
        guard validEmail(email) else { return "Enter a valid email address." }
        let (st, o) = await call("POST", "/recovery/request", ["email": email])
        return (200..<300).contains(st) ? nil : err(o, st)
    }

    /// New phone: redeem the emailed code. Returns the recovery code to restore with, or an error. Single use.
    static func redeem(_ emailInput: String, _ pin: String) async -> (code: String?, error: String?) {
        let email = cleanEmail(emailInput), p = cleanPin(pin)
        guard p.count == 6 else { return (nil, "Enter the 6-digit code from the email.") }
        let (st, o) = await call("POST", "/recovery/redeem", ["email": email, "code": p])
        if (200..<300).contains(st), let rc = o["recoveryCode"] as? String {
            guard let n = Backup.normalize(rc) else { return (nil, "That recovery code isn't one this iPhone can read.") }
            return (n, nil)
        }
        if st == 404 { return (nil, "That email and code don't match. Codes work once, for 15 minutes — send a new one if it's older.") }
        return (nil, err(o, st))
    }

    /// After a restore with a code that came back through [email]: this phone is enrolled with that same code.
    static func markRestored(email: String, code: String) { setLocal(cleanEmail(email), verified: true, code: code) }
}

/// After a restore, brings the plans saved with that backup over to the account now on this phone:
/// POST /recovery/claim-plans { lookup, auth } (the backup's own lookup and X-Backup-Auth values, never the code).
/// It never fails a restore: until it goes through it waits here, sealed on this phone, and tries again quietly at
/// launch and when the connection comes back; Backup & restore shows "Try again". Then Apple subscriptions are
/// re-linked to this account and /users/{uid} is read again so plan screens update.
@MainActor
enum PlanClaim {
    private struct Pending: Codable { let lookup: String; let auth: String }
    // "plan…" keys are device keys (Backup.isDeviceKey): never backed up or restored.
    private static let pendingKey = "planClaimPending", failedKey = "planClaimFailed", noAccountKey = "planClaimNoAccountTries"
    /// Quiet retries while the server says this phone's account isn't set up yet (409 no_account).
    private static let maxNoAccountTries = 3
    private static var running = false
    private static var monitor: NWPathMonitor?

    static var pending: Bool { SecureStore.get(Pending.self, forKey: pendingKey) != nil }
    /// A claim is waiting and the last try didn't go through: Backup & restore offers "Try again".
    static var failed: Bool { pending && UserDefaults.standard.bool(forKey: failedKey) }

    static func afterRestore(_ k: Backup.Keys) async {
        SecureStore.set(Pending(lookup: k.lookup, auth: k.secret), forKey: pendingKey)
        UserDefaults.standard.set(false, forKey: failedKey)
        UserDefaults.standard.set(0, forKey: noAccountKey)
        await run(manual: true)
    }

    /// At launch: retry a waiting claim now, and again whenever the connection comes back.
    static func start() async {
        if monitor == nil {
            let m = NWPathMonitor()
            m.pathUpdateHandler = { path in
                guard path.status == .satisfied else { return }
                Task { @MainActor in if pending { await run(manual: false) } }
            }
            m.start(queue: DispatchQueue(label: "holysteps.planclaim"))
            monitor = m
        }
        if pending { await run(manual: false) }
    }

    /// Returns true when nothing is left waiting.
    @discardableResult
    static func run(manual: Bool) async -> Bool {
        guard let p = SecureStore.get(Pending.self, forKey: pendingKey) else { return true }
        let d = UserDefaults.standard
        if !manual && d.integer(forKey: noAccountKey) >= maxNoAccountTries { return false }
        guard !running else { return false }
        running = true; defer { running = false }
        let (st, o) = await post(p)
        let reason = o["reason"] as? String
        let done: Bool
        switch st {
        case 200..<300, 400, 403, 404: done = true          // claimed, nothing to claim, bad request or banned
        case 409 where reason == "no_account":
            d.set(d.integer(forKey: noAccountKey) + 1, forKey: noAccountKey); done = false
        case 409: done = true                                // same_account
        default: done = false                                // 401, 429, 502, no connection: later
        }
        if done { SecureStore.set(Pending?.none, forKey: pendingKey); d.removeObject(forKey: failedKey); d.removeObject(forKey: noAccountKey) }
        else { d.set(true, forKey: failedKey) }
        if st != 0 {
            // Apple subscriptions follow the person to this account too, then plan screens read the account again.
            await StoreKitManager.shared.syncEntitlements()
            await AccountStore.shared.refreshAccount()
        }
        return done
    }

    private static func post(_ p: Pending) async -> (Int, [String: Any]) {
        guard let url = URL(string: "\(Backup.api)/recovery/claim-plans"), let tok = await AccountStore.shared.serverToken() else { return (0, [:]) }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["lookup": p.lookup, "auth": p.auth])
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return (0, [:]) }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
    }
}
