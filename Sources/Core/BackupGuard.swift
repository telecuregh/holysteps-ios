import Foundation

/// A backup never replaces the last good one with a snapshot that is missing something this phone has (audit D2).
///
/// iOS keeps walks.json, baby.json, baby_share.json and sermon-notes.json with complete file protection: while the
/// screen is locked they can't be read, and the hourly backup can run then (BackupSchedule). It used to skip such
/// a file silently and upload the rest, so a restore could bring back a phone without its walks, baby log or zones.
/// Now BackupRunner doesn't start while protected data is unavailable, and if anything that is on the phone still
/// can't be read when the snapshot is made, the upload waits for the next backup instead.
enum BackupGuard {
    /// A part that is on this phone but couldn't be read: the file exists and reading it gave nothing.
    static func isUnreadable(exists: Bool, read: Data?) -> Bool { exists && read == nil }

    /// The sealed settings classes (SealedDefaults "bg"/"fg") that couldn't be opened, as unreadable parts.
    static func sealedUnreadable(_ classes: [String]) -> [String] { classes.sorted().map { "sealed:" + $0 } }

    /// Whether this snapshot must not be uploaded ([unreadable]: Backup.snapshotParts).
    static func mustWait(unreadable: [String]) -> Bool { !unreadable.isEmpty }

    /// Shown on the backup screen if it happens while the phone is unlocked (rare: the phone locked mid-backup).
    static let waitMessage = "Some of your HolySteps data couldn't be read just now, so this backup waited. It will try again soon."
}
