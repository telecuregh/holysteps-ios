import XCTest
@testable import HolySteps

@MainActor
final class StoreKitCatalogTests: XCTestCase {
    func testPartialCatalogOnlyExposesReturnedProducts() {
        let returned: Set<String> = [
            "com.holysteps.app.complete.monthly",
            "com.holysteps.app.unified.calm.monthly",
        ]

        XCTAssertEqual(
            StoreKitManager.sellableItemIds(returnedProductIds: returned),
            ["complete_monthly", "faith_monthly"]
        )
    }

    func testCoupleIsHardBlockedEvenWhenStoreKitReturnsIt() {
        let returned: Set<String> = [
            "com.holysteps.app.unified.couple.yearly",
            "com.holysteps.app.unified.family.yearly",
        ]

        XCTAssertEqual(
            StoreKitManager.sellableItemIds(returnedProductIds: returned),
            ["family_yearly"]
        )
    }
}
