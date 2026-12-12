import SwiftUI

/// A one-time notice for people who used HolySteps before its data was kept out of iCloud and computer device backups
/// (DeviceBackupExclusion, Dec 9 2026). Until then an iCloud phone upgrade carried HolySteps' data along; now it doesn't,
/// so someone who relied on that would lose their data on the next new iPhone without warning (REVIEW.md 5, S12). The
/// notice says so once and points to the encrypted HolySteps backup and its recovery code. New installs don't see it:
/// onboarding's "Keep your data safe" step already covers them.
enum DeviceBackupNotice {
    static let stateKey = "deviceBackupNotice.v1"
    /// "due" (an earlier user, not shown yet), "skip" (a new install) or "seen".
    static var state: String { UserDefaults.standard.string(forKey: stateKey) ?? "" }

    static let title = "HolySteps no longer moves with iCloud"
    static let body = "To keep your health, faith and journal data private, HolySteps now keeps it out of iCloud and computer backups. That means moving to a new iPhone with an iCloud backup or Quick Start will no longer bring your HolySteps data along."
    static let action = "Use the encrypted HolySteps backup instead: it's locked with a recovery code only you hold. Keep that code somewhere safe; you'll need it on your new phone."
    static let backupOn = "Your encrypted backup is on. Make sure your recovery code is saved somewhere safe, away from this phone."

    /// Decided once, at the first launch of this version, before anything else runs: someone who had already set the app
    /// up (onboarded, or a name saved) is due the notice.
    static func decide(defaults d: UserDefaults = .standard, uiTest: Bool = ProcessInfo.processInfo.arguments.contains("-uiTestReset")) {
        guard d.string(forKey: stateKey) == nil else { return }
        // UI test runs start from a fresh install's data, whatever their launch arguments say.
        if uiTest { d.set("skip", forKey: stateKey); return }
        let earlierUser = d.bool(forKey: "onboarded") || d.object(forKey: "name") != nil
        d.set(earlierUser ? "due" : "skip", forKey: stateKey)
    }

    static func markSeen(defaults d: UserDefaults = .standard) { d.set("seen", forKey: stateKey) }
}

struct DeviceBackupNoticeSheet: View {
    var onDone: () -> Void
    @State private var openBackup = false
    private let backupOn = Backup.code != nil

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T(DeviceBackupNotice.title).font(.hs(22, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T(DeviceBackupNotice.body).font(.hs(14)).foregroundStyle(HS.textSecondary)
                        T(backupOn ? DeviceBackupNotice.backupOn : DeviceBackupNotice.action).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        if backupOn {
                            GoldButton(title: "Got it") { DeviceBackupNotice.markSeen(); onDone() }
                        } else {
                            GoldButton(title: "Turn on encrypted backup") { DeviceBackupNotice.markSeen(); openBackup = true }
                            Button(tr("Not now")) { DeviceBackupNotice.markSeen(); BackupReminder.schedule(); onDone() }
                                .buttonStyle(.bordered).frame(maxWidth: .infinity)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationDestination(isPresented: $openBackup) { OwnBackupView() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { DeviceBackupNotice.markSeen(); onDone() } } }
        }
        .interactiveDismissDisabled()
    }
}

/// Shows DeviceBackupNoticeSheet once, to someone who used HolySteps before this version, on a launch where the recovery
/// email prompt isn't showing.
struct DeviceBackupNoticePrompt: ViewModifier {
    @State private var show = false

    func body(content: Content) -> some View {
        content
            .task {
                // The own-backup sheet (OwnBackupIntro) says the same and more: it shows instead, and marks this seen.
                guard DeviceBackupNotice.state == "due", !OwnBackupIntro.shows(), !EscrowRetirePrompt.shownThisLaunch else { return }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !EscrowRetirePrompt.shownThisLaunch, !OwnBackupIntro.shows() else { return }
                show = true
            }
            .sheet(isPresented: $show) { DeviceBackupNoticeSheet { show = false } }
    }
}

extension View {
    func deviceBackupNotice() -> some View { modifier(DeviceBackupNoticePrompt()) }
}
