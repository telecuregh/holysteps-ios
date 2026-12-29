import SwiftUI
import UserNotifications

/// The privacy promise shown in onboarding, the Terms screen and Settings > Privacy. It says only what is true for this
/// version (REVIEW.md 1.1, Dec 9 2026): what stays on the phone, what is end-to-end encrypted, and, plainly, what is not
/// and could be handed over. The earlier "We can't hand over what we don't have" was not true yet (sign-in email,
/// purchases, church member lists, league step totals and public Prayer Wall posts are still held), so it is gone.
///
/// The short promise stands alone only while the server says every phone has updated and the old copies are gone
/// (`GET /holysteps/api/privacy/promise` → `{full: true}`, REVIEW-2 M1). Until then, or when the answer is more than a
/// day old or couldn't be fetched (fail closed), `caveat` follows it: the website's own words.
enum PrivacyPromise {
    /// The first privacy words a new person reads (the Terms screen and setup's backup step): a warm summary of `text`
    /// that says nothing `text` doesn't, with the full words one tap away ("Read more").
    static let summary = "Teen Mode entries stay on this phone. Your own backup files can include encrypted health logs, journals and prayers. Read more about your purchases and other information we keep."
    static let text = "We keep as little as we can. Teen Mode entries stay on this phone. When you turn on backups, HolySteps saves an encrypted file on this phone and can also save it in a folder you choose. The file can include health logs, journals and prayers. Private group messages and Walk Safety locations are encrypted for group members. HolySteps may have access to records such as your sign-in email if you use one, your purchases, church member lists, public Prayer Wall posts and league step totals. We could be required to hand them over."
    /// The website's qualifier (privacy.html "Our promise"), shown until the server's flag says `full`.
    static let caveat = "Until every phone has updated to the current app version (we will then require the update), older app versions still send group posts, names and Walk Safety locations without this encryption; we delete those older copies after the update."
    static let url = URL(string: "https://holysteps.org/holysteps/api/privacy/promise")!
    static let cacheMs: Int64 = 24 * 3_600_000
    static let fullKey = "privacyPromiseFull", checkedKey = "privacyPromiseCheckedAt"

    /// Pure (tested): the lines to show. `full`: the server's flag, fresh.
    static func lines(full: Bool) -> [String] { full ? [text] : [text, caveat, SafetyModel.switchOverPolicy] }
    /// Pure (tested): what a new person sees first: the summary, or every line once they tap Read more.
    static func firstRead(expanded: Bool, full: Bool) -> [String] { expanded ? lines(full: full) : [summary] }
    /// What to show now, from the cached answer.
    static var lines: [String] { lines(full: isFull) }
    /// Pure (tested): only a JSON answer whose `full` is exactly `true` counts.
    static func fullFrom(_ data: Data?) -> Bool {
        guard let data, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let v = o["full"] as? NSNumber, CFGetTypeID(v) == CFBooleanGetTypeID() else { return false }
        return v.boolValue
    }
    /// Pure (tested): a cached `full` holds for a day after it was fetched; a clock set back doesn't extend it.
    static func cachedFull(_ full: Bool, checkedAt: Int64, now: Int64) -> Bool {
        full && checkedAt > 0 && now >= checkedAt && now - checkedAt < cacheMs
    }
    static var isFull: Bool {
        let d = UserDefaults.hs
        return cachedFull(d.bool(forKey: fullKey), checkedAt: Int64(d.double(forKey: checkedKey)), now: Firestore.nowMs)
    }
    /// Fetches the flag once a day. No sign-in; nothing about the person is sent. Offline or an error: keep the caveat.
    static func refreshIfStale() async {
        let d = UserDefaults.hs, now = Firestore.nowMs, checked = Int64(d.double(forKey: checkedKey))
        if checked > 0, now >= checked, now - checked < cacheMs { return }
        var r = URLRequest(url: url, timeoutInterval: 10); r.httpMethod = "GET"
        guard let (data, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return }
        d.set(fullFrom(data), forKey: fullKey); d.set(Double(Firestore.nowMs), forKey: checkedKey)
    }
}

/// The promise as it stands now: the short promise, and the website's qualifier until the server's flag says `full`.
/// `summary`: where a new person first reads it (setup), the warm summary comes first and the full words open with
/// Read more, in place (nothing opens by itself).
struct PrivacyPromiseText: View {
    var size: CGFloat = 13
    var center = false
    var summary = false
    @State private var more = false
    @SealedStorage(PrivacyPromise.fullKey) private var full = false
    @SealedStorage(PrivacyPromise.checkedKey) private var checkedAt = 0.0
    var body: some View {
        let isFull = PrivacyPromise.cachedFull(full, checkedAt: Int64(checkedAt), now: Firestore.nowMs)
        let lines = summary ? PrivacyPromise.firstRead(expanded: more, full: isFull) : PrivacyPromise.lines(full: isFull)
        VStack(alignment: center ? .center : .leading, spacing: 6) {
            ForEach(lines, id: \.self) { l in
                let main = l == PrivacyPromise.text || l == PrivacyPromise.summary
                T(l).font(.hs(main ? size : size - 1, main ? .semibold : .regular))
                    .foregroundStyle(main ? HS.text : HS.textSecondary)
                    .multilineTextAlignment(center ? .center : .leading)
            }
            if summary {
                Button { more.toggle() } label: {
                    T(more ? "Show less" : "Read more").font(.hs(size - 1, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .task { await PrivacyPromise.refreshIfStale() }
    }
}

/// A gentle reminder 7 days after onboarding if backup still isn't on. Never repeats; cancelled once backup is on.
enum BackupReminder {
    static let id = "backupReminder"
    static func schedule(after days: Double = 7) {
        guard Backup.code == nil else { return }
        let n = UNMutableNotificationContent()
        n.title = tr("Keep your HolySteps data safe")
        n.body = tr("Turn on the encrypted backup so your data comes with you to a new phone. Only your recovery code opens it.")
        n.userInfo = ["route": "feature:Backup & restore"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: n,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: days * 86_400, repeats: false)))
    }
    static func cancelIfDone() {
        if Backup.code != nil { UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id]) }
    }
}

/// Onboarding's backup step (OWN-BACKUP-CONTRACT 3): "Back up automatically to this phone and my cloud", on by
/// default. Continue with it on asks for the folder (Files), writes the first backup there and shows the recovery code
/// to save; turned off (or "Not now"), setup goes on and a reminder comes in 7 days. Never blocks the app.
struct BackupSetupStep: View {
    var onDone: () -> Void
    @State private var on = true
    @State private var code: String? = Backup.code
    @State private var ready = OwnBackup.isOn && OwnBackup.hasFolder && !OwnBackup.accessLost
    @State private var saved = false
    @State private var busy = false
    @State private var copied = false
    @State private var picking = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    T("Keep your data safe").font(.hs(26, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center).padding(.top, 24)
                    PrivacyPromiseText(size: 15, center: true, summary: true)
                    if ready, let c = code { codeCard(c) } else { switchCard }
                    if busy { ProgressView() }
                }
                .padding(.horizontal, 28).padding(.bottom, 16)
            }
            buttons
        }
        .ownBackupFolderFlow(picking: $picking) { ok in folderDone(ok) }
    }

    private var switchCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: $on) { T(OwnBackupCopy.switchTitle).font(.hs(14, .semibold)).foregroundStyle(HS.text) }
                    .tint(HS.gold)
                    .accessibilityIdentifier("backup-switch")
                T(OwnBackupCopy.switchDetail).font(.hs(12)).foregroundStyle(HS.textMuted)
                if on { T(OwnBackupCopy.cloudHint).font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
        }
    }

    private func codeCard(_ c: String) -> some View {
        VStack(spacing: 12) {
            GlassCard(warm: true) {
                VStack(spacing: 10) {
                    T("Your recovery code").font(.hs(13, .semibold)).foregroundStyle(HS.textSecondary)
                    D(Backup.grouped(c)).font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(HS.text)
                        .textSelection(.enabled).multilineTextAlignment(.center)
                    Button(copied ? tr("Copied") : tr("Copy code")) { copy(c) }.buttonStyle(.bordered)
                }.frame(maxWidth: .infinity)
            }
            T(OwnBackupCopy.codeNote).font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
            Toggle(isOn: $saved) { T("I saved my recovery code somewhere safe").font(.hs(14)).foregroundStyle(HS.text) }
                .toggleStyle(.switch).tint(HS.gold)
        }
    }

    @ViewBuilder private var buttons: some View {
        if ready {
            GoldButton(title: "Continue") { onDone() }.disabled(!saved).opacity(saved ? 1 : 0.45)
                .padding(.horizontal, 28).padding(.bottom, 24)
        } else {
            GoldButton(title: busy ? "Turning on…" : "Continue") { start() }.disabled(busy).padding(.horizontal, 28)
            Button(tr("Not now")) { skip() }
                .buttonStyle(.bordered).padding(.vertical, 12).accessibilityIdentifier("backup-not-now")
        }
    }

    private func start() {
        guard on else { skip(); return }
        OwnBackup.prepareCode()
        code = Backup.code
        BackupReminder.cancelIfDone()
        picking = true
    }

    private func folderDone(_ ok: Bool) {
        code = Backup.code
        ready = ok && OwnBackup.hasFolder
        busy = false
    }

    /// Off or "Not now": no backup yet, and one reminder in 7 days.
    private func skip() {
        if Backup.code != nil { UserDefaults.hs.set(true, forKey: Backup.offKey) }
        BackupReminder.schedule()
        onDone()
    }

    private func copy(_ c: String) {
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: Backup.grouped(c)]],
                                      options: [.expirationDate: Date().addingTimeInterval(300), .localOnly: true])
        copied = true
    }
}
