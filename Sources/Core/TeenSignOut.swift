import Foundation
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

/// "Sign out of this phone" in Teen Mode (owner report, Dec 10 2026: a teen had no way to sign out). Mirrors Android's
/// TeenSignOut.
///
/// Teen Mode has no account (TEEN-CONTRACT §1.1): the teen is an anonymous sign-in, so signing out means leaving. Profile
/// says so plainly first: everything HolySteps keeps on this iPhone is erased and can't be brought back (teens have no
/// backup), and App Store subscriptions stay with the Apple Account and can be restored. After "Sign out and erase":
///
///  1. The anonymous sign-in is forgotten, as after "Delete my account" (AccountDeletion.run).
///  2. ProfileView's eraseThisPhone runs (the same erase "Delete my account" ends with): it empties the stores already
///     loaded in memory, and My Faith Family forgets this phone.
///  3. Everything else HolySteps keeps here goes: its settings except the age band, its files, the widgets' copy and its
///     notifications. Setup is marked not done, so the next start is a first start.
///  4. The stores in memory still hold old data, so HolySteps asks to be closed and opened again (TeenSignedOutCover, as
///     RestartCover does after a restore). At that start, before anything reads a setting, the erase runs once more
///     (finishIfPending) for anything written back meanwhile. Then the Terms, setup and a fresh anonymous sign-in that
///     starts fresh on this phone (nothing is sent to a server).
///
/// **The band stays.** The contract has no rule for a teen signing out, so the band is remembered on this iPhone only
/// (no account link, nothing sent): the age gate comes back already answered "13-17" (AgeGate.needsCheck is false),
/// and AgeGate.record still refuses to move a teen band to adult unless the server's 18 check said so (`.raised`,
/// §2.2). TeenServer's `teen_needs_anonymous` handling (a registered account on a teen phone) is unchanged.
enum TeenSignOut {
    // MARK: Words (English; T and tr translate them, Resources/ios_es_teen.json has each)

    static let rowTitle = "Sign out of this phone"
    static let rowValue = "Erases HolySteps' data on this iPhone"
    static let title = "Sign out of this phone?"
    static let explain: [String] = [
        "Teen Mode doesn't use an account, so there's nothing to sign back in to. Signing out erases everything HolySteps keeps on this iPhone: your cycle log, notes and progress.",
        "It can't be brought back, because Teen Mode has no backup.",
        "Subscriptions bought in the App Store stay with your Apple Account. You can restore them after you sign out.",
        "A Family plan seat from a code ends on this iPhone. Your parent can free it and give you the code again.",
        "This iPhone stays in Teen Mode.",
    ]
    static let confirm = "Sign out and erase"
    static let doneTitle = "You're signed out"
    static let doneBody = "HolySteps' data on this iPhone is erased. To start fresh, close HolySteps and open it again."
    static let howToClose = "Swipe HolySteps up and away in the app switcher, then tap HolySteps on your Home Screen."

    /// Set while the erase is due: the next start erases once more before anything reads its settings.
    static let pendingKey = "teen.signOutErasePending"

    // MARK: Pure (TeenSignOutTests)

    /// The settings that stay through the sign-out: the band, the day it was checked and where it came from, only for
    /// 13-17 (empty otherwise: nothing to do). Not "ageBandSent": the new anonymous sign-in sends the band again.
    static func kept(from defaults: [String: Any]) -> [String: Any] {
        guard let raw = defaults[AgeGate.bandKey] as? String, AgeBand(rawValue: raw) == .teen else { return [:] }
        var out: [String: Any] = [AgeGate.bandKey: raw]
        for k in [AgeGate.checkedKey, AgeGate.sourceKey] { if let v = defaults[k] { out[k] = v } }
        return out
    }

    /// The settings right after the erase: the kept band, setup not done (the next start is a first start: no Terms
    /// accepted either, as that key is gone), and, when `pending`, the note that the next start erases once more.
    static func afterErase(from defaults: [String: Any], pending: Bool) -> [String: Any] {
        var out = kept(from: defaults)
        guard !out.isEmpty else { return [:] }
        out["onboarded"] = false
        if pending { out[pendingKey] = true }
        return out
    }

    /// The settings part of the erase on `ud` (its domain `domain`). Nothing changes, and false comes back, when this
    /// isn't a teen phone.
    @discardableResult
    static func eraseSettings(_ ud: UserDefaults, domain: String, pending: Bool) -> Bool {
        let before = ud.persistentDomain(forName: domain) ?? [:]
        let after = afterErase(from: before, pending: pending)
        guard !after.isEmpty else { ud.removeObject(forKey: pendingKey); return false }
        for (k, _) in before { ud.removeObject(forKey: k) }
        for (k, v) in after { ud.set(v, forKey: k) }
        return true
    }

    /// The app's own folders that are emptied (the folders themselves stay). Settings (Library/Preferences) go through
    /// UserDefaults, never as files.
    static func folders(home: URL) -> [URL] {
        ["Documents", "Library/Application Support", "Library/Caches", "tmp"].map { (p: String) -> URL in
            home.appendingPathComponent(p, isDirectory: true)
        }
    }

    /// Removes everything inside `folder`. Best effort: what can't be removed is left and the rest still goes.
    static func empty(_ folder: URL, fileManager fm: FileManager = .default) {
        guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: []) else { return }
        for u in items { try? fm.removeItem(at: u) }
    }

    // MARK: On this iPhone

    /// Steps 1–4 above, after "Sign out and erase". `erase` is ProfileView's eraseThisPhone. Returns false (nothing done)
    /// outside Teen Mode.
    @MainActor @discardableResult
    static func run(erase: () -> Void) -> Bool {
        guard TeenProfile.isTeen else { return false }
        Account.signOut()
        AccountStore.shared.forgetDeletedAccount(account: true)
        erase()
        eraseStorage(pending: true)
        TeenSignedOutCover.show()
        return true
    }

    /// At the very start of the app (HolyStepsApp.init, before anything reads a setting): a sign-out's erase runs once
    /// more for anything written back before the app closed, then the first start goes on with the band already set.
    static func finishIfPending() {
        guard UserDefaults.hs.bool(forKey: pendingKey) else { return }
        eraseStorage(pending: false)
    }

    /// The whole message, in the app's language (paragraphs).
    static func message() -> String {
        explain.map { (line: String) -> String in tr(line) }.joined(separator: "\n\n")
    }

    private static func eraseStorage(pending: Bool) {
        guard let id = Bundle.main.bundleIdentifier, eraseSettings(.hs, domain: id, pending: pending) else { return }
        UserDefaults(suiteName: SharedState.group)?.removePersistentDomain(forName: SharedState.group)
        for f in folders(home: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)) { empty(f) }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// After "Sign out of this phone", over everything (sheets included), as RestartCover after a restore: the stores already
/// loaded in memory still hold the old data, so HolySteps asks to be closed and opened again. Nothing else can be done
/// here. The next start is a first start, with the age gate already answered.
@MainActor
enum TeenSignedOutCover {
    private static var window: UIWindow?

    static func show() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { (s: UIScene) -> UIWindowScene? in s as? UIWindowScene }
        guard let scene = scenes.first(where: { (s: UIWindowScene) -> Bool in s.activationState == .foregroundActive }) ?? scenes.first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        w.rootViewController = UIHostingController(rootView: TeenSignedOutCoverView())
        w.makeKeyAndVisible()
        window = w
    }
}

private struct TeenSignedOutCoverView: View {
    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T(TeenSignOut.doneTitle).font(.hs(26)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T(TeenSignOut.doneBody).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("How to close HolySteps").font(.hs(14, .bold)).foregroundStyle(HS.text)
                            T(TeenSignOut.howToClose).font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                    }
                }
                .padding(24)
                .padding(.top, 40)
            }
        }
        .preferredColorScheme(HS.isLight ? .light : .dark)
    }
}
