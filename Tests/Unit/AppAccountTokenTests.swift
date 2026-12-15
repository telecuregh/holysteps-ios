import XCTest
@testable import HolySteps

/// Owner decision 1 (local-only): an App Store purchase carries no appAccountToken derived from any HolySteps id, and
/// nothing about it is sent with an account token. StoreKit 2 verifies entitlements on the phone.
final class AppAccountTokenTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testPurchaseCarriesNoAccountToken() throws {
        let s = try source("Sources/Account/StoreKitManager.swift")
        XCTAssertFalse(s.contains(".appAccountToken("), "no appAccountToken on purchases")
        XCTAssertFalse(s.contains("Authorization"), "no account token with purchases")
        XCTAssertFalse(s.contains("/apple/verify"), "the old account-binding verify is gone")
    }

    func testItemPlans() {
        XCTAssertEqual(StoreKitManager.plans(forItem: "complete_yearly"), Set(Plan.allCases))
        XCTAssertEqual(StoreKitManager.plans(forItem: "family_yearly"), Set(Plan.allCases))
        XCTAssertEqual(StoreKitManager.plans(forItem: "couple_yearly"), [.faith, .cycle, .wellness])
        XCTAssertEqual(StoreKitManager.plans(forItem: "faith_monthly"), [.faith])
        XCTAssertEqual(StoreKitManager.plans(forItem: "choose2_yearly", chosenPair: ["fitness", "cycle"]), [.fitness, .cycle])
    }

    func testPlanClockNeverGoesBackAndAsksForACheckIn() {
        XCTAssertEqual(PlanClock.anchored(wallMs: 1_000, lastSeenMs: 5_000), 5_000, "a clock set back doesn't reopen plans")
        XCTAssertEqual(PlanClock.anchored(wallMs: 9_000, lastSeenMs: 5_000), 9_000)
        let day: Int64 = 86_400_000
        XCTAssertFalse(PlanClock.needsCheckIn(nowMs: 29 * day, lastOnlineMs: 1))
        XCTAssertTrue(PlanClock.needsCheckIn(nowMs: 32 * day, lastOnlineMs: 1))
    }
}
