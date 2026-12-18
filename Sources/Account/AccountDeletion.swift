import Foundation

/// "Delete my account" (owner decision, Dec 10 2026): the account is deleted right away and can't be undone. There is no
/// waiting period and nothing to cancel.
///
///  1. The request is filed as before (deletionRequests/{uid}, the same three fields the Firestore rules allow), so it is
///     on record before anything else happens. A server that doesn't have step 2 yet still carries it out from there.
///  2. The encrypted backup on this phone is stopped (none may land after the delete) and My Faith Family forgets this
///     phone, as before.
///  3. POST /holysteps/api/account/delete with the sign-in token and {"immediate": true}: the server deletes the account
///     now and answers {"status": "deleted" | "finishing" | "recorded"} (userDeletion.ts deleteAccountNow).
///  4. Once the request is on record, this phone is signed out and its HolySteps data erased (ProfileView).
///
/// An App Store subscription isn't canceled by any of this: Apple bills it until the person cancels it in Settings, so
/// the confirmation says so and offers Apple's Manage Subscriptions sheet first.
@MainActor
enum AccountDeletion {
    static let url = URL(string: AppLinks.site + "/holysteps/api/account/delete")!

    typealias Outcome = AccountDeletionOutcome

    /// Pure (tested): what the server's answer means. `filed` is whether deletionRequests/{uid} is on record; `code` is
    /// nil when the call never got an answer.
    nonisolated static func outcome(code: Int?, body: [String: Any]?, filed: Bool) -> Outcome {
        if let code, (200..<300).contains(code) {
            switch body?["status"] as? String {
            case "deleted": return .deleted
            case "recorded": return .recorded
            default: return .finishing
            }
        }
        return filed ? .recorded : .failed
    }

    /// Pure (tested): the phone is signed out and its data erased only once the request is on record.
    nonisolated static func signsOut(_ outcome: Outcome) -> Bool { outcome != .failed }

    /// Pure (tested): the line shown under the button afterwards (English; the view translates it).
    nonisolated static func message(_ outcome: Outcome) -> String {
        switch outcome {
        case .deleted: return "Your account was deleted. This iPhone is signed out and its HolySteps data is erased."
        case .finishing: return "Your account was deleted and this iPhone is signed out. A few remaining records are being erased automatically."
        case .recorded: return "Your request was received and this iPhone is signed out. Your account will be erased from our servers automatically."
        case .failed: return "Couldn't delete your account. Check your connection and try again, or email support@holysteps.org."
        }
    }

    /// Pure (tested): the body sent to the server.
    nonisolated static func requestBody() -> [String: Any] { ["immediate": true] }

    /// Files the request, asks the server to delete the account now, and signs this phone out when the request is on
    /// record. Erasing this phone's data is the caller's (it needs the app's store).
    static func run() async -> Outcome {
        guard let uid = await AccountStore.shared.ensureUid() else { return .failed }
        // The token is taken before the account can go: a refresh after it's gone would start a new account.
        guard let tok = await AccountStore.shared.token() else { return .failed }
        let version = "iOS " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        var filed = false
        do {
            try await Firestore.commit([.set("deletionRequests/\(uid)", ["uid": .string(uid), "requestedAt": .int(Firestore.nowMs),
                                                                         "appVersion": .string(String(version.prefix(32)))], mustNotExist: true)])
            filed = true
        } catch {
            // Already filed (an earlier tap) counts as filed; anything else means nothing changed.
            filed = (try? await Firestore.get("deletionRequests/\(uid)")) != nil
        }
        guard filed else { return .failed }

        // No automatic backup may land after the account's backups are deleted; the copy of the code kept for email
        // recovery goes too. Best effort: the server deletes the account's backups either way.
        await Backup.turnOff()
        // My Faith Family: this phone's slot in its parent's box is deleted (best effort, 5 s), then the tree is forgotten.
        await FaithFamilySync.leaveAndForget()

        var r = URLRequest(url: url, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: requestBody())
        var code: Int? = nil
        var body: [String: Any]? = nil
        if let (data, resp) = try? await URLSession.shared.data(for: r) {
            code = (resp as? HTTPURLResponse)?.statusCode
            body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        let result = outcome(code: code, body: body, filed: filed)
        if signsOut(result) {
            Account.signOut()
            AccountStore.shared.forgetDeletedAccount(account: true)
        }
        return result
    }
}

/// What "Delete my account" came to (AccountDeletion.outcome). Top level so tests and views use it from any context.
enum AccountDeletionOutcome: Equatable, Sendable {
    /// Everything is gone from the server, sign-in included.
    case deleted
    /// The sign-in is gone; a few records are still being erased and the server retries them by itself.
    case finishing
    /// On record and carried out by the server without anything more from this phone (an older server, a network
    /// error after the request was filed, or a deletion the law requires us to wait on).
    case recorded
    /// Nothing was filed: the person can try again.
    case failed
}
