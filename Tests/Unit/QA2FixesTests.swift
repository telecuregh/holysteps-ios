import XCTest
@testable import HolySteps

/// Fixes from the Dec 10 2026 second, deeper QA pass (audit/qa2/IOS.md).
final class QA2FixesTests: XCTestCase {

    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: App Store purchases (QA2-IAP-1)

    /// A purchase the server never confirmed stays unfinished, so StoreKit hands it over again at the next launch and the
    /// plan still switches on; only an answer that settles it finishes the transaction.
    func testServerUnreachableLeavesThePurchaseUnfinished() {
        XCTAssertFalse(StoreKitManager.finishesTransaction(serverStatus: nil), "offline, or no sign-in yet")
        for transient in [401, 408, 429, 500, 502, 503] {
            XCTAssertFalse(StoreKitManager.finishesTransaction(serverStatus: transient), "\(transient)")
        }
        for settled in [200, 201, 400, 403, 409] {
            XCTAssertTrue(StoreKitManager.finishesTransaction(serverStatus: settled), "\(settled)")
        }
    }

}
