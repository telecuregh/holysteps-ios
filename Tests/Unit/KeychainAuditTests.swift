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
