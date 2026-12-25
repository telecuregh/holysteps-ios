import XCTest
@testable import HolySteps

/// The prices built into the app (shown until the website's price list answers) are the admin console's usual prices.
/// The App Store's own prices come from App Store Connect and aren't checked here.
final class StorePricesTests: XCTestCase {

    @MainActor func testBuiltInPricesAreTheUsualPrices() {
        // The owner's prices, Choose 2 included ($6.00 a month, $39.99 a year).
        let expected: [String: Double] = [
            "faith_monthly": 3.00, "faith_yearly": 20.99,
            "fitness_monthly": 3.00, "fitness_yearly": 22.99,
            "cycle_monthly": 3.00, "cycle_yearly": 20.99,
            "wellness_monthly": 3.00, "wellness_yearly": 20.99,
            "choose2_monthly": 6.00, "choose2_yearly": 39.99,
            "complete_monthly": 10.00, "complete_yearly": 66.99,
            "couple_yearly": 99.99, "family_yearly": 119.99,
        ]
        let items = StorePrices.defaults
        XCTAssertEqual(Set(items.map(\.id)), Set(expected.keys))
        for i in items {
            XCTAssertEqual(i.price, expected[i.id] ?? -1, accuracy: 0.001, i.id)
            // No sale built in: the usual price is the price.
            XCTAssertEqual(i.listPrice, i.price, accuracy: 0.001, i.id)
            XCTAssertEqual(i.percentOff, 0, i.id)
        }
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "couple_yearly" }?.priceText, "$99.99")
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

    @MainActor func testChooseTwoCatalogAndLegacyRestore() {
        XCTAssertTrue(StoreKitManager.chooseTwoForSale)
        for item in ["choose2_monthly", "choose2_yearly"] {
            XCTAssertTrue(StoreKitManager.forSaleInApp(item))
            XCTAssertNotNil(StoreKitManager.productIdsByItem[item])
            XCTAssertTrue(StoreKitManager.subscriptionItemIds.contains(item))
        }
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.choose2.monthly"), "choose2_monthly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.choose2.yearly"), "choose2_yearly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.unified.choose2.yearly"), "choose2_yearly")
        let m = StorePrices.defaults.first { $0.id == "choose2_monthly" }, y = StorePrices.defaults.first { $0.id == "choose2_yearly" }
        XCTAssertEqual(m?.priceText, "$6.00"); XCTAssertEqual(y?.priceText, "$39.99")
        XCTAssertEqual(m?.kind, "choose2"); XCTAssertEqual(m?.seats, 1)
        XCTAssertEqual(ChooseTwo.monthlyPrice, 6.00); XCTAssertEqual(ChooseTwo.yearlyPrice, 39.99)
        let prices: [Double] = [3.00, 6.00, 10.00, 20.99, 39.99, 66.99]
        XCTAssertEqual(prices, prices.sorted())
    }

    func testChooseTwoPairRules() {
        XCTAssertNil(ChooseTwo.validPair([]))
        XCTAssertNil(ChooseTwo.validPair([.faith]))
        XCTAssertNil(ChooseTwo.validPair([.faith, .fitness, .cycle]))
        XCTAssertEqual(ChooseTwo.validPair([.cycle, .faith]), ["faith", "cycle"])
        XCTAssertEqual(ChooseTwo.body(["faith", "fitness"]) as NSDictionary, ["plans": ["faith", "fitness"]] as NSDictionary)
        XCTAssertEqual(ChooseTwo.reservation(code: 200, json: ["ok": true]), .recorded)
        XCTAssertEqual(ChooseTwo.reservation(code: 400, json: ["error": "Choose exactly two different plans."]), .refused("Choose exactly two different plans."))
        XCTAssertEqual(ChooseTwo.reservation(code: 502, json: nil), .refused(tr("Couldn't save those two plans. Try again in a moment.")))
        // The pair travels with the signed transaction (what the server binds).
        XCTAssertEqual(EntPass.body(jws: "j", pair: ["faith", "fitness"])["pair"] as? [String], ["faith", "fitness"])
        XCTAssertNil(EntPass.body(jws: "j", pair: ["faith"])["pair"])
    }

    @MainActor func testCanonicalProductsAreSoldAndLegacyProductsRemainRecognized() {
        XCTAssertEqual(StoreKitManager.productIdsByItem.count, 14)
        XCTAssertEqual(StoreKitManager.productIdsByItem.keys.filter { StoreKitManager.forSaleInApp($0) }.count, 13)
        XCTAssertEqual(StoreKitManager.allProductIds.count, 25)
        XCTAssertTrue(StoreKitManager.plans(forItem: "choose2_yearly", chosenPair: ["fitness", "fitness"]).isEmpty)
        XCTAssertTrue(StoreKitManager.plans(forItem: "choose2_yearly", chosenPair: ["fitness", "unknown"]).isEmpty)
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.unified.fitness.monthly"), "fitness_monthly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.fitness.monthly"), "fitness_monthly")
        XCTAssertEqual(StoreKitManager.itemId(forProductId: "com.holysteps.app.complete.yearly"), "complete_yearly")
        XCTAssertNil(StoreKitManager.itemId(forProductId: "com.holysteps.app.unknown.monthly"))
        XCTAssertFalse(StoreKitManager.productIdsByItem.values.contains("com.holysteps.app.fitness.monthly"))
        XCTAssertTrue(StoreKitManager.allProductIds.contains("com.holysteps.app.fitness.monthly"))
    }

    func testSetupComparesCompleteWithThePlansThatFit() {
        // Faith and Cycle on their own ($33.98 a year): Complete is $33.01 more.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$66.99", complete: 66.99, apart: 33.98, count: 2),
                       tr("Or all four as Complete for $66.99/yr, just $33.01 more than these 2."))
        // The same price: never "$0.00 more".
        XCTAssertEqual(StorePrices.completeNote(completeText: "$66.99", complete: 66.99, apart: 66.99, count: 2),
                       tr("Or all four as Complete for $66.99/yr, the same as these 2 on their own."))
        // A total above Complete's (an example figure for three plans): it says by how much Complete is less.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$66.99", complete: 66.99, apart: 76.97, count: 3),
                       tr("Or all four as Complete for $66.99/yr, $9.98 less than these 3 on their own."))
        // All four on their own ($77.96 a year).
        XCTAssertEqual(StorePrices.completeNote(completeText: "$66.99", complete: 66.99, apart: 77.96, count: 4),
                       "Or all four as Complete for $66.99/yr, $10.97 less than these 4 on their own.")
    }

    /// Four single-purpose apps a year (Dec 2026 US prices), the same total as Android and the website.
    func testSeparateAppsComparison() {
        XCTAssertEqual(StorePrices.separateApps.count, 4)
        XCTAssertEqual(StorePrices.separateAppsTotal, 279.96, accuracy: 0.001)
    }
}

extension StorePricesTests {
    func testPlanPurchaseControls() {
        for loading in [true, false] {
            XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: true, loading: loading, missing: false,
                hasSubscription: false, canSwitch: false), .subscribe)
        }
        XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: false, loading: true, missing: false,
            hasSubscription: false, canSwitch: false), .loading)
        XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: false, loading: false, missing: true,
            hasSubscription: false, canSwitch: false), .retry)
        XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: true, loading: false, missing: false,
            hasSubscription: true, canSwitch: false), .manage)
        XCTAssertEqual(PlanPurchaseControl.resolve(hasPrice: true, loading: false, missing: false,
            hasSubscription: true, canSwitch: true), .subscribe)
    }
}

extension StorePricesTests {
    func testIndividualOffersDependOnAppleOwnershipNotAccountAccess() {
        for plan in Plan.allCases {
            XCTAssertFalse(PlanPurchaseControl.appleCovers(plan, owned: []))
            XCTAssertTrue(PlanPurchaseControl.appleCovers(plan, owned: [plan.rawValue + "_monthly"]))
            XCTAssertTrue(PlanPurchaseControl.appleCovers(plan, owned: [plan.rawValue + "_yearly"]))
            XCTAssertTrue(PlanPurchaseControl.appleCovers(plan, owned: ["complete_yearly"]))
            XCTAssertTrue(PlanPurchaseControl.appleCovers(plan, owned: ["family_yearly"]))
        }
        XCTAssertFalse(PlanPurchaseControl.appleCovers(.fitness, owned: ["faith_monthly"]))
        XCTAssertFalse(PlanPurchaseControl.appleCovers(.fitness, owned: ["couple_yearly"]))
    }
}
