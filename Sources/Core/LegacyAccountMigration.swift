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
/// in, does this once:
///  1. Pulls what HolySteps' server held for them (their profile and plan record, their public profile, their consent
///     record, and their group memberships with the end-to-end encrypted group records) into this phone's sealed store.
///  2. Confirms the copy is saved (it reads it back) before anything is deleted.
///  3. Asks the server to delete its copy (POST /api/account/delete), then signs out of Firebase for good.
/// Nothing is deleted before step 2 succeeds; anything that fails is tried again at the next start. There are no paid
/// users with server-held plans (owner, Dec 15): App Store plans stay with the Apple ID and are read on the phone.
@MainActor
enum LegacyAccountMigration {
    static let copyKey = "legacyServerCopy.v1"
    static let doneKey = "legacyAccountMoved"
    static let noticeKey = "legacyAccountMovedNotice"
    static let deleteURL = URL(string: AccountStore.site + "/holysteps/api/account/delete")!

    /// Collections whose documents list their members' account ids (read once, so the group records are kept).
    static let membershipCollections: [(collection: String, field: String)] = [
        ("sg", "memberUids"), ("partnerLinks", "uids"), ("accountabilityPairs", "uids"), ("safetyCircles", "memberUids"),
        ("leagues", "memberUids"), ("habitCircles", "memberUids"), ("readingGroups", "memberUids"), ("churches", "memberUids"),
        ("familyRelays", "memberUids"), ("cycleCircles", "memberUids"),
    ]

    /// Pure (tested): the body sent with the delete request. Nothing but the instruction.
    nonisolated static func deleteBody() -> [String: Any] { ["immediate": true] }

    /// Pure (tested): whether the server answered that its copy is gone (or was never there).
    nonisolated static func deleted(code: Int?) -> Bool {
        guard let code else { return false }
        return (200..<300).contains(code) || code == 404 || code == 410
    }

    static var needed: Bool { LegacyAccount.present && !UserDefaults.hs.bool(forKey: doneKey) }

    /// Runs the move if this phone still has an older sign-in. Never from a Kids Profile.
    static func runIfNeeded() async {
        guard LegacyAccount.present, !KidsMode.active else { return }
        if UserDefaults.hs.bool(forKey: doneKey) { LegacyAccount.signOut(); return }
        guard let (tok, uid) = await LegacyAccount.token() else {
            // The account was already removed on the server (the token was refused): nothing is left to pull.
            if await tokenRefused() { finish(); }
            return
        }
        // 1. Pull.
        var copy: [String: Any] = ["movedOn": AppStore.dayKey()]
        for (name, path) in [("user", "users/\(uid)"), ("publicProfile", "publicProfiles/\(uid)"), ("consents", "consents/\(uid)")] {
            let r = await LegacyAccount.docStatus(path, token: tok)
            guard r.ok else { return }   // try again next start
            if let j = r.json, let d = try? JSONSerialization.data(withJSONObject: j) { copy[name] = d }
        }
        var groups: [String: Data] = [:]
        for (col, field) in membershipCollections {
            guard let docs = await LegacyAccount.queryContains(col, field: field, uid: uid, token: tok) else { return }
            for d in docs {
                guard let name = d["name"] as? String, let data = try? JSONSerialization.data(withJSONObject: d) else { continue }
                groups[name] = data
            }
        }
        copy["groups"] = groups
        // 2. Save and confirm it reads back from the sealed store.
        UserDefaults.hs.set(copy, forKey: copyKey)
        UserDefaults.hs.synchronize()
        guard let back = UserDefaults.hs.dictionary(forKey: copyKey), back["movedOn"] as? String == copy["movedOn"] as? String,
              (back["groups"] as? [String: Data])?.count == groups.count else { return }
        // 3. The server deletes its copy; then sign out for good.
        var r = URLRequest(url: deleteURL, timeoutInterval: 60)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: deleteBody())
        let code = (try? await URLSession.shared.data(for: r)).flatMap { ($0.1 as? HTTPURLResponse)?.statusCode }
        guard deleted(code: code) else { return }
        finish()
    }

    private static func tokenRefused() async -> Bool {
        // A refresh token the server refuses (400) belongs to an account that no longer exists.
        guard let refresh = Keychain.get("refreshToken"), let key = FirebaseConfig.apiKey,
              let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(key)") else { return false }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("grant_type=refresh_token&refresh_token=\(refresh.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refresh)".utf8)
        let code = (try? await URLSession.shared.data(for: r)).flatMap { ($0.1 as? HTTPURLResponse)?.statusCode }
        return code == 400
    }

    private static func finish() {
        UserDefaults.hs.set(true, forKey: doneKey)
        UserDefaults.hs.set(true, forKey: noticeKey)
        LegacyAccount.signOut()
    }
}

/// The one-time sheet after the move: what changed, and an offer to back up now (the phone is the only copy).
struct LegacyMoveNoticeModifier: ViewModifier {
    @SealedStorage(LegacyAccountMigration.noticeKey) private var show = false
    func body(content: Content) -> some View {
        content.sheet(isPresented: $show) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T("Your data now lives on this phone").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T("HolySteps no longer has accounts. We copied what our server kept for you to this phone, encrypted, and deleted the server copy. You're signed out, and nothing new is kept on our server.")
                            .font(.hs(15)).foregroundStyle(HS.textMuted)
                        T("HolySteps keeps your data only on this phone. If you lose the phone and have no backup file, your data is gone. We cannot restore it.")
                            .font(.hs(15)).foregroundStyle(HS.text)
                        NavigationLink { OwnBackupView() } label: { T("Back up now").font(.hs(16, .semibold)) }
                            .buttonStyle(.borderedProminent)
                        Button(tr("Done")) { show = false }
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
