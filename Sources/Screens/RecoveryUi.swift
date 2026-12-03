import SwiftUI

/// Android's RecoveryUi.kt: adding and confirming a recovery email, the reminder until it's confirmed, and restoring
/// with it on a new phone. See Recovery.swift for the server calls.
enum RecoveryText {
    static let emailNote = "We'll only use this to help you get back into your account if you lose your phone, password or recovery code. No marketing."
    static let sealedCopy = "Adding a recovery email means HolySteps keeps a sealed copy of your recovery code. We can use it only to help you restore."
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
        GoldButton(title: busy ? "Checking…" : "Confirm") { confirm() }.disabled(busy)
        HStack {
            Button(tr("Resend code")) { send() }.buttonStyle(.bordered).disabled(busy)
            Button(tr("Use a different email")) { stage = .email; pin = ""; error = ""; info = "" }.buttonStyle(.bordered).disabled(busy)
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
            if let err = await Recovery.enroll(e) { error = tr(err) }
            else {
                if stage == .code { info = tr("We sent a new code.") }
                stage = .code; pin = ""
            }
            busy = false
        }
    }

    private func confirm() {
        let e = email, p = pin
        guard p.count == 6 else { error = tr("Enter the 6-digit code from the email."); return }
        busy = true; error = ""; info = ""
        Task {
            if let err = await Recovery.verify(e, p) { error = tr(err) } else { stage = .done }
            busy = false
        }
    }
}

/// New phone, recovery code lost: the recovery email gets a one-time code, and the server hands back the recovery
/// code. [onRecovered] uses it (restore, or fill in a form) and returns an error, or nil to close.
struct RecoveryRestoreSheet: View {
    var actionTitle = "Restore"
    var onRecovered: (_ code: String, _ email: String) async -> String?
    var onClose: () -> Void

    @State private var email = ""
    @State private var pin = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error = ""
    @State private var info = ""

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
