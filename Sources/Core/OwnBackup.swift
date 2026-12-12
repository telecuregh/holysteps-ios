import Foundation

/// The person's own backup (OWN-BACKUP-CONTRACT.md, Dec 11 2026): HolySteps stops keeping backups on its server. The
/// sealed backup goes into one file, HolySteps-backup.hsb, in a folder the person picks once in Files (any place they
/// like: On My iPhone, iCloud Drive, another cloud's folder). HolySteps never picks the place, never uses CloudKit or
/// the iCloud key-value store, and adds nothing to iCloud device backups (the Dec 9 decision, DeviceBackupExclusion).
///
/// The file is a header line, `HSB1 ios <unix-seconds>\n`, then exactly the sealed blob older versions uploaded to
/// `/backup/:lookup` (Backup.sealedBlob). Restoring strips the header and opens the rest with the recovery code, the
/// same way a server restore does (Backup.openSealed). Android writes the same format with `android`.
enum OwnBackup {
    static let fileName = "HolySteps-backup.hsb"
    static let magic = "HSB1"
    static let platform = "ios"

    // Every key starts with "ownBackup.": Backup.isDeviceKey keeps them on this phone (a folder is this phone's own).
    /// A security-scoped bookmark to the folder the person picked.
    static let bookmarkKey = "ownBackup.folder"
    /// The folder's name, to show.
    static let folderNameKey = "ownBackup.folderName"
    /// The folder can't be reached any more (moved, deleted, or access was taken away): "Choose folder again".
    static let accessLostKey = "ownBackup.accessLost"
    /// The lookup whose server copy was deleted after the first own backup with that code (OWN-BACKUP-CONTRACT 5).
    static let serverDeletedKey = "ownBackup.serverDeleted"

    /// Where the folder is: "phone" (On My iPhone), "icloud" (iCloud Drive) or "cloud" (another cloud drive's folder).
    static let locationKey = "ownBackup.location"
    /// The cloud drive's own name for a third-party folder (Google Drive, OneDrive, Dropbox…), when iOS gives one.
    static let providerKey = "ownBackup.provider"

    static let noFolderMessage = "Choose a folder for your backup."
    static let offlineMessage = "Your cloud folder couldn't be reached. Your backup is saved on this iPhone and goes to the folder next time."
    static let accessLostMessage = "HolySteps can't reach your backup folder anymore. Choose the folder again."

    // MARK: The file (pure)

    /// `HSB1 ios <unix-seconds>\n`.
    static func header(platform: String = platform, at date: Date) -> Data {
        Data("\(magic) \(platform) \(Int64(date.timeIntervalSince1970))\n".utf8)
    }

    /// The whole backup file: the header line, then the sealed blob.
    static func file(sealed: Data, at date: Date, platform: String = platform) -> Data {
        header(platform: platform, at: date) + sealed
    }

    struct Parsed: Equatable {
        let platform: String
        let createdAt: Date
        let sealed: Data
    }

    /// Reads a backup file's header; nil when it isn't one.
    static func parse(_ data: Data) -> Parsed? {
        let bytes = [UInt8](data.prefix(64))
        guard let nl = bytes.firstIndex(of: 0x0A), nl > 0,
              let line = String(bytes: bytes[0..<nl], encoding: .ascii) else { return nil }
        let parts = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == magic, parts[1] == "ios" || parts[1] == "android",
              let secs = Int64(parts[2]), secs >= 0 else { return nil }
        let sealed = data.subdata(in: (data.startIndex + nl + 1)..<data.endIndex)
        guard sealed.count >= 32 else { return nil }
        return Parsed(platform: parts[1], createdAt: Date(timeIntervalSince1970: TimeInterval(secs)), sealed: sealed)
    }

    /// Opens a backup file with a recovery code, without changing anything on this phone. Slow (the code's key takes
    /// 120,000 rounds to make): call it off the main thread.
    static func open(file data: Data, code input: String) -> Backup.Fetch {
        guard let p = parse(data) else { return .failed("That isn't a HolySteps backup file.") }
        guard let c = Backup.normalize(input) else {
            return .failed("That recovery code isn't complete. It has 24 letters and numbers. Dashes and spaces are optional.")
        }
        return Backup.openSealed(p.sealed, code: c, keys: Backup.keys(c))
    }

    // MARK: The folder

    /// A folder is chosen (it may still turn out to be unreachable when the next backup is written).
    static var hasFolder: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }
    static var folderName: String? { UserDefaults.standard.string(forKey: folderNameKey) }
    static var accessLost: Bool { UserDefaults.standard.bool(forKey: accessLostKey) }

    /// Keeps the folder the person picked (from the folder picker). False if iOS won't let HolySteps keep it.
    @discardableResult
    static func setFolder(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return false }
        let d = UserDefaults.standard
        d.set(bookmark, forKey: bookmarkKey)
        d.set(url.lastPathComponent, forKey: folderNameKey)
        let place = location(of: url)
        d.set(place.kind, forKey: locationKey)
        if let name = place.provider { d.set(name, forKey: providerKey) } else { d.removeObject(forKey: providerKey) }
        d.removeObject(forKey: accessLostKey)
        // A new folder holds no backup yet: the next one is written even if nothing changed.
        d.removeObject(forKey: Backup.hashKey)
        d.removeObject(forKey: "lastBackupError")
        return true
    }

    static func forgetFolder() {
        let d = UserDefaults.standard
        for k in [bookmarkKey, folderNameKey, accessLostKey, locationKey, providerKey] { d.removeObject(forKey: k) }
    }

    /// Where a picked folder lives, from what iOS says about it (called while its security scope is open). Any Files
    /// location may be picked: On My iPhone, iCloud Drive, or a cloud drive app that offers folders.
    static func location(of url: URL) -> (kind: String, provider: String?) {
        let v = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemContainerDisplayNameKey])
        return locationKind(path: url.path, ubiquitous: v?.isUbiquitousItem == true, containerName: v?.ubiquitousItemContainerDisplayName)
    }

    /// Pure (tested): iCloud Drive's folders live under "Mobile Documents"; another provider's items are ubiquitous.
    static func locationKind(path: String, ubiquitous: Bool, containerName: String?) -> (kind: String, provider: String?) {
        if path.contains("/Mobile Documents/") { return ("icloud", "iCloud Drive") }
        if ubiquitous { return ("cloud", containerName.flatMap { $0.isEmpty ? nil : $0 }) }
        return ("phone", nil)
    }

    static var place: String? { UserDefaults.standard.string(forKey: locationKey) }
    static var providerName: String? { UserDefaults.standard.string(forKey: providerKey) }

    // MARK: This phone's own copy

    /// The latest backup file, also kept in Application Support (kept out of iCloud and computer device backups by
    /// DeviceBackupExclusion), so it's never lost while a cloud folder is offline.
    static var privateURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("own-backup", isDirectory: true).appendingPathComponent(fileName)
    }

    @discardableResult
    static func writePrivate(_ file: Data) -> Bool {
        let dir = privateURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        DeviceBackupExclusion.exclude(dir)
        return (try? file.write(to: privateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// The folder from its bookmark, refreshing a stale bookmark; nil when it can't be resolved.
    static func resolveFolder() -> URL? {
        let d = UserDefaults.standard
        guard let bookmark = d.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) { d.set(fresh, forKey: bookmarkKey) }
        }
        return url
    }

    /// The backup file already in [folder] (picked just now), if there is one, read before anything replaces it.
    static func existingFile(in folder: URL) -> Data? {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var out: Data?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder.appendingPathComponent(fileName), options: [], error: &err) { url in
            out = try? Data(contentsOf: url)
        }
        return out.flatMap { parse($0) != nil ? $0 : nil }
    }

    enum WriteResult: Equatable {
        case written
        case noFolder
        case accessLost
        case failed(String)
    }

    /// Writes the backup file into the chosen folder: to a temporary file next to it, then swapped in, so a backup cut
    /// short never leaves half a file. Coordinated, so a cloud folder's app sees one complete change.
    static func write(_ file: Data) -> WriteResult {
        guard hasFolder else { return .noFolder }
        guard let folder = resolveFolder() else { markLost(); return .accessLost }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { markLost(); return .accessLost }
        let dest = folder.appendingPathComponent(fileName)
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: dest, options: .forReplacing, error: &coordError) { url in
            writeError = replace(url, with: file)
        }
        if let e = writeError ?? coordError {
            if isPermission(e) { markLost(); return .accessLost }
            // Most often a cloud drive that's offline: the copy on this phone is kept, and the next backup tries again.
            return .failed(offlineMessage)
        }
        UserDefaults.standard.removeObject(forKey: accessLostKey)
        return .written
    }

    /// Temporary file, then rename over the old one. nil when it worked.
    static func replace(_ url: URL, with data: Data) -> Error? {
        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(fileName).\(UUID().uuidString).tmp")
        do {
            try data.write(to: tmp)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
            return nil
        } catch {
            try? fm.removeItem(at: tmp)
            // Some file providers refuse a swap: an atomic write of the whole file still never leaves half a file.
            do { try data.write(to: url, options: .atomic); return nil } catch { return error }
        }
    }

    private static func isPermission(_ e: Error) -> Bool {
        let n = e as NSError
        let codes = [NSFileReadNoPermissionError, NSFileWriteNoPermissionError, NSFileNoSuchFileError, NSFileReadNoSuchFileError]
        return n.domain == NSCocoaErrorDomain && codes.contains(n.code) || (n.domain == NSPOSIXErrorDomain && [1, 2, 13].contains(n.code))
    }

    private static func markLost() { UserDefaults.standard.set(true, forKey: accessLostKey) }

    // MARK: Retiring the server copy

    /// After the first backup file with this code is written, asks the server once to delete the backup an older
    /// version kept there (same auth as before), and remembers it did. A plan still comes back on a new phone: the
    /// server keeps only its small hashed plan-recovery record (OWN-BACKUP-CONTRACT 5).
    static func retireServerCopy(_ k: Backup.Keys) async {
        let d = UserDefaults.standard
        guard d.string(forKey: serverDeletedKey) != k.lookup else { return }
        guard let (status, _) = try? await Backup.request(.delete, k) else { return }
        if (200..<300).contains(status) || status == 404 { d.set(k.lookup, forKey: serverDeletedKey) }
    }

    // MARK: The switch

    /// "Back up automatically" is on: a recovery code is here and backup wasn't turned off.
    static var isOn: Bool { Backup.code != nil && !Backup.offByChoice && !TeenProfile.isTeen }

    /// Makes sure there's a recovery code to seal with. A code an earlier install left on this iPhone is used again,
    /// so its older backup files still open (and a folder that holds one offers to restore it first).
    static func prepareCode() {
        if Backup.code != nil {
            UserDefaults.standard.removeObject(forKey: Backup.offKey)
            return
        }
        Backup.code = Backup.previousInstallCode ?? Backup.newCode()
    }

    /// Turns automatic backups off on this phone. The recovery code stays, so the files already saved still open.
    @MainActor static func turnOff() async {
        UserDefaults.standard.set(true, forKey: Backup.offKey)
        await BackupRunner.shared.settle()
        BackupSchedule.cancel()
        BackupRunner.shared.reload()
    }
}

/// The one-time sheet after the update for people who already used HolySteps (OWN-BACKUP-CONTRACT 3): the same switch
/// as at sign-up, and the folder. Never shown in UI test runs (-uiTestReset): a sheet that opens by itself covered the
/// tabs in UI tests before.
enum OwnBackupIntro {
    static let stateKey = "ownBackup.intro"
    /// "due" (an earlier user, not shown yet), "skip" (a new install: setup asks) or "seen".
    static var state: String { UserDefaults.standard.string(forKey: stateKey) ?? "" }

    static func decide(defaults d: UserDefaults = .standard, uiTest: Bool = ProcessInfo.processInfo.arguments.contains("-uiTestReset")) {
        guard d.string(forKey: stateKey) == nil else { return }
        if uiTest { d.set("skip", forKey: stateKey); return }
        let earlierUser = d.bool(forKey: "onboarded") || d.object(forKey: "name") != nil
        d.set(earlierUser ? "due" : "skip", forKey: stateKey)
    }

    /// Whether the sheet shows now.
    static func shows(defaults d: UserDefaults = .standard, uiTest: Bool = ProcessInfo.processInfo.arguments.contains("-uiTestReset")) -> Bool {
        !uiTest && !TeenProfile.isTeen && d.string(forKey: stateKey) == "due"
    }

    static func markSeen(defaults d: UserDefaults = .standard) { d.set("seen", forKey: stateKey) }
}
