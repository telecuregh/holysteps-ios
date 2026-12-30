import StoreKit
import XCTest
@testable import HolySteps

/// Separate read-only check of the published monthly offers. No purchase,
/// account credentials, subscription actions or test catalog are used.
final class CatalogReadTests: XCTestCase {
    @MainActor func testMonthlyOffers() async throws {
        let faith = try XCTUnwrap(StoreKitManager.productIdsByItem["faith_monthly"])
        let complete = try XCTUnwrap(StoreKitManager.productIdsByItem["complete_monthly"])
        let ids = Set([faith, complete])
        XCTAssertEqual(ids.count, 2)
        let catalog = try await Product.products(for: ids)
        XCTAssertEqual(Set(catalog.map(\.id)), ids)
        for item in catalog {
            print("QA catalog offer", item.id, item.displayPrice)
            XCTAssertEqual(item.type, .autoRenewable)
            XCTAssertEqual(item.subscription?.subscriptionPeriod.unit, .month)
            XCTAssertEqual(item.subscription?.subscriptionPeriod.value, 1)
            XCTAssertGreaterThan(item.price, 0)
            if item.priceFormatStyle.currencyCode == "USD" {
                XCTAssertEqual(item.price, Decimal(item.id == faith ? 3 : 10))
            }
        }
    }
}
