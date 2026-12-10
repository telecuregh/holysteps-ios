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
    static let summary = "We keep as little about you as we can. Your health logs, journal and prayers stay on this phone, and nothing is sold or used for ads. A few things, like your purchases, are kept on our servers; tap Read more to see exactly what."
    static let text = "We keep as little as we can. Your health logs, journal and prayers stay on your phone. Posts and names in your private groups and circles, and your Walk Safety location, are encrypted so only your group can read them. Some things are not encrypted and we could be required to hand them over: your sign-in email if you use one, your purchases, church member lists, league step totals and public Prayer Wall posts."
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
        let d = UserDefaults.standard
        return cachedFull(d.bool(forKey: fullKey), checkedAt: Int64(d.double(forKey: checkedKey)), now: Firestore.nowMs)
    }
    /// Fetches the flag once a day. No sign-in; nothing about the person is sent. Offline or an error: keep the caveat.
    static func refreshIfStale() async {
        let d = UserDefaults.standard, now = Firestore.nowMs, checked = Int64(d.double(forKey: checkedKey))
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
    @AppStorage(PrivacyPromise.fullKey) private var full = false
    @AppStorage(PrivacyPromise.checkedKey) private var checkedAt = 0.0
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

/// Onboarding's backup step: turn on the encrypted backup and save the recovery code, or "Not now" (a reminder in
/// 7 days). Never blocks the app.
struct BackupSetupStep: View {
    var onDone: () -> Void
    @State private var code: String? = Backup.code
    @State private var saved = false
    @State private var busy = false
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    T("Keep your data safe").font(.hs(26, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center).padding(.top, 24)
                    PrivacyPromiseText(size: 15, center: true, summary: true)
                    T("Because your data lives on this iPhone, turn on the encrypted backup so it comes with you to a new phone. It's locked with a recovery code only you hold.")
                        .font(.hs(14)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                    if let c = code {
                        GlassCard(warm: true) {
                            VStack(spacing: 10) {
                                T("Your recovery code").font(.hs(13, .semibold)).foregroundStyle(HS.textSecondary)
                                D(Backup.grouped(c)).font(.system(size: 20, weight: .semibold, design: .monospaced)).foregroundStyle(HS.text)
                                    .textSelection(.enabled).multilineTextAlignment(.center)
                                Button(copied ? tr("Copied") : tr("Copy code")) {
                                    UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: Backup.grouped(c)]],
                                                                  options: [.expirationDate: Date().addingTimeInterval(300), .localOnly: true])
                                    copied = true
                                }.buttonStyle(.bordered)
                            }.frame(maxWidth: .infinity)
                        }
                        Toggle(isOn: $saved) { T("I saved my recovery code somewhere safe").font(.hs(14)).foregroundStyle(HS.text) }
                            .toggleStyle(.switch).tint(HS.gold)
                    }
                    if busy { ProgressView() }
                }
                .padding(.horizontal, 28).padding(.bottom, 16)
            }
            if code == nil {
                GoldButton(title: busy ? "Turning on…" : "Turn on encrypted backup") {
                    let c = Backup.newCode(); Backup.code = c; code = c
                    BackupReminder.cancelIfDone()
                    busy = true
                    Task { _ = await Backup.backUpNow(); busy = false }
                }.disabled(busy).padding(.horizontal, 28)
                Button(tr("Not now")) { BackupReminder.schedule(); onDone() }
                    .buttonStyle(.bordered).padding(.vertical, 12).accessibilityIdentifier("backup-not-now")
            } else {
                GoldButton(title: "Continue") { onDone() }.disabled(!saved).opacity(saved ? 1 : 0.45)
                    .padding(.horizontal, 28).padding(.bottom, 24)
            }
        }
    }
}
