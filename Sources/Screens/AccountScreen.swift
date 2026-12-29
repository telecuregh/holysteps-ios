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
    @State private var revealPassword = false
    init(startWithSignIn: Bool = false, onEntryDone: ((Bool) -> Void)? = nil) {
        self.onEntryDone = onEntryDone
        _mode = State(initialValue: startWithSignIn ? .signIn : .intro)
    }
    @State private var busy = false
    @State private var attempt: UUID?
    @State private var passwordTask: Task<Void,Never>?
    @State private var authenticated = false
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
    @State private var lockPassword = ""
    @State private var confirmSignOut = false
    @State private var resealPassword = ""
    @State private var showReseal = false

    // Recovery email (after sign-up, and the reminder until it's confirmed)
    @State private var emailSheet: RecoveryEmailRequest?
    @State private var lostCode = false
    @State private var lostCodeForSignIn = false
    @State private var recoveryRefresh = 0

    // The age gate records the band before showing its teen welcome. Keep that welcome
    // visible until completion, with consent and every account view behind TeenGuard.
    var body: some View {
        if let pending, checkingAge {
            AgeGateView { advance(pending) }
        } else {
            TeenGuard(screen: "AccountScreen") { teenGuardedBody }
        }
    }

    @ViewBuilder private var teenGuardedBody: some View {
        if let pending {
            ConsentGateView {
                Legal.accept()
                advance(pending)
            }
        } else {
            accountForm
        }
    }

    // Hold the action in memory until this device has completed the required checks.
    private func advance(_ action: Mode) {
        checkingAge = false
        guard !TeenProfile.isTeen, !AgeGate.blocked else {
            pending = nil
            cUsername = ""; cPassword = ""; cConfirm = ""; cAgreed = false
            siUsername = ""; siPassword = ""; revealPassword = false
            onEntryDone?(false)
            return
        }
        let returning = action == .signIn && PhoneProfiles.returningAdult(siUsername)
        let askAge = AgeGate.needsCheck && !returning
        // For a returning local profile, finishEntry checks terms after authentication and restore.
        if onEntryDone != nil && (askAge || (!returning && !Legal.accepted)) {
            checkingAge = askAge
            pending = action
            return
        }
        pending = nil
        message = ""
        switch action {
        case .signIn:
            let u = siUsername, p = siPassword
            revealPassword = false
            startLogin(u, p)
        case .intro: siPassword = ""; onEntryDone?(false)
        case .forgot: siPassword = ""; fUsername = siUsername; mode = .forgot
        case .create: beginRegistration()
        }
    }

    @MainActor private func stopLogin(timedOut: Bool) {
        guard attempt != nil, !authenticated else { return }
        attempt = nil
        passwordTask?.cancel()
        passwordTask = nil
        busy = false
        isError = timedOut
        message = timedOut ? "Sign-in timed out. Please try again." : ""
    }

    @MainActor private func startLogin(_ username: String, _ password: String) {
        guard !busy else { return }
        let id = UUID()
        attempt = id
        busy = true
        authenticated = false
        passwordTask = Task { @MainActor in
            let timeout = Task { @MainActor in
                do { try await Task.sleep(nanoseconds: 18_000_000_000) } catch { return }
                if attempt == id { stopLogin(timedOut: true) }
            }
            defer { timeout.cancel() }
            let outcome = await Account.signIn(usernameInput: username, password: password) {
                if attempt == id { authenticated = true }
            }
            guard attempt == id, !Task.isCancelled else { return }
            attempt = nil
            passwordTask = nil
            busy = false
            authenticated = false
            handle(outcome)
        }
    }

    @Environment(\.dynamicTypeSize) private var accountTypeSize
    private enum LoginFocus { case username, password }
    @FocusState private var loginFocus: LoginFocus?

    private func brandHeader(wide: Bool, compact: Bool) -> some View {
        let size: CGFloat = wide ? 148 : (compact ? 60 : 98)
        return VStack(spacing: wide ? 18 : 10) {
            Image("brand_logo").resizable().scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: HS.gold.opacity(0.18), radius: 18, y: 6)
                .accessibilityHidden(true)
            Text(verbatim: "HolySteps").font(.hs(wide ? 42 : 32, .bold))
                .foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
        }.frame(maxWidth: .infinity)
    }

    private var accountContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if attempt != nil {
                signInForm.disabled(true)
                if authenticated {
                    T("Opening your profile…")
                } else {
                    Button(tr("Cancel sign-in")) { stopLogin(timedOut: false) }.buttonStyle(.bordered)
                }
            } else if busy && mode == .create {
                createForm.disabled(true)
            } else if busy && (onEntryDone != nil || mode == .signIn || mode == .forgot) {
                ProgressView().frame(maxWidth: .infinity)
            } else if Account.status.signedIn {
                signedIn
            } else {
                notSignedIn
            }
            if !message.isEmpty {
                D(message).font(.hs(13)).foregroundStyle(isError ? HS.readable(0xF43F5E) : HS.readable(0x56B892))
            }
        }
    }

    private var accountForm: some View {
        ZStack {
            HSBackground()
            GeometryReader { geo in
                let wide = geo.size.width >= 820 && !accountTypeSize.isAccessibilitySize
                ScrollView {
                    if onEntryDone != nil {
                        let layout = wide ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(spacing: 24))
                        layout {
                            brandHeader(wide: wide, compact: geo.size.height < 670 || mode != .signIn)
                                .frame(maxWidth: wide ? 330 : 460)
                            accountContent.frame(maxWidth: 460)
                        }
                        .padding(.horizontal, wide ? 40 : 20)
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            T("🔑 Account").font(.hs(24)).foregroundStyle(HS.text)
                            accountContent
                        }.padding(20)
                    }
                }.scrollDismissesKeyboard(.interactively)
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
            if Account.needsProfilePassword {
                SecureField(tr("Account password"), text: $lockPassword)
            }
            Button(tr("Sign out"), role: .destructive) {
                let password = lockPassword
                lockPassword = ""
                run {
                    if let reason = await Account.saveAndSignOut(password: password) {
                        message = tr(reason)
                        isError = true
                    }
                }
            }
            Button(tr("Cancel"), role: .cancel) { lockPassword = "" }
        } message: { T("Your encrypted profile stays on this phone. Close and reopen HolySteps to switch accounts. Uninstalling removes saved profiles.") }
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
                Button { siPassword = ""; message = ""; mode = .create } label: {
                    T("Sign up").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .overlay(Capsule().stroke(HS.gold.opacity(0.65), lineWidth: 1))
                }.buttonStyle(.plain)
                Button(tr("Continue without an account")) { advance(.intro) }.foregroundStyle(HS.textSecondary).frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Button(tr("Back to sign in")) { cUsername = ""; cPassword = ""; cConfirm = ""; cAgreed = false; mode = .signIn; message = ""; needsCode = false; recoveryInput = "" }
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
        advance(.create)
    }

    private func beginRegistration() {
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
            message = tr("Account created. Your profile is saved on this phone.")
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
                    loginFields
                }
            }
        }
    }

    private func submitLogin() {
        guard !busy else { return }
        guard !AccountRules.normalizeUsername(siUsername).isEmpty, !siPassword.isEmpty else {
            message = tr("Enter your username and password.")
            isError = true
            return
        }
        loginFocus = nil
        advance(.signIn)
    }

    private var loginFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            T("Sign in").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            HStack(spacing: 12) {
                Image(systemName: "person").foregroundStyle(HS.textSecondary).accessibilityHidden(true)
                TextField(tr("Username"), text: $siUsername)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .textContentType(.username).focused($loginFocus, equals: .username)
                    .submitLabel(.next).onSubmit { loginFocus = .password }
            }.loginSurface(active: loginFocus == .username)
            HStack(spacing: 12) {
                Image(systemName: "lock").foregroundStyle(HS.textSecondary).accessibilityHidden(true)
                Group {
                    if revealPassword { TextField(tr("Password"), text: $siPassword) }
                    else { SecureField(tr("Password"), text: $siPassword) }
                }.textInputAutocapitalization(.never).autocorrectionDisabled()
                    .textContentType(.password).focused($loginFocus, equals: .password)
                    .submitLabel(.go).onSubmit(submitLogin)
                Button {
                    let editing = loginFocus == .password
                    revealPassword.toggle()
                    if editing { DispatchQueue.main.async { loginFocus = .password } }
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .foregroundStyle(HS.textSecondary).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel(tr(revealPassword ? "Hide password" : "Show password"))
            }.loginSurface(active: loginFocus == .password)
            Button(tr("Forgot your password?")) { advance(.forgot) }
                .font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
            GoldButton(title: busy ? "Signing in…" : "Sign in", action: submitLogin).disabled(busy)
        }.padding(.vertical, 4)
    }

    private func handle(_ outcome: Account.SignInOutcome) {
        switch outcome {
        case .failed(let reason):
            message = tr(reason); isError = true; return
        case .needsRecoveryCode:
            needsCode = true; message = ""; return
        case .ready, .restored, .noBackupYet:
            break
        }
        guard Account.status.signedIn else {
            message = tr("Sign in again first."); isError = true; return
        }
        // Only a confirmed missing copy can start a new backup. Failed reads never
        // adopt this phone or replace an existing encrypted copy.
        if case .noBackupYet(let code) = outcome, !Backup.offByChoice {
            Backup.code = code
        }
        Account.recordRestore(outcome)
        siPassword = ""; fPassword = ""; fConfirm = ""; fCode = ""; recoveryInput = ""
        needsCode = false
        PlanClaim.shared.clearObsoleteClaim()
        let owner = ServerAccount.shared.uid
        if let owner, let name = Account.username, Account.status.signedIn {
            PhoneProfiles.restoreAge(name: name, uid: owner)
        }
        if let done = onEntryDone { done(true) }
        else { NotificationCenter.default.post(name: .existingAccountOpened, object: nil) }
        Task { @MainActor in
            guard let owner, ServerAccount.shared.uid == owner, Account.status.signedIn else { return }
            await AccountPass.refresh(force: true)
            guard ServerAccount.shared.uid == owner, Account.status.signedIn else { return }
            await AccountStore.shared.refreshAccount()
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
                        handle(outcome)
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
                T("Your subscription follows your account. Saved profiles stay on this device.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                if Backup.code != nil {
                    D(BackupRunner.statusLine(running: backups.running, lastAt: backups.lastAt)).font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                if status.needsReseal, Backup.code != nil {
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
    // MARK: Helpers

    @ViewBuilder private func field(_ placeholder: String, text: Binding<String>, autocap: Bool) -> some View {
        TextField(tr(placeholder), text: text)
            .textInputAutocapitalization(autocap ? .characters : .never)
            .autocorrectionDisabled()
            .textFieldStyle()
    }

    private func run(_ f: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            await f()
        }
    }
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

private extension View {
    func loginSurface(active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return self.foregroundStyle(HS.text).tint(HS.gold)
            .padding(.leading, 16).padding(.trailing, 8)
            .frame(minHeight: 54)
            .background(shape.fill(HS.cardFill))
            .overlay(shape.stroke(active ? HS.gold : HS.textSecondary.opacity(0.28), lineWidth: active ? 1.5 : 1))
    }
}
