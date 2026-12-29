import XCTest
@testable import HolySteps

final class CompletePromotionTests: XCTestCase {
    @MainActor func testOnlyTheTwoAdvertisedProductsMatch() {
        for (sku, item) in StoreKitManager.itemIdByProductId {
            switch sku {
            case "com.holysteps.app.complete.monthly":
                XCTAssertEqual(CompletePromotion.match(sku), .monthly)
            case "com.holysteps.app.complete.yearly":
                XCTAssertEqual(CompletePromotion.match(sku), .yearly)
            default:
                XCTAssertNil(CompletePromotion.match(sku), item)
            }
        }
        XCTAssertNil(CompletePromotion.match("complete_monthly"))
        XCTAssertNil(CompletePromotion.match("com.holysteps.app.complete.annual"))
        XCTAssertNil(CompletePromotion.match(""))
    }

    @MainActor func testTermAndAccountProtections() throws {
        for offer in [CompletePromotion.monthly, .yearly] {
            let product = try XCTUnwrap(StoreKitManager.productIdsByItem[offer.rawValue])
            XCTAssertEqual(CompletePromotion.match(product), offer)
            XCTAssertEqual(StoreKitManager.plans(forItem: offer.rawValue), Set(Plan.allCases))
            XCTAssertTrue(StoreKitManager.forSaleInApp(offer.rawValue))
            XCTAssertTrue(StoreKitManager.subscriptionItemIds.contains(offer.rawValue))
        }
        XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: true, loading: false, missing: false,
                                                  hasSubscription: true, canSwitch: false), .manage)
    }
}
