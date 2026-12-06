import Foundation
import StoreKit

/**
 Buying a plan through Apple's In-App Purchase.

 Before this, the paywall's button said "Finish on our website" and opened Stripe checkout in Safari. For digital
 subscriptions that is App Store guideline 3.1.1 and a certain rejection — the US-storefront reading the app relied
 on needs an External Purchase Link entitlement the app does not hold, and `StoreRegion.isUS` defaulted to true
 anyway, so the link-out showed worldwide whenever the storefront lookup failed.

 The server half was already finished and is good: `HolySteps-admin/src/apple.ts` verifies StoreKit 2 signed
 transactions against Apple's own root certificates, binds one `originalTransactionId` to one account so a purchase
 cannot be shared around, handles App Store Server Notifications V2, and uses max/min date arithmetic so a replayed
 transaction cannot move a plan's end date backwards. All this file does is buy, and hand the signed transaction over.

 Flow:
   1. `load()` asks Apple for the products.
   2. `buy(planId:)` purchases, then posts the signed JWS to /holysteps/api/apple/verify.
   3. `listen()` watches `Transaction.updates` so renewals, Ask-to-Buy approvals and Family Sharing purchases that
      arrive later are reported too.
   4. `restore()` re-reports whatever this Apple ID already owns.

 A transaction is only `finish()`ed once the server has accepted it. If the app is killed mid-flight, Apple redelivers
 it through `Transaction.updates` on the next launch, so nobody pays and goes ungranted.
 */
@MainActor
final class AppleStore: ObservableObject {
    static let shared = AppleStore()

    @Published private(set) var products: [String: Product] = [:]      // keyed by Apple product id
    @Published private(set) var loaded = false
    @Published private(set) var busyPlanId: String?

    enum Failure: LocalizedError {
        case notOffered, cancelled, pending, unverified, server(String)
        var errorDescription: String? {
            switch self {
            case .notOffered: return tr("That plan isn't available on this device right now.")
            case .cancelled:  return nil   // the person tapped Cancel; say nothing
            case .pending:    return tr("Your purchase needs approval. We'll switch the plan on as soon as it comes through.")
            case .unverified: return tr("Couldn't verify that purchase with Apple. Nothing was charged twice — try Restore Purchases.")
            case .server(let m): return m
            }
        }
    }

    /// HolySteps plan id → Apple product id. Mirrors APPLE_PRODUCT_PLANS in HolySteps-admin/src/appleCore.ts; the
    /// server rejects any product id it does not know, so these must stay in step.
    ///
    /// `complete_2yr` is deliberately absent: Apple's longest auto-renewable period is one year, so a two-year plan
    /// cannot be an Apple subscription. It stays available on the website.
    static let productIds: [String: String] = [
        "faith_monthly":    "com.holysteps.app.calm.monthly",      // "calm" is this plan's Apple id, historically
        "faith_yearly":     "com.holysteps.app.calm.yearly",
        "fitness_monthly":  "com.holysteps.app.fitness.monthly",
        "fitness_yearly":   "com.holysteps.app.fitness.yearly",
        "cycle_monthly":    "com.holysteps.app.cycle.monthly",
        "cycle_yearly":     "com.holysteps.app.cycle.yearly",
        "wellness_monthly": "com.holysteps.app.wellness.monthly",
        "wellness_yearly":  "com.holysteps.app.wellness.yearly",
        "complete_monthly": "com.holysteps.app.complete.monthly",
        "complete_yearly":  "com.holysteps.app.complete.yearly",
        "couple_yearly":    "com.holysteps.app.couple.yearly",
        "family_yearly":    "com.holysteps.app.family.yearly",
    ]

    /// True when this plan can be bought with Apple IAP. `complete_2yr` cannot.
    static func sellable(_ planId: String) -> Bool { productIds[planId] != nil }

    private var listener: Task<Void, Never>?

    private init() {}

    // MARK: Products

    func load() async {
        guard !loaded else { return }
        do {
            let found = try await Product.products(for: Array(Self.productIds.values))
            products = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
            loaded = true
        } catch {
            // Offline, or the products are not configured in App Store Connect yet. The paywall falls back to its
            // own price table, which priceParity.test.ts keeps honest.
            loaded = false
        }
    }

    /// Apple's own localised price for a plan ("£4.99", "₹399"), or nil before products load. Always prefer this to
    /// a hardcoded number: it is correct in every storefront and currency.
    func displayPrice(_ planId: String) -> String? {
        Self.productIds[planId].flatMap { products[$0] }?.displayPrice
    }

    // MARK: Buying

    func buy(planId: String) async throws {
        guard let apple = Self.productIds[planId], let product = products[apple] else { throw Failure.notOffered }
        busyPlanId = planId
        defer { busyPlanId = nil }

        // No appAccountToken. It has to be a UUID and a Firebase uid is not one, so the only thing we could send is
        // a random value — which would look like account linkage while providing none. The account is identified by
        // the Firebase bearer token on the verify call, which is the binding the server actually trusts
        // (appleBindDecision ties originalTransactionId to that uid).
        let result = try await product.purchase()

        switch result {
        case .success(let verification):
            try await report(verification)
        case .userCancelled:
            throw Failure.cancelled
        case .pending:
            // Ask to Buy, or Strong Customer Authentication. It arrives later through Transaction.updates.
            throw Failure.pending
        @unknown default:
            throw Failure.notOffered
        }
    }

    /// Hands a signed transaction to the server, which is the only thing that decides what it grants.
    private func report(_ verification: VerificationResult<Transaction>) async throws {
        guard case .verified(let transaction) = verification else { throw Failure.unverified }
        do {
            try await postToServer(jws: verification.jwsRepresentation)
            // Only now: finishing earlier would let a server failure lose the purchase for good.
            await transaction.finish()
            await AccountStore.shared.refreshAccount()
        } catch {
            // Left unfinished on purpose, so Apple redelivers it via Transaction.updates and we try again.
            throw error
        }
    }

    private func postToServer(jws: String) async throws {
        guard let url = URL(string: AccountStore.site + "/holysteps/api/apple/verify") else { throw Failure.notOffered }
        let body: [String: Any] = ["signedTransaction": jws]

        for attempt in 0..<2 {
            guard let tok = await AccountStore.shared.token(force: attempt == 1) else {
                throw Failure.server(tr("Sign in again and try once more."))
            }
            var req = URLRequest(url: url, timeoutInterval: 30)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, resp) = try await URLSession.shared.data(for: req)
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200: return
            case 401 where attempt == 0: continue            // stale Firebase token; retry once with a fresh one
            default:
                throw Failure.server((json?["error"] as? String) ?? tr("Couldn't confirm that purchase. Try Restore Purchases."))
            }
        }
        throw Failure.server(tr("Couldn't confirm that purchase. Try Restore Purchases."))
    }

    // MARK: Renewals, Ask-to-Buy, Family Sharing

    /// Start once, at launch. Anything Apple delivers outside a purchase we initiated lands here: renewals, an
    /// Ask-to-Buy approval, a Family Sharing copy on a family member's own phone, or a retry of something we failed
    /// to report. Without this, a renewal would never reach the server and the plan would lapse while being paid for.
    func listen() {
        guard listener == nil else { return }
        listener = Task.detached { [weak self] in
            for await update in Transaction.updates {
                guard let self else { return }
                try? await self.report(update)
            }
        }
    }

    // MARK: Restore

    /// "Restore Purchases". Required by App Store review for any subscription app, and terms.html already promises it.
    func restore() async throws {
        try? await AppStore.sync()
        var restored = 0
        for await entitlement in Transaction.currentEntitlements {
            do { try await report(entitlement); restored += 1 } catch { /* keep going; others may restore */ }
        }
        if restored == 0 { throw Failure.server(tr("No purchases found on this Apple ID.")) }
    }

    /// Apple's own subscription management, instead of sending people to a website.
    var canManageSubscriptions: Bool { true }
}
