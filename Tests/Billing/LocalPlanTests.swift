// Only compiled into the isolated simulator billing job. No production app
// launch tasks, account sync, store credentials, or real checkout.
import XCTest
import StoreKit
import StoreKitTest
@testable import HolySteps

@available(iOS 17.0, *)
final class LocalPlanTests: XCTestCase {
    @MainActor
    private func verify(_ item: String, plans: Set<Plan>, refund: Bool) async throws {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "qa.local.com.holysteps.app")
        XCTAssertEqual(StoreKitManager.allProductIds.count, 2)
        print("QA billing session", item)
        let session = try SKTestSession(configurationFileNamed: "QAPlans")
        session.resetToDefaultState()
        session.clearTransactions()
        session.storefront = "USA"
        session.locale = Locale(identifier: "en_US")
        session.disableDialogs = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let id = try XCTUnwrap(StoreKitManager.productIdsByItem[item])
        guard id.hasPrefix("qa.local.") else { return XCTFail("Expected a simulated identifier") }
        // Use the same StoreKit 2 purchase API as the Subscribe button. Do not
        // attempt checkout unless BOTH the host and offer match the local catalog.
        #if DEBUG && targetEnvironment(simulator)
        guard Bundle.main.bundleIdentifier == "qa.local.com.holysteps.app",
              StoreKitManager.allProductIds.allSatisfy({ $0.hasPrefix("qa.local.") }) else {
            return XCTFail("Only the local test host and simulated offers may check out")
        }
        // Read the mock catalog before the first entitlement query. Give the
        // simulator service time to install the configuration on a cold start.
        var candidate: Product?
        for attempt in 1...4 {
            let products = try await Product.products(for: StoreKitManager.allProductIds)
            print("QA billing catalog", item, attempt, products.count)
            candidate = products.first { $0.id == id }
            if candidate != nil { break }
            if attempt < 4 { try await Task.sleep(nanoseconds: 1_000_000_000) }
        }
        guard let offer = candidate else { return XCTFail("No matching QA product in local simulator catalog") }
        guard offer.description.hasSuffix(" plan test fixture") else { return XCTFail("Missing QA description") }
        guard offer.type == .autoRenewable, offer.subscription?.subscriptionPeriod.unit == .month,
              offer.subscription?.subscriptionPeriod.value == 1 else { return XCTFail("Incorrect QA offer period") }
        guard offer.priceFormatStyle.currencyCode == "USD",
              offer.price == Decimal(item == "faith_monthly" ? 3 : 10) else {
            return XCTFail("Unexpected QA price in the USA storefront")
        }
        let initial = StoreKitManager()
        print("QA billing read entitlements", item)
        await initial.refreshOwned()
        XCTAssertTrue(initial.ownedItems.isEmpty)
        print("QA billing start local purchase", item)
        guard case .success(.verified(let purchase)) = try await offer.purchase() else {
            return XCTFail("The simulator did not verify the local purchase")
        }
        #else
        #error("Billing checks require a Debug simulator")
        #endif
        print("QA billing purchase returned", item)
        XCTAssertEqual(purchase.productType, .autoRenewable)
        XCTAssertEqual(purchase.price, Decimal(item == "faith_monthly" ? 3 : 10))
        XCTAssertEqual(purchase.environment, .xcode)
        XCTAssertEqual(purchase.productID, id)
        print("QA billing read entitlements", item)
        await initial.refreshOwned()
        XCTAssertEqual(initial.ownedItems, [item])
        XCTAssertFalse(initial.onlyIntroOffer)
        let stored = try XCTUnwrap(initial.entitlements.first)
        XCTAssertEqual(stored.originalId, purchase.originalID)
        XCTAssertEqual(StoreKitManager.plans(forItem: stored.itemId), plans)
        await purchase.finish()

        // No cached items. Rebuild from StoreKit just as refreshOwned does at launch.
        let restored = StoreKitManager()
        XCTAssertTrue(restored.ownedItems.isEmpty)
        await restored.refreshOwned()
        XCTAssertEqual(restored.ownedProductIds, [id])
        XCTAssertEqual(restored.entitlements, initial.entitlements)
        let number = try XCTUnwrap(session.allTransactions().first).identifier
        if refund {
            try session.refundTransaction(identifier: number)
        } else {
            try session.disableAutoRenewForTransaction(identifier: number)
            await restored.refreshOwned()
            XCTAssertEqual(restored.ownedItems, [item], "Canceling must keep access through the paid term")
            try session.expireSubscription(productIdentifier: id)
        }
        for _ in 0..<12 {
            await restored.refreshOwned()
            if restored.ownedItems.isEmpty && (!refund || restored.revokedItems.contains(item)) { break }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        XCTAssertTrue(restored.ownedItems.isEmpty)
        XCTAssertTrue(restored.entitlements.isEmpty)
        if refund { XCTAssertTrue(restored.revokedItems.contains(item)) }
    }

    @MainActor func testFaithBuyReadBackCancelExpire() async throws {
        try await verify("faith_monthly", plans: [.faith], refund: false)
    }
    @MainActor func testCompleteBuyReadBackRefund() async throws {
        try await verify("complete_monthly", plans: Set(Plan.allCases), refund: true)
    }
}
