import Foundation

/// Android's upsertPublicProfile: the account's own profile on the server (users/{uid}: name and the app version; "used
/// the app today" goes to the server's own date instead, AppActive) and the only part other people can read (publicProfiles/{uid}: name and
/// duel rating). The admin console lists people from users/{uid}, so this is how it knows an iPhone account's name.
/// Only the fields firestore.rules lets the app write; plans and everything the server owns are left untouched.
/// The week's step total and the prayer streak are never sent (FIXPLAN S15, legal audit L-04): nothing reads them
/// there, league rows and group missions carry their own numbers, and firestore.rules refuse them from iPhones.
@MainActor
enum ProfileSync {
    private static var running = false

    /// At most every few hours, unless the name just changed.
    static func run(store: AppStore, force: Bool = false) async {
        let d = UserDefaults.standard
        let last = d.double(forKey: "profileSyncAt")
        let name = store.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard force || Date().timeIntervalSince1970 - last > 3 * 3600 || d.string(forKey: "profileSyncName") != name, !running else { return }
        // Teen Mode has no profile on the server: no name, no public profile, not discoverable (TEEN-CONTRACT §1.1).
        guard !TeenProfile.isTeen, !KidsMode.active else { return }
        running = true
        defer { running = false }
        guard let uid = await AccountStore.shared.ensureUid() else { return }
        let pub = try? await Firestore.get("publicProfiles/\(uid)")
        let serverName = (pub?["displayName"].string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // The name typed in the app; else the account's existing name (a fresh install has none saved yet); else the
        // same neutral nickname leagues use ("Walker 4821", owner decision D4): no faith word, in either mode.
        var shown = name.isEmpty ? serverName : name
        if name.isEmpty && (shown.isEmpty || (ExistingAccountSetup.isMadeUpName(shown) && shown.hasPrefix("Believer"))) {
            shown = LeagueOptIn.nickname
        }
        shown = String(shown.prefix(100))
        let version = "iOS " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        let adult = AdultCommunityAccess.confirmed
        let fields: [String: FSValue] = [
            "displayName": .string(shown),
            "appVersion": .string(String(version.prefix(32))),
        ]
        do { try await Firestore.commit([.merge("users/\(uid)", fields)]) } catch { return }
        // The old timestamp is no longer written; remove the one earlier versions left, once.
        if !d.bool(forKey: "lastActiveAtDeleted"),
           (try? await Firestore.commit([.update("users/\(uid)", [:], deleting: ["lastActiveAt"])])) != nil {
            d.set(true, forKey: "lastActiveAtDeleted")
        }
        // Its own write: the rules deployed before the Dec 8 rules refused this field, which made the whole profile
        // write fail; on its own, a refusal can't stop the fields above.
        try? await Firestore.commit([.merge("users/\(uid)", ["adultConfirmed": .bool(adult)])])
        // The rating stays as the server has it (it can only move by one duel's worth per write).
        let rating = pub.map { $0["duelRating"].int } ?? Int64(min(3000, max(100, d.integer(forKey: "duelRating") == 0 ? 1000 : d.integer(forKey: "duelRating"))))
        try? await Firestore.commit([.merge("publicProfiles/\(uid)", ["displayName": .string(shown), "duelRating": .int(rating)])])
        d.set(Date().timeIntervalSince1970, forKey: "profileSyncAt")
        d.set(name, forKey: "profileSyncName")
        // Someone placed in a league by an older version is taken out until they join (owner decision D4), and the
        // step allowance is kept current for those in a league or group (TrustReporter).
        await LeagueOptIn.clearAutoJoinIfNeeded()
        await TrustReporter.reportIfDue()
    }
}
