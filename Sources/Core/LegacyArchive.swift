import Foundation

/// The person's own words from groups made before end-to-end encryption (church sermon comments, reading-group notes),
/// kept on this phone before the plain copies on the server go (REVIEW.md 5 and S8: the server purge deletes legacy
/// documents after the forced update). Before this member's own legacy documents are deleted, each is copied here and,
/// if the sealed group doesn't have it yet, into the sealed group too (SG.carryOwn). The file lives in Application
/// Support, out of iCloud device backups like everything else, and travels in the encrypted HolySteps backup
/// (Backup.backedUpFiles).
enum LegacyArchive {
    static let fileName = "legacy-archive.json"

    struct Entry: Codable, Equatable {
        /// "sermonComment" or "readingNote".
        var kind: String
        /// The legacy document's path (so the same one is never kept twice).
        var path: String
        /// Where it was written: the church or reading group's name.
        var group: String
        var text: String
        /// When it was first written (ms).
        var at: Int64
        /// The sermon id or the reading day, when there is one.
        var ref: String = ""
    }

    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(fileName)
    }

    static func all(at url: URL = url) -> [Entry] {
        guard let d = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
    }

    /// Adds [entries] that aren't kept yet. Returns false only when the file couldn't be written, so the caller keeps
    /// the server copies until it can.
    @discardableResult
    static func keep(_ entries: [Entry], at url: URL = url) -> Bool {
        guard !entries.isEmpty else { return true }
        var list = all(at: url)
        let have = Set(list.map(\.path))
        list += entries.filter { !have.contains($0.path) && !$0.text.isEmpty }
        list.sort { $0.at < $1.at }
        guard let d = try? JSONEncoder().encode(list) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try d.write(to: url, options: [.atomic, .completeFileProtection])
        } catch { return false }
        DeviceBackupExclusion.exclude(url)
        return true
    }
}
