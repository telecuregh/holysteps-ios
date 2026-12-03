import SwiftUI
import CryptoKit
import CommonCrypto

/// Android's encrypted backup (Backup.kt, Vault.kt), on the same server with the same keys: everything HolySteps keeps
/// on this iPhone is sealed here with a key made from the person's recovery code (PBKDF2-SHA256, 120,000 rounds), and
/// the server keeps only unreadable bytes. Without the code nobody, including us, can open it. Not included: things
/// tied to this phone or account (sign-in, purchases, step counts from Apple Health) and skin journal photos.
/// An iPhone backup restores on an iPhone; Android keeps its own format.
enum Backup {
    static let api = "https://holysteps.org/holysteps/api"
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let recoveryBytes = 15

    static func base32(_ b: [UInt8]) -> String {
        var out = "", buf = 0, bits = 0
        for x in b { buf = (buf << 8) | Int(x); bits += 8; while bits >= 5 { out.append(alphabet[(buf >> (bits - 5)) & 31]); bits -= 5 }; buf &= (1 << bits) - 1 }
        if bits > 0 { out.append(alphabet[(buf << (5 - bits)) & 31]) }
        return out
    }
    /// Reads the code the way people type it: any case, spaces, dashes or other separators, O for 0 and I or L for 1.
    static func normalize(_ text: String) -> String? {
        let clean = text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.map { c -> Character in c == "O" ? "0" : (c == "I" || c == "L") ? "1" : c }
        guard clean.count == (recoveryBytes * 8 + 4) / 5 else { return nil }
        var out: [UInt8] = [], buf = 0, bits = 0
        for c in clean {
            guard let v = alphabet.firstIndex(of: c) else { return nil }
            buf = (buf << 5) | v; bits += 5
            if bits >= 8 { if out.count < recoveryBytes { out.append(UInt8((buf >> (bits - 8)) & 0xFF)) }; bits -= 8 }
            buf &= (1 << bits) - 1
        }
        return out.count == recoveryBytes ? base32(out) : nil
    }
    static func newCode() -> String { base32((0..<recoveryBytes).map { _ in UInt8.random(in: 0...255) }) }
    static func grouped(_ c: String) -> String { stride(from: 0, to: c.count, by: 4).map { i in String(Array(c)[i..<min(i + 4, c.count)]) }.joined(separator: "-") }

    struct Keys { let lookup, secret: String; let key: SymmetricKey }
    static func keys(_ code: String) -> Keys {
        var out = [UInt8](repeating: 0, count: 64)
        let salt = Array("HolySteps backup v1".utf8)
        _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), code, code.utf8.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 120_000, &out, 64)
        let hex = { (b: ArraySlice<UInt8>) in b.map { String(format: "%02x", $0) }.joined() }
        return Keys(lookup: hex(out[32..<48]), secret: SHA256.hash(data: Data(out[48..<64])).map { String(format: "%02x", $0) }.joined(), key: SymmetricKey(data: Data(out[0..<32])))
    }
    private static let magic: [UInt8] = [0x48, 0x53, 0x56, 1]
    static func seal(_ key: SymmetricKey, _ plain: Data, context: String) -> Data? {
        guard let b = try? AES.GCM.seal(plain, using: key, authenticating: Data(context.utf8)) else { return nil }
        return Data(magic) + Data(b.nonce) + b.ciphertext + b.tag
    }
    static func open(_ key: SymmetricKey, _ d: Data, context: String) -> Data? {
        guard d.count >= 32, Array(d.prefix(4)) == magic, let n = try? AES.GCM.Nonce(data: d.subdata(in: 4..<16)),
              let box = try? AES.GCM.SealedBox(nonce: n, ciphertext: d.subdata(in: 16..<(d.count - 16)), tag: d.suffix(16)) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: Data(context.utf8))
    }

    /// Settings that belong to this phone or this account, so they're neither saved nor restored.
    static func isDeviceKey(_ k: String) -> Bool {
        let exact: Set<String> = ["accountUid", "healthAsked", "lastBackupAt", "lastBackupError", "legalSyncedVersion", hereKey, rearmKey,
                                  // Postpartum check-ins, daily moods and safety plan: promised never to be uploaded or backed up.
                                  "ppChecks", "npMoods", "npHelpers", "npPlan",
                                  // A live Safety Circle share or SOS belongs to the phone that started it.
                                  "safetySharing", "safetyShareStarted", "safetyShareUntil", "safetyDueAt", "safetySos"]
        // usernameAccount…: the account this phone is signed in to. A restore must not wipe it (a new phone signs in,
        // then restores the account's backup, which may have been saved before the account existed).
        // freedom…/shield…: Freedom (and its site blocking) promises it's left out of backups.
        // planClaim…: the plan claim still waiting after a restore. featureUse./profileSync: this phone's bookkeeping.
        let prefixes = ["usernameAccount", "Apple", "NS", "AK", "com.apple", "WebKit", "INNext", "PK", "MSV", "plan", "purchase", "trial", "steps", "stepCache",
                        "freedom", "shield", "featureUse.", "profileSync"]
        return exact.contains(k) || prefixes.contains { k.hasPrefix($0) }
    }

    static func snapshot() throws -> Data {
        var all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        // SecureStore's fields are sealed with a key that never leaves this phone, so the raw bytes sitting in
        // UserDefaults would be unreadable on another device. Swap in the plaintext here instead — safe, since
        // this whole snapshot is about to be sealed end-to-end with the person's own recovery code below.
        for key in SecureStore.managedKeys {
            if let plain = SecureStore.plainJSON(forKey: key) { all[key] = plain }
        }
        let mine = all.filter { !isDeviceKey($0.key) }
        let plist = try PropertyListSerialization.data(fromPropertyList: mine, format: .binary, options: 0)
        // Data kept in files and Keychain items rather than UserDefaults (still "v": 1: older versions read only "defaults").
        var files: [String: String] = [:]
        for name in fileNames { if let d = try? Data(contentsOf: fileURL(name)) { files[name] = d.base64EncodedString() } }
        var keychain: [String: String] = [:]
        for p in keychainPrefixes { for a in Keychain.accounts(prefix: p) { if let v = Keychain.get(a) { keychain[a] = v } } }
        let body: [String: Any] = ["v": 1, "platform": "ios", "createdAt": Int64(Date().timeIntervalSince1970 * 1000), "defaults": plist.base64EncodedString(),
                                   "files": files, "keychain": keychain]
        return try JSONSerialization.data(withJSONObject: body)
    }

    /// The person's own data kept as files in Application Support: the baby log and its family sharing, walks and
    /// routes, and sermon notes. Not included: downloads (Bible, voice packs, sermon audio, trainer clips), skin
    /// journal entries and photos and sleep sound clips (both promised never to leave the phone).
    static let fileNames = ["baby.json", "baby_share.json", "walks.json", "sermon-notes.json"]
    /// Keychain items that are the person's own: the keys for a shared baby log and for partner pairing.
    /// Not included: sign-in, purchase and backup secrets, downloaded audio keys, and Freedom's partner link.
    static let keychainPrefixes = ["babyFamily.", "partnerPair."]
    static func fileURL(_ name: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(name)
    }

    /// Set by a restore: the next launch (with every store loaded fresh from the restored data) re-arms reminders,
    /// notifications and widgets. A device key, so it never travels.
    static let rearmKey = "restoreRearmPending"

    enum Failure: Error, LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    private static func request(_ method: String, _ k: Keys, body: Data? = nil) async throws -> (Int, Data) {
        guard let url = URL(string: "\(api)/backup/\(k.lookup)") else { throw Failure.message("Bad address.") }
        var r = URLRequest(url: url, timeoutInterval: 60); r.httpMethod = method
        r.setValue(k.secret, forHTTPHeaderField: "X-Backup-Auth")
        if let tok = await AccountStore.shared.serverToken() { r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = body; r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type") }
        let (d, resp) = try await URLSession.shared.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }
    private static func serverError(_ d: Data) -> String {
        ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["error"] as? String ?? "The backup server didn't answer. Try again later."
    }

    /// The recovery code (Keychain, this device only). iOS keeps Keychain items when an app is deleted, so after a
    /// reinstall an old code would still be here while everything else is gone: the next daily backup would then
    /// save the fresh, empty app over the person's real backup. A code counts only once this install has used it
    /// (hereKey); one left by an earlier install is set aside and offered for restoring instead (previousInstallCode).
    static var code: String? {
        get {
            guard let c = Keychain.get("backupCode") else { return nil }
            let d = UserDefaults.standard
            if d.bool(forKey: hereKey) { return c }
            // Installs from before this check: they've backed up (or tried to) from this install.
            if d.double(forKey: "lastBackupAt") > 0 || d.string(forKey: "lastBackupError") != nil { d.set(true, forKey: hereKey); return c }
            Keychain.set(c, for: previousKey); Keychain.set(nil, for: "backupCode")
            return nil
        }
        set {
            let old = Keychain.get("backupCode"), rec = Recovery.state   // before the change
            Keychain.set(newValue, for: "backupCode")
            if let old, let new = newValue, old != new, rec.on, let e = rec.email { Recovery.rotateLater(email: e, old: old, new: new) }
            if newValue != nil { UserDefaults.standard.set(true, forKey: hereKey); Keychain.set(nil, for: previousKey) }
            else { UserDefaults.standard.removeObject(forKey: hereKey) }
        }
    }
    static let hereKey = "backupCodeHere"
    private static let previousKey = "backupCodePrevious"
    /// A recovery code an earlier install of HolySteps left on this iPhone (see `code`), until it's used or dismissed.
    static var previousInstallCode: String? { code == nil ? Keychain.get(previousKey) : nil }
    static func forgetPreviousInstallCode() { Keychain.set(nil, for: previousKey) }

    @discardableResult
    static func backUpNow() async -> Bool {
        guard let code else { return false }
        let k = keys(code)
        do {
            let plain = try (snapshot() as NSData).compressed(using: .zlib) as Data
            guard let sealed = seal(k.key, plain, context: "holysteps-backup-ios-v1:\(k.lookup)") else { throw Failure.message("Couldn't seal the backup.") }
            let (st, d) = try await request("PUT", k, body: sealed)
            guard (200..<300).contains(st) else { throw Failure.message(serverError(d)) }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastBackupAt"); UserDefaults.standard.removeObject(forKey: "lastBackupError")
            return true
        } catch {
            UserDefaults.standard.set(error.localizedDescription, forKey: "lastBackupError"); return false
        }
    }

    /// Turns backup on (the same as "Turn on backup") if it isn't yet, so a recovery email has a code to protect.
    /// Returns false, leaving it off, while an earlier install's code is waiting to be restored with (see `code`):
    /// a new code would replace it, and the next backup would save this fresh app over the real one.
    static func ensureOn() async -> Bool {
        if code != nil { return true }
        if previousInstallCode != nil { return false }
        code = newCode()
        await backUpNow()
        return true
    }

    /// Once a day at most, when the app leaves the screen.
    static func maybeAuto() {
        guard code != nil, Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: "lastBackupAt") > 86_400 else { return }
        Task { await backUpNow() }
    }

    static func turnOff() async {
        // The copy of the code kept for email recovery would open nothing now: ask the server to erase it too.
        if let e = Recovery.state.email { _ = await Recovery.disable(e) }
        Recovery.forgetLocal()
        if let c = code { _ = try? await request("DELETE", keys(c)) }
        code = nil; UserDefaults.standard.removeObject(forKey: "lastBackupAt")
    }

    /// Downloads and opens the backup for this code, then replaces this phone's HolySteps data with it.
    static func restore(_ input: String) async -> String? {
        guard let c = normalize(input) else { return "That recovery code isn't complete. It has 24 letters and numbers. Dashes and spaces are optional." }
        let k = keys(c)
        let oldCode = code, rec = Recovery.state   // email recovery as it was before this restore
        guard let (st, d) = try? await request("GET", k) else { return "Couldn't reach the backup server. Check your connection." }
        if st == 404 { return "No backup found for that recovery code. Check it and try again." }
        guard (200..<300).contains(st) else { return serverError(d) }
        if open(k.key, d, context: "holysteps-backup-v1:\(k.lookup)") != nil {
            return "That backup was made on an Android phone. It can be restored on Android; on iPhone, start fresh and turn backup on here."
        }
        guard let z = open(k.key, d, context: "holysteps-backup-ios-v1:\(k.lookup)"),
              let plain = try? (z as NSData).decompressed(using: .zlib) as Data,
              let j = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let b64 = j["defaults"] as? String, let pd = Data(base64Encoded: b64),
              let dict = try? PropertyListSerialization.propertyList(from: pd, format: nil) as? [String: Any] else { return "That backup couldn't be opened with this code." }
        if (j["v"] as? Int ?? 1) > 1 { return "That backup was made by a newer HolySteps. Update the app and try again." }
        let ud = UserDefaults.standard
        for (key, _) in ud.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:] where !isDeviceKey(key) { ud.removeObject(forKey: key) }
        for (key, v) in dict where !isDeviceKey(key) { ud.set(v, forKey: key) }
        // Re-seal SecureStore's fields with THIS device's own key, so they're protected here too instead of
        // sitting as the plaintext this snapshot carried them as (see snapshot() above).
        for key in SecureStore.managedKeys { SecureStore.resealAfterRestore(key) }
        // Files and Keychain items, when the backup has them (backups from before they were included leave these alone).
        if let files = j["files"] as? [String: String] {
            try? FileManager.default.createDirectory(at: fileURL("x").deletingLastPathComponent(), withIntermediateDirectories: true)
            for name in fileNames {
                var url = fileURL(name)
                if let b = files[name], let d = Data(base64Encoded: b) {
                    try? d.write(to: url, options: [.atomic, .completeFileProtection])
                    if name == "sermon-notes.json" { var v = URLResourceValues(); v.isExcludedFromBackup = true; try? url.setResourceValues(v) }
                } else {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        if let items = j["keychain"] as? [String: String] {
            for p in keychainPrefixes { for a in Keychain.accounts(prefix: p) where items[a] == nil { Keychain.set(nil, for: a) } }
            for (a, v) in items where keychainPrefixes.contains(where: { a.hasPrefix($0) }) { Keychain.set(v, for: a) }
        }
        ud.set(true, forKey: rearmKey)
        code = c
        // This phone's recovery email protected the old code: keep it protecting the code now in use.
        if let old = oldCode, old != c, rec.on, let e = rec.email, Recovery.state.email == nil || Recovery.state.email == e {
            Recovery.carryOver(email: e, old: old, new: c)
        }
        // Bring the plans saved with this backup over to the account now on this phone (never fails the restore).
        await PlanClaim.afterRestore(k)
        return nil
    }
}

struct BackupView: View {
    @State private var code = Backup.code
    @State private var busy = false
    @State private var restoring = false
    @State private var input = ""
    @State private var message = ""
    @State private var confirmOff = false
    @State private var restored = false
    @State private var recState = Recovery.state
    @State private var confirmRecOff = false
    @State private var emailSheet: RecoveryEmailRequest?
    @State private var emailRestore = false
    @State private var previousCode = Backup.previousInstallCode
    @State private var emailRestored = false
    @State private var planFailed = PlanClaim.failed

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("🔐 Encrypted backup").font(.hs(24)).foregroundStyle(HS.text)
                    T("Your prayers, journal, cycle dates, highlights and settings, sealed on this iPhone with a recovery code only you hold. Our server keeps unreadable bytes; without the code nobody, including us, can open them. Skin journal photos and your sign-in aren't included.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if recState.on {
                        T(RecoveryText.sealedCopy).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    if let c = code {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 8) {
                                T("Your recovery code").font(.hs(14, .bold)).foregroundStyle(HS.text)
                                D(Backup.grouped(c)).font(.system(.title3, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                                T("Write it down and keep it somewhere safe. It's the only way to open your backup on a new iPhone. We can't recover it for you.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                                let last = UserDefaults.standard.double(forKey: "lastBackupAt")
                                D(last > 0 ? tr("Last backup: \(Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .shortened))") : tr("Not backed up yet"))
                                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                if let e = UserDefaults.standard.string(forKey: "lastBackupError") { D(e).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                                HStack {
                                    GoldButton(title: busy ? "Backing up…" : "Back up now") { run { message = await Backup.backUpNow() ? tr("Backed up.") : (UserDefaults.standard.string(forKey: "lastBackupError") ?? "") } }
                                        .disabled(busy)
                                    Button(tr("Turn off"), role: .destructive) { confirmOff = true }.buttonStyle(.bordered).disabled(busy)
                                }
                            }
                        }
                        recoveryCard
                    } else {
                        if let p = previousCode {
                            // iOS keeps Keychain items after an app is deleted: the code from before a reinstall.
                            GlassCard(glow: HS.readable(0x56B892)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    T("Reinstalled HolySteps?").font(.hs(14, .bold)).foregroundStyle(HS.text)
                                    T("The recovery code from your earlier install is still on this iPhone. Restore your backup with it, or dismiss it to start fresh.")
                                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                    D(Backup.grouped(p)).font(.system(.body, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                                    GoldButton(title: busy ? "Restoring…" : "Restore with this code") {
                                        run { if let e = await Backup.restore(p) { message = tr(e) } else { afterRestore() } }
                                    }.disabled(busy)
                                    Button(tr("Dismiss")) { Backup.forgetPreviousInstallCode(); previousCode = nil }.buttonStyle(.bordered).disabled(busy)
                                }
                            }
                        }
                        GoldButton(title: "Turn on backup") {
                            let c = Backup.newCode(); Backup.code = c; code = c; previousCode = nil; recState = Recovery.state
                            run { message = await Backup.backUpNow() ? tr("Backed up. Write your recovery code down now.") : (UserDefaults.standard.string(forKey: "lastBackupError") ?? "") }
                        }.disabled(busy)
                    }
                    if planFailed {
                        GlassCard(glow: HS.readable(0xF59E0B)) {
                            VStack(alignment: .leading, spacing: 8) {
                                T("Couldn't bring back your plan yet. Try again.").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                GoldButton(title: busy ? "Trying…" : "Try again") {
                                    run { await PlanClaim.run(manual: true); planFailed = PlanClaim.failed }
                                }.disabled(busy)
                            }
                        }
                    }
                    Button(tr("Restore from a recovery code")) { restoring = true }.buttonStyle(.bordered).disabled(busy)
                    Button(tr("Forgot your code? Use email recovery")) { emailRestore = true }.buttonStyle(.bordered).disabled(busy)
                    if busy { ProgressView() }
                    if !message.isEmpty { D(message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    T("HolySteps backs up once a day when you leave the app, if backup is on.").font(.hs(11)).foregroundStyle(HS.textMuted)
                }.padding(20)
            }
        }
        .onAppear { planFailed = PlanClaim.failed }
        .alert(tr("Restore your backup?"), isPresented: $restoring) {
            TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $input).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Restore"), role: .destructive) { let i = input; input = ""; run { if let e = await Backup.restore(i) { message = tr(e) } else { afterRestore() } } }
            Button(tr("Cancel"), role: .cancel) { input = "" }
        } message: { D(tr("Enter the 24-character recovery code you saved when you turned on backup. This replaces what HolySteps has on this iPhone with the backup.") + "\n\n" + tr(RecoveryText.codeHelp)) }
        .alert(tr("Turn off backup?"), isPresented: $confirmOff) {
            Button(tr("Turn off and delete it"), role: .destructive) { run { await Backup.turnOff(); code = nil; recState = Recovery.state; message = tr("Backup is off, and the copy on our server was deleted.") } }
            Button(tr("Cancel"), role: .cancel) {}
        } message: { T("The backup on our server is deleted, and your recovery code stops working.") }
        .alert(tr("Restored"), isPresented: $restored) { Button(tr("OK")) {} } message: { T("Close HolySteps and open it again to see everything. Your reminders and widgets are set up again when it opens.") }
        .alert(tr("Turn off email recovery?"), isPresented: $confirmRecOff) {
            Button(tr("Turn off"), role: .destructive) { let e = recState.email ?? ""; run { if let err = await Recovery.disable(e) { message = tr(err) } else { recState = Recovery.state; message = tr("Email recovery is off.") } } }
            Button(tr("Keep it on"), role: .cancel) {}
        } message: { T("HolySteps deletes the copy it could open. Your backup still works with your recovery code — but if you lose that code, no one can restore it.") }
        .sheet(item: $emailSheet, onDismiss: { recState = Recovery.state }) { r in
            RecoveryEmailSheet(startEmail: r.email, autoSend: r.autoSend, resumeCode: r.resumeCode) { emailSheet = nil }
        }
        .sheet(isPresented: $emailRestore, onDismiss: {
            recState = Recovery.state
            // Shown once the sheet is gone (an alert can't appear over a sheet that's closing).
            if emailRestored { emailRestored = false; afterRestore() }
        }) {
            RecoveryRestoreSheet(onRecovered: { rc, email in
                if let e = await Backup.restore(rc) { return e }
                Recovery.markRestored(email: email, code: rc)
                emailRestored = true
                return nil
            }, onClose: { emailRestore = false })
        }
    }

    private func afterRestore() {
        code = Backup.code; previousCode = nil; recState = Recovery.state; message = ""; restored = true; planFailed = PlanClaim.failed
    }

    @ViewBuilder private var recoveryCard: some View {
        if recState.on {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    T("Email recovery is on").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    D(tr("If you lose this phone and your recovery code, enter \(recState.email ?? "") on a new phone and we'll help you restore.")).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    T(RecoveryText.sealedCopy).font(.hs(11)).foregroundStyle(HS.textMuted)
                    Button(tr("Turn off email recovery"), role: .destructive) { confirmRecOff = true }.buttonStyle(.bordered).disabled(busy)
                }
            }
        } else {
            RecoveryReminderCard(refresh: recState.email.hashValue ^ (recState.verified ? 1 : 0)) { email, autoSend, resume in
                emailSheet = RecoveryEmailRequest(email: email, autoSend: autoSend, resumeCode: resume)
            }
            T("Leave it off to keep the strongest privacy: then only your recovery code can ever open your backup.")
                .font(.hs(11)).foregroundStyle(HS.textMuted)
        }
    }

    private func run(_ f: @escaping () async -> Void) { busy = true; Task { await f(); busy = false } }
}
