import XCTest
@testable import HolySteps

/// The fallback price list matches the owner-approved US prices (shown until holysteps.org's list answers).
final class PricingTests: XCTestCase {
    @MainActor func testFallbackCatalog() {
        let items = StorePrices.defaults
        func price(_ id: String) -> Double? { items.first { $0.id == id }?.price }
        for p in ["faith", "fitness", "cycle", "wellness"] {
            XCTAssertEqual(price("\(p)_monthly"), 5.99)
            XCTAssertEqual(price("\(p)_yearly"), 71.88)   // 12 months, no yearly discount
        }
        XCTAssertEqual(price("complete_monthly"), 10)
        XCTAssertEqual(price("complete_yearly"), 120)
        XCTAssertEqual(price("complete_2yr"), 240)
        XCTAssertEqual(price("family_monthly"), 15)
        XCTAssertEqual(price("family_yearly"), 180)
        XCTAssertEqual(items.first { $0.id == "family_yearly" }?.seats, 2)
        XCTAssertEqual(items.first { $0.id == "family_monthly" }?.seats, 2)
        XCTAssertNil(price("couple_yearly"))
        XCTAssertTrue(items.allSatisfy { $0.listPrice == $0.price })   // no "save X%" claims
    }
}
