import SwiftUI

/// Android's AccountScreen: a username and password that bring your subscription and your encrypted backup to a
/// new iPhone. See UsernameAccount.swift for the "how" (it's the same zero-knowledge protocol as Android, so an
/// account made on either phone works on both). This screen is the "what the person sees": create, sign in,
/// forgot password, and the signed-in state with change-password and sign-out.
struct AccountScreen: View {
    private enum Mode: Equatable { case intro, create, signIn, forgot }
    @State private var mode: Mode
    /// [startWithSignIn]: opened from onboarding's "Have an account? Sign in".
    private let onEntryDone: ((Bool) -> Void)?
    @State private var pending: Mode?
    @State private var checkingAge = false
    @State private var restoreProblem = false
    @State private var revealPassword = false
    init(startWithSignIn: Bool = false, onEntryDone: ((Bool) -> Void)? = nil) {
        self.onEntryDone = onEntryDone
        _mode = State(initialValue: startWithSignIn ? .signIn : .intro)
    }
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false

    // Create
    @State private var cUsername = ""
    @State private var cPassword = ""
    @State private var cConfirm = ""
    @State private var cEmail = ""
    @State private var cAgreed = false
    @State private var showNewCode = false
    @State private var newCodeValue = ""

    // Sign in
    @State private var siUsername = ""
    @State private var siPassword = ""
    @State private var needsCode = false
    @State private var recoveryInput = ""
    /// Signed in to an account with no backup yet: this phone's data becomes its backup by itself (adoptCard).
    @State private var adoptCode: String?
    @State private var adopt: AdoptState = .waiting
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var backups = BackupRunner.shared

    // Forgot
    @State private var fUsername = ""
    @State private var fCode = ""
    @State private var fPassword = ""
    @State private var fConfirm = ""

    // Signed in
    @State private var changingPassword = false
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var newConfirm = ""
    @State private var confirmSignOut = false
    @State private var resealPassword = ""
    @State private var showReseal = false

    // Recovery email (after sign-up, and the reminder until it's confirmed)
    @State private var emailSheet: RecoveryEmailRequest?
    @State private var lostCode = false
    @State private var lostCodeForSignIn = false
    @State private var recoveryRefresh = 0

    private enum AdoptState: Equatable {
        /// Backup was turned off on this phone by choice: it starts only with a tap.
        case waiting
        case running, done
        case failed(String)
    }

    var body: some View {
        if let pending {
            if checkingAge {
                AgeGateView {
                    checkingAge = false
                    if TeenProfile.isTeen || AgeGate.blocked {
                        siPassword = ""
                        onEntryDone?(false)
                    } else { advance(pending) }
                }
            } else if !Legal.accepted {
                ConsentGateView {
                    Legal.accept()
                    advance(pending)
                }
            }
        } else {
            TeenGuard(screen: "AccountScreen") { teenGuardedBody }
        }
    }

    // Hold the action in memory until this device has completed the required checks.
    private func advance(_ action: Mode) {
        if onEntryDone != nil && (AgeGate.needsCheck || AgeGate.blocked || !Legal.accepted) {
            checkingAge = AgeGate.needsCheck || AgeGate.blocked
            pending = action
            return
        }
        pending = nil
        message = ""
        switch action {
        case .signIn:
            let u = siUsername, p = siPassword
            revealPassword = false
            run { handle(await Account.signIn(usernameInput: u, password: p)) }
        case .intro: siPassword = ""; onEntryDone?(false)
        case .forgot: siPassword = ""; fUsername = siUsername; mode = .forgot
        case .create: siPassword = ""; mode = .create
        }
    }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if onEntryDone != nil {
                        T("HolySteps").font(.hs(30, .bold)).foregroundStyle(HS.text)
                            .frame(maxWidth: .infinity).padding(.vertical, 28)
                    } else { T("🔑 Account").font(.hs(24)).foregroundStyle(HS.text) }
                    if adoptCode != nil { adoptCard }
                    if onEntryDone != nil && busy {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if restoreProblem {
                        T("Signed in").font(.hs(20, .bold)).foregroundStyle(HS.text)
                        Button(tr("Try again")) {
                            restoreProblem = false
                            advance(.signIn)
                        }
                        Button(tr("Continue to HolySteps")) { siPassword = ""; onEntryDone?(true) }
                    } else if Account.status.signedIn {
                        signedIn
                    } else {
                        notSignedIn
                    }
                    if !message.isEmpty {
                        D(message).font(.hs(13)).foregroundStyle(isError ? HS.readable(0xF43F5E) : HS.readable(0x56B892))
                    }
                }.padding(20)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showNewCode) { newCodeSheet }
        .sheet(item: $emailSheet, onDismiss: { recoveryRefresh += 1 }) { r in
            RecoveryEmailSheet(startEmail: r.email, autoSend: r.autoSend, resumeCode: r.resumeCode) { emailSheet = nil }
        }
        .sheet(isPresented: $lostCode, onDismiss: { recoveryRefresh += 1 }) {
            RecoveryRestoreSheet(actionTitle: "Get my recovery code", onRecovered: { code, email in
                let grouped = Backup.grouped(code)
                if lostCodeForSignIn { recoveryInput = grouped } else { fCode = grouped }
                Recovery.markRestored(email: email, code: code)
                message = tr("Got your recovery code. It's filled in below."); isError = false
                return nil
            }, onClose: { lostCode = false })
        }
        .alert(tr("Sign out?"), isPresented: $confirmSignOut) {
            Button(tr("Sign out"), role: .destructive) { Account.signOut(); message = ""; mode = .intro }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("Signing out stops account sync on this phone. Local entries stay visible here. Sign back in to resume sync.") }
        .alert(tr("Re-enter your password"), isPresented: $showReseal) {
            SecureField(tr("Password"), text: $resealPassword)
            Button(tr("Confirm")) { let p = resealPassword; resealPassword = ""; run { if let e = await Account.reseal(password: p) { message = tr(e); isError = true } else { message = tr("Your account is up to date."); isError = false } } }
            Button(tr("Cancel"), role: .cancel) { resealPassword = "" }
        } message: { T("Your backup changed since this account last saved its key. Enter your password once more to keep it in sync.") }
    }

    // MARK: Not signed in

    @ViewBuilder private var notSignedIn: some View {
        let status = Account.status
        if onEntryDone == nil { T("A username and password you make up yourself, plus an email only for getting back in. They bring your subscription and your encrypted backup to any iPhone. Your password never leaves your phone.")
            .font(.hs(13)).foregroundStyle(HS.textSecondary)
        }
        if status.sessionEnded {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    T("Signed out").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    D(tr("This phone isn't signed in to @\(status.username ?? ""). Sign in again with its password to pick it back up.")).font(.hs(12)).foregroundStyle(HS.textSecondary)
                }
            }
        }
        switch mode {
        case .intro:
            GoldButton(title: "Create an account") { mode = .create; message = "" }
            Button(tr(status.sessionEnded ? "Sign in again" : "Sign in")) { siUsername = status.username ?? ""; mode = .signIn; message = "" }.buttonStyle(.bordered)
            Button(tr("Forgot your password?")) { mode = .forgot; message = "" }.buttonStyle(.bordered)
        case .create: createForm
        case .signIn: signInForm
        case .forgot: forgotForm
        }
        if onEntryDone != nil {
            if mode == .signIn && !needsCode {
                Button(tr("Sign up")) { advance(.create) }.buttonStyle(.bordered).frame(maxWidth: .infinity)
                Button(tr("Continue without an account")) { advance(.intro) }.frame(maxWidth: .infinity)
            } else {
                Button(tr("Back to sign in")) { mode = .signIn; message = ""; needsCode = false; recoveryInput = "" }
            }
        } else if mode != .intro {
            Button(tr("Back")) { mode = .intro; message = "" }.buttonStyle(.bordered)
        }
    }

    @ViewBuilder private var createForm: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("Create an account").font(.hs(14, .bold)).foregroundStyle(HS.text)
                field("Username", text: $cUsername, autocap: false)
                    .textContentType(.username)
                if let p = cUsername.isEmpty ? nil : AccountRules.usernameProblem(cUsername) { D(tr(p)).font(.hs(11)).foregroundStyle(HS.readable(0xF43F5E)) }
                SecureField(tr("Password"), text: $cPassword).textContentType(.newPassword).textFieldStyle()
                StrengthBar(score: AccountRules.strength(cPassword))
                SecureField(tr("Confirm password"), text: $cConfirm).textContentType(.newPassword).textFieldStyle()
                if !cConfirm.isEmpty && cConfirm != cPassword { T("Passwords don't match.").font(.hs(11)).foregroundStyle(HS.readable(0xF43F5E)) }
                T("Choose a password you'll remember. We can't see it or send it to you. If you forget it, your recovery code lets you set a new one.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                Toggle(isOn: $cAgreed) {
                    T("I understand that if I lose both my password and my recovery code, nobody can bring my data back, not even HolySteps.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                }.toggleStyle(.switch).tint(HS.gold)
                GoldButton(title: busy ? "Creating your account…" : "Create account") { submitCreate() }.disabled(busy)
                T(RecoveryText.sealedCopy).font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private func submitCreate() {
        let username = AccountRules.normalizeUsername(cUsername)
        if username.isEmpty { message = tr("Choose a username."); isError = true; return }
        if let p = AccountRules.usernameProblem(username) { message = tr(p); isError = true; return }
        if cPassword.isEmpty { message = tr("Choose a password."); isError = true; return }
        if let p = AccountRules.passwordProblem(cPassword, username) { message = tr(p); isError = true; return }
        guard cPassword == cConfirm else { message = tr("Type the same password again to confirm it."); isError = true; return }
        guard cAgreed else { message = tr("Tick the box to confirm you understand how recovery works."); isError = true; return }
        message = ""
        if Backup.code == nil {
            newCodeValue = Backup.newCode()
            showNewCode = true
        } else {
            run { await finishCreate(newCode: nil) }
        }
    }

    private func finishCreate(newCode: String?) async {
        if let e = await Account.create(usernameInput: cUsername, password: cPassword, newCode: newCode) {
            message = tr(e); isError = true
        } else {
            message = tr("Account created. Your subscription and backup will follow you to any iPhone you sign in on.")
            isError = false; mode = .intro; cPassword = ""; cConfirm = ""; cAgreed = false
            onEntryDone?(false)
            // No email is asked for: recovery email has ended (Recovery.newEnrollmentEnded).
        }
    }

    @ViewBuilder private var newCodeSheet: some View {
        ZStack {
            HSBackground()
            VStack(alignment: .leading, spacing: 14) {
                T("Your recovery code").font(.hs(20, .bold)).foregroundStyle(HS.text)
                T("Backup isn't on yet, so creating your account turns it on with this code. Write it down and keep it somewhere safe — it's the only way to open your backup on a new iPhone, and we can't recover it for you.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                GlassCard {
                    D(Backup.grouped(newCodeValue)).font(.system(.title3, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .center)
                }
                GoldButton(title: busy ? "Creating…" : "I've saved it — create my account") {
                    let c = newCodeValue; showNewCode = false
                    run { await finishCreate(newCode: c) }
                }.disabled(busy)
                Button(tr("Cancel")) { showNewCode = false }.buttonStyle(.bordered)
            }.padding(20)
        }
    }

    @ViewBuilder private var signInForm: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                if needsCode {
                    T("This account's saved key is from before — finish with your recovery code to pick it back up.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    field("Recovery code (XXXX-XXXX-XXXX-XXXX-XXXX-XXXX)", text: $recoveryInput, autocap: true)
                    T(RecoveryText.codeHelp).font(.hs(11)).foregroundStyle(HS.textSecondary)
                        .font(.system(.body, design: .monospaced))
                    GoldButton(title: busy ? "Signing in…" : "Finish signing in") {
                        let u = siUsername, p = siPassword, c = recoveryInput
                        run {
                            let outcome = await Account.finishWithRecoveryCode(usernameInput: u, password: p, codeInput: c)
                            handle(outcome)
                        }
                    }.disabled(busy)
                    Button(tr("I lost my recovery code too")) { lostCodeForSignIn = true; lostCode = true }.buttonStyle(.bordered)
                } else {
                    T("Sign in").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    field("Username", text: $siUsername, autocap: false)
                        .textContentType(.username)
                    HStack {
                        Group {
                            if revealPassword { TextField(tr("Password"), text: $siPassword).textInputAutocapitalization(.never).autocorrectionDisabled() }
                            else { SecureField(tr("Password"), text: $siPassword) }
                        }.textContentType(.password).textFieldStyle()
                        Button { revealPassword.toggle() } label: {
                            Image(systemName: revealPassword ? "eye.slash" : "eye").frame(width: 44, height: 44)
                        }.accessibilityLabel(tr(revealPassword ? "Hide password" : "Show password"))
                    }
                    GoldButton(title: busy ? "Signing in…" : "Sign in") {
                        let u = siUsername, p = siPassword
                        guard !AccountRules.normalizeUsername(u).isEmpty, !p.isEmpty else { message = tr("Enter your username and password."); isError = true; return }
                        advance(.signIn)
                    }.disabled(busy)
                    // Reinstalled or on a new phone, still holding the recovery code but not the password.
                    Button(tr("Forgot your password?")) { advance(.forgot) }.buttonStyle(.bordered)
                }
            }
        }
    }

    private func handle(_ outcome: Account.SignInOutcome) {
        if let done = onEntryDone {
            switch outcome {
            case .ready, .restored(error: nil):
                siPassword = ""; done(true); return
            case .noBackupYet(let code):
                // Only an authenticated, confirmed missing copy can start a new backup.
                if !Backup.offByChoice && Account.status.signedIn { Backup.code = code }
                siPassword = ""; done(true); return
            case .restored(error: .some(let error)):
                message = tr(error); isError = true
                restoreProblem = true
                if siPassword.isEmpty { siPassword = fPassword }
                return
            default: break
            }
        }
        switch outcome {
        case .ready:
            message = tr("Signed in."); isError = false; mode = .intro; siPassword = ""; needsCode = false; recoveryInput = ""
        case .restored(let err):
            if let err, err.hasPrefix("That backup was made on an Android phone") {
                // Signed in fine; only the backup's format differs. Not a sign-in failure.
                message = tr("Signed in.") + " " + tr(err); isError = false
            } else if let err { message = tr("Signed in, but your backup couldn't be restored: ") + tr(err); isError = true } else { message = tr("Signed in, and your backup is restored. Close and reopen HolySteps to see everything."); isError = false }
            mode = .intro; siPassword = ""; needsCode = false; recoveryInput = ""
        case .noBackupYet(let code):
            message = ""; isError = false; mode = .intro; siPassword = ""; needsCode = false; recoveryInput = ""
            beginAdopt(code)
        case .needsRecoveryCode:
            needsCode = true; message = ""
        case .failed(let m):
            message = tr(m); isError = true
        }
    }

    @ViewBuilder private var forgotForm: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("Set a new password").font(.hs(14, .bold)).foregroundStyle(HS.text)
                T("Your recovery code is the 24-character code you saved when you turned on backup. It proves the account is yours without us ever seeing your data.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                field("Username", text: $fUsername, autocap: false)
                    .textContentType(.username)
                field("Recovery code (XXXX-XXXX-XXXX-XXXX-XXXX-XXXX)", text: $fCode, autocap: true)
                T(RecoveryText.codeHelp).font(.hs(11)).foregroundStyle(HS.textSecondary)
                    .font(.system(.body, design: .monospaced))
                SecureField(tr("New password"), text: $fPassword).textContentType(.newPassword).textFieldStyle()
                StrengthBar(score: AccountRules.strength(fPassword))
                SecureField(tr("Type it again"), text: $fConfirm).textContentType(.newPassword).textFieldStyle()
                GoldButton(title: busy ? "Setting your new password…" : "Set new password and sign in") {
                    if AccountRules.normalizeUsername(fUsername).isEmpty || fCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || fPassword.isEmpty {
                        message = tr("Fill in your username, recovery code and new password."); isError = true; return
                    }
                    if let p = AccountRules.passwordProblem(fPassword, fUsername) { message = tr(p); isError = true; return }
                    guard fPassword == fConfirm else { message = tr("Type the same password again to confirm it."); isError = true; return }
                    let u = fUsername, c = fCode, p = fPassword
                    run {
                        let outcome = await Account.resetPassword(usernameInput: u, codeInput: c, newPassword: p)
                        if onEntryDone != nil { siUsername = u; handle(outcome); return }
                        switch outcome {
                        case .ready: message = tr("Password reset. You're signed in."); isError = false; mode = .intro; fPassword = ""; fConfirm = ""; fCode = ""
                        case .restored(let err):
                            if let err, !err.hasPrefix("That backup was made on an Android phone") { message = tr("Password reset. You're signed in, but your backup couldn't be restored: ") + tr(err); isError = true }
                            else if let err { message = tr("Password reset. You're signed in.") + " " + tr(err); isError = false }
                            else { message = tr("Password reset. You're signed in, and your backup is restored. Close and reopen HolySteps to see everything."); isError = false }
                            mode = .intro; fPassword = ""; fConfirm = ""; fCode = ""
                        case .noBackupYet(let code): message = tr("Password reset. You're signed in."); isError = false; mode = .intro; fPassword = ""; fConfirm = ""; fCode = ""; beginAdopt(code)
                        case .needsRecoveryCode: message = tr("Something went wrong. Try again."); isError = true
                        case .failed(let m): message = tr(m); isError = true
                        }
                    }
                }.disabled(busy)
                Button(tr("I lost my recovery code too")) { lostCodeForSignIn = false; lostCode = true }.buttonStyle(.bordered)
                T("Your recovery email gets a one-time code, and we fill in your recovery code for you. If you never added a recovery email, sign in on a phone that's still signed in and open Backup & restore to see your code.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }

    // MARK: Signed in

    @ViewBuilder private var signedIn: some View {
        let status = Account.status
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Signed in").font(.hs(14, .bold)).foregroundStyle(HS.text)
                D("@\(status.username ?? "")").font(.hs(16, .semibold)).foregroundStyle(HS.gold)
                T("Your subscription and encrypted backup follow this account to any iPhone you sign in on.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                if Backup.code != nil {
                    D(BackupRunner.statusLine(running: backups.running, lastAt: backups.lastAt)).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                if status.needsReseal {
                    Button(tr("Finish syncing your backup key")) { showReseal = true }.buttonStyle(.bordered)
                }
            }
        }
        RecoveryReminderCard(refresh: recoveryRefresh) { email, autoSend, resume in
            emailSheet = RecoveryEmailRequest(email: email, autoSend: autoSend, resumeCode: resume)
        }
        if changingPassword {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    T("Change password").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    SecureField(tr("Current password"), text: $oldPassword).textFieldStyle()
                    SecureField(tr("New password"), text: $newPassword).textFieldStyle()
                    StrengthBar(score: AccountRules.strength(newPassword))
                    SecureField(tr("Confirm new password"), text: $newConfirm).textFieldStyle()
                    HStack {
                        GoldButton(title: busy ? "Saving…" : "Save") {
                            guard newPassword == newConfirm else { message = tr("Passwords don't match."); isError = true; return }
                            let o = oldPassword, n = newPassword
                            run {
                                if let e = await Account.changePassword(oldPassword: o, newPassword: n) { message = tr(e); isError = true }
                                else { message = tr("Password changed."); isError = false; changingPassword = false; oldPassword = ""; newPassword = ""; newConfirm = "" }
                            }
                        }.disabled(busy)
                        Button(tr("Cancel")) { changingPassword = false; oldPassword = ""; newPassword = ""; newConfirm = "" }.buttonStyle(.bordered)
                    }
                }
            }
        } else {
            Button(tr("Change password")) { changingPassword = true; message = "" }.buttonStyle(.bordered)
        }
        Button(tr("Sign out"), role: .destructive) { confirmSignOut = true }.buttonStyle(.bordered)
    }

    // MARK: No backup yet

    /// The account had no backup: keep this phone's data and back it up, by itself, without a tap (unless the person
    /// turned backup off on this phone). Nothing waits on it: Continue is always there.
    private func beginAdopt(_ code: String) {
        adoptCode = code
        adopt = .waiting
        if !Backup.offByChoice { runAdopt() }
    }

    private func runAdopt() {
        guard let code = adoptCode, adopt != .running else { return }
        adopt = .running
        Task {
            if let e = await Account.adoptThisPhone(code: code) { adopt = .failed(e) } else { adopt = .done }
        }
    }

    @ViewBuilder private var adoptCard: some View {
        GlassCard(glow: HS.readable(0x56B892)) {
            VStack(alignment: .leading, spacing: 8) {
                T("Your account doesn't have a backup yet, so HolySteps will keep what's on this phone and back it up to your account.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                switch adopt {
                case .waiting:
                    T("Backup is off on this phone, so it didn't start by itself.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    GoldButton(title: "Back up this phone") { runAdopt() }
                case .running:
                    T("Backing up this phone…").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T("You can keep using HolySteps: it finishes by itself.").font(.hs(12)).foregroundStyle(HS.textMuted)
                case .done:
                    T("Backed up ✓").font(.hs(15, .semibold)).foregroundStyle(HS.readable(0x56B892))
                    T("This phone is backed up to your account. HolySteps backs it up by itself every hour.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                case .failed(let problem):
                    D(tr(problem)).font(.hs(13)).foregroundStyle(HS.readable(0xF43F5E))
                    GoldButton(title: "Try again") { runAdopt() }
                    T("HolySteps also tries again by itself every hour.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Button(tr("Continue")) { adoptCode = nil; dismiss() }.buttonStyle(.bordered)
            }
        }
    }

    // MARK: Helpers

    @ViewBuilder private func field(_ placeholder: String, text: Binding<String>, autocap: Bool) -> some View {
        TextField(tr(placeholder), text: text)
            .textInputAutocapitalization(autocap ? .characters : .never)
            .autocorrectionDisabled()
            .textFieldStyle()
    }

    private func run(_ f: @escaping () async -> Void) { busy = true; Task { await f(); busy = false } }
}

private extension View {
    func textFieldStyle() -> some View { self.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(HS.cardFill)) }
}

private struct StrengthBar: View {
    let score: Int   // 0...4
    var body: some View {
        let (label, color): (String, UInt32) = score <= 1 ? ("Weak", 0xF43F5E) : score == 2 ? ("Okay", 0xF59E0B) : score == 3 ? ("Strong", 0x56B892) : ("Very strong", 0x56B892)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(i < score ? HS.readable(color) : HS.cardFill).frame(height: 4)
                }
            }
            T(label).font(.hs(10)).foregroundStyle(HS.readable(color))
        }
    }
}
