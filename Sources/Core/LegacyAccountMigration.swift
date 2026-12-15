import Foundation
import SwiftUI

/// The sign-in an older version made (Firebase, through its REST API). Used only by the one-time move below; nothing
/// else in the app signs in any more (owner decision 2: no accounts).
enum LegacyAccount {
    private static let session = URLSession(configuration: .ephemeral)

    /// Whether this phone still holds an older version's sign-in.
    static var present: Bool { Keychain.get("refreshToken") != nil }

    /// A fresh ID token and the account id, from the refresh token in the Keychain. nil offline or once it's gone.
    static func token() async -> (token: String, uid: String)? {
        guard let refresh = Keychain.get("refreshToken"), let key = FirebaseConfig.apiKey,
              let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(key)") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        let enc = refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh
        r.httpBody = Data("grant_type=refresh_token&refresh_token=\(enc)".utf8)
        guard let (data, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = j["id_token"] as? String, let uid = j["user_id"] as? String else { return nil }
        return (id, uid)
    }

    /// Forgets the sign-in for good: the refresh token, the account id and the username account's names.
    static func signOut() {
        Keychain.set(nil, for: "refreshToken")
        Keychain.set(nil, for: "iapAccountToken")
        for k in ["accountUid", "usernameAccountName", "usernameAccountUid", "usernameAccountExisting", "profileSyncAt", "profileSyncName"] {
            UserDefaults.hs.removeObject(forKey: k)
        }
    }

    /// GET a Firestore document as its raw JSON (nil when it isn't there).
    static func getDoc(_ path: String, token: String) async -> [String: Any]? {
        guard let project = FirebaseConfig.projectId,
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/\(path)") else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Whether a document read worked: 200 (there) or 404 (not there) both count; anything else means "try later".
    static func docStatus(_ path: String, token: String) async -> (ok: Bool, json: [String: Any]?) {
        guard let project = FirebaseConfig.projectId,
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/\(path)") else { return (false, nil) }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await session.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return (false, nil) }
        if code == 404 || code == 403 { return (true, nil) }
        guard code == 200 else { return (false, nil) }
        return (true, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }

    /// The documents of one collection where `field` contains `uid` (group memberships), as raw JSON.
    static func queryContains(_ collection: String, field: String, uid: String, token: String) async -> [[String: Any]]? {
        guard let project = FirebaseConfig.projectId,
              let url = URL(string: "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents:runQuery") else { return nil }
        let q: [String: Any] = ["structuredQuery": ["from": [["collectionId": collection]], "limit": 200,
                                                    "where": ["fieldFilter": ["field": ["fieldPath": field], "op": "ARRAY_CONTAINS",
                                                                              "value": ["stringValue": uid]]]]]
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: q)
        guard let (data, resp) = try? await session.data(for: r) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { return [] }
        guard code == 200, let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return nil }
        return rows.compactMap { $0["document"] as? [String: Any] }
    }
}

/// Owner decision 2: HolySteps has no accounts. The first start after the update, for someone an older version signed
/// in, does this once (best effort; there are no paid users):
///  1. Pulls everything HolySteps' server holds about the account (POST /v2/migrate/export with the old sign-in: the
///     Firestore documents, the server rows and the sign-in record) into this phone's sealed store.
///  2. Confirms the copy reads back from the sealed store before anything is deleted.
///  3. Asks the server to delete its copy (POST /v2/migrate/delete), then signs out of Firebase for good.
/// Nothing is deleted before step 2 succeeds; anything that fails is tried again at the next start. After the release
/// purge the server answers 410: there is nothing left, so the phone just signs out.
@MainActor
enum LegacyAccountMigration {
    static let copyKey = "legacyServerCopy.v1"
    static let doneKey = "legacyAccountMoved"
    static let noticeKey = "legacyAccountMovedNotice"
    static let exportURL = URL(string: AccountStore.site + "/holysteps/api/v2/migrate/export")!
    static let deleteURL = URL(string: AccountStore.site + "/holysteps/api/v2/migrate/delete")!

    /// Pure (tested): the request body. Nothing but an empty object (the old sign-in token says whose account).
    nonisolated static func body() -> [String: Any] { [:] }

    /// Pure (tested): whether the server's answer to delete means its copy is gone.
    nonisolated static func deleted(code: Int?, json: [String: Any]) -> Bool {
        guard let code else { return false }
        if code == 410 { return true }
        return code == 200 && (json["deleted"] as? Bool) == true
    }

    static var needed: Bool { LegacyAccount.present && !UserDefaults.hs.bool(forKey: doneKey) }

    private static func post(_ url: URL, token: String) async -> (Int, Data)? {
        var r = URLRequest(url: url, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body())
        guard let (d, resp) = try? await URLSession(configuration: .ephemeral).data(for: r) else { return nil }
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    /// Runs the move if this phone still has an older sign-in. Never from a Kids Profile.
    static func runIfNeeded() async {
        guard LegacyAccount.present, !KidsMode.active else { return }
        if UserDefaults.hs.bool(forKey: doneKey) { LegacyAccount.signOut(); return }
        guard let (tok, _) = await LegacyAccount.token() else {
            // The sign-in was refused: the account is already gone on the server.
            if await tokenRefused() { finish(purged: true) }
            return
        }
        // 1. Pull (unless an earlier start already saved it).
        if UserDefaults.hs.data(forKey: copyKey) == nil {
            guard let (code, data) = await post(exportURL, token: tok) else { return }
            // After the release purge there is nothing left online: keep everything on this phone, sign out, say so once.
            if Self.purged(code: code, data: data) { finish(purged: true); return }
            guard code == 200, (try? JSONSerialization.jsonObject(with: data)) is [String: Any] else { return }
            UserDefaults.hs.set(data, forKey: copyKey)
            UserDefaults.hs.synchronize()
            // 2. Confirm it reads back.
            guard UserDefaults.hs.data(forKey: copyKey) == data else { return }
        }
        // 3. The server deletes its copy; then sign out for good.
        guard let (code, data) = await post(deleteURL, token: tok),
              deleted(code: code, json: ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]) else { return }
        finish()
    }

    private static func tokenRefused() async -> Bool {
        guard let refresh = Keychain.get("refreshToken"), let key = FirebaseConfig.apiKey,
              let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(key)") else { return false }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("grant_type=refresh_token&refresh_token=\(refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh)".utf8)
        let code = (try? await URLSession.shared.data(for: r)).flatMap { ($0.1 as? HTTPURLResponse)?.statusCode }
        return code == 400
    }

    /// Pure (tested): the server no longer has the account's data (410 after the purge, or an export with nothing in it).
    nonisolated static func purged(code: Int, data: Data) -> Bool {
        if code == 410 { return true }
        guard code == 200, let j = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        if let n = j["records"] as? NSNumber { return n.intValue == 0 }
        return false
    }

    /// Done for good: never tried again (no error loop), signed out, and the one-time sheet says what happened.
    static func finish(purged: Bool = false) {
        UserDefaults.hs.set(true, forKey: doneKey)
        UserDefaults.hs.set(purged ? "purged" : "moved", forKey: noticeKey)
        LegacyAccount.signOut()
    }

    /// The sheet's words (IN-APP-STRINGS M2/M4, and the after-purge line).
    nonisolated static func noticeLines(purged: Bool) -> [String] {
        purged ? ["Your old online copy was removed when HolySteps moved to on-device storage. Everything on this phone is kept."]
               : ["Your old HolySteps account and the data we stored for it have been deleted from our servers.",
                  "Your data is now on this phone. Save a backup file so you don't lose it if this phone is lost."]
    }
}

/// The one-time sheet after the move: what changed, and an offer to back up now (the phone is the only copy).
struct LegacyMoveNoticeModifier: ViewModifier {
    @SealedStorage(LegacyAccountMigration.noticeKey) private var state = ""
    private var show: Binding<Bool> {
        Binding(get: { state == "moved" || state == "purged" }, set: { if !$0 { state = "seen" } })
    }
    func body(content: Content) -> some View {
        content.sheet(isPresented: show) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T("HolySteps no longer keeps accounts").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T("From this version, your data is kept only on this phone, encrypted.").font(.hs(15)).foregroundStyle(HS.textMuted)
                        ForEach(LegacyAccountMigration.noticeLines(purged: state == "purged"), id: \.self) { line in
                            T(line).font(.hs(15)).foregroundStyle(HS.text)
                        }
                        NavigationLink { OwnBackupView() } label: { T("Back up now").font(.hs(16, .semibold)) }
                            .buttonStyle(.borderedProminent)
                        Button(tr("Later")) { state = "seen" }
                    }
                    .padding(20)
                }
                .background(HS.bgMid.ignoresSafeArea())
            }
        }
    }
}

extension View {
    func legacyMoveNotice() -> some View { modifier(LegacyMoveNoticeModifier()) }
}
