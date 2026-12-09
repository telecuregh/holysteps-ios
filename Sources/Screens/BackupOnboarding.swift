import SwiftUI
import UserNotifications

/// The privacy promise shown in onboarding, the Terms screen and Settings > Privacy. It says only what is true for this
/// version (REVIEW.md 1.1, Dec 9 2026): what stays on the phone, what is end-to-end encrypted, and, plainly, what is not
/// and could be handed over. The earlier "We can't hand over what we don't have" was not true yet (sign-in email,
/// purchases, church member lists, league step totals and public Prayer Wall posts are still held), so it is gone.
enum PrivacyPromise {
    static let text = "We keep as little as we can. Your health logs, journal and prayers stay on your phone. Posts and names in your private groups and circles, and your Walk Safety location, are encrypted so only your group can read them. Some things are not encrypted and we could be required to hand them over: your sign-in email if you use one, your purchases, church member lists, league step totals and public Prayer Wall posts."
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
                    T(PrivacyPromise.text).font(.hs(15, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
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
