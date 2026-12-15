import XCTest
@testable import HolySteps

/// A backup never uploads a snapshot missing something the phone has (audit D2): a file kept with complete
/// protection can't be read while the screen is locked, and that must hold the upload back, not drop the file.
final class BackupGuardTests: XCTestCase {
    func testAFileThatIsThereButCantBeReadHoldsTheBackup() {
        XCTAssertTrue(BackupGuard.isUnreadable(exists: true, read: nil), "walks.json locked: wait")
        XCTAssertFalse(BackupGuard.isUnreadable(exists: false, read: nil), "no baby log yet: nothing missing")
        XCTAssertFalse(BackupGuard.isUnreadable(exists: true, read: Data("[]".utf8)))
        XCTAssertTrue(BackupGuard.mustWait(unreadable: ["walks.json"]))
        XCTAssertTrue(BackupGuard.mustWait(unreadable: ["mapPrivacy"]))
        XCTAssertFalse(BackupGuard.mustWait(unreadable: []))
        XCTAssertFalse(BackupGuard.waitMessage.isEmpty)
    }

    /// The sealed settings (SealedDefaults): a class that can't be opened (fg while locked) holds the upload back.
    func testAClosedSealedClassHoldsTheBackup() {
        XCTAssertEqual(BackupGuard.sealedUnreadable(["fg"]), ["sealed:fg"])
        XCTAssertEqual(BackupGuard.sealedUnreadable(["fg", "bg"]), ["sealed:bg", "sealed:fg"])
        XCTAssertTrue(BackupGuard.mustWait(unreadable: BackupGuard.sealedUnreadable(["fg"])))
        XCTAssertFalse(BackupGuard.mustWait(unreadable: BackupGuard.sealedUnreadable([])))
    }
}
