import SwiftUI

/// Android's RecoveryUi.kt: adding and confirming a recovery email, the reminder until it's confirmed, and restoring
/// with it on a new phone. See Recovery.swift for the server calls.
enum RecoveryText {
    static let emailNote = "Optional. We'll only use it to help you get back into your account if you lose your phone and your recovery code. No marketing."
    /// The default, with no email: the code is kept in the person's own iCloud Keychain, never on our server.
    static let keychainDefault = "Without an email, your recovery code is saved in your iCloud Keychain (end-to-end encrypted by Apple), and only that code can open your backup. HolySteps never has a copy."
    /// Under every field where a recovery code is typed (Backup.normalize reads it with or without dashes, any case).
    static let codeHelp = "No need to type the dashes. Just enter the letters and numbers."
    /// Honest about escrow (the same wording as privacy.html): while email recovery is on, the server can open the backup.
    static let sealedCopy = "Adding a recovery email means HolySteps keeps a sealed copy of your recovery code, so while email recovery is on, HolySteps can open your backup. We use it only to help you restore, and restoring with your email takes 24 hours, with an email you can use to stop it. Turn email recovery off any time to go back to code-only."
}

/// The code was right, but the email already protects another backup (server 409 email_in_use), most often this
/// person's own from before a reinstall: restore it, move the email to this phone, or use another email.
struct RecoveryEmailInUse: Equatable {
    let canMove: Bool
    /// That backup's recovery code (newer servers send it back to the email's proven owner); nil: get it by email.
    let recoveryCode: String?
}

struct RecoveryEmailInUseCard: View {
    let inUse: RecoveryEmailInUse
    let busy: Bool
    var onRestore: () -> Void
    var onMove: () -> Void
    var onDifferent: () -> Void
    var body: some View {
        GlassCard(glow: HS.readable(0xF59E0B)) {
            VStack(alignment: .leading, spacing: 8) {
                T(Recovery.emailInUseDefault).font(.hs(14, .bold)).foregroundStyle(HS.text)
                T("Restore it to bring your data back to this phone.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                GoldButton(title: "Restore my backup") { onRestore() }.disabled(busy)
                if inUse.canMove {
                    Button(tr(busy ? "Moving…" : "Move this email to this phone instead")) { onMove() }
                        .font(.hs(13)).buttonStyle(.bordered).controlSize(.small).disabled(busy).padding(.top, 6)
                    T(Recovery.moveWarning).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                Button(tr("Use a different email")) { onDifferent() }
                    .font(.hs(13)).buttonStyle(.bordered).controlSize(.small).disabled(busy)
            }
        }
    }
}

/// Which backup restore is open, for `.sheet(item:)` (BackupRestoreSheet).
struct BackupRestoreRequest: Identifiable {
    let id = UUID()
    var code: String? = nil
    var email: String? = nil
}

/// Android's RestoreDialog: find the backup for a recovery code, show when it was made, and restore it. The restore
/// then asks for HolySteps to be opened again, as every restore does (RestoreAftercare). [presetCode]: the code is
/// already known (the recovery email proved it owns this backup), so the backup is looked up straight away.
/// [presetEmail] without a code: starts at "get your recovery code by email", with the code sent to that email already.
/// The email that proved it owns the restored backup stays its recovery email here (Recovery.markRestored).
struct BackupRestoreSheet: View {
    var presetCode: String? = nil
    var presetEmail: String? = nil
    var onClose: () -> Void

    private enum Stage { case code, email }
    @State private var stage = Stage.code
    @State private var input = ""
    @State private var found: Backup.Fetched?
    /// The email that proved it owns a backup (verify's email_in_use answer, or redeem), and that backup's code.
    @State private var recoveredBy: (email: String, code: String)?
    @State private var busy = false
    @State private var error = ""
    @State private var started = false

    var body: some View {
        ZStack {
            if stage == .email {
                RecoveryRestoreSheet(actionTitle: "Continue", startEmail: presetEmail, autoSend: presetEmail != nil && presetCode == nil,
                                     onRecovered: { rc, email in
                    // Single use: from here on the code itself finds the backup, even if this first try fails.
                    stage = .code; input = Backup.grouped(rc); recoveredBy = (Recovery.cleanEmail(email), rc)
                    await find(rc)
                    return nil
                }, onClose: { if stage == .email { cancelEmail() } })
            } else {
                ZStack {
                    HSBackground()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            T("Restore from a backup").font(.hs(20, .bold)).foregroundStyle(HS.text)
                            if let f = found { foundStage(f) } else { codeStage }
                            if busy { ProgressView() }
                            if !error.isEmpty { D(error).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                        }.padding(20)
                    }
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            guard !started else { return }
            started = true
            if let c = presetCode.flatMap(Backup.normalize) {
                input = Backup.grouped(c)
                if let e = presetEmail { recoveredBy = (Recovery.cleanEmail(e), c) }
                Task { await find(c) }
            } else if let e = presetEmail, Recovery.validEmail(e) {
                stage = .email
            } else if let p = Backup.previousInstallCode {
                // iOS keeps Keychain items after an app is deleted: the code from before a reinstall.
                input = Backup.grouped(p)
            }
        }
    }

    @ViewBuilder private var codeStage: some View {
        T("Enter the 24-character recovery code you saved when you turned on backup.").font(.hs(13)).foregroundStyle(HS.textSecondary)
        TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $input)
            .textInputAutocapitalization(.characters).autocorrectionDisabled()
            .font(.system(.body, design: .monospaced))
            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
            .onChange(of: input) { _, _ in error = "" }
        T(RecoveryText.codeHelp).font(.hs(11)).foregroundStyle(HS.textMuted)
        GoldButton(title: busy ? "Checking…" : "Find my backup") { let i = input; Task { await find(i) } }.disabled(busy)
        Button(tr("Forgot your code? Use email recovery")) { error = ""; stage = .email }.buttonStyle(.bordered).disabled(busy)
        Button(tr("Cancel")) { onClose() }.buttonStyle(.bordered).disabled(busy)
    }

    @ViewBuilder private func foundStage(_ f: Backup.Fetched) -> some View {
        if let at = f.createdAt {
            D(tr("Found a backup from \(at.formatted(.dateTime.year().month(.wide).day().hour().minute().locale(I18n.shared.locale))).")).font(.hs(14)).foregroundStyle(HS.text)
        }
        T("Restoring replaces what's on this phone now with what's in the backup.").font(.hs(13)).foregroundStyle(HS.textSecondary)
        GoldButton(title: busy ? "Restoring…" : "Restore") { restore(f) }.disabled(busy)
        Button(tr("Cancel")) { onClose() }.buttonStyle(.bordered).disabled(busy)
    }

    private func cancelEmail() {
        // Opened only to get the code by email: closing that closes the restore too.
        if presetCode == nil, presetEmail != nil { onClose() } else { stage = .code }
    }

    private func find(_ code: String) async {
        busy = true; error = ""
        switch await Backup.fetch(code) {
        case .found(let f): found = f
        case .failed(let m): error = tr(m)
        }
        busy = false
    }

    private func restore(_ f: Backup.Fetched) {
        busy = true; error = ""
        Task {
            await Backup.apply(f)
            // The email that proved it owns this backup stays its recovery email here ("Email recovery is on"). A code
            // typed in by hand proves nothing about an email.
            if let r = recoveredBy, Backup.normalize(r.code) == f.code { Recovery.markRestored(email: r.email, code: f.code) }
            AppTelemetry.signedIn(method: "restore")   // back into the account from a recovery code or recovery email
            busy = false
            onClose()
        }
    }
}

/// Add or confirm a recovery email: the email (unless given), then the 6-digit code we email to it, with Resend,
/// "Use a different email" and "I'll verify later" so nobody gets stuck here.
struct RecoveryEmailSheet: View {
    var startEmail: String? = nil
    /// Send the code as soon as the sheet opens (right after sign-up, or to confirm again after the code changed).
    var autoSend = false
    /// A code was already sent: open at the code entry.
    var resumeCode = false
    var onClose: () -> Void

    private enum Stage { case email, code, done }
    @State private var stage = Stage.email
    @State private var email = ""
    @State private var pin = ""
    @State private var busy = false
    @State private var error = ""
    @State private var info = ""
    @State private var started = false
    @State private var inUse: RecoveryEmailInUse?
    @State private var restore: BackupRestoreRequest?

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch stage {
                    case .email: emailStage
                    case .code: codeStage
                    case .done: doneStage
                    }
                    if !info.isEmpty { D(info).font(.hs(12)).foregroundStyle(HS.readable(0x56B892)) }
                    if !error.isEmpty { D(error).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                }.padding(20)
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            guard !started else { return }
            started = true
            email = startEmail ?? ""
            if resumeCode && Recovery.validEmail(email) { stage = .code }
            else if autoSend && Recovery.validEmail(email) { send() }
        }
        .sheet(item: $restore) { r in BackupRestoreSheet(presetCode: r.code, presetEmail: r.email) { restore = nil } }
    }

    @ViewBuilder private var emailStage: some View {
        T("Recovery email").font(.hs(20, .bold)).foregroundStyle(HS.text)
        T("Enter an email you'll keep. We'll send a code to confirm it's yours.").font(.hs(13)).foregroundStyle(HS.textSecondary)
        TextField(tr("Email"), text: $email)
            .keyboardType(.emailAddress).textContentType(.emailAddress)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
            .onChange(of: email) { _, _ in error = "" }
        T(RecoveryText.emailNote).font(.hs(12)).foregroundStyle(HS.textSecondary)
        T(RecoveryText.sealedCopy).font(.hs(11)).foregroundStyle(HS.textMuted)
        GoldButton(title: busy ? "Sending…" : "Send code") { send() }.disabled(busy)
        Button(tr("I'll verify later")) { onClose() }.buttonStyle(.bordered).disabled(busy)
    }

    @ViewBuilder private var codeStage: some View {
        T("Check your email").font(.hs(20, .bold)).foregroundStyle(HS.text)
        D(tr("Enter the 6-digit code we emailed to \(Recovery.cleanEmail(email)).")).font(.hs(13)).foregroundStyle(HS.textSecondary)
        TextField(tr("6-digit code"), text: $pin)
            .keyboardType(.numberPad).textContentType(.oneTimeCode)
            .font(.system(.title3, design: .monospaced))
            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
            .onChange(of: pin) { _, v in let c = Recovery.cleanPin(v); if c != v { pin = c }; error = "" }
        if let inUse {
            RecoveryEmailInUseCard(inUse: inUse, busy: busy,
                                   onRestore: { restore = BackupRestoreRequest(code: inUse.recoveryCode, email: Recovery.cleanEmail(email)) },
                                   onMove: { confirm(move: true) }, onDifferent: differentEmail)
        } else {
            GoldButton(title: busy ? "Checking…" : "Confirm") { confirm() }.disabled(busy)
            HStack {
                Button(tr("Resend code")) { send() }.buttonStyle(.bordered).disabled(busy)
                Button(tr("Use a different email")) { differentEmail() }.buttonStyle(.bordered).disabled(busy)
            }
        }
        Button(tr("I'll verify later")) { onClose() }.buttonStyle(.bordered).disabled(busy)
        T("The code works for 15 minutes. Check spam if it hasn't arrived.").font(.hs(11)).foregroundStyle(HS.textMuted)
    }

    @ViewBuilder private var doneStage: some View {
        T("Email recovery is on").font(.hs(20, .bold)).foregroundStyle(HS.text)
        T("Email recovery is on. If you lose your phone and your code, enter this email on a new phone to restore.").font(.hs(13)).foregroundStyle(HS.textSecondary)
        GoldButton(title: "Done") { onClose() }
    }

    private func send() {
        guard Recovery.validEmail(email) else { error = tr("Enter a valid email address."); stage = .email; return }
        let e = email
        busy = true; error = ""; info = ""
        Task {
            if let err = await Recovery.enroll(e) {
                if err == Recovery.mailDelayed { info = tr(err) } else { error = tr(err) }
            }
            else {
                if stage == .code { info = tr("We sent a new code.") }
                stage = .code; pin = ""
            }
            busy = false
        }
    }

    private func differentEmail() { stage = .email; pin = ""; error = ""; info = ""; inUse = nil }

    private func confirm(move: Bool = false) {
        let e = email, p = pin
        guard p.count == 6 else { error = tr("Enter the 6-digit code from the email."); return }
        busy = true; error = ""; info = ""
        Task {
            switch await Recovery.verify(e, p, move: move) {
            case .ok: inUse = nil; stage = .done
            case .failed(let m): error = tr(m)
            case .emailInUse(let m, let canMove, let code):
                if move { error = tr(m) } else { inUse = RecoveryEmailInUse(canMove: canMove, recoveryCode: code) }
            }
            busy = false
        }
    }
}

/// New phone, recovery code lost: the recovery email gets a one-time code, and the server hands back the recovery
/// code. [onRecovered] uses it (restore, or fill in a form) and returns an error, or nil to close.
struct RecoveryRestoreSheet: View {
    var actionTitle = "Restore"
    var startEmail: String? = nil
    /// Send the one-time code to [startEmail] as soon as the sheet opens.
    var autoSend = false
    var onRecovered: (_ code: String, _ email: String) async -> String?
    var onClose: () -> Void

    @State private var email = ""
    @State private var pin = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error = ""
    @State private var info = ""
    @State private var started = false

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Restore with email").font(.hs(20, .bold)).foregroundStyle(HS.text)
                    if !sent {
                        T("Enter the email you set up for recovery. We'll send a one-time code.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                        TextField(tr("Email"), text: $email)
                            .keyboardType(.emailAddress).textContentType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                            .onChange(of: email) { _, _ in error = "" }
                        GoldButton(title: busy ? "Sending…" : "Send code") { request() }.disabled(busy)
                    } else {
                        D(tr("Enter the 6-digit code we emailed to \(Recovery.cleanEmail(email)). If this email isn't set up for recovery, no code will arrive."))
                            .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        TextField(tr("6-digit code"), text: $pin)
                            .keyboardType(.numberPad).textContentType(.oneTimeCode)
                            .font(.system(.title3, design: .monospaced))
                            .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill))
                            .onChange(of: pin) { _, v in let c = Recovery.cleanPin(v); if c != v { pin = c }; error = "" }
                        GoldButton(title: busy ? "Checking…" : actionTitle) { redeem() }.disabled(busy)
                        HStack {
                            Button(tr("Resend code")) { request() }.buttonStyle(.bordered).disabled(busy)
                            Button(tr("Use a different email")) { sent = false; pin = ""; error = ""; info = "" }.buttonStyle(.bordered).disabled(busy)
                        }
                    }
                    Button(tr("Cancel")) { onClose() }.buttonStyle(.bordered).disabled(busy)
                    if !info.isEmpty { D(info).font(.hs(12)).foregroundStyle(HS.readable(0x56B892)) }
                    if !error.isEmpty { D(error).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                }.padding(20)
            }
        }
        .interactiveDismissDisabled(busy)
        .onAppear {
            guard !started else { return }
            started = true
            if let e = startEmail { email = Recovery.cleanEmail(e) }
            if autoSend && Recovery.validEmail(email) { request() }
        }
    }

    private func request() {
        guard Recovery.validEmail(email) else { error = tr("Enter a valid email address."); return }
        let e = email, again = sent
        busy = true; error = ""; info = ""
        Task {
            if let err = await Recovery.requestCode(e) { error = tr(err) }
            else { sent = true; pin = ""; if again { info = tr("We sent a new code.") } }
            busy = false
        }
    }

    private func redeem() {
        let e = email, p = pin
        guard p.count == 6 else { error = tr("Enter the 6-digit code from the email."); return }
        busy = true; error = ""; info = ""
        Task {
            let out = await Recovery.redeem(e, p)
            if let rc = out.code {
                if let err = await onRecovered(rc, Recovery.cleanEmail(e)) { error = tr(err) } else { onClose() }
            } else {
                error = tr(out.error ?? "That email and code don't match.")
            }
            busy = false
        }
    }
}

/// Shown in Account and Backup until a recovery email is confirmed (and again if the recovery code changed).
/// Needs backup on, since the email protects the recovery code backup makes.
struct RecoveryReminderCard: View {
    /// Bumped by the parent after the sheet closes, so the card re-reads the saved state.
    var refresh: Int = 0
    var onOpen: (_ email: String?, _ autoSend: Bool, _ resumeCode: Bool) -> Void

    var body: some View {
        let s = Recovery.state
        let _ = refresh
        if Backup.code != nil, !s.on {
            GlassCard(glow: HS.readable(0xF59E0B)) {
                VStack(alignment: .leading, spacing: 8) {
                    if let e = s.email, s.stale {
                        T("Confirm your recovery email again").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        D(tr("Your recovery code changed, so the copy kept for \(e) no longer opens your backup. Confirm the email again to keep email recovery working."))
                            .font(.hs(12)).foregroundStyle(HS.textSecondary)
                        GoldButton(title: "Confirm email") { onOpen(e, true, false) }
                    } else if let e = s.email, !s.sent {
                        T("Confirm your recovery email").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        D(tr("We haven't been able to send the 6-digit code to \(e) yet. Send it now so we can help you get back into your account if you lose your phone, password or recovery code."))
                            .font(.hs(12)).foregroundStyle(HS.textSecondary)
                        GoldButton(title: "Send code") { onOpen(e, true, false) }
                        Button(tr("Use a different email")) { onOpen(nil, false, false) }.buttonStyle(.bordered)
                    } else if let e = s.email {
                        T("Verify your recovery email").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        D(tr("We sent a 6-digit code to \(e). Enter it so we can help you get back into your account if you lose your phone, password or recovery code."))
                            .font(.hs(12)).foregroundStyle(HS.textSecondary)
                        GoldButton(title: "Enter code") { onOpen(e, false, true) }
                        Button(tr("Use a different email")) { onOpen(nil, false, false) }.buttonStyle(.bordered)
                    } else {
                        T("Add a recovery email").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        T(RecoveryText.emailNote).font(.hs(12)).foregroundStyle(HS.textSecondary)
                        T(RecoveryText.sealedCopy).font(.hs(11)).foregroundStyle(HS.textMuted)
                        GoldButton(title: "Add email") { onOpen(nil, false, false) }
                    }
                }
            }
        }
    }
}

/// Which recovery-email sheet is open, for `.sheet(item:)`.
struct RecoveryEmailRequest: Identifiable {
    let id = UUID()
    var email: String?
    var autoSend: Bool
    var resumeCode: Bool
}

/// The optional "Recovery email" step in onboarding. Skipping is the default path: backup turns on with its recovery
/// code kept in the person's iCloud Keychain, and HolySteps' server never holds a copy (zero-knowledge). Adding an
/// email is the opt-in for server escrow: the server keeps a sealed copy of the code to help that person restore.
///
/// Continue keeps the email on this phone (sealed), makes sure there's a recovery code and an encrypted backup (the
/// same as "Turn on backup"), then enrolls the email for recovery and asks for the code. Skip does only the backup.
/// Someone who already has a backup (a reinstall, a new phone) restores it from here instead: "Already have a backup?
/// Restore it", or "Restore my backup" when the email they confirm already protects one. A restore ends on Home after
/// HolySteps is opened again: the backup carries the finished setup, and the email step counts as done (Backup.apply).
struct RecoveryEmailStep: View {
    var title = "Recovery email (optional)"
    var subtitle = "Add an email only if you want HolySteps to help you restore when you lose both your phone and your recovery code."
    var onDone: () -> Void

    /// UI tests run with no server: keep the email and go on without network calls (and without sending email).
    static var offline: Bool { ProcessInfo.processInfo.arguments.contains("-uiTestReset") }

    private enum Stage { case email, code, done }
    @State private var stage = Stage.email
    @State private var email = ""
    @State private var pin = ""
    @State private var busy = false
    @State private var error = ""
    @State private var info = ""
    /// The email is saved but the code couldn't be sent: offer Try again, or go on and send it later.
    @State private var sendFailed = false
    @State private var cooldown = 0
    @State private var doneNote = ""
    @State private var inUse: RecoveryEmailInUse?
    /// An earlier install's recovery code is waiting on this iPhone (Backup.ensureOn): offer to restore with it.
    @State private var waitingCode: String?
    @State private var restore: BackupRestoreRequest?
    @FocusState private var focused: Bool

    private var valid: Bool { Recovery.validEmail(email) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 12) {
                    switch stage {
                    case .email: emailStage
                    case .code: codeStage
                    case .done: doneStage
                    }
                    if !info.isEmpty { D(info).font(.hs(12)).foregroundStyle(HS.readable(0x56B892)).frame(maxWidth: .infinity, alignment: .leading) }
                    if !error.isEmpty { D(error).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)).frame(maxWidth: .infinity, alignment: .leading) }
                    if busy { ProgressView().padding(.top, 4) }
                }
                .padding(.horizontal, 28).padding(.bottom, 16)
            }
            buttons.padding(.horizontal, 28).padding(.bottom, 24).padding(.top, 8)
        }
        .sheet(item: $restore) { r in BackupRestoreSheet(presetCode: r.code, presetEmail: r.email) { restore = nil } }
    }

    private func header(_ t: String, _ sub: String) -> some View {
        VStack(spacing: 10) {
            T(t).font(.hs(26, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center).padding(.top, 24)
            D(sub).font(.hs(15)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
    }

    private func fieldStyle<V: View>(_ v: V) -> some View {
        v.font(.hs(17)).padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.12), lineWidth: 1))
    }

    @ViewBuilder private var emailStage: some View {
        header(title, tr(subtitle))
        // A reinstall or a new phone: bring the backup back instead of starting over.
        Button { restore = BackupRestoreRequest() } label: { T("Already have a backup? Restore it").font(.hs(14)).foregroundStyle(HS.gold) }
            .disabled(busy).padding(.bottom, 4)
        fieldStyle(
            TextField(tr("Email"), text: $email)
                .keyboardType(.emailAddress).textContentType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.continue).focused($focused)
                .onSubmit { if valid && !busy { submit() } }
                .onChange(of: email) { _, v in
                    let c = v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if c != v { email = c }
                    error = ""; sendFailed = false
                }
                .accessibilityIdentifier("recoveryEmailField")
        )
        if !email.isEmpty && !valid {
            T("Enter a valid email address.").font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)).frame(maxWidth: .infinity, alignment: .leading)
        }
        T(RecoveryText.emailNote).font(.hs(12)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
        T(RecoveryText.sealedCopy).font(.hs(12)).foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity, alignment: .leading)
        T(RecoveryText.keychainDefault).font(.hs(12)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var codeStage: some View {
        header("Check your email", tr("Enter the 6-digit code we emailed to \(Recovery.cleanEmail(email))."))
        fieldStyle(
            TextField(tr("6-digit code"), text: $pin)
                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                .font(.system(.title3, design: .monospaced)).multilineTextAlignment(.center)
                .onChange(of: pin) { _, v in let c = Recovery.cleanPin(v); if c != v { pin = c }; error = "" }
        )
        T("The code works for 15 minutes. Check spam if it hasn't arrived.").font(.hs(11)).foregroundStyle(HS.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var doneStage: some View {
        header("You're all set", doneNote.isEmpty ? tr("Email recovery is on. If you lose your phone, password or recovery code, enter this email on a new phone to get back in.") : doneNote)
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 10) {
            switch stage {
            case .email:
                if sendFailed {
                    GoldButton(title: busy ? "Sending…" : "Try again") { submit() }.disabled(busy)
                    Button(tr("I'll verify later")) { onDone() }.buttonStyle(.bordered).disabled(busy)
                } else {
                    GoldButton(title: busy ? "Saving…" : "Add email recovery") { submit() }
                        .disabled(!valid || busy).opacity(valid ? 1 : 0.45)
                    Button(tr("Skip, keep my code in iCloud Keychain")) { skip() }.buttonStyle(.bordered).disabled(busy)
                        .accessibilityIdentifier("recoveryEmailSkip")
                }
            case .code:
                if let inUse {
                    RecoveryEmailInUseCard(inUse: inUse, busy: busy,
                                           onRestore: { restore = BackupRestoreRequest(code: inUse.recoveryCode, email: Recovery.cleanEmail(email)) },
                                           onMove: { verify(move: true) }, onDifferent: differentEmail)
                } else {
                    GoldButton(title: busy ? "Checking…" : "Verify") { verify() }.disabled(busy || pin.count != 6).opacity(pin.count == 6 ? 1 : 0.45)
                    HStack {
                        Button(cooldown > 0 ? tr("Resend code (\(cooldown)s)") : tr("Resend code")) { resend() }
                            .buttonStyle(.bordered).disabled(busy || cooldown > 0)
                        Button(tr("Use a different email")) { differentEmail() }
                            .buttonStyle(.bordered).disabled(busy)
                    }
                }
                // Always a way forward: confirming can wait.
                Button(tr("I'll verify later")) { onDone() }.buttonStyle(.bordered).disabled(busy)
            case .done:
                if let c = waitingCode {
                    GoldButton(title: "Restore my backup") { restore = BackupRestoreRequest(code: c) }
                    Button(tr("Continue")) { onDone() }.buttonStyle(.bordered)
                } else {
                    GoldButton(title: "Continue") { onDone() }
                }
            }
        }
    }

    private func submit() {
        let e = Recovery.cleanEmail(email)
        guard Recovery.validEmail(e) else { error = tr("Enter a valid email address."); return }
        focused = false
        Recovery.saveEmail(e)
        if Self.offline { onDone(); return }
        busy = true; error = ""; info = ""
        Task {
            defer { busy = false }
            // The email protects the recovery code: make sure there is one, and a backup it opens.
            guard await Backup.ensureOn() else {
                // An earlier install's recovery code is waiting to restore with; a new one would replace it.
                doneNote = tr("Your email is saved on this iPhone. Restore your backup in Profile > Backup & restore, then confirm the email there.")
                waitingCode = Backup.previousInstallCode
                stage = .done
                return
            }
            if let err = await Recovery.enroll(e) {
                if err == Recovery.mailDelayed {
                    // The email couldn't go out right now (mail service down or slow). Sign-up must never stop here:
                    // the email is saved and pending, and the reminder offers to send the code later.
                    doneNote = tr(err); stage = .done
                } else {
                    error = tr(err); sendFailed = true
                }
            } else {
                pin = ""; stage = .code; startCooldown()
            }
        }
    }

    /// No email: backup still turns on (its code goes to iCloud Keychain, Backup.code), with no copy on our server.
    private func skip() {
        UserDefaults.standard.set(true, forKey: Recovery.askedKey)
        if !Self.offline { Task { _ = await Backup.ensureOn() } }
        onDone()
    }

    private func resend() {
        let e = Recovery.cleanEmail(email)
        busy = true; error = ""; info = ""
        Task {
            defer { busy = false }
            if let err = await Recovery.enroll(e) { error = tr(err) } else { info = tr("We sent a new code."); pin = "" }
            startCooldown()
        }
    }

    private func differentEmail() { stage = .email; pin = ""; error = ""; info = ""; sendFailed = false; inUse = nil }

    private func verify(move: Bool = false) {
        let e = Recovery.cleanEmail(email), p = pin
        guard p.count == 6 else { error = tr("Enter the 6-digit code from the email."); return }
        busy = true; error = ""; info = ""
        Task {
            defer { busy = false }
            switch await Recovery.verify(e, p, move: move) {
            case .ok: inUse = nil; doneNote = ""; stage = .done
            case .failed(let m): error = tr(m)
            case .emailInUse(let m, let canMove, let code):
                if move { error = tr(m) } else { inUse = RecoveryEmailInUse(canMove: canMove, recoveryCode: code) }
            }
        }
    }

    private func startCooldown() {
        let running = cooldown > 0
        cooldown = 30
        guard !running else { return }
        Task {
            while cooldown > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                cooldown -= 1
            }
        }
    }
}

/// Was a required, full-screen "Add your email" step for people who used HolySteps before it asked for one. The
/// email is optional now, so the app no longer shows it (HolyStepsApp); kept for the optional prompt's layout.
struct AddEmailGate: View {
    var onDone: () -> Void
    var body: some View {
        ZStack {
            HSBackground()
            RecoveryEmailStep(onDone: onDone)
        }
    }
}
