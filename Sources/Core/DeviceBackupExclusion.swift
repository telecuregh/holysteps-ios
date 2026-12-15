import Foundation

/// Keeps HolySteps' personal data out of iCloud and computer device backups (owner decision, Dec 9 2026,
/// "subpoena-free"). An iCloud backup without Advanced Data Protection can be opened by Apple, and so reached by a
/// subpoena to Apple. People keep their data through HolySteps' own encrypted backup, which only their recovery code
/// opens (Backup.swift).
///
/// The flag is set on the folders, not only the files: UserDefaults and atomic writes replace files, and a replaced file
/// loses its own flag, while a folder's flag covers everything inside it. Run at every launch (it's cheap), so a folder
/// that iOS or a restore recreated is excluded again. The Keychain items HolySteps writes are already "this device only",
/// so they never go into a backup.
enum DeviceBackupExclusion {
    /// The folders holding what the person logged: settings and everything kept in UserDefaults (Library/Preferences),
    /// Application Support (baby log, walks, sermon notes, the profile photo, cycle files), Documents, and the widgets'
    /// shared app-group folder.
    static func personalFolders(fm: FileManager = .default) -> [URL] {
        var out: [URL] = []
        let lib = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        out.append(lib.appendingPathComponent("Preferences", isDirectory: true))
        // The sealed store and relay replicas (SealedDefaults): their keys are ThisDeviceOnly anyway.
        out.append(lib.appendingPathComponent("HolyStepsSealed", isDirectory: true))
        out.append(fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
        out.append(fm.urls(for: .documentDirectory, in: .userDomainMask)[0])
        if let group = fm.containerURL(forSecurityApplicationGroupIdentifier: SharedState.group) {
            out.append(group.appendingPathComponent("Library/Preferences", isDirectory: true))
            out.append(group.appendingPathComponent("Library/Application Support", isDirectory: true))
        }
        return out
    }

    /// Excludes every personal folder (creating it if it doesn't exist yet, so the flag is there before data is).
    static func apply(fm: FileManager = .default) {
        for dir in personalFolders(fm: fm) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            exclude(dir)
        }
    }

    /// Sets isExcludedFromBackup on one file or folder.
    static func exclude(_ url: URL) {
        var u = url
        var v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? u.setResourceValues(v)
    }

    /// Whether [url] is excluded (for the tests and the privacy screen).
    static func isExcluded(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true
    }
}
