import SwiftUI
import CryptoKit
import CommonCrypto
import Security

/// Android's encrypted backup (Backup.kt, Vault.kt), on the same server with the same keys: everything HolySteps keeps
/// on this iPhone is sealed here with a key made from the person's recovery code (PBKDF2-SHA256, 120,000 rounds), and
/// the server keeps only unreadable bytes. Without the code nobody, including us, can open it. Included: every setting
/// and everything the person logged (all of UserDefaults but the keys in isDeviceKey), the baby log, sermon notes, map privacy and
/// walks (files), and partner and family pairing keys (Keychain). Not included: things tied to this phone or account
/// (sign-in, plans and purchases, step counts from Apple Health, downloads), skin journal photos, sleep recordings,
/// and postpartum check-ins, daily moods and safety plan, which were promised never to leave the phone. After a
/// restore, RestoreAftercare brings back the person's plan, re-arms reminders and asks for a fresh start of the app.
/// An iPhone backup restores on an iPhone; Android keeps its own format.
///
/// Since the own-backup change (OWN-BACKUP-CONTRACT, Dec 11 2026) the sealed backup goes into a file in a folder the
/// person chooses (OwnBackup.swift), never to the server. The server is only read, to restore a backup an older
/// version saved there, and asked once to delete it.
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
    /// Also never saved and never wiped by a restore: postpartum check-ins (ppChecks), daily moods (npMoods) and the
    /// safety plan (npPlan) were promised to stay on this phone only (Postpartum.swift, NewParentCare.swift).
    static func isDeviceKey(_ k: String) -> Bool {
        let exact: Set<String> = [
            "accountUid", "lastBackupAt", "lastBackupError", "legalSyncedVersion", hereKey, RestoreAftercare.rearmKey,
            // The sealed store's own bookkeeping (SealedDefaults): this phone's migration state.
            SealedDefaults.migratedKey, "hs.sealed.lastMigration",
            // When this phone last backed up and what it sent (AutoBackup.swift), and backup turned off here by choice.
            hashKey, offKey, "accountPrivateBackupOwner",
            // Promised never to leave this phone.
            "ppChecks", "npMoods", "npPlan",
            // Kids Profiles: a child's first name and age and the parent PIN. The Kids screen says everything stays on
            // this phone, so they're never in a backup or a Link copy (Android Backup.DEVICE_KEYS does the same).
            "kidsProfiles", "kidsPinHash", "kidsPinSalt", KidsMode.activeKey,
            // The age gate's answer belongs to the person holding this phone (Android keeps it in its own file, outside
            // backups). A restore used to overwrite it: a phone that answered 13-17 could become 18+ from someone else's
            // backup, and a backup from before the gate removed it, so the gate asked again. "ageBandSent" is what this
            // phone's account told the server, so a restore onto another account must not mark it as already sent.
            // First-run decisions belong to this phone (FirstRun): a backup never makes another phone "existing".
            FirstRun.installKey, FirstRun.ageCardDismissedKey, FirstRun.storeSignalTriedKey,
            AgeGate.bandKey, AgeGate.checkedKey, AgeGate.sourceKey, AgeGate.blockedUntilKey, TeenServer.sentKey,
            // The account's plan state (re-read from the server for the account now on this phone) and its caches.
            "accountDocCache", "legacyTrackers", "freeAiQueriesLeft", "profileSyncAt", "profileSyncName",
            // Apple Health: permission prompts and step histories it fills in again by itself.
            "healthAsked", "tempHealthAsked", "appleHealthIntroSeen", "spiritHrvAsked", "wearableAskedSpo2",
            "wearableOn", "wearableSync", "wyStepHistory", "seasonSteps",
            // This phone's own state: a live location share, Screen Time picks, server-chosen defaults, prompts.
            "safetySharing", "safetyShareUntil", "safetyShareStarted", "safetyDueAt", "safetySos",
            "shieldSelection", "shieldUnlockAt", "shieldLockUntil", "shieldFailCount",
            "voicePaceServer", "updateDismissedVersion",
            // Step milestones: the on/off, the walk-after-meals times and today's reached times stay on this phone
            // (STEP-MILESTONES-CONTRACT: nothing new sent to or stored on the server).
            StepMilestones.onKey, StepMilestones.stateKey, MealWalk.onKey, MealWalk.timesKey
        ]
        // usernameAccount…: the account this phone is signed in to. A restore must not wipe it (a new phone signs in,
        // then restores the account's backup, which may have been saved before the account existed).
        let prefixes = ["usernameAccount", "Apple", "NS", "AK", "com.apple", "WebKit", "INNext", "PK", "MSV", "plan", "purchase", "trial",
                        "steps", "stepCache", "featureUse.",
                        // This install's id, version and session for AppTelemetry: another phone is another install.
                        "telemetry.",
                        // What the server said about this phone's step trust, and its App Check state (TrustReporter,
                        // AppCheck): another phone proves itself again.
                        "trust.", "appCheck.",
                        // Freedom (its vault and older keys) is left out of backups, as its screens promise and Android does.
                        "freedom.",
                        // The owner's switch for challenges is the server's word for this phone, read again at launch. The challenge list
                        // itself ("duelChallenges.v1": codes and tokens) does travel, in the sealed backup only.
                        "duelChallenges.flagOn",
                        // The same for My Faith Family's switch, and the day this phone last read its boxes. The tree itself
                        // ("faithFamily.v1") travels in the sealed backup only.
                        "faithFamily.flagOn", "faithFamily.lastSyncDay",
                        // The own backup's folder (a bookmark for this phone only), its state and the one-time sheet
                        // (OwnBackup.swift): another phone chooses its own folder.
                        "ownBackup."]
        // Teen Mode: cycle logs and the teen's own state never leave this phone, not even in the encrypted backup
        // (TEEN-CONTRACT §3.2, teen-13plus.md §5.2).
        if TeenProfile.isTeen && (isCycleKey(k) || k.hasPrefix("teen.") || k == "cycleSymptoms" || k == "cycleFlow") { return true }
        return exact.contains(k) || prefixes.contains { k.hasPrefix($0) }
    }

    /// Cycle, pregnancy and pregnancy-loss records (Android's CYCLE_MAIN_KEYS and CYCLE_FILES). They go in the main
    /// backup only while it opens with the recovery code alone; while email recovery is on (the server keeps a sealed
    /// copy of the code) they go in a separate section sealed with CycleBackupKey, which HolySteps never gets.
    static let cycleKeys: Set<String> = [
        "periodStarts", "periodDays", "periodConfirmedStarts", "periodLegacyStarts", "cycleLength", "periodLength", "cycleRegularity",
        "cycleGoal", "cycleConditions", "cycleSymptoms", "cycleFlow", "cycleMood", "cyclePredictionsPaused",
        "signsBBT", "signsMucus", "signsLH", "signsSex", "pregnancyDue", "pregnancyTests", "pregKicks", "pregKickCount", "pregKickStart",
        "pregContractions", "pregContractionStart", "pregAppointments", "pregFirstBirth", "severityLog", "headaches",
        "bcMethod", "bcStart", "bcActive", "bcMinute", "bcTaken", "bcYears", "ppUsing", "ppChanges", "ppFlags", "ppHours", "ppRemindersOn",
        "loss_since_v1", "herCycleCode", "herCycleKey", "herCycleMyKey",
    ]
    static func isCycleKey(_ k: String) -> Bool { cycleKeys.contains(k) || k.hasPrefix("loss") }
    /// True while email recovery is on: the server could open the main backup, so cycle records stay out of it.
    /// Local-only: email recovery is retired and no server holds a copy of the recovery code, so cycle records go in
    /// the main backup again, sealed only by the code. No new key goes to iCloud Keychain (owner decision 3: no iCloud
    /// for health data); a key already there still opens older backups that left them out.
    static var cycleLeftOut: Bool { false }

    /// The Cycle tab's "where your data lives" line, matching exactly what the backup does. Title and body.
    static func cyclePrivacyLine(backupOn: Bool, escrow: Bool) -> (String, String) {
        let what = "Your period dates, flow, symptoms, signs, headaches and pregnancy details are kept on this phone."
        if escrow && backupOn {
            return ("On this phone and in a separately locked backup", what + " Because HolySteps keeps a sealed copy of your recovery code, your backup puts them in a separate part locked with a second key. That key is made on this phone and kept only here and in your iCloud Keychain. HolySteps never gets it, so HolySteps can't open them, even with your recovery code. On a new iPhone they come back only if that key comes over with your iCloud Keychain.")
        }
        if escrow { return ("On this phone only", what + " HolySteps doesn't upload them. Because HolySteps keeps a sealed copy of your recovery code, they'd go in a separate part of your backup locked with a key that stays on this phone and in your iCloud Keychain.") }
        if backupOn { return ("On this phone and in your encrypted backup", what + " Your HolySteps backup includes them, locked on this phone with your recovery code before it's uploaded, so HolySteps can't read them.") }
        return ("On this phone only", what + " HolySteps doesn't upload them.")
    }

    /// Files in Application Support that hold what the person logged. Skin journal photos and sleep recordings stay
    /// out (they never leave the phone); Bible, voice, sermon audio and trainer downloads come back by downloading.
    static let backedUpFiles = ["baby.json", "baby_share.json", "sermon-notes.json", "walks.json", AvatarStore.fileName, LegacyArchive.fileName]
    /// Files the app keeps out of iCloud and computer backups: all of them (DeviceBackupExclusion), written back the same way.
    private static let notInDeviceBackup: Set<String> = Set(backedUpFiles)
    private static var supportDir: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }

    /// Keychain items that pair this person with a partner or family (AccountabilityPartner.swift "freedomPartner",
    /// PartnerCoaching.swift "partnerPair.<doc>", BabyShare.swift "babyFamily.<fid>"). Sign-in, the recovery code, this
    /// phone's local key, App Store and sermon audio keys are not in it.
    static func isPairingItem(_ account: String) -> Bool {
        account == "freedomPartner" || account.hasPrefix("partnerPair.") || account.hasPrefix("babyFamily.")
            // Sealed groups and safety circles (SealedCrypto.swift): group keys, this phone's key-exchange key, and the
            // author tokens that let this person delete or edit what they wrote. Only in the encrypted backup.
            || account.hasPrefix(SGKeys.prefix) || account == SGKeys.deviceKeyName || account == AuthorTokens.keyName
    }
    static func pairingItems() -> [String: String] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.holysteps.app",
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let items = out as? [[String: Any]] else { return [:] }
        var found: [String: String] = [:]
        for item in items {
            guard let a = item[kSecAttrAccount as String] as? String, isPairingItem(a), let v = Keychain.get(a) else { continue }
            found[a] = v
        }
        return found
    }

    /// [forLink] true is the copy HolySteps Link (Sources/Link) sends to the person's own browser to read. It leaves
    /// out the partner and family pairing keys (a browser has no use for them), everything in Freedom (FreedomView
    /// promises it stays on this phone; iOS has no setting to let it go) and each walk's GPS route (the browser shows
    /// walk summaries only; the "route" field is kept, empty, so the file still decodes as WalkRecord).
    static func snapshot(forLink: Bool = false) throws -> Data { try encode(snapshotBody(forLink: forLink)) }

    /// What a snapshot holds before it's written out: "defaults" is still a dictionary and there's no "createdAt"
    /// yet, so the same data always gives the same contentHash (AutoBackup.swift skips an upload when it's unchanged).
    static func snapshotBody(forLink: Bool = false) -> [String: Any] { snapshotParts(forLink: forLink).body }

    /// The snapshot, and the parts that are on this phone but couldn't be read for it right now (a file kept with
    /// complete protection while the screen is locked, the walk zones, or this phone's own key before the first
    /// unlock). A backup with any such part is not uploaded (BackupGuard): it would replace the last good backup with
    /// one missing the walks, the baby log or the zones.
    static func snapshotParts(forLink: Bool = false) -> (body: [String: Any], unreadable: [String]) {
        var unreadable: [String] = []
        var all = UserDefaults.hs.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        // SecureStore's fields are sealed with a key that never leaves this phone, so the raw bytes sitting in
        // UserDefaults would be unreadable on another device. Swap in the plaintext here instead — safe, since
        // this whole snapshot is about to be sealed end-to-end with the person's own recovery code below.
        let keyReady = SecureStore.keyAvailable
        for key in SecureStore.managedKeys {
            if let plain = SecureStore.plainJSON(forKey: key) { all[key] = plain }
            else if !keyReady, all[key] is Data { unreadable.append("secure:" + key) }
        }
        // A sealed class (SealedDefaults) that couldn't be opened just now — fg while the screen is locked, either one
        // before the first unlock — is missing from `all`: such a snapshot would replace the last good backup with one
        // without the journal, prayers or everything else, so it waits too (BackupGuard).
        unreadable += BackupGuard.sealedUnreadable((UserDefaults.hs as? SealedDefaults)?.unreadableClasses.map(\.rawValue) ?? [])
        var mine = all.filter { !isDeviceKey($0.key) && !(forLink && isLinkExcludedKey($0.key)) }
        // Email recovery on: cycle records leave the main backup and go in their own sealed section (or nowhere).
        var cycleExtra: [String: Any] = [:]
        if !forLink && cycleLeftOut {
            let cycle = mine.filter { isCycleKey($0.key) }
            mine = mine.filter { !isCycleKey($0.key) }
            cycleExtra["cycleLeftOut"] = true
            if !cycle.isEmpty, let key = CycleBackupKey.forSealing(),
               let plist = try? PropertyListSerialization.data(fromPropertyList: cycle, format: .binary, options: 0),
               let sealed = CycleBackupKey.seal(key, plist) {
                cycleExtra["cycleSealed"] = sealed
                cycleExtra["cycleTag"] = CycleBackupKey.tag(key, plist)
            }
        }
        var files: [String: String] = [:]
        for name in backedUpFiles {
            let url = supportDir.appendingPathComponent(name)
            guard var d = SealedFile.read(url) else {
                if BackupGuard.isUnreadable(exists: FileManager.default.fileExists(atPath: url.path), read: nil) { unreadable.append(name) }
                continue
            }
            // A family share's outbox is this phone's queue of changes still to send: the new phone starts its own.
            // Sorted keys, so the same share always writes the same bytes.
            if name == "baby_share.json", var o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                o["outbox"] = []
                if let clean = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) { d = clean }
            }
            if forLink, name == "walks.json", let clean = withoutRoutes(d) { d = clean }
            files[name] = d.base64EncodedString()
        }
        let keychain: [String: String] = forLink ? [:] : pairingItems()
        var out: [String: Any] = ["v": 1, "platform": "ios", "defaults": mine, "files": files, "keychain": keychain]
        for (k, v) in cycleExtra { out[k] = v }
        // Map privacy (WalkPrivacy.swift): the private zones and each walk's stored random trim, as plain text inside
        // this sealed snapshot, so a restored phone shares walks the same way. Never sent to HolySteps Link.
        if !forLink {
            switch MapPrivacyStore.backupState() {
            case .text(let privacy): out["mapPrivacy"] = privacy
            case .unreadable: unreadable.append("mapPrivacy")
            case .absent: break
            }
        }
        return (out, unreadable)
    }

    /// The snapshot's JSON: its settings as a binary property list, and the time it was made.
    /// Extra fields are ignored by older versions of the app, so the format stays v1.
    static func encode(_ body: [String: Any], createdAt: Date = Date()) throws -> Data {
        var out = body
        out.removeValue(forKey: "cycleTag")   // only for "nothing changed"; never uploaded
        let defaults = body["defaults"] as? [String: Any] ?? [:]
        out["defaults"] = try PropertyListSerialization.data(fromPropertyList: defaults, format: .binary, options: 0).base64EncodedString()
        out["createdAt"] = Int64(createdAt.timeIntervalSince1970 * 1000)
        return try JSONSerialization.data(withJSONObject: out)
    }

    /// Settings HolySteps Link never sends: Freedom's vault and its older keys, and My Faith Family (TREE-CONTRACT 3.12:
    /// it travels in the sealed backup only).
    static func isLinkExcludedKey(_ k: String) -> Bool { k.hasPrefix("freedom.") || k == FaithFamily.key }

    /// walks.json with every walk's route emptied; nil if it isn't a list of walks.
    static func withoutRoutes(_ d: Data) -> Data? {
        guard let list = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return nil }
        let clean = list.map { w -> [String: Any] in var w = w; if w["route"] != nil { w["route"] = [Any]() }; return w }
        return try? JSONSerialization.data(withJSONObject: clean)
    }

    enum Failure: Error, LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    /// Its own session with time limits, so a backup or restore can never wait forever on a connection that went
    /// quiet: 30 seconds without a byte, and 5 minutes for the whole transfer (a backup also has its own deadline).
    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 30
        c.timeoutIntervalForResource = 300
        c.waitsForConnectivity = false
        // Nothing from a backup or restore is kept in the on-disk URL cache.
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    /// What the app may still ask the legacy backup endpoint about. The current account-scoped vault is an opaque,
    /// end-to-end encrypted copy of the same `.hsb` file, so password login can restore it on another device.
    enum Method: String, CaseIterable { case get = "GET", delete = "DELETE" }

    static func request(_ method: Method, _ k: Keys) async throws -> (Int, Data) {
        guard let url = URL(string: "\(api)/backup/\(k.lookup)") else { throw Failure.message("Bad address.") }
        var r = URLRequest(url: url, timeoutInterval: 30); r.httpMethod = method.rawValue
        r.setValue(k.secret, forHTTPHeaderField: "X-Backup-Auth")
        if let tok = await AccountStore.shared.serverToken() { r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization") }
        let (d, resp) = try await session.data(for: r)
        return ((resp as? HTTPURLResponse)?.statusCode ?? 0, d)
    }

    @MainActor static func privateOwner(_ code: String) -> String? {
        guard Account.ownsBackup(code), let uid = ServerAccount.shared.uid else { return nil }
        return uid + ":" + AccountRules.codeFingerprint(code)
    }

    @MainActor static func includesPrivate(_ code: String) -> Bool {
        guard let owner = privateOwner(code) else { return false }
        return UserDefaults.hs.string(forKey: "accountPrivateBackupOwner") == owner
    }

    @MainActor static func syncAccountCopy(_ file: Data, code: String) async -> Bool {
        guard let owner = privateOwner(code) else { return false }
        if includesPrivate(code) { return await uploadAccountPhoneVault(file, code: code) }
        guard let url = URL(string: "\(api)/web-vault"),
              let token = await AccountStore.shared.serverToken(), owner == privateOwner(code) else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, owner == privateOwner(code) else { return false }
        let key = keys(code).key
        var tag = "\"0\""
        var previous: [String: Any] = [:]
        if http.statusCode == 200 {
            guard let plain = open(key, data, context: "holysteps-web-v1"),
                  let root = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
                  let revision = http.value(forHTTPHeaderField: "ETag") else { return false }
            guard root["source"] as? String == "ios-basics-v1" else { return true }
            tag = revision
            previous = root["model"] as? [String: Any] ?? [:]
        } else if http.statusCode != 404 { return false }
        let d = UserDefaults.hs
        let name = d.string(forKey: "name") ?? ""
        let goal = d.integer(forKey: "stepGoal")
        let days = Set((d.stringArray(forKey: "readDays") ?? []) + (previous["readDays"] as? [String] ?? [])).sorted().filter { $0.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil }
        let bible: [String: Any] = ["translation": d.string(forKey: "bibleTranslation") ?? "KJV", "lastBook": "", "lastCh": 0, "day": 0, "highlights": [], "memorized": 0]
        var model: [String: Any] = ["platform": "web", "name": name.isEmpty ? (previous["name"] as? String ?? "") : String(name.prefix(80)),
            "stepGoal": goal > 0 ? goal : (previous["stepGoal"] as? Int ?? 8000), "createdAt": Date().timeIntervalSince1970 * 1000,
            "steps": [:], "walks": [], "journal": [], "plans": [], "prayers": [], "prayerDays": [], "prayerWalks": 0, "prayerStreak": 0,
            "readDays": Array(days.suffix(3660)), "readStreak": 0, "walkStreak": 0, "bible": bible, "distanceUnit": "mi",
            "fasting": ["done": 0, "goalHours": 0, "since": 0], "cycleSealed": false, "otherKeys": 0]
        if d.string(forKey: "contentMode") == "WELLNESS" { model["ext"] = ["profile": ["mode": "wellness"]] }
        let payload: [String: Any] = ["platform": "web", "source": "ios-basics-v1", "model": model]
        guard let plain = try? JSONSerialization.data(withJSONObject: payload),
              let box = seal(key, plain, context: "holysteps-web-v1") else { return false }
        request.httpMethod = "PUT"
        request.httpBody = box
        request.setValue(tag, forHTTPHeaderField: "If-Match")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        guard let (_, result) = try? await session.data(for: request) else { return false }
        return (200..<300).contains((result as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Uploads only ciphertext, keyed by the authenticated account. HolySteps never receives the recovery key.
    @discardableResult
    @MainActor static func uploadAccountPhoneVault(_ file: Data, code: String) async -> Bool {
        guard Account.ownsBackup(code), let owner = ServerAccount.shared.uid,
              let url = URL(string: "\(api)/account/phone-vault"), let tok = await AccountStore.shared.serverToken(),
              owner == ServerAccount.shared.uid, includesPrivate(code) else { return false }
        var r = URLRequest(url: url, timeoutInterval: 60); r.httpMethod = "PUT"; r.httpBody = file
        r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        guard let (_, resp) = try? await session.data(for: r) else { return false }
        return (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
    private static func serverError(_ d: Data) -> String {
        ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["error"] as? String ?? "The backup server didn't answer. Try again later."
    }

    /// The recovery code (Keychain, this device only). iOS keeps Keychain items when an app is deleted, so after a
    /// reinstall an old code would still be here while everything else is gone: the next hourly backup would then
    /// save the fresh, empty app over the person's real backup. A code counts only once this install has used it
    /// (hereKey); one left by an earlier install is set aside and offered for restoring instead (previousInstallCode).
    static var code: String? {
        get {
            guard let c = Keychain.get("backupCode") else { return nil }
            let d = UserDefaults.hs
            if d.bool(forKey: hereKey) { return c }
            // Installs from before this check: they've backed up (or tried to) from this install.
            if d.double(forKey: "lastBackupAt") > 0 || d.string(forKey: "lastBackupError") != nil { d.set(true, forKey: hereKey); return c }
            Keychain.set(c, for: previousKey); Keychain.set(nil, for: "backupCode")
            return nil
        }
        set {
            let old = Keychain.get("backupCode"), rec = Recovery.state   // before the change
            Keychain.set(newValue, for: "backupCode")
            // The default safe place for the code: the person's own iCloud Keychain (never our server).
            ICloudCode.save(ICloudCode.enabled ? newValue : nil)
            if let old, let new = newValue, old != new, rec.on, let e = rec.email { Recovery.rotateLater(email: e, old: old, new: new) }
            let d = UserDefaults.hs
            // Turning backup on (or a new code) ends an earlier "Turn off" here.
            if newValue != nil { d.set(true, forKey: hereKey); d.removeObject(forKey: offKey); Keychain.set(nil, for: previousKey) }
            else { d.removeObject(forKey: hereKey) }
            // A new or changed code: the server's plan-recovery record needs its lookup (PlanRecord).
            if old != newValue, newValue != nil { PlanRecord.changedSoon() }
            if old != newValue {
                // The last backup and what it sent were for the old code: the new one hasn't been backed up yet.
                d.removeObject(forKey: "lastBackupAt"); d.removeObject(forKey: "lastBackupError"); d.removeObject(forKey: hashKey)
                Task { @MainActor in BackupRunner.shared.reload() }
            }
        }
    }
    static let hereKey = "backupCodeHere"
    private static let previousKey = "backupCodePrevious"
    /// A recovery code an earlier install of HolySteps left on this iPhone (see `code`), until it's used or dismissed.
    static var previousInstallCode: String? { code == nil ? Keychain.get(previousKey) : nil }
    static func forgetPreviousInstallCode() { Keychain.set(nil, for: previousKey) }

    /// Backs up now: one backup at a time, ended within about 90 seconds by success or a clear error (BackupRunner,
    /// AutoBackup.swift). [force] false skips the upload when nothing changed since the last one (the hourly backup).
    /// On failure the reason is in UserDefaults "lastBackupError" (and BackupRunner.shared.error).
    @discardableResult
    static func backUpNow(force: Bool = true) async -> Bool {
        await BackupRunner.shared.run(force: force)
    }

    enum Outcome: Equatable {
        /// Sent; the fingerprint of what was sent (fingerprint(lookup:contentHash:)).
        case uploaded(String)
        /// Nothing changed since the last backup with this code, so nothing was sent.
        case unchanged(String)
        case failed(String)
        /// Stopped on purpose (iOS ended the app's background time): no error to show.
        case cancelled
    }

    /// One backup with [code]: snapshot, seal and write the backup file to the person's own folder (OwnBackup), unless
    /// it's the same as the last one ([stored]) and not forced. Account sync sends encrypted basics unless
    /// this account enabled a full private copy on this device.
    /// Runs off the main thread (BackupRunner starts it detached), so key making and sealing never hold up the screen.
    static func upload(code: String, stored: String?, force: Bool) async -> Outcome {
        syncICloudCode()
        let k = keys(code)
        if Task.isCancelled { return .cancelled }
        let parts = snapshotParts()
        // Something on this phone couldn't be read right now: wait for the next backup rather than replace the last
        // good one with a snapshot missing it (BackupGuard).
        if BackupGuard.mustWait(unreadable: parts.unreadable) { return .failed(BackupGuard.waitMessage) }
        let body = parts.body
        let fp = fingerprint(lookup: k.lookup, contentHash: contentHash(body))
        guard shouldUpload(stored: stored, current: fp, force: force) else { return .unchanged(fp) }
        do {
            let now = Date()
            guard let sealed = try sealedBlob(k, body: body, createdAt: now) else { return .failed("Couldn't seal the backup.") }
            if Task.isCancelled { return .cancelled }
            let file = OwnBackup.file(sealed: sealed, at: now)
            // This phone's own copy first (kept out of device backups), so a cloud folder that's offline never costs
            // the latest backup; the folder's copy is tried again with the next backup.
            guard OwnBackup.writePrivate(file) else { return .failed("Couldn't save the backup on this phone.") }
            // Account continuity does not depend on the optional folder copy. Publish the opaque file as soon as the
            // account is authenticated, then try the person's chosen folder separately below.
            let signedIn = await Account.status.signedIn
            let synced = signedIn ? await syncAccountCopy(file, code: code) : false
            switch OwnBackup.write(file) {
            case .written: break
            case .noFolder: break
            case .accessLost: return .failed(OwnBackup.accessLostMessage)
            case .failed(let m): return .failed(m)
            }
            if signedIn && !synced { return .failed("Saved on this phone. Account sync is pending. Check your connection and sign-in.") }
            if OwnBackup.hasFolder { await OwnBackup.retireServerCopy(k) }
            return .uploaded(fp)
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return .cancelled }
            return .failed(failureMessage(error))
        }
    }

    /// The context the iPhone seals a backup with (Android: androidContext). Both are bound to the code's lookup.
    static func iosContext(_ lookup: String) -> String { "holysteps-backup-ios-v1:\(lookup)" }
    static func androidContext(_ lookup: String) -> String { "holysteps-backup-v1:\(lookup)" }

    /// The sealed backup: exactly the bytes older versions uploaded to /backup/:lookup (the snapshot's JSON, raw DEFLATE,
    /// AES-256-GCM with the recovery code's key). The backup file is these bytes after its header line (OwnBackup).
    static func sealedBlob(_ k: Keys, body: [String: Any], createdAt: Date) throws -> Data? {
        let plain = try (encode(body, createdAt: createdAt) as NSData).compressed(using: .zlib) as Data
        return seal(k.key, plain, context: iosContext(k.lookup))
    }

    /// Opens sealed backup bytes (from the server or a backup file) with the recovery code, without changing anything.
    static func webContext(_ lookup: String) -> String { "holysteps-backup-web-v1:\(lookup)" }

    static func openSealed(_ d: Data, code c: String, keys k: Keys) -> Fetch {
        // A file from the web app (holysteps.org/app, "HSB1 web"): gzip of {v:1, platform:"web", createdAt, ageBand, model}.
        // It is merged into this phone (WebBackupMerge), never put in place of it.
        if let z = open(k.key, d, context: webContext(k.lookup)) {
            guard let plain = try? z.gunzipped(), let j = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
                  (j["v"] as? Int) == 1, let model = j["model"] as? [String: Any] else { return .failed("That backup couldn't be opened with this code.") }
            return .found(Fetched(code: c, keys: k, body: j, defaults: [:], web: model))
        }
        if open(k.key, d, context: androidContext(k.lookup)) != nil {
            return .failed(androidMessage)
        }
        guard let z = open(k.key, d, context: iosContext(k.lookup)),
              let plain = try? (z as NSData).decompressed(using: .zlib) as Data,
              let j = try? JSONSerialization.jsonObject(with: plain) as? [String: Any],
              let b64 = j["defaults"] as? String, let pd = Data(base64Encoded: b64),
              let dict = try? PropertyListSerialization.propertyList(from: pd, format: nil) as? [String: Any] else { return .failed("That backup couldn't be opened with this code.") }
        if (j["v"] as? Int ?? 1) > 1 { return .failed("That backup was made by a newer HolySteps. Update the app and try again.") }
        return .found(Fetched(code: c, keys: k, body: j, defaults: dict))
    }
    static let androidMessage = "That backup was made on an Android phone. It can be restored on Android; on iPhone, start fresh and turn backup on here."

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

    /// Puts a code made before iCloud Keychain copies existed into iCloud Keychain once (called with every backup).
    static func syncICloudCode() {
        if ICloudCode.enabled, let c = code, ICloudCode.read() != c { ICloudCode.save(c) }
    }

    /// "Turn off": stops the hourly backup on this phone until the person turns it on again, and deletes the backup.
    static func turnOff() async {
        // No automatic backup starts from here on, and one on its way ends first: none may land after the delete.
        UserDefaults.hs.set(true, forKey: offKey)
        await BackupRunner.shared.settle()
        // The copy of the code kept for email recovery would open nothing now: ask the server to erase it too.
        if let e = Recovery.state.email { _ = await Recovery.disable(e) }
        Recovery.forgetLocal()
        if let c = code { _ = try? await request(.delete, keys(c)) }
        code = nil
        BackupSchedule.cancel()
    }

    /// A backup downloaded and opened with its recovery code, not yet put on this phone (apply does that).
    struct Fetched {
        /// The recovery code, normalized.
        let code: String
        let keys: Keys
        /// The snapshot as it was sealed, and its settings read back from it.
        let body: [String: Any]
        let defaults: [String: Any]
        /// A web app backup's model (merged into this phone instead of replacing it).
        var web: [String: Any]? = nil
        /// When the backup was made (every iPhone backup carries it).
        var createdAt: Date? { (body["createdAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }
    }

    enum Fetch {
        case found(Fetched)
        case failed(String)
    }

    /// Downloads and opens the backup for this code, then replaces this phone's HolySteps data with it.
    static func restore(_ input: String, owner: String? = nil) async -> String? {
        switch await fetch(input, owner: owner) {
        case .failed(let m): return m
        case .found(let f): await apply(f); return nil
        }
    }

    /// Downloads and opens the backup for this code without changing anything on this phone, so the person can see
    /// when it was made before restoring it (Android's RestoreDialog, "Found a backup from …").
    static func fetch(_ input: String, owner: String? = nil) async -> Fetch {
        guard let c = normalize(input) else { return .failed("That recovery code isn't complete. It has 24 letters and numbers. Dashes and spaces are optional.") }
        // A backup on its way could otherwise land after this restore reads the server.
        await BackupRunner.shared.settle()
        let k = keys(c)
        if let owner {
            guard let url = URL(string: "\(api)/account/phone-vault"),
                  let tok = await AccountStore.shared.serverToken(), await ServerAccount.shared.uid == owner else { return .failed("Sign in again first.") }
            var r = URLRequest(url: url, timeoutInterval: 60)
            r.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            guard let (file, response) = try? await session.data(for: r),
                  let http = response as? HTTPURLResponse, await ServerAccount.shared.uid == owner else { return .failed("Couldn't reach your account. Try again.") }
            if http.statusCode == 200 { return OwnBackup.open(file: file, code: c) }
            if http.statusCode != 404 { return .failed(serverError(file)) }
        }
        guard let (st, d) = try? await request(.get, k) else { return .failed("Couldn't reach the backup server. Check your connection.") }
        if st == 404 || (owner != nil && st == 410) { return .failed("No backup found for that recovery code. Check it and try again.") }
        guard (200..<300).contains(st) else { return .failed(serverError(d)) }
        return openSealed(d, code: c, keys: k)
    }

    /// Replaces this phone's HolySteps data with a fetched backup, then asks for a fresh start (RestoreAftercare).
    static func apply(_ f: Fetched) async {
        if let model = f.web { WebBackupMerge.merge(model); return }
        let c = f.code, k = f.keys, j = f.body, dict = f.defaults
        // A backup started while the person looked at what was found must not land after the data changes.
        await BackupRunner.shared.settle()
        let oldCode = code, rec = Recovery.state   // email recovery as it was before this restore
        let legalAccepted = Legal.accepted
        let ud = UserDefaults.hs
        // The separately sealed cycle section opens with the key on this phone or in iCloud Keychain. A backup without
        // the cycle records (or whose section can't be opened here) keeps the ones already on this phone.
        var restored = dict
        var keepCycle = false
        if (j["cycleLeftOut"] as? Bool) == true {
            if let s = j["cycleSealed"] as? String, let key = CycleBackupKey.find(), let plain = CycleBackupKey.open(key, s),
               let cycle = try? PropertyListSerialization.propertyList(from: plain, format: nil) as? [String: Any] {
                for (k, v) in cycle where isCycleKey(k) { restored[k] = v }
            } else { keepCycle = true }
        }
        func keep(_ key: String) -> Bool { isDeviceKey(key) || (keepCycle && isCycleKey(key)) }
        for (key, _) in ud.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:] where !keep(key) { ud.removeObject(forKey: key) }
        for (key, v) in restored where !keep(key) { ud.set(v, forKey: key) }
        // Re-seal SecureStore's fields with THIS device's own key, so they're protected here too instead of
        // sitting as the plaintext this snapshot carried them as (see snapshot() above).
        for key in SecureStore.managedKeys { SecureStore.resealAfterRestore(key) }
        // Files and pairing keys: only in backups from this version on. An older backup leaves this phone's as they are.
        if let files = j["files"] as? [String: String] {
            try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
            for name in backedUpFiles {
                var url = supportDir.appendingPathComponent(name)
                guard let b64 = files[name], let d = Data(base64Encoded: b64) else { try? FileManager.default.removeItem(at: url); continue }
                // Sealed with this phone's own key (SealedFile): the snapshot carried it as plain bytes inside its own seal.
                try? SealedFile.write(d, to: url, .fg)
                if notInDeviceBackup.contains(name) { var v = URLResourceValues(); v.isExcludedFromBackup = true; try? url.setResourceValues(v) }
            }
        }
        // Map privacy: only in backups from this version on; an older backup leaves this phone's zones as they are.
        if let privacy = j["mapPrivacy"] as? String, !privacy.isEmpty { MapPrivacyStore.restoreText(privacy) }
        if let items = j["keychain"] as? [String: String] {
            for (a, _) in pairingItems() where items[a] == nil { Keychain.set(nil, for: a) }
            for (a, v) in items where isPairingItem(a) { Keychain.set(v, for: a) }
        }
        code = c
        // After every restore: refresh the plan-recovery record for this code (PlanRecord), in the background.
        PlanRecord.changedSoon()
        // What the last backup sent no longer matches this phone's data.
        UserDefaults.hs.removeObject(forKey: hashKey)
        // This phone's recovery email protected the old code: keep it protecting the code now in use.
        if let old = oldCode, old != c, rec.on, let e = rec.email, Recovery.state.email == nil || Recovery.state.email == e {
            Recovery.carryOver(email: e, old: old, new: c)
        }
        // A restore never lands back in first-run: the backup's "onboarded" skips setup, the one-time "Add your email"
        // step counts as done (the reminder in Account and Backup still offers a recovery email), and the Terms
        // accepted on this phone stay accepted even when the backup holds an older acceptance.
        ud.set(true, forKey: Recovery.askedKey)
        if legalAccepted { Legal.accept() }
        // Bring the person's plan back to the account now on this phone, re-arm reminders, refresh widgets, and ask
        // for a fresh start so every screen reads the restored data.
        await MainActor.run { AvatarStore.shared.reload() }
        await RestoreAftercare.didRestore(lookup: k.lookup, auth: k.secret)
    }
}

/// The recovery code's default backup: a copy in the person's iCloud Keychain (a synchronizable Keychain item, end to
/// end encrypted by Apple and synced only to their own devices), so a new iPhone on the same Apple ID can restore
/// without email and without HolySteps ever holding the code. Mirrors Android's Block Store default. The person can
/// turn it off in Backup & restore; email recovery (server escrow) stays a separate opt-in.
enum ICloudCode {
    static let toggleKey = "recoveryCodeICloud"
    static var enabled: Bool { UserDefaults.hs.object(forKey: toggleKey) as? Bool ?? true }
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.holysteps.app.recovery",
         kSecAttrAccount as String: "backupCode", kSecAttrSynchronizable as String: kCFBooleanTrue as Any]
    }
    static func save(_ code: String?) {
        SecItemDelete(query as CFDictionary)
        guard let code, let d = code.data(using: .utf8) else { return }
        var add = query
        add[kSecValueData as String] = d
        // Synced items can't be ThisDeviceOnly; AfterFirstUnlock keeps it readable for the daily backup.
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8).flatMap(Backup.normalize)
    }
    static func setEnabled(_ on: Bool) {
        UserDefaults.hs.set(on, forKey: toggleKey)
        save(on ? Backup.code : nil)
    }
}

struct BackupView: View {
    @State private var code = Backup.code
    @State private var busy = false
    @State private var restoring = false
    @State private var input = ""
    @State private var message = ""
    @ObservedObject private var planClaim = PlanClaim.shared
    @State private var recState = Recovery.state
    @State private var confirmRecOff = false
    @State private var emailSheet: RecoveryEmailRequest?
    @State private var emailRestore = false
    @State private var previousCode = Backup.previousInstallCode
    @State private var emailRestored = false
    @State private var iCloudOn = ICloudCode.enabled
    @State private var iCloudCode = ICloudCode.read()
    /// The backup on its way (by itself every hour, or "Back up now"), and the last one's time or problem.
    @ObservedObject private var runner = BackupRunner.shared

    var body: some View { TeenGuard(screen: "BackupView") { teenGuardedBody } }

    @ViewBuilder private var teenGuardedBody: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Restore an older backup").font(.hs(24)).foregroundStyle(HS.text)
                    // Own backup (OWN-BACKUP-CONTRACT): new backups are files in the person's own folder (OwnBackupView).
                    // This screen restores a backup an older version kept on the HolySteps server, until it's deleted.
                    T("Older versions of HolySteps kept your sealed backup on our server. Restore it here with its recovery code. New backups are a file in a folder you choose (Profile > Backup), and HolySteps deletes the server copy after your first one.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    if planClaim.needsRetry { planClaimCard }
                    keptCard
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
                                D(BackupRunner.statusLine(running: runner.running, lastAt: runner.lastAt))
                                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                if let e = runner.error, !runner.running { D(tr(e)).font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E)) }
                                Toggle(isOn: Binding(get: { iCloudOn }, set: { iCloudOn = $0; ICloudCode.setEnabled($0) })) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        T("Keep my code in iCloud Keychain").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                                        T("End-to-end encrypted by Apple and on your own devices only, so a new iPhone with your Apple ID can restore. HolySteps never sees it.")
                                            .font(.hs(11)).foregroundStyle(HS.textMuted)
                                    }
                                }
                                .tint(HS.goldButton)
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
                        if let ic = iCloudCode, ic != previousCode {
                            // A new iPhone on the same Apple ID: the code from iCloud Keychain, no email or server needed.
                            GlassCard(glow: HS.readable(0x56B892)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    T("Your recovery code is in iCloud Keychain").font(.hs(14, .bold)).foregroundStyle(HS.text)
                                    T("Restore the backup it opens, or turn on a new backup to start fresh.")
                                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                                    GoldButton(title: busy ? "Restoring…" : "Restore with my iCloud Keychain code") {
                                        run { if let e = await Backup.restore(ic) { message = tr(e) } else { afterRestore() } }
                                    }.disabled(busy)
                                }
                            }
                        }
                    }
                    Button(tr("Restore from a recovery code")) { restoring = true }.buttonStyle(.bordered).disabled(busy)
                    Button(tr("Forgot your code? Use email recovery")) { emailRestore = true }.buttonStyle(.bordered).disabled(busy)
                    if busy { ProgressView() }
                    if !message.isEmpty { D(message).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }.padding(20)
            }
        }
        .alert(tr("Restore your backup?"), isPresented: $restoring) {
            TextField("XXXX-XXXX-XXXX-XXXX-XXXX-XXXX", text: $input).textInputAutocapitalization(.characters).autocorrectionDisabled()
            Button(tr("Restore"), role: .destructive) { let i = input; input = ""; run { if let e = await Backup.restore(i) { message = tr(e) } else { afterRestore() } } }
            Button(tr("Cancel"), role: .cancel) { input = "" }
        } message: { D(tr("Enter the 24-character recovery code you saved when you turned on backup. This replaces what HolySteps has on this iPhone with the backup.") + "\n\n" + tr(RecoveryText.codeHelp)) }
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
        // RestoreAftercare shows the "close and open HolySteps again" screen over everything.
        code = Backup.code; previousCode = nil; recState = Recovery.state; message = ""; iCloudCode = ICloudCode.read()
        AppTelemetry.signedIn(method: "restore")   // back into the account from a recovery code or recovery email
    }

    private var planClaimCard: some View {
        GlassCard(glow: HS.readable(0xF59E0B)) {
            VStack(alignment: .leading, spacing: 8) {
                T("Couldn't bring back your plan yet. Try again.").font(.hs(14, .bold)).foregroundStyle(HS.text)
                T("Your data is restored. HolySteps also tries again by itself when you open the app or come back online.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                GoldButton(title: planClaim.working ? "Trying…" : "Try again") { Task { await planClaim.retry() } }
                    .disabled(planClaim.working)
            }
        }
    }

    private var keptCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("What's kept").font(.hs(14, .bold)).foregroundStyle(HS.text)
                T("Your settings (theme, language, reminders, voice and pace, home shortcuts, Cycle lock), prayer list, prayer garden, journals, Bible notes, highlights and bookmarks, devotional and plan progress, streaks and points, sermon notes and reflections, routines, cycle logs, symptoms, temperature, fertility signs, headaches, blood pressure, pregnancy, loss and baby logs, men's and women's care, walks, and your partner and family pairings. Your plan comes back to this account when you restore.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                T("What's not kept").font(.hs(14, .bold)).foregroundStyle(HS.text).padding(.top, 4)
                T("Your sign-in and purchases (they stay with your account and Apple ID), Apple Health data and step counts, downloaded Bible, voice and sermon audio (download them again), skin journal photos, sleep recordings, and your postpartum check-ins, daily moods and safety plan, which never leave this phone.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
            }
        }
    }

    @ViewBuilder private var recoveryCard: some View {
        // Recovery email has ended: someone who still has it saves their code, then HolySteps' copy is deleted.
        EscrowRetireCard { recState = Recovery.state }
        T("Keep your recovery code safe. Signed-in adults can restore an encrypted account backup on another device.")
            .font(.hs(11)).foregroundStyle(HS.textMuted)
    }

    private func run(_ f: @escaping () async -> Void) { busy = true; Task { await f(); busy = false } }
}
