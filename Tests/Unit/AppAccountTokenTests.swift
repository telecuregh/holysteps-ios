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

    /// Choose 2's pair call lives in ChooseTwo.swift (the only place that may send a bearer), not in the purchase code.
    func testChooseTwoWiring() throws {
        let c = try source("Sources/Core/ChooseTwo.swift")
        XCTAssertTrue(c.contains("/holysteps/api/plans/choose-two"))
        let s = try source("Sources/Account/StoreKitManager.swift")
        XCTAssertTrue(s.contains("ChooseTwo.reserve"), "the pair is recorded before the store purchase")
        XCTAssertLessThan(s.range(of: "ChooseTwo.reserve")!.lowerBound, s.range(of: "present(product)")!.lowerBound)
    }

    @MainActor
    func testPartialCatalogNeedsExactProductEvenIfLegacyExists() {
        let active = StoreKitManager.productIdsByItem.filter { StoreKitManager.forSaleInApp($0.key) }
        var ids = Set(active.values)
        // Six individual or bundle choices at two billing intervals, plus Family yearly.
        // Couple remains restore-only. Reject a missing plan even if an unrelated SKU replaces it.
        let expected: Set<String> = [
            "faith_monthly", "faith_yearly", "fitness_monthly", "fitness_yearly",
            "cycle_monthly", "cycle_yearly", "wellness_monthly", "wellness_yearly",
            "choose2_monthly", "choose2_yearly", "complete_monthly", "complete_yearly", "family_yearly"
        ]
        XCTAssertEqual(Set(active.keys), expected)
        XCTAssertEqual(ids.count, expected.count, "Every offer needs a distinct Apple product ID")
        XCTAssertEqual(active["choose2_monthly"], "com.holysteps.app.choose2.monthly")
        XCTAssertEqual(active["choose2_yearly"], "com.holysteps.app.unified.choose2.yearly")
        XCTAssertTrue(StoreKitManager.missingItems(in: ids).isEmpty)
        for (item, id) in active {
            ids.remove(id)
            let legacy = StoreKitManager.legacyProductIdsByItem[item] ?? []
            XCTAssertEqual(StoreKitManager.missingItems(in: ids.union(legacy)), [item])
            ids.insert(id)
        }
    }

    func testItemPlans() {
        XCTAssertEqual(StoreKitManager.plans(forItem: "complete_yearly"), Set(Plan.allCases))
        XCTAssertEqual(StoreKitManager.plans(forItem: "family_yearly"), Set(Plan.allCases))
        XCTAssertEqual(StoreKitManager.plans(forItem: "couple_yearly"), [.faith, .cycle, .wellness])
        XCTAssertEqual(StoreKitManager.plans(forItem: "faith_monthly"), [.faith])
        XCTAssertEqual(StoreKitManager.plans(forItem: "choose2_yearly", chosenPair: ["fitness", "cycle"]), [.fitness, .cycle])
        // Choose 2 opens exactly its two plans; the other two stay locked.
        let two = StoreKitManager.plans(forItem: "choose2_monthly", chosenPair: ["faith", "wellness"])
        XCTAssertEqual(two, [.faith, .wellness]); XCTAssertFalse(two.contains(.fitness)); XCTAssertFalse(two.contains(.cycle))
    }

    func testPlanClockNeverGoesBackAndAsksForACheckIn() {
        XCTAssertEqual(PlanClock.anchored(wallMs: 1_000, lastSeenMs: 5_000), 5_000, "a clock set back doesn't reopen plans")
        XCTAssertEqual(PlanClock.anchored(wallMs: 9_000, lastSeenMs: 5_000), 9_000)
        let day: Int64 = 86_400_000
        XCTAssertFalse(PlanClock.needsCheckIn(nowMs: 29 * day, lastOnlineMs: 1))
        XCTAssertTrue(PlanClock.needsCheckIn(nowMs: 32 * day, lastOnlineMs: 1))
    }
}

/// Owner decision 2: the one-time move of an older account (LegacyAccountMigration).
final class LegacyMoveTests: XCTestCase {
    func testAfterThePurgeNothingIsDeletedAndItNeverLoops() {
        XCTAssertTrue(LegacyAccountMigration.purged(code: 410, data: Data()))
        XCTAssertTrue(LegacyAccountMigration.purged(code: 200, data: Data(#"{"v":1,"records":0}"#.utf8)))
        XCTAssertFalse(LegacyAccountMigration.purged(code: 200, data: Data(#"{"v":1,"records":3}"#.utf8)))
        XCTAssertFalse(LegacyAccountMigration.purged(code: 503, data: Data()))
        XCTAssertFalse(LegacyAccountMigration.purged(code: 0, data: Data()))
        XCTAssertEqual(LegacyAccountMigration.noticeLines(purged: true),
                       ["Your old online copy was removed when HolySteps moved to on-device storage. Everything on this phone is kept."])
    }

    @MainActor func testFinishSignsOutOnceAndKeepsLocalData() {
        let d = UserDefaults.hs
        d.set("Ruth", forKey: "name")
        LegacyAccountMigration.finish(purged: true)
        XCTAssertTrue(d.bool(forKey: LegacyAccountMigration.doneKey), "never tried again")
        XCTAssertEqual(d.string(forKey: LegacyAccountMigration.noticeKey), "purged")
        XCTAssertEqual(d.string(forKey: "name"), "Ruth", "the phone's own data is kept")
        XCTAssertFalse(LegacyAccount.present)
        d.removeObject(forKey: LegacyAccountMigration.doneKey); d.removeObject(forKey: LegacyAccountMigration.noticeKey)
    }

    func testDeleteCountsOnlyWhenTheServerConfirms() {
        XCTAssertTrue(LegacyAccountMigration.deleted(code: 200, json: ["deleted": true]))
        XCTAssertFalse(LegacyAccountMigration.deleted(code: 202, json: ["deleted": false, "remaining": 2]))
        XCTAssertTrue(LegacyAccountMigration.deleted(code: 410, json: [:]))
        XCTAssertFalse(LegacyAccountMigration.deleted(code: nil, json: [:]))
        XCTAssertTrue(LegacyAccountMigration.body().isEmpty, "the request carries nothing but the old sign-in")
    }
}
