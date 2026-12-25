import SwiftUI
import UIKit
import Network
import WidgetKit

/// What happens after any backup restore succeeds (recovery code, recovery email, sign-in or forgot password: they
/// all go through Backup.restore): the person's plan is brought back to the account now on this phone (PlanClaim),
/// App Store subscriptions are linked again, widgets refresh, and the app asks to be opened fresh so every screen
/// reads the restored data. At that next start, reminders are armed again from the restored settings.
enum RestoreAftercare {
    /// Set by a restore, read at the next start of the app (never in a backup: Backup.isDeviceKey).
    static let rearmKey = "restoreRearmPending"

    @MainActor static func didRestore(lookup: String, auth: String, signingIn: Bool) {
        UserDefaults.hs.set(true, forKey: rearmKey)
        WidgetCenter.shared.reloadAllTimelines()
        // AccountScreen refreshes the authenticated account pass and StoreKit after opening Home.
        // An explicit file import still needs a fresh app launch.
        if signingIn {
            PlanClaim.shared.clearObsoleteClaim()
            Task { await rearm() }
            return
        }
        PlanClaim.shared.begin(lookup: lookup, auth: auth)
        RestartCover.show()
    }

    /// At every start of the app: finishes a restore from the last run, and retries a plan claim still pending.
    @MainActor static func launch() async {
        if UserDefaults.hs.bool(forKey: rearmKey) {
            UserDefaults.hs.removeObject(forKey: rearmKey)
            await rearm()
        }
        await PlanClaim.shared.resume()
    }

    /// Every reminder that comes from a setting, scheduled again from the restored settings (each one clears its own
    /// earlier notifications first). Reminders tied to a moment (a fast, a feed, a period product) start again the
    /// next time that's logged; DayNudges, MorningStretch, RecapReminder and the plan ending notice run at every start.
    @MainActor private static func rearm() async {
        // Every reminder from the restored settings, including the daily dose, routine reminders, period products and
        // the baby's next feed (Reminders.rearmAll), then trimmed to what iOS keeps.
        await NotificationBudget.rebuild(store: nil)
        await DuelAlertsLocal.check()
        // The restored daily-motivation choice goes back to the widget.
        MotivationSettings.mirrorToWidget()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// POST /holysteps/api/recovery/claim-plans: moves the plans of the account that made the backup to the account now
/// on this phone. Proof is the same lookup and auth the backup GET/PUT use (never the recovery code itself). A claim
/// that fails never fails the restore: it waits in the Keychain (this phone only) and is tried again at the next
/// start, when the phone comes back online, or with Try again on Backup & restore.
@MainActor
final class PlanClaim: ObservableObject {
    static let shared = PlanClaim()

    private struct Pending: Codable { var lookup: String; var auth: String; var noAccountTries: Int }
    private static let pendingKey = "planClaimPending"

    /// A claim is waiting after a try that didn't go through: Backup & restore shows Try again.
    @Published private(set) var needsRetry = false
    @Published private(set) var working = false
    /// The server moved at least one plan to this account.
    @Published private(set) var moved = false
    /// Nothing left to do (moved, nothing to move, or already on this account).
    @Published private(set) var finished = false

    private var monitor: NWPathMonitor?
    private var lastTry = Date.distantPast

    private static func load() -> Pending? {
        Keychain.get(pendingKey).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Pending.self, from: $0) }
    }
    private static func save(_ p: Pending?) {
        Keychain.set(p.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }, for: pendingKey)
    }

    func clearObsoleteClaim() {
        Self.save(nil)
        needsRetry = false
        moved = false
        finished = false
        monitor?.cancel()
        monitor = nil
    }

    /// Right after a restore.
    func begin(lookup: String, auth: String) {
        guard !PlanRecord.retired else {
            clearObsoleteClaim()
            Task { await AccountStore.shared.refreshAccount() }
            return
        }
        Self.save(Pending(lookup: lookup, auth: auth, noAccountTries: 0))
        needsRetry = false; moved = false; finished = false
        watch()
        Task {
            await attempt()
            // Apple subscriptions follow the Apple ID: link them to the account now on this phone too.
            await StoreKitManager.shared.resyncEntitlements()
            await AccountStore.shared.refreshAccount()
        }
    }

    /// At the start of the app: quietly tries a claim still waiting.
    func resume() async {
        guard !PlanRecord.retired else { clearObsoleteClaim(); return }
        guard Self.load() != nil else { needsRetry = false; return }
        needsRetry = true
        watch()
        await attempt()
    }

    /// The Try again button.
    func retry() async {
        await attempt()
        if finished { await StoreKitManager.shared.resyncEntitlements() }
    }

    private func attempt() async {
        guard !PlanRecord.retired else { clearObsoleteClaim(); return }
        guard !working, var p = Self.load() else { return }
        working = true
        defer { working = false }
        lastTry = Date()
        let (status, reason) = await post(p)
        switch status {
        case 200..<300:
            await done(moved: true)
        case 400, 404, 403, 410:
            // 400: nothing this phone can fix. 404 not_found / owner_unknown: no plans to bring back. 403: the account
            // is banned. None of these gets better by trying again.
            await done(moved: false)
        case 409 where reason.contains("no_account"):
            // This phone's account isn't set up on the server yet: a few more tries, then let it go.
            p.noAccountTries += 1
            if p.noAccountTries >= 3 { await done(moved: false) } else { Self.save(p); needsRetry = true }
        case 409:
            await done(moved: false)   // same_account: the plans are already on this account
        default:
            needsRetry = true           // 401, 429, 502 or offline: later
        }
    }

    private func done(moved m: Bool) async {
        Self.save(nil)
        needsRetry = false; finished = true; moved = m
        monitor?.cancel(); monitor = nil
        await AccountStore.shared.refreshAccount()   // re-read users/{uid}: the plan switches on here
    }

    private func post(_ p: Pending) async -> (Int, String) {
        guard let url = URL(string: "\(Backup.api)/recovery/claim-plans"),
              let tok = await AccountStore.shared.serverToken() else { return (0, "") }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["lookup": p.lookup, "auth": p.auth])
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else { return (0, "") }
        let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        let reason = ["error", "code", "reason"].compactMap { o[$0] as? String }.joined(separator: " ").lowercased()
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, reason)
    }

    /// Back online while a claim waits: try again (at most every 30 seconds).
    private func watch() {
        guard monitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in
                let claim = PlanClaim.shared
                guard claim.needsRetry, Date().timeIntervalSince(claim.lastTry) > 30 else { return }
                await claim.attempt()
            }
        }
        m.start(queue: DispatchQueue(label: "com.holysteps.app.plan-claim"))
        monitor = m
    }
}

/// After a restore, over everything (sheets included): the stores already loaded in memory still hold this phone's
/// old data, so the app asks to be closed and opened again before anything else is done.
@MainActor
enum RestartCover {
    private static var window: UIWindow?

    static func show() {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        w.rootViewController = UIHostingController(rootView: RestoredCoverView())
        w.makeKeyAndVisible()
        window = w
    }
}

private struct RestoredCoverView: View {
    @ObservedObject private var claim = PlanClaim.shared

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Your backup is restored").font(.hs(26)).foregroundStyle(HS.text)
                    T("To finish, close HolySteps and open it again. Then every screen shows your restored data and settings, and your reminders are set again.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("How to close HolySteps").font(.hs(14, .bold)).foregroundStyle(HS.text)
                            T("Swipe up from the bottom of the screen and pause, then swipe HolySteps up and away. On an iPhone with a Home button, double-click it instead. Then tap HolySteps on your Home Screen.")
                                .font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                    }
                    if claim.working {
                        HStack(spacing: 8) { ProgressView(); T("Bringing back your plan…").font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    } else if claim.needsRetry {
                        GlassCard(glow: HS.readable(0xF59E0B)) {
                            VStack(alignment: .leading, spacing: 8) {
                                T("Couldn't bring back your plan yet. Try again.").font(.hs(14, .bold)).foregroundStyle(HS.text)
                                T("HolySteps also tries again by itself when you open the app or come back online.")
                                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                GoldButton(title: "Try again") { Task { await claim.retry() } }
                            }
                        }
                    } else if claim.finished && claim.moved {
                        T("Your plan is back on this account.").font(.hs(13, .semibold)).foregroundStyle(HS.readable(0x56B892))
                    }
                }
                .padding(24)
                .padding(.top, 40)
            }
        }
        .preferredColorScheme(HS.isLight ? .light : .dark)
    }
}
