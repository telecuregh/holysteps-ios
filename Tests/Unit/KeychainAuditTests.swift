import XCTest
import Security
@testable import HolySteps

/// Every Keychain item is this device only, except the recovery code's iCloud copy and the cycle section's key.
final class KeychainAuditTests: XCTestCase {
    func testMovableClassesMapToThisDeviceOnly() {
        XCTAssertEqual(KeychainAudit.thisDeviceOnly(for: kSecAttrAccessibleAfterFirstUnlock as String) as String?,
                       kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        XCTAssertEqual(KeychainAudit.thisDeviceOnly(for: kSecAttrAccessibleWhenUnlocked as String) as String?,
                       kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        XCTAssertNil(KeychainAudit.thisDeviceOnly(for: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))
        XCTAssertNil(KeychainAudit.thisDeviceOnly(for: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))
    }

    func testOnlyTheRecoveryCodeAndCycleKeyMayTravel() {
        let afu = kSecAttrAccessibleAfterFirstUnlock as String, local = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        XCTAssertFalse(KeychainAudit.needsFix(service: "com.holysteps.app.recovery", accessible: afu, synchronizable: true))
        XCTAssertFalse(KeychainAudit.needsFix(service: "com.holysteps.app.cyclebackup", accessible: afu, synchronizable: true))
        XCTAssertTrue(KeychainAudit.needsFix(service: "com.holysteps.app", accessible: afu, synchronizable: false))
        XCTAssertTrue(KeychainAudit.needsFix(service: "com.holysteps.app", accessible: local, synchronizable: true))
        XCTAssertFalse(KeychainAudit.needsFix(service: "com.holysteps.app.sealed", accessible: local, synchronizable: false))
    }

    func testRunningItNeverThrowsOrCrashes() { KeychainAudit.run() }
}

/// Share-sheet exports left in tmp are removed once they are an hour old; nothing else in tmp is touched.
final class TempExportsTests: XCTestCase {
    func testOldExportsAreRemovedOthersKept() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tmp-exports-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for n in ["holysteps-cycle-2026-12-01.csv", "HolySteps-my-data-2026-12-01.zip", "other.bin"] {
            try Data("x".utf8).write(to: dir.appendingPathComponent(n))
        }
        TempExports.purge(in: dir, now: Date())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 3, "fresh exports may still be shared")
        TempExports.purge(in: dir, now: Date().addingTimeInterval(2 * 3600))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["other.bin"])
    }
}
