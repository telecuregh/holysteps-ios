import Foundation

/// Opt-in email recovery, matching Android's Recovery.kt.
///
/// Normally a backup opens only with the recovery code the person holds, and the server keeps unreadable bytes — we
/// can't open it, and can't help if the code is lost. If someone would rather HolySteps be able to restore for them
/// when they lose both their phone and their code, they enroll an email: the app sends the recovery code once, and the
/// server seals it with its own key. That is the one path where the server can open a backup, entered only by choosing
/// it. Email ownership is the proof — to enroll, and to restore on a new phone. People who never enroll stay
/// fully zero-knowledge.
enum Recovery {
    struct State { let email: String?; let verified: Bool; var on: Bool { email != nil && verified } }
    static var state: State {
        State(email: UserDefaults.standard.string(forKey: "recoveryEmail"), verified: UserDefaults.standard.bool(forKey: "recoveryVerified"))
    }
    private static func setLocal(_ email: String?, _ verified: Bool) {
        let d = UserDefaults.standard
        if let email { d.set(email, forKey: "recoveryEmail"); d.set(verified, forKey: "recoveryVerified") }
        else { d.removeObject(forKey: "recoveryEmail"); d.removeObject(forKey: "recoveryVerified") }
    }

    private static func call(_ method: String, _ path: String, _ body: [String: String]) async -> (Int, [String: Any]) {
        guard let url = URL(string: "\(Backup.api)\(path)") else { return (0, [:]) }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let tok = await AccountStore.shared.token() { r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return (0, [:]) }
        let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, obj)
    }
    private static func err(_ o: [String: Any], _ st: Int) -> String {
        (o["error"] as? String) ?? (st == 0 ? "Couldn't reach HolySteps. Check your connection and try again." : "Something went wrong (\(st)). Try again.")
    }

    /// Enroll this phone's recovery code under the email; the server emails a 6-digit code. Returns an error, or nil on success.
    static func enroll(_ email: String) async -> String? {
        guard let code = Backup.code else { return "Turn on backup first, so there's a code to protect." }
        let (st, o) = await call("PUT", "/recovery/enroll", ["email": email, "code": code])
        if (200..<300).contains(st) { setLocal(email, false); return nil }
        return err(o, st)
    }

    static func verify(_ email: String, _ code: String) async -> String? {
        let (st, o) = await call("POST", "/recovery/verify", ["email": email, "code": code])
        if (200..<300).contains(st) { setLocal(email, true); return nil }
        return err(o, st)
    }

    static func disable(_ email: String) async -> String? {
        guard let code = Backup.code else { return "No recovery code on this phone." }
        let (st, o) = await call("POST", "/recovery/disable", ["email": email, "code": code])
        if (200..<300).contains(st), (o["ok"] as? Bool) == true { setLocal(nil, false); return nil }
        return "Couldn't turn it off. Check the email and try again."
    }

    /// New phone: ask the server to email a one-time code. Always succeeds (so outsiders can't learn which emails are enrolled).
    static func requestCode(_ email: String) async -> String? {
        let (st, o) = await call("POST", "/recovery/request", ["email": email])
        return (200..<300).contains(st) ? nil : err(o, st)
    }

    /// New phone: redeem the emailed code. Returns the recovery code to restore with, or an error.
    static func redeem(_ email: String, _ code: String) async -> (code: String?, error: String?) {
        let (st, o) = await call("POST", "/recovery/redeem", ["email": email, "code": code])
        if (200..<300).contains(st), let rc = o["recoveryCode"] as? String { return (rc, nil) }
        return (nil, err(o, st))
    }
}
