import XCTest
@testable import HolySteps

/// The prices built into the app (shown until the website's price list answers) are the admin console's usual prices.
/// The App Store's own prices come from App Store Connect and aren't checked here.
final class StorePricesTests: XCTestCase {

    @MainActor func testBuiltInPricesAreTheUsualPrices() {
        let expected: [String: Double] = [
            "faith_monthly": 2, "faith_yearly": 20,
            "fitness_monthly": 4, "fitness_yearly": 40,
            "cycle_monthly": 2, "cycle_yearly": 20,
            "wellness_monthly": 2, "wellness_yearly": 20,
            "complete_monthly": 8, "complete_yearly": 80, "complete_2yr": 140,
            "couple_yearly": 70.99, "family_yearly": 100,
        ]
        let items = StorePrices.defaults
        XCTAssertEqual(Set(items.map(\.id)), Set(expected.keys))
        for i in items {
            XCTAssertEqual(i.price, expected[i.id] ?? -1, accuracy: 0.001, i.id)
            // No sale built in: the usual price is the price.
            XCTAssertEqual(i.listPrice, i.price, accuracy: 0.001, i.id)
            XCTAssertEqual(i.percentOff, 0, i.id)
        }
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "couple_yearly" }?.priceText, "$70.99")
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "family_yearly" }?.seats, 6)
        XCTAssertEqual(StorePrices.defaults.first { $0.id == "couple_yearly" }?.seats, 2)
    }

    func testSetupComparesCompleteWithThePlansThatFit() {
        // Faith and Cycle on their own ($40 a year): Complete is $40 more.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$80.00", complete: 80, apart: 40, count: 2),
                       tr("Or all four as Complete for $80.00/yr, just $40.00 more than these 2."))
        // Faith, Fitness and Cycle ($80 a year): the same price, never "$0.00 more".
        XCTAssertEqual(StorePrices.completeNote(completeText: "$80.00", complete: 80, apart: 80, count: 3),
                       tr("Or all four as Complete for $80.00/yr, the same as these 3 on their own."))
        // All four on their own ($100 a year): Complete costs less.
        XCTAssertEqual(StorePrices.completeNote(completeText: "$80.00", complete: 80, apart: 100, count: 4),
                       tr("Or all four as Complete for $80.00/yr, less than these 4 on their own."))
    }
}
