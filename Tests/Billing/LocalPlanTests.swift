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
        session.disableDialogs = true
        defer {
            session.clearTransactions()
            session.resetToDefaultState()
        }
        let id = try XCTUnwrap(StoreKitManager.productIdsByItem[item])
        guard id.hasPrefix("qa.local.") else { return XCTFail("Expected a simulated identifier") }
        let initial = StoreKitManager()
        print("QA billing read entitlements", item)
        await initial.refreshOwned()
        XCTAssertTrue(initial.ownedItems.isEmpty)
        // Use the same StoreKit 2 purchase API as the Subscribe button. Do not
        // attempt checkout unless BOTH the host and offer match the local catalog.
        #if DEBUG && targetEnvironment(simulator)
        guard Bundle.main.bundleIdentifier == "qa.local.com.holysteps.app",
              let offer = try await Product.products(for: [id]).first,
              offer.id == id, offer.description.hasSuffix(" plan test fixture"),
              offer.type == .autoRenewable, offer.subscription?.subscriptionPeriod.unit == .month,
              offer.price == Decimal(item == "faith_monthly" ? 3 : 10) else {
            return XCTFail("The local monthly catalog was not loaded by StoreKit")
        }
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
