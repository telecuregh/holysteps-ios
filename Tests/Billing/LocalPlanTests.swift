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
        let session = try SKTestSession(configurationFileNamed: "QAPlans")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let id = try XCTUnwrap(StoreKitManager.productIdsByItem[item])
        guard id.hasPrefix("qa.local.") else { return XCTFail("Expected a simulated identifier") }
        var products: [Product] = []
        for _ in 0..<5 {
            products = try await Product.products(for: [id])
            if !products.isEmpty { break }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        let offer = try XCTUnwrap(products.first, "Simulator did not find the local test product")
        XCTAssertEqual(offer.type, .autoRenewable)
        XCTAssertEqual(offer.subscription?.subscriptionPeriod.unit, .month)
        let initial = StoreKitManager()
        await initial.refreshOwned()
        XCTAssertTrue(initial.ownedItems.isEmpty)
        // Exercise the same API as Subscribe. Never open a purchase sheet with a live product.
        #if DEBUG && targetEnvironment(simulator)
        guard offer.id == id && offer.description.hasSuffix(" plan test fixture") else {
            return XCTFail("Expected the local QAPlans product")
        }
        XCTAssertEqual(offer.price, item == "faith_monthly" ? 3 : 10)
        let result = try await offer.purchase()
        guard case .success(.verified(let purchase)) = result else {
            return XCTFail("Simulated purchase failed verification, was cancelled or is pending")
        }
        #else
        #error("Billing checks require a Debug simulator")
        #endif
        XCTAssertEqual(purchase.environment, .xcode)
        XCTAssertEqual(purchase.productID, id)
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
