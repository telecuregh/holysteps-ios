import Foundation
import CryptoKit
import CommonCrypto

/// A HolySteps account: a username and password that bring everything — and your subscription — back on a new
/// iPhone, while HolySteps still can't read any of it. Mirrors Android's AccountRules/Account (data/Account.kt):
/// a zero-knowledge login, the same idea Bitwarden, 1Password and Proton use.
///
///  - The person picks a username and password. No email, phone number or name.
///  - On the phone the password goes through PBKDF2-SHA256 (600,000 rounds, OWASP 2023) with the username as salt
///    and splits into two keys. One becomes the Firebase sign-in password ("hs1.…"), so Google and HolySteps only
///    ever see a value that can't be turned back into the password. The other seals the person's recovery code —
///    the same code this app's existing encrypted Backup (Backup.swift) already uses.
///  - The sealed recovery code is kept on our server for the signed-in owner (GET/PUT /account/key). A new iPhone
///    signs in, opens it with the password, and restores the encrypted backup through the existing Backup.restore.
///    We never hold anything that opens the data.
///  - Forgot password: the recovery code proves who you are and sets a new password; nothing readable changes hands.
///
/// HolySteps' server already speaks this exact protocol for Android, so an account created here (or on Android)
/// resolves to the same Firebase user and the same /account/key record from either platform — only the *contents*
/// of a device's own backup stay platform-specific (see Backup.swift's own note on that).
enum AccountRules {
    static let emailDomain = "id.holysteps.org"
    static let iterations = 600_000
    static let passwordMin = 10
    static let passwordMax = 128

    private static let usernamePattern = try! NSRegularExpression(pattern: "^[a-z0-9](?:[a-z0-9._-]{1,22})[a-z0-9]$")
    private static let reserved: Set<String> = [
        "admin", "administrator", "holysteps", "support", "help", "root", "system", "official",
        "moderator", "staff", "team", "security", "billing", "privacy", "null", "undefined", "anonymous",
    ]
    // The most common passwords in breach lists that are 10 characters or longer.
    private static let common: Set<String> = [
        "1234567890", "0987654321", "qwertyuiop", "password12", "password123", "password1234",
        "1q2w3e4r5t", "1qaz2wsx3edc", "qwerty1234", "qwerty12345", "iloveyou12", "iloveyou123", "abcdefghij", "abc1234567",
        "1111111111", "0000000000", "1234512345", "princess12", "sunshine12", "football12", "jesuslovesme", "jesusislord",
        "blessed123", "godisgood1", "godisgood123", "faithfulgod", "holysteps1", "holysteps123", "letmein123", "welcome123",
    ]

    static func normalizeUsername(_ input: String) -> String { input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    /// Nil when the username is fine, otherwise what to fix.
    static func usernameProblem(_ input: String) -> String? {
        let u = normalizeUsername(input)
        if u.count < 3 { return "Use at least 3 characters." }
        if u.count > 24 { return "Use 24 characters or fewer." }
        let range = NSRange(u.startIndex..<u.endIndex, in: u)
        if usernamePattern.firstMatch(in: u, range: range) == nil {
            return "Use letters, numbers, dots, dashes or underscores, starting and ending with a letter or number."
        }
        if reserved.contains(u) { return "That username isn't available." }
        return nil
    }

    /// Nil when the password is fine. Length over composition rules, as NIST SP 800-63B recommends.
    static func passwordProblem(_ password: String, _ username: String) -> String? {
        let lower = password.lowercased()
        let u = normalizeUsername(username)
        if password.count < passwordMin { return "Use at least 10 characters. A short phrase is easiest to remember." }
        if password.count > passwordMax { return "Use 128 characters or fewer." }
        if Set(password).count < 4 { return "Use a mix of different characters." }
        if common.contains(lower) { return "That password is too common. Try a short phrase only you would know." }
        if u.count >= 3 && lower.contains(u) { return "Don't include your username in your password." }
        return nil
    }

    /// 0 to 4, for the strength bar.
    static func strength(_ password: String) -> Int {
        guard !password.isEmpty else { return 0 }
        var classes = 0
        if password.range(of: "[a-z]", options: .regularExpression) != nil { classes += 1 }
        if password.range(of: "[A-Z]", options: .regularExpression) != nil { classes += 1 }
        if password.range(of: "[0-9]", options: .regularExpression) != nil { classes += 1 }
        if password.range(of: "[^A-Za-z0-9]", options: .regularExpression) != nil { classes += 1 }
        var score = password.count >= 20 ? 4 : password.count >= 14 ? 3 : password.count >= passwordMin ? 2 : password.count >= 6 ? 1 : 0
        if classes >= 3 { score += 1 }
        return min(max(score, 0), 4)
    }

    static func email(_ username: String) -> String { "\(normalizeUsername(username))@\(emailDomain)" }

    struct Derived { let signInPassword: String; let wrapKey: SymmetricKey }

    /// Slow on purpose (about a second): call this off the main thread (see Task.detached at every call site below).
    static func derive(username: String, password: String, iterations: Int = AccountRules.iterations) -> Derived {
        var master = [UInt8](repeating: 0, count: 64)
        let salt = Array("HolySteps account v1|\(normalizeUsername(username))".utf8)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.utf8.count, salt, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &master, 64)
        let authKey = SymmetricKey(data: Data(master[0..<32]))
        let wrapSeed = SymmetricKey(data: Data(master[32..<64]))
        let auth = HMAC<SHA256>.authenticationCode(for: Data("holysteps-account-signin".utf8), using: authKey)
        let wrap = HMAC<SHA256>.authenticationCode(for: Data("holysteps-account-wrap".utf8), using: wrapSeed)
        let b64 = Data(auth).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        for i in master.indices { master[i] = 0 }
        return Derived(signInPassword: "hs1.\(b64)", wrapKey: SymmetricKey(data: Data(wrap)))
    }

    private static func context(_ username: String) -> String { "holysteps-account-v1:\(normalizeUsername(username))" }

    static func sealCode(wrapKey: SymmetricKey, username: String, recoveryCode: String) -> Data? {
        Backup.seal(wrapKey, Data(recoveryCode.utf8), context: context(username))
    }
    static func openCode(wrapKey: SymmetricKey, username: String, sealed: Data) -> String? {
        guard let plain = Backup.open(wrapKey, sealed, context: context(username)), let s = String(data: plain, encoding: .utf8) else { return nil }
        return Backup.normalize(s)
    }

    /// What proves the recovery code to the server for a password reset (the server keeps only its SHA-256).
    static func resetProof(_ recoveryCode: String) -> String {
        hex(Data(HMAC<SHA256>.authenticationCode(for: Data("holysteps-account-reset".utf8), using: Backup.keys(recoveryCode).key)))
    }
    static func codeFingerprint(_ recoveryCode: String) -> String {
        hex(Data(SHA256.hash(data: Data("holysteps-code|\(recoveryCode)".utf8))))
    }
    private static func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
}

/// The account on this phone, built on AccountStore's existing anonymous identity (so plans, groups and consents
/// stay when it becomes a real account) and the existing encrypted Backup. Mirrors Android's `object Account`
/// (data/Account.kt) — see AccountRules's doc comment above for the protocol both platforms share.
///
@MainActor
enum Account {
    struct Status {
        var username: String?
        var signedIn: Bool
        /// The recovery code changed since it was last sealed and uploaded (backup turned off/on, or a different
        /// backup restored): the account needs its password once more to re-seal the new one (reseal(password:)).
        var needsReseal: Bool
        var sessionEnded: Bool { username != nil && !signedIn }
    }

    enum SignInOutcome {
        case ready
        /// We attempted to bring back the account's existing backup (Backup.restore); nil means it worked.
        case restored(error: String?)
        /// The account has no backup yet: this phone's own data becomes it (adoptThisPhone(code:)).
        case noBackupYet(code: String)
        /// The saved key couldn't be opened with this password (an upload that never reached the server from
        /// another phone): the recovery code finishes signing in and re-seals it (finishWithRecoveryCode).
        case needsRecoveryCode
        case failed(String)

        func retryOwner(_ uid: String?) -> String? {
            guard case .restored(.some(_)) = self else { return nil }
            return uid
        }
    }

    private static let userKey = "usernameAccountName"
    private static let uidKey = "usernameAccountUid"
    private static let codeFpKey = "usernameAccountCodeFp"
    private static let pendingKey = "usernameAccountPending"   // Keychain: a sealed-key upload that hasn't reached the server yet
    /// Signed in to an account made before (not one made just now on this phone). A usernameAccount… key, so a restore
    /// keeps it and no backup carries it (Backup.isDeviceKey).
    private static let existingKey = "usernameAccountExisting"

    static var username: String? { UserDefaults.hs.string(forKey: userKey) }

    /// Signed in on this phone to an account that existed before, so setup's questions aren't asked again
    /// (ExistingAccountSetup). Android's Account.signedInToExisting.
    static var signedInToExisting: Bool { UserDefaults.hs.bool(forKey: existingKey) }

    static var status: Status {
        let user = username
        let ownerUid = UserDefaults.hs.string(forKey: uidKey)
        let signedIn = user != nil && ownerUid != nil && ServerAccount.shared.uid == ownerUid
        let fp = UserDefaults.hs.string(forKey: codeFpKey)
        let code = Backup.code
        return Status(username: user, signedIn: signedIn,
                      needsReseal: signedIn && fp != nil && (code == nil || AccountRules.codeFingerprint(code!) != fp))
    }

    static let offline = "You're offline. Everything on this phone still works; connect to the internet to do this."
    static let wrong = "That username or password isn't right."
    static let badCode = "That isn't a complete recovery code. It has 24 letters and numbers. Dashes and spaces are optional."

    // MARK: Create

    /// [newCode] is used only if backup isn't on yet (the screen shows it first so it can be written down).
    static func create(usernameInput: String, password: String, newCode: String?) async -> String? {
        let username = AccountRules.normalizeUsername(usernameInput)
        if let owner = Account.username, owner != username { return "Sign out of the current profile before switching accounts." }
        if Account.username == nil && UserDefaults.hs.bool(forKey: "onboarded") && Backup.code != nil {
            return "Sign in to the previous profile and sign out first."
        }
        if let p = AccountRules.usernameProblem(username) { return p }
        if let p = AccountRules.passwordProblem(password, username) { return p }
        if Account.status.signedIn { return "This phone is already signed in to an account." }
        // Check the recovery key before registration. Do not block setup on a folder provider.
        let code: String
        if let existing = Backup.code {
            code = existing
        } else {
            guard let c = newCode.flatMap(Backup.normalize) else { return "Turn on backup first." }
            Backup.code = c
            guard Backup.code == c else { return "Unlock this phone and try again." }
            code = c
        }
        let d = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: password) }.value
        guard var idToken = await AccountStore.shared.serverToken() else { return offline }
        // Only an anonymous identity can be upgraded into a new username account.
        // Start a fresh anonymous identity first, as Android requires an anonymous user before linking.
        if !isAnonymous(idToken) {
            await AccountStore.shared.signUp()
            guard let fresh = await AccountStore.shared.token(), isAnonymous(fresh) else { return offline }
            idToken = fresh
        }
        guard let url = AccountStore.shared.endpoint("https://identitytoolkit.googleapis.com/v1/accounts:update") else {
            return "This build isn't connected to HolySteps accounts."
        }
        let body: [String: Any] = ["idToken": idToken, "email": AccountRules.email(username), "password": d.signInPassword, "returnSecureToken": true]
        guard let (data, resp) = try? await loginSession.data(for: AccountStore.shared.request(url, json: body)) else {
            return "Couldn’t confirm registration. Try signing in with the username you chose before creating another account."
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200, let newIdToken = obj?["idToken"] as? String, let refresh = obj?["refreshToken"] as? String, let localId = obj?["localId"] as? String else {
            let msg = (obj?["error"] as? [String: Any])?["message"] as? String ?? ""
            return msg == "EMAIL_EXISTS" ? "That username is taken. Try another." : toolkitProblem(msg, status)
        }
        AccountStore.shared.adoptIdentity(uid: localId, idToken: newIdToken, refreshToken: refresh, expiresIn: obj?["expiresIn"] as? String)
        AppTelemetry.signedIn(method: "password", signup: true)
        UserDefaults.hs.set(false, forKey: existingKey)   // a new account: setup still asks its questions
        remember(username: username, uid: localId, code: code, wrapKey: d.wrapKey)
        // The pending wrapped key is already persisted for retry. A store or file provider
        // that never answers must not prevent a registered user from entering the app.
        Task { @MainActor in
            guard ownsBackup(code), ServerAccount.shared.uid == localId else { return }
            await uploadPendingKey()
            guard ownsBackup(code), ServerAccount.shared.uid == localId else { return }
            _ = await Backup.backUpNow()
        }
        return nil
    }

    // MARK: Sign in

    static func signIn(usernameInput: String, password: String, authenticated: () -> Void = {}) async -> SignInOutcome {
        let username = AccountRules.normalizeUsername(usernameInput)
        if let owner = Account.username, owner != username { return .failed("Sign out of the current profile before switching accounts.") }
        guard AccountRules.usernameProblem(username) == nil, !password.isEmpty else { return .failed(wrong) }
        let d = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: password) }.value
        guard !Task.isCancelled else { return .failed(offline) }
        switch await signInWithToolkit(email: AccountRules.email(username), signInPassword: d.signInPassword) {
        case .failed(let m): return .failed(m)
        case .success(let uid):
            authenticated()
            AppTelemetry.signedIn(method: "password")
            UserDefaults.hs.set(true, forKey: existingKey)
            return await afterSignedIn(username: username, uid: uid, d: d)
        }
    }

    /// The saved key couldn't be opened (an old key, or none yet): the recovery code finishes signing in and re-seals it.
    static func finishWithRecoveryCode(usernameInput: String, password: String, codeInput: String) async -> SignInOutcome {
        let username = AccountRules.normalizeUsername(usernameInput)
        guard let code = Backup.normalize(codeInput) else { return .failed(badCode) }
        if UserDefaults.hs.bool(forKey: "onboarded") && Backup.code != code {
            return .failed("Sign out of this profile before restoring another one.")
        }
        guard let uid = ServerAccount.shared.uid else { return .failed("Sign in again first.") }
        let d = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: password) }.value
        // Is it really this account's code? Its backup answers to it (or the account has none yet).
        let err = await Backup.restore(code, owner: uid)
        if let err, !err.hasPrefix("No backup found") { return .failed(err) }
        remember(username: username, uid: uid, code: code, wrapKey: d.wrapKey)
        Task { @MainActor in
            guard ServerAccount.shared.uid == uid else { return }
            await uploadPendingKey()
        }
        return err == nil ? .restored(error: nil) : .noBackupYet(code: code)
    }

    /// Keeps this phone's data and makes it the account's backup (the account had none): backup is on with the
    /// account's code from here on, and runs by itself every hour. Nil when it's backed up, otherwise the problem.
    static func adoptThisPhone(code: String) async -> String? {
        Backup.code = code
        if await Backup.backUpNow() { return nil }
        return UserDefaults.hs.string(forKey: "lastBackupError") ?? "Backup failed. Try again."
    }

    private static func afterSignedIn(username: String, uid: String, d: AccountRules.Derived) async -> SignInOutcome {
        guard let url = URL(string: "\(Backup.api)/account/key") else { return .failed("Something went wrong. Try again.") }
        var r = URLRequest(url: url, timeoutInterval: 12); r.httpMethod = "GET"
        guard let tok = await AccountStore.shared.token() else { return .failed(offline) }
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await loginSession.data(for: r) else { return .failed("Couldn’t open your account. Please try signing in again.") }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        var code: String?
        if status == 200, let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let b64 = obj["wrapped"] as? String, let sealed = Data(base64Encoded: b64) {
            code = AccountRules.openCode(wrapKey: d.wrapKey, username: username, sealed: sealed)
        } else if status != 404 {
            if status == 429 { return .failed("Too many tries from this network. Wait a few minutes and try again.") }
            if status == 401 || status == 403 { return .failed("Your sign-in didn't go through: check your username and password, or your session expired. Sign in again.") }
            let msg = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
            return .failed(msg ?? "Signed in, but couldn't reach your saved key (\(status)). Try again in a moment.")
        }
        // Older versions left unowned entries on sign-out. Never attach them to a different login.
        if Account.username == nil && UserDefaults.hs.bool(forKey: "onboarded") &&
            (Backup.code == nil || Backup.code != code) {
            ServerAccount.shared.forget()
            return .failed("This phone still has a previous profile. Sign in as its owner and sign out securely first.")
        }
        guard let code else { return .needsRecoveryCode }
        guard ServerAccount.shared.uid == uid else { return .failed("Sign in again first.") }
        remember(username: username, uid: uid, code: code, wrapKey: nil)
        // Refresh paid access after routing. StoreKit can wait indefinitely for the store.
        // Only use pre-migration backups on a device without this account's local copy.
        if Backup.code == code { return .ready }
        if let local = PhoneProfiles.read(uid: uid, code: code) {
            guard ServerAccount.shared.uid == uid else { return .failed(wrong) }
            switch local {
            case .failed(let reason):
                signOut()
                return .failed(reason)
            case .found(let copy):
                await Backup.apply(copy, signingIn: true)
                guard ServerAccount.shared.uid == uid else { return .failed(wrong) }
                if !AgeGate.blocked && !TeenProfile.isTeen &&
                    PhoneProfiles.hasCurrentTerms(copy, uid: uid) {
                    Legal.accept()
                }
                return .restored(error: nil)
            }
        }
        return await restoreRemote(code: code, uid: uid)
    }

    nonisolated static let retryKey = "usernameAccountRestoreRetry"

    static func recordRestore(_ outcome: SignInOutcome) {
        let error: String?
        switch outcome {
        case .restored(let reason): error = reason
        case .ready, .noBackupYet:
            guard UserDefaults.hs.string(forKey: retryKey) != nil else { return }
            error = nil
        default: return
        }
        UserDefaults.hs.set(outcome.retryOwner(ServerAccount.shared.uid), forKey: retryKey)
        UserDefaults.hs.set(error, forKey: "lastBackupError")
        BackupRunner.shared.reload()
    }

    private static var retrying = false

    static func retryRestore(owner: String) async -> Bool {
        guard !retrying, owner == ServerAccount.shared.uid,
              owner == UserDefaults.hs.string(forKey: retryKey),
              let code = profileCode else { return false }
        retrying = true
        defer { retrying = false }
        let result = await restoreRemote(code: code, uid: owner)
        guard owner == ServerAccount.shared.uid, status.signedIn else { return false }
        recordRestore(result)
        switch result {
        case .restored(nil), .ready:
            NotificationCenter.default.post(name: .existingAccountOpened, object: nil)
            return true
        case .noBackupYet:
            if !Backup.offByChoice { Backup.code = code }
            return true
        default: return false
        }
    }

    private static func restoreRemote(code: String, uid: String) async -> SignInOutcome {
        // Limit optional migration reads only. Never time out or abandon an in-progress local write.
        let migration = Task { @MainActor in
            let web = await fetchWebVault(code)
            guard !Task.isCancelled, ServerAccount.shared.uid == uid else {
                return (web, Backup.Fetch.failed("Could not load saved data. Try again."))
            }
            return (web, await Backup.fetch(code, owner: uid))
        }
        let deadline = Task {
            do { try await Task.sleep(nanoseconds: 12_000_000_000) } catch { return }
            migration.cancel()
        }
        let (web, result) = await migration.value
        deadline.cancel()
        guard ServerAccount.shared.uid == uid else { return .failed("Sign in again first.") }
        let err: String?
        switch result {
        case .found(let copy):
            await Backup.apply(copy, signingIn: true)
            err = nil
        case .failed(let reason):
            err = reason
        }
        guard uid == ServerAccount.shared.uid else { return .failed("Sign in again first.") }
        // A usable web profile is independent of the phone snapshot's format.
        if let web { WebBackupMerge.merge(web) }
        if let err, !err.hasPrefix("No backup found") { return .restored(error: err) }
        if err != nil && web != nil { Backup.code = code; return .ready }
        return err == nil ? .restored(error: nil) : (err!.hasPrefix("No backup found") ? .noBackupYet(code: code) : .restored(error: err))
    }

    /// Downloads and decrypts the browser's encrypted vault. A missing/temporary web copy is not a sign-in failure;
    /// the normal phone-backup path remains authoritative for phone-only data.
    private static func fetchWebVault(_ code: String) async -> [String: Any]? {
        guard let url = URL(string: "\(Backup.api)/web-vault"), let tok = await AccountStore.shared.token() else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 12); r.httpMethod = "GET"
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let k = Backup.keys(code)
        guard let plain = Backup.open(k.key, data, context: "holysteps-web-v1"),
              let json = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              json["platform"] as? String == "web" else { return nil }
        if let model = json["model"] as? [String: Any] { return model }
        guard json["walks"] is [Any], json["steps"] is [String: Any] else { return nil }
        return json
    }

    // MARK: Forgot password

    static func resetPassword(usernameInput: String, codeInput: String, newPassword: String) async -> SignInOutcome {
        let username = AccountRules.normalizeUsername(usernameInput)
        if let owner = Account.username, owner != username { return .failed("Sign out of the current profile before switching accounts.") }
        if AccountRules.usernameProblem(username) != nil { return .failed("Check your username.") }
        guard let code = Backup.normalize(codeInput) else { return .failed(badCode) }
        if UserDefaults.hs.bool(forKey: "onboarded") && Backup.code != code {
            return .failed("Sign out of this profile before restoring another one.")
        }
        if let p = AccountRules.passwordProblem(newPassword, username) { return .failed(p) }
        let d = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: newPassword) }.value
        guard let url = URL(string: "\(Backup.api)/account/reset") else { return .failed("Something went wrong. Try again.") }
        // The server only answers a signed-in app (any identity: on a fresh install, this phone's new anonymous one).
        guard let tok = await AccountStore.shared.serverToken() else { return .failed(offline) }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = ["username": username, "reset": AccountRules.resetProof(code), "password": d.signInPassword]
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: r) else { return .failed(offline) }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
            if status == 429 { return .failed(msg ?? "Too many tries from this network. Wait a few minutes and try again.") }
            if status == 401 { return .failed("Couldn't connect to HolySteps. Close the app, open it again and try once more.") }
            return .failed(msg ?? "Something went wrong (\(status)). Try again.")
        }
        switch await signInWithToolkit(email: AccountRules.email(username), signInPassword: d.signInPassword) {
        case .failed(let m): return .failed(m)
        case .success(let uid):
            AppTelemetry.signedIn(method: "password")
            UserDefaults.hs.set(true, forKey: existingKey)
            // The key saved on the server was sealed with the OLD password, so it can't be opened now: we already
            // hold the code (it just proved the account is ours), so re-seal it with the new password and restore
            // with it, the same as Android. (afterSignedIn here would always end in "needs recovery code".)
            remember(username: username, uid: uid, code: code, wrapKey: d.wrapKey)
            await uploadPendingKey()
            await AccountStore.shared.refreshAccount()
            if Backup.code == code { return .ready }
            let err = await Backup.restore(code, owner: uid)
            return err == nil ? .restored(error: nil) : (err!.hasPrefix("No backup found") ? .noBackupYet(code: code) : .restored(error: err))
        }
    }

    // MARK: Signed in

    static func changePassword(oldPassword: String, newPassword: String) async -> String? {
        guard let username, let uid = ServerAccount.shared.uid, uid == UserDefaults.hs.string(forKey: uidKey) else { return "You're not signed in." }
        if let p = AccountRules.passwordProblem(newPassword, username) { return p }
        if newPassword == oldPassword { return "Choose a password you haven't used here." }
        guard let code = Backup.code else { return "Turn backup on again first." }
        let old = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: oldPassword) }.value
        let new = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: newPassword) }.value
        if case .failed = await signInWithToolkit(email: AccountRules.email(username), signInPassword: old.signInPassword) {
            return "Your current password isn't right."
        }
        // signInWithToolkit just adopted a fresh idToken for this same identity — reuse it rather than refreshing again.
        guard let tok = await AccountStore.shared.token() else { return offline }
        guard let url = AccountStore.shared.endpoint("https://identitytoolkit.googleapis.com/v1/accounts:update") else { return "Something went wrong. Try again." }
        let body: [String: Any] = ["idToken": tok, "password": new.signInPassword, "returnSecureToken": true]
        guard let (data, resp) = try? await URLSession.shared.data(for: AccountStore.shared.request(url, json: body)) else { return offline }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = j["idToken"] as? String, let refresh = j["refreshToken"] as? String else {
            return "Something went wrong. Try again."
        }
        AccountStore.shared.adoptIdentity(uid: uid, idToken: idToken, refreshToken: refresh, expiresIn: j["expiresIn"] as? String)
        remember(username: username, uid: uid, code: code, wrapKey: new.wrapKey)
        await uploadPendingKey()
        return nil
    }

    /// After the recovery code changed (backup turned off and on, or a different backup restored): re-seals the new code.
    static func reseal(password: String) async -> String? {
        guard let username else { return "You're not signed in." }
        guard let code = Backup.code else { return "Turn backup on first." }
        let d = await Task.detached(priority: .userInitiated) { AccountRules.derive(username: username, password: password) }.value
        switch await signInWithToolkit(email: AccountRules.email(username), signInPassword: d.signInPassword) {
        case .failed: return "That password isn't right."
        case .success(let uid):
            remember(username: username, uid: uid, code: code, wrapKey: d.wrapKey)
            await uploadPendingKey()
            return nil
        }
    }

    // Separate from optional backups. The caller must still verify the live session and fingerprint.
    nonisolated static let profileKey = "signedInProfileKeyV1"

    static func matchingProfileCode(_ local: String?, backup: String?, fingerprint: String?) -> String? {
        guard let fingerprint else { return nil }
        return [local, backup].compactMap { $0 }.first {
            Backup.normalize($0) == $0 && AccountRules.codeFingerprint($0) == fingerprint
        }
    }

    private static var profileCode: String? {
        guard status.signedIn else { return nil }
        return matchingProfileCode(Keychain.get(profileKey), backup: Backup.code,
                                   fingerprint: UserDefaults.hs.string(forKey: codeFpKey))
    }

    static var needsProfilePassword: Bool { status.signedIn && profileCode == nil }

    static func saveAndSignOut(password: String = "") async -> String? {
        let changed = "Your account changed. Reopen HolySteps and try again."
        guard status.signedIn, let uid = ServerAccount.shared.uid, let name = username else { return changed }
        if profileCode == nil {
            // Repair older sessions without changing the account key or turning backups on.
            guard !password.isEmpty else { return "Enter your password to lock this profile." }
            guard let url = URL(string: "\(Backup.api)/account/key"),
                  let token = await AccountStore.shared.token(), ServerAccount.shared.uid == uid else { return offline }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, response) = try? await loginSession.data(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let wrapped = object["wrapped"] as? String, let sealed = Data(base64Encoded: wrapped) else {
                return "Couldn’t retrieve your account key. Check your connection and try again."
            }
            let d = await Task.detached { AccountRules.derive(username: name, password: password) }.value
            guard let recovered = AccountRules.openCode(wrapKey: d.wrapKey, username: name, sealed: sealed) else { return wrong }
            guard status.signedIn, ServerAccount.shared.uid == uid, username == name,
                  matchingProfileCode(recovered, backup: nil, fingerprint: UserDefaults.hs.string(forKey: codeFpKey)) != nil
            else { return changed }
            Keychain.set(recovered, for: profileKey)
        }
        guard let code = profileCode else { return "Unlock your phone and try again." }
        if !(await uploadPendingKey()), Keychain.get(pendingKey) != nil {
            return "Your new account key hasn’t synced. Connect to the internet and try again."
        }
        await BackupRunner.shared.settle()
        guard ServerAccount.shared.uid == uid, profileCode == code, Keychain.get(pendingKey) == nil else { return changed }
        do {
            var parts = Backup.snapshotParts()
            parts.body["localProfile"] = PhoneProfiles.slot(uid)
            if Legal.accepted && AgeGate.band == .adult && !AgeGate.blocked {
                parts.body["localTerms"] = Legal.version
            }
            guard parts.unreadable.isEmpty else { return "Some records are locked. Unlock your phone and reopen HolySteps. You’re still signed in." }
            let now = Date()
            guard let blob = try Backup.sealedBlob(Backup.keys(code), body: parts.body, createdAt: now) else {
                return "Couldn’t encrypt this profile. You’re still signed in."
            }
            try PhoneProfiles.stage(uid: uid, code: code, bytes: OwnBackup.file(sealed: blob, at: now), username: Account.username)
        } catch {
            return "Couldn’t save and verify this profile. Check free space on your phone. You’re still signed in."
        }
        signOut()
        Keychain.set(nil, for: "backupCode")
        PhoneProfiles.lockScreens()
        return nil
    }

    /// Credential cleanup for deletion, teen mode and the verified profile switch.
    static func signOut() {
        Keychain.set(nil, for: profileKey)
        ServerAccount.shared.forget()
        UserDefaults.hs.removeObject(forKey: userKey)
        UserDefaults.hs.removeObject(forKey: uidKey)
        UserDefaults.hs.removeObject(forKey: codeFpKey)
        UserDefaults.hs.removeObject(forKey: retryKey)
        UserDefaults.hs.removeObject(forKey: existingKey)
        Keychain.set(nil, for: pendingKey)
    }

    /// Called at launch (alongside AccountStore.start()) to retry an upload that didn't make it out last time.
    static func sync() async {
        if status.signedIn { await uploadPendingKey() }
    }

    // MARK: Internals

    private static func remember(username: String, uid: String, code: String, wrapKey: SymmetricKey?) {
        Keychain.set(nil, for: pendingKey)
        UserDefaults.hs.set(username, forKey: userKey)
        UserDefaults.hs.set(uid, forKey: uidKey)
        UserDefaults.hs.set(AccountRules.codeFingerprint(code), forKey: codeFpKey)
        // A successful GET already verified this key. Only new or changed keys need a PUT.
        Keychain.set(code, for: profileKey)
        guard let wrapKey, let sealed = AccountRules.sealCode(wrapKey: wrapKey, username: username, recoveryCode: code) else { return }
        let pending = ["wrapped": sealed.base64EncodedString(), "reset": AccountRules.resetProof(code)]
        if let data = try? JSONSerialization.data(withJSONObject: pending), let json = String(data: data, encoding: .utf8) {
            Keychain.set(json, for: pendingKey)   // Keychain, not UserDefaults: the reset proof inside could reset the password
        }
    }

    static func ownsBackup(_ code: String) -> Bool {
        status.signedIn && Backup.code == code &&
            UserDefaults.hs.string(forKey: codeFpKey) == AccountRules.codeFingerprint(code)
    }

    @discardableResult
    private static func uploadPendingKey() async -> Bool {
        guard let json = Keychain.get(pendingKey) else { return true }
        guard status.signedIn, let owner = ServerAccount.shared.uid else { return false }
        guard let url = URL(string: "\(Backup.api)/account/key") else { return false }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = "PUT"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let tok = await AccountStore.shared.token(), owner == ServerAccount.shared.uid,
              status.signedIn, Keychain.get(pendingKey) == json else { return false }
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        r.httpBody = json.data(using: .utf8)
        guard let (_, resp) = try? await URLSession.shared.data(for: r) else { return false }
        let ok = (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0)
        if ok && owner == ServerAccount.shared.uid && Keychain.get(pendingKey) == json { Keychain.set(nil, for: pendingKey) }
        return ok
    }

    private enum ToolkitResult { case success(uid: String); case failed(String) }

    /// Firebase's error in words, instead of one "Something went wrong" for everything (which hid real problems).
    private static func toolkitProblem(_ msg: String, _ status: Int) -> String {
        if msg.hasPrefix("TOO_MANY_ATTEMPTS_TRY_LATER") { return "Too many tries. Wait a few minutes and try again." }
        if msg == "USER_DISABLED" { return "This account has been turned off. Write to support@holysteps.org." }
        if msg.hasPrefix("WEAK_PASSWORD") { return "Choose a longer password." }
        if msg.hasPrefix("INVALID_ID_TOKEN") || msg.hasPrefix("TOKEN_EXPIRED") || msg == "CREDENTIAL_TOO_OLD_LOGIN_AGAIN" { return "Your sign-in expired. Try again." }
        if status == 0 { return offline }
        return msg.isEmpty ? "Something went wrong (\(status)). Try again in a moment." : "Something went wrong (\(msg)). Try again in a moment."
    }

    /// Whether an ID token belongs to an anonymous identity (no email claim), read from its payload.
    private static func isAnonymous(_ idToken: String) -> Bool {
        let parts = idToken.split(separator: ".")
        guard parts.count >= 2 else { return true }
        var b = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let d = Data(base64Encoded: b), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return true }
        return ((j["email"] as? String) ?? "").isEmpty
    }

    private static let loginSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 16
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private static func signInWithToolkit(email: String, signInPassword: String) async -> ToolkitResult {
        guard let url = AccountStore.shared.endpoint("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword") else {
            return .failed("This build isn't connected to HolySteps accounts.")
        }
        let body: [String: Any] = ["email": email, "password": signInPassword, "returnSecureToken": true]
        var request = AccountStore.shared.request(url, json: body)
        request.timeoutInterval = 15
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uiTestDelayedLogin") {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return .failed(offline)
        }
        #endif
        guard let (data, resp) = try? await loginSession.data(for: request), !Task.isCancelled else {
            return .failed("Couldn’t reach sign-in. Check your connection and try again.")
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200, let idToken = obj?["idToken"] as? String, let refresh = obj?["refreshToken"] as? String, let localId = obj?["localId"] as? String else {
            let msg = (obj?["error"] as? [String: Any])?["message"] as? String ?? ""
            if ["EMAIL_NOT_FOUND", "INVALID_PASSWORD", "INVALID_LOGIN_CREDENTIALS"].contains(msg) { return .failed(wrong) }
            return .failed(toolkitProblem(msg, status))
        }
        guard !PhoneProfiles.switching, UserDefaults.hs.string(forKey: uidKey).map({ $0 == localId }) ?? true else {
            return .failed("Sign out of the current profile first.")
        }
        AccountStore.shared.adoptIdentity(uid: localId, idToken: idToken, refreshToken: refresh, expiresIn: obj?["expiresIn"] as? String)
        return .success(uid: localId)
    }
}

extension AccountStore {
    /// An ID token for HolySteps' server, signing this phone in first when it has no identity yet (a fresh install
    /// or a reinstall that hasn't reached the server since launch). The recovery and reset endpoints accept any identity.
    func serverToken() async -> String? { await ServerAccount.shared.token() }
}

extension Account {
    /// Best effort after account entry, outside the sign-in and backup flows.
    static func syncWellness(into store: AppStore) async {
        guard let uid = ServerAccount.shared.uid, let code = profileCode,
              let url = URL(string: Backup.api + "/account/wellness") else { return }
        func current() -> Bool {
            !Task.isCancelled && !PhoneProfiles.switching && !ProfileCurtain.shared.signedOut &&
            AgeGate.band == .adult && !AgeGate.blocked && !KidsMode.active && !TeenProfile.isTeen &&
            ServerAccount.shared.uid == uid && status.signedIn && profileCode == code
        }
        guard current(), let token = await ServerAccount.shared.token(), current() else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("1", forHTTPHeaderField: "X-HolySteps-Adult")
        guard let (data, response) = try? await loginSession.data(for: request), current(),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 1024,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if let box = object["choice"] as? String, store.gender.isEmpty {
            let saved = await Task.detached {
                WellnessPreference.decode(uid: uid, code: code, box: box)
            }.value
            guard let saved, current(), store.gender.isEmpty,
                  (UserDefaults.hs.string(forKey: "gender") ?? "").isEmpty else { return }
            store.gender = saved
        } else if object["choice"] is NSNull, let version = object["version"] as? String {
            let value = store.gender
            guard !value.isEmpty, UserDefaults.hs.string(forKey: "gender") == value else { return }
            let encoded = await Task.detached {
                WellnessPreference.encode(uid: uid, code: code, gender: value)
            }.value
            guard let encoded, current(), value == store.gender else { return }
            request.httpMethod = "PUT"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: ["choice": encoded, "version": version])
            _ = try? await loginSession.data(for: request)
        }
    }
}
