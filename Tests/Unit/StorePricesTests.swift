import XCTest
@testable import HolySteps

/// The prices built into the app (shown until the website's price list answers) are the admin console's usual prices.
/// The App Store's own prices come from App Store Connect and aren't checked here.
final class StorePricesTests: XCTestCase {

    @MainActor func testBuiltInPricesAreTheUsualPrices() {
        // The owner's prices. Choose 2 isn't approved, so it has no built-in price.
        let expected: [String: Double] = [
            "faith_monthly": 6.99, "faith_yearly": 49.99,
            "fitness_monthly": 7.99, "fitness_yearly": 59.99,
            "cycle_monthly": 6.99, "cycle_yearly": 29.99,
            "wellness_monthly": 6.99, "wellness_yearly": 49.99,
            "complete_monthly": 14.99, "complete_yearly": 99.99,
            "couple_yearly": 149.99, "family_yearly": 179.99,
        ]
        let items = StorePrices.defaults
        XCTAssertEqual(Set(items.map(\.id)), Set(expected.keys))
        for i in items {
            XCTAssertEqual(i.price, expected[i.id] ?? -1, accuracy: 0.001, i.id)
            // No sale built in: the usual price is the price.
            XCTAssertEqual(i.listPrice, i.price, accuracy: 0.001, i.id)
            XCTAssertEqual(i.percentOff, 0, i.id)
        }
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "couple_yearly" }?.priceText, "$149.99")
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "family_yearly" }?.seats, 6)
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "couple_yearly" }?.seats, 2)
        // Couple is Faith, Cycle and Wellness for two; Family is all four.
        XCTAssertEqual(Set(StorePrices.defaults.first { $0.id == "couple_yearly" }?.plans ?? []), ["faith", "cycle", "wellness"])
        XCTAssertEqual(Set(StorePrices.defaults.first { $0.id == "family_yearly" }?.plans ?? []), ["faith", "fitness", "cycle", "wellness"])
        // The plan names the store, the website and Android use.
        XCTAssertEqual(Plan.allCases.map(\.name), ["Faith", "Fitness", "Cycle", "Wellness"])
        XCTAssertEqual(StoreKitManager.productIdsByItem["faith_monthly"], "com.holysteps.app.unified.calm.monthly")
        XCTAssertEqual(StoreKitManager.productIdsByItem["cycle_yearly"], "com.holysteps.app.unified.cycle.yearly")
    }

    /// Choose 2 isn't approved: its code stays, but it isn't in the catalog the app loads or sells.
    @MainActor func testChooseTwoIsNotForSale() {
        XCTAssertFalse(StoreKitManager.chooseTwoForSale)
        XCTAssertNil(StoreKitManager.productIdsByItem["choose2_monthly"])
        XCTAssertNil(StoreKitManager.productIdsByItem["choose2_yearly"])
        XCTAssertFalse(StoreKitManager.allProductIds.contains { $0.contains("choose2") })
        XCTAssertFalse(StorePrices.defaults.contains { $0.kind == "choose2" || $0.id.hasPrefix("choose2_") })
        XCTAssertEqual(StoreKitManager.chooseTwoProductIdsByItem["choose2_monthly"], "com.holysteps.app.choose2.monthly")
    }

    @MainActor func testCanonicalProductsAreSoldAndLegacyProductsRemainRecognized() {
        XCTAssertEqual(StoreKitManager.productIdsByItem.count, 12)
        XCTAssertEqual(StoreKitManager.allProductIds.count, 22)
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.unified.fitness.monthly"), "fitness_monthly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.fitness.monthly"), "fitness_monthly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.complete.yearly"), "complete_yearly")
        XCTAssertNil(StoreKitManager.itemId(forProductId: "com.holysteps.app.unknown.monthly"))
        XCTAssertFalse(StoreKitManager.productIdsByItem.values.contains("com.holysteps.app.fitness.monthly"))
        XCTAssertTrue(StoreKitManager.allProductIds.contains("com.holysteps.app.fitness.monthly"))
    }

    func testSetupComparesCompleteWithThePlansThatFit() {
        // Faith and Cycle on their own ($79.98 a year): Complete is $20.01 more.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$99.99", complete: 99.99, apart: 79.98, count: 2),
                       tr("Or all four as Complete for $99.99/yr, just $20.01 more than these 2."))
        // The same price: never "$0.00 more".
        XCTAssertEqual(StorePrices.completeNote(completeText: "$99.99", complete: 99.99, apart: 99.99, count: 2),
                       tr("Or all four as Complete for $99.99/yr, the same as these 2 on their own."))
        // Faith, Fitness and Cycle ($139.97 a year): Complete is well under them, and says by how much.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$99.99", complete: 99.99, apart: 139.97, count: 3),
                       tr("Or all four as Complete for $99.99/yr, $39.98 less than these 3 on their own."))
        // All four on their own ($189.96 a year).
        XCTAssertEqual(StorePrices.completeNote(completeText: "$99.99", complete: 99.99, apart: 189.96, count: 4),
                       "Or all four as Complete for $99.99/yr, $89.97 less than these 4 on their own.")
    }

    /// Four single-purpose apps a year (Dec 2026 US prices), the same total as Android and the website.
    func testSeparateAppsComparison() {
        XCTAssertEqual(StorePrices.separateApps.count, 4)
        XCTAssertEqual(StorePrices.separateAppsTotal, 279.96, accuracy: 0.001)
    }
}
