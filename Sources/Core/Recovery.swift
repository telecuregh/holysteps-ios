import Foundation
import CryptoKit

/// Opt-in email recovery, matching Android's Recovery.kt and the server's /holysteps/api/recovery/* (vault.ts).
///
/// Normally a backup opens only with the recovery code the person holds, and the server keeps unreadable bytes — we
/// can't open it, and can't help if the code is lost. If someone adds a recovery email, the app sends the recovery
/// code once, and the server keeps a sealed copy of it that HolySteps uses only to help that person restore. Email
/// ownership is the proof — to enroll, and to restore on a new phone. People who never add one stay fully
/// zero-knowledge.
///
///   PUT  /recovery/enroll  { email, code: recovery code }  → emails a 6-digit code (15 minutes, 5 tries)
///   POST /recovery/verify  { email, code: 6 digits, move? }  → 409 { error, code: "email_in_use", canMove, recoveryCode? }
///                                                              when the email already protects another backup (its code
///                                                              comes back to the proven owner); move: true moves it here
///   POST /recovery/disable { email, code: recovery code }  → { ok }
///   POST /recovery/request { email }                        → always { ok } (no hint whether the email is enrolled)
///   POST /recovery/redeem  { email, code: 6 digits }        → { recoveryCode }
/// Every call needs a Firebase ID token (any identity, the anonymous one on a fresh install too).
///
/// Ending (owner decision, Dec 9 2026, "subpoena-free"): the server must not be able to open anyone's backup, so no new
/// email recovery starts (`enroll` refuses). Someone who already has it is shown their recovery code once
/// (EscrowRetireSheet), confirms they saved it, and only then `retireEscrow()` deletes the server's copy and the email.
/// Restoring with the email (request/redeem) keeps working until the server's copy is gone (60 days at most).
enum Recovery {
    /// No new recovery emails: the server would hold a copy of the code that opens the backup.
    static let newEnrollmentEnded = true
    /// The message shown where a recovery email used to be offered.
    static let endedMessage = "Recovery email has ended: HolySteps no longer keeps a copy of anyone's recovery code, so only your code can open your backup. Keep your code somewhere safe."
    /// When this phone last showed the person their code in the retire sheet (ms), so a later launch knows it was seen.
    static let codeShownKey = "recoveryCodeShownAt"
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
            guard let legacy = UserDefaults.hs.string(forKey: emailKey) else { return nil }
            SecureStore.set(legacy, forKey: emailKey)
            return legacy
        }
        set { SecureStore.set(newValue, forKey: emailKey) }
    }

    /// Whether this phone has an email saved (confirmed or not), without touching the recovery code.
    static var hasEmail: Bool { storedEmail != nil }
    /// Set while email recovery is being turned on, so the backup made just before it already leaves cycle records out.
    static let cycleOutPendingKey = "recoveryCycleOutPending"

    static var state: State { state(code: Backup.code) }

    /// The enrollment as it stands for [code], this phone's recovery code (read only when it matters).
    static func state(code: @autoclosure () -> String?) -> State {
        let d = UserDefaults.hs
        let email = storedEmail
        let fp = d.string(forKey: fpKey)
        // Enrollments from before the fingerprint was kept count as current.
        let stale = email != nil && fp != nil && code().map(fingerprint) != fp
        // Enrollments from before "sent" was kept had their code sent.
        let sent = d.object(forKey: sentKey) == nil ? true : d.bool(forKey: sentKey)
        return State(email: email, verified: d.bool(forKey: verifiedKey), stale: stale, sent: sent)
    }

    private static func setLocal(_ email: String?, verified: Bool, code: String?, sent: Bool = true) {
        let d = UserDefaults.hs
        if let email {
            storedEmail = email; d.set(verified, forKey: verifiedKey); d.set(sent, forKey: sentKey)
            d.set(true, forKey: askedKey)
            if let code { d.set(fingerprint(code), forKey: fpKey) }
        } else {
            storedEmail = nil
            d.removeObject(forKey: verifiedKey); d.removeObject(forKey: fpKey); d.removeObject(forKey: sentKey)
            d.removeObject(forKey: cycleOutPendingKey)
        }
    }

    /// Keep the email on this phone before (or without) reaching the server, so it's never lost to a bad connection.
    /// The reminder in Account and Backup then sends the code.
    static func saveEmail(_ emailInput: String) {
        let email = cleanEmail(emailInput)
        guard validEmail(email) else { return }
        if let cur = storedEmail, cur == email { UserDefaults.hs.set(true, forKey: askedKey); return }
        UserDefaults.hs.removeObject(forKey: fpKey)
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

    /// Email recovery is retired (local-only, contract C21): /recovery/enroll, /verify and every other recovery route are
    /// never called any more. Nothing leaves the phone; the person keeps their own recovery code.
    nonisolated static func retiredCall(_ path: String) -> Bool { path.hasPrefix("/recovery/") }

    private static func call(_ method: String, _ path: String, _ body: [String: Any]) async -> (Int, [String: Any]) {
        if retiredCall(path) { return (410, ["error": endedMessage]) }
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

    /// What enroll() returns when the server kept the email but couldn't send the code yet. Callers treat it as a
    /// soft outcome: the email is saved on this phone and the reminder resends the code later. Never a dead end.
    static let mailDelayed = "Your email is saved. We couldn't send the confirmation code just now; we'll remind you to confirm it in Profile > Account."

    /// Enroll this phone's recovery code under the email; the server emails a 6-digit code. Also "Resend": enrolling
    /// again sends a fresh code. Returns an error, or nil on success.
    static func enroll(_ emailInput: String) async -> String? {
        if newEnrollmentEnded { return endedMessage }
        let email = cleanEmail(emailInput)
        guard validEmail(email) else { return "Enter a valid email address." }
        guard let code = Backup.code else { return "Turn on backup first, so there's a code to protect." }
        // Before the server gets a copy of the code: upload a backup with the cycle records taken out (Backup.cycleLeftOut),
        // so nothing the server could open holds them. If that fails, nothing is sent.
        if !Backup.cycleLeftOut {
            UserDefaults.hs.set(true, forKey: cycleOutPendingKey)
            guard await Backup.backUpNow(force: true) else {
                UserDefaults.hs.removeObject(forKey: cycleOutPendingKey)
                return "Couldn't update your backup first. Check your connection and try again."
            }
        }
        let (st, o) = await call("PUT", "/recovery/enroll", ["email": email, "code": code])
        if (200..<300).contains(st) { setLocal(email, verified: false, code: code); return nil }
        if st == 503 {
            // The server saved the enrollment but couldn't send the email: keep it pending so the reminder can resend.
            setLocal(email, verified: false, code: code, sent: false)
            return mailDelayed
        }
        return err(o, st)
    }

    enum VerifyResult: Equatable {
        case ok
        case failed(String)
        /// The code was right, but the email already protects another backup (most often this person's own, from
        /// before a reinstall). [canMove]: the server lets this phone take the email over (verify again with move: true).
        /// [recoveryCode]: that backup's recovery code, which the server sends back to the email's proven owner so it
        /// can be restored here (normalized; nil from an older server, which only sends it by email: redeem).
        case emailInUse(message: String, canMove: Bool, recoveryCode: String?)
    }

    static let emailInUseDefault = "This email already has a HolySteps backup."
    static let moveWarning = "If you move it, the other backup can no longer be recovered with this email."

    /// What the server's answer to /recovery/verify means.
    static func verifyResult(status st: Int, body o: [String: Any]) -> VerifyResult {
        if (200..<300).contains(st) { return .ok }
        if st == 409, o["code"] as? String == "email_in_use" {
            return .emailInUse(message: (o["error"] as? String) ?? emailInUseDefault, canMove: o["canMove"] as? Bool ?? false,
                               recoveryCode: (o["recoveryCode"] as? String).flatMap(Backup.normalize))
        }
        if st == 404 { return .failed("That code has expired. Send a new one.") }   // "Start email recovery first": no enrollment on the server
        return .failed(err(o, st))
    }

    /// Confirms the email with the 6-digit code. [move]: take the email over from the account it's confirmed for now
    /// (only after the person chose "Move this email to this account").
    static func verify(_ emailInput: String, _ pin: String, move: Bool = false) async -> VerifyResult {
        let email = cleanEmail(emailInput), p = cleanPin(pin)
        guard p.count == 6 else { return .failed("Enter the 6-digit code from the email.") }
        var body: [String: Any] = ["email": email, "code": p]
        if move { body["move"] = true }
        let (st, o) = await call("POST", "/recovery/verify", body)
        let result = verifyResult(status: st, body: o)
        if result == .ok { setLocal(email, verified: true, code: Backup.code) }
        return result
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

    /// Whether the person must still be shown their code before the server's copy can go: an email is on this phone.
    static var needsRetire: Bool { hasEmail }

    /// The person saw their recovery code and confirmed they saved it: delete the server's copy of the code and the
    /// email (POST /recovery/disable, proof is the code; then /recovery/escrow/delete for anything this account still
    /// has pending). Only called from EscrowRetireSheet after the confirmation. Returns an error, or nil once it's gone.
    static func retireEscrow() async -> String? {
        guard UserDefaults.hs.object(forKey: codeShownKey) != nil else { return "Save your recovery code first." }
        let email = storedEmail.map(cleanEmail) ?? ""
        var ok = false
        if let code = Backup.code, !email.isEmpty {
            let (st, o) = await call("POST", "/recovery/disable", ["email": email, "code": code])
            ok = (200..<300).contains(st) && o["ok"] is Bool
        }
        // Whatever else the server holds for this account (a pending copy, an older code): the account is the proof.
        let (st2, _) = await call("POST", "/recovery/escrow/delete", email.isEmpty ? [:] : ["email": email])
        ok = ok || (200..<300).contains(st2)
        guard ok else { return "Couldn't reach HolySteps. Check your connection and try again." }
        setLocal(nil, verified: false, code: nil)
        return nil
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
        // The server's 24-hour safety wait (409 { pending, releaseAt }): a fresh email code works after releaseAt.
        if st == 409, (o["pending"] as? Bool) == true || o["releaseAt"] != nil {
            var msg = tr("For your safety, restoring with your email takes 24 hours. We've emailed you; if this wasn't you, use the link to stop it.")
            if let ms = (o["releaseAt"] as? NSNumber)?.doubleValue, ms > 0 {
                let when = Date(timeIntervalSince1970: ms / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(I18n.shared.locale))
                msg += " " + tr("You can finish after {0}, with a new code from the email.").replacingOccurrences(of: "{0}", with: when)
            }
            return (nil, msg)
        }
        if st == 404 { return (nil, "That email and code don't match. Codes work once, for 15 minutes — send a new one if it's older.") }
        return (nil, err(o, st))
    }

    /// After a restore with a code that came back through [email] (redeem, or verify's email_in_use answer): the email
    /// already protects that backup on the server, so here it counts as set up for that code ("Email recovery is on")
    /// and nothing asks to confirm it again. Also marks the email as given (the one-time "Add your email" step).
    static func markRestored(email: String, code: String) { setLocal(cleanEmail(email), verified: true, code: Backup.normalize(code) ?? code) }
}
