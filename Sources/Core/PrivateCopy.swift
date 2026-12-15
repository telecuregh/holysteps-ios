import UIKit

/// Copying something personal (a prayer, a Faith Chat answer): on this iPhone's clipboard only (no Universal Clipboard to
/// other devices) and gone after ten minutes, like the recovery code's copy (BackupOnboarding).
enum PrivateCopy {
    static let lifetime: TimeInterval = 600
    static func copy(_ text: String) {
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: text]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(lifetime)])
    }
}

/// Files made only to hand to the share sheet (cycle CSV, doctor and health PDFs, the walk card, "My data" zip) are
/// written to tmp in the clear, as they must be for another app to read them. They are removed at the next launch
/// once they are an hour old, instead of waiting for iOS to clear tmp.
enum TempExports {
    static let prefixes = ["holysteps-", "HolySteps-my-data-", "HolySteps walk"]
    static let maxAge: TimeInterval = 3600

    static func isExport(_ name: String) -> Bool { prefixes.contains { name.hasPrefix($0) } }

    static func purge(in dir: URL = FileManager.default.temporaryDirectory, now: Date = Date()) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for f in files where isExport(f.lastPathComponent) {
            let at = (try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if now.timeIntervalSince(at) > maxAge { try? fm.removeItem(at: f) }
        }
    }
}
