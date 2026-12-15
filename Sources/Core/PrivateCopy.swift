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
