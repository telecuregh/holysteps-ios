import Foundation

/// "Delete my account" (owner decisions: Dec 10 2026, deletion is instant; Dec 17 2026, accounts are back on the server).
/// App Review Guideline 5.1.1(v). The account is deleted right away and can't be undone: no waiting period, nothing to
/// cancel.
///
///  1. POST /holysteps/api/account/delete with this install's HolySteps account token (ServerAccount, Firebase
///     anonymous sign-in): the server records the request and deletes the account now, sign-in included, and answers
///     {"status": "deleted" | "finishing" | "recorded"} (server userDeletion.ts accountDeleteHandler).
///  2. Once the server has taken it, this iPhone forgets the account: ServerAccount's sign-in and id, and the account
///     pass (a gift or a redeemed code), through AccountStore.forgetDeletedAccount(account: true).
///  3. The row then offers to erase the HolySteps data on this iPhone too (ProfileView's eraseThisPhone). That is the
///     person's choice: what they wrote was never on the account.
///
/// An App Store subscription isn't canceled by any of this: Apple bills it until the person cancels it in Settings, so
/// the confirmation says so and offers Apple's Manage Subscriptions sheet first.
@MainActor
enum AccountDeletion {
    nonisolated static let url = URL(string: AppLinks.site + "/holysteps/api/account/delete")!

    typealias Outcome = AccountDeletionOutcome

    /// Pure (tested): what the server's answer means. `code` is nil when the call never got an answer.
    nonisolated static func outcome(code: Int?, body: [String: Any]?) -> Outcome {
        guard let code, (200..<300).contains(code) else { return .failed }
        switch body?["status"] as? String {
        case "deleted": return .deleted
        case "recorded": return .recorded
        default: return .finishing
        }
    }

    /// Pure (tested): this iPhone forgets the account only once the server has taken the request (or there was none).
    nonisolated static func signsOut(_ outcome: Outcome) -> Bool { outcome != .failed }

    /// Pure (tested): the line shown under the button afterwards (English; the view translates it).
    nonisolated static func message(_ outcome: Outcome) -> String {
        switch outcome {
        case .deleted: return "Your account was deleted and this iPhone is signed out of it."
        case .finishing: return "Your account was deleted and this iPhone is signed out of it. A few remaining records are being erased automatically."
        case .recorded: return "Your request was received and this iPhone is signed out of it. Your account will be erased from our servers automatically."
        case .noAccount: return "This iPhone had no HolySteps account on our servers, so there was nothing to delete there."
        case .failed: return "Couldn't delete your account. Check your connection and try again, or email support@holysteps.org with your Account ID."
        }
    }

    /// Pure (tested): the body sent to the server.
    nonisolated static func requestBody() -> [String: Any] { ["immediate": true] }

    /// Pure (tested): the request, signed in with the account's own Firebase ID token.
    nonisolated static func request(token: String, appVersion: String) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue(String(appVersion.prefix(32)), forHTTPHeaderField: "X-App-Version")
        r.httpBody = try? JSONSerialization.data(withJSONObject: requestBody())
        return r
    }

    /// Whether this install has signed in to a HolySteps account (ServerAccount keeps its sign-in in the Keychain).
    static var hasAccount: Bool { Keychain.get(ServerAccount.refreshKey) != nil }

    /// Asks the server to delete the account now, and forgets it on this iPhone once the server has taken the request.
    /// Erasing this iPhone's data is offered by the caller (it needs the app's store).
    static func run() async -> Outcome {
        // Never signed in (no connection since install, or already deleted): there is nothing on our servers. Asking for
        // a token here would sign up a new account just to delete it.
        guard hasAccount else {
            forget()
            return .noAccount
        }
        guard let tok = await ServerAccount.shared.token() else { return .failed }
        let version = "iOS " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        var code: Int? = nil
        var body: [String: Any]? = nil
        if let (data, resp) = try? await URLSession.shared.data(for: request(token: tok, appVersion: version)) {
            code = (resp as? HTTPURLResponse)?.statusCode
            body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        let result = outcome(code: code, body: body)
        if signsOut(result) { forget() }
        return result
    }

    /// The account's sign-in, id and account pass, and any older sign-in, are forgotten on this iPhone.
    private static func forget() {
        Account.signOut()
        AccountStore.shared.forgetDeletedAccount(account: true)
    }
}

/// What "Delete my account" came to (AccountDeletion.outcome). Top level so tests and views use it from any context.
enum AccountDeletionOutcome: Equatable, Sendable {
    /// Everything is gone from the server, sign-in included.
    case deleted
    /// The sign-in is gone; a few records are still being erased and the server retries them by itself.
    case finishing
    /// On record and carried out by the server by itself (a deletion the law requires us to wait on).
    case recorded
    /// This iPhone never had a HolySteps account on the server.
    case noAccount
    /// The server didn't take it: nothing changed, and the person can try again.
    case failed
}
