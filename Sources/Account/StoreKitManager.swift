import StoreKit
import Foundation
import UIKit
import CryptoKit

// Real Apple In-App Purchase (App Store Review Guideline 3.1.1) for HolySteps' subscriptions. Mirrors the server's
// appleCore.ts / apple.ts (HolySteps-admin): the same Product IDs, the same "Apple's own expiresDate is the
// single authority" model. Local-only: no account token is attached to a purchase, and entitlements are read and verified
// on this iPhone (StoreKit 2); HolySteps' server keeps no purchase record.
//
// Every paid plan the iPhone app shows is an Apple product, Couple and Family included (both yearly). Family uses
// Apple Family Sharing; Couple must not use it because Apple sharing allows up to five additional people, not one.
// Only the 2-year Complete term has no Apple product (Apple limits auto-renewable terms to at most one year), so
// the iPhone app doesn't offer it at all. Churches are an organization service handled by contacting HolySteps,
// with no price or purchase in the app.
@MainActor
final class StoreKitManager: ObservableObject {
    static let shared = StoreKitManager()

    /// Only present an offer when Apple returns a matching product for this storefront.
    nonisolated static let chooseTwoForSale = true
    /// Couple (Faith, Cycle and Wellness for two) can't be bought in the iPhone app until delivering the second seat
    /// is tested end to end (APP-STORE-SUBSCRIPTIONS.md). Its product stays in the catalog so a Couple bought elsewhere
    /// or earlier is still recognized, restored and renewed; only new purchases are off (PlansView shows no Subscribe,
    /// and purchase() refuses it). Only the owner turns this on.
    nonisolated static let coupleForSale = false
    nonisolated static func forSaleInApp(_ itemId: String) -> Bool {
        if itemId.hasPrefix("choose2_") { return chooseTwoForSale }
        return itemId != "couple_yearly" || coupleForSale
    }

    /// The Choose 2 products, kept apart from the catalog below until chooseTwoForSale is turned on.
    static let chooseTwoProductIdsByItem: [String: String] = [
        "choose2_monthly": "com.holysteps.app.choose2.monthly",
        "choose2_yearly": "com.holysteps.app.unified.choose2.yearly",
    ]

    /// The product sold to new customers for each website/Android plan-item id. Every id here belongs to the
    /// canonical HolySteps Complete subscription group, so Apple can perform upgrades and downgrades without a
    /// second overlapping renewal. "faith" is the internal key and "calm" is its App Store-facing name.
    static let productIdsByItem: [String: String] = StoreKitManager.chooseTwoForSale
        ? StoreKitManager.forSaleProductIdsByItem.merging(StoreKitManager.chooseTwoProductIdsByItem) { current, _ in current }
        : StoreKitManager.forSaleProductIdsByItem

    private static let forSaleProductIdsByItem: [String: String] = [
        "complete_monthly": "com.holysteps.app.complete.monthly",
        "complete_yearly": "com.holysteps.app.complete.yearly",
        "faith_monthly": "com.holysteps.app.unified.calm.monthly",
        "faith_yearly": "com.holysteps.app.unified.calm.yearly",
        "fitness_monthly": "com.holysteps.app.unified.fitness.monthly",
        "fitness_yearly": "com.holysteps.app.unified.fitness.yearly",
        "cycle_monthly": "com.holysteps.app.unified.cycle.monthly",
        "cycle_yearly": "com.holysteps.app.unified.cycle.yearly",
        "wellness_monthly": "com.holysteps.app.unified.wellness.monthly",
        "wellness_yearly": "com.holysteps.app.unified.wellness.yearly",
        "couple_yearly": "com.holysteps.app.unified.couple.yearly",   // 2 seats: Faith, Cycle and Wellness
        "family_yearly": "com.holysteps.app.unified.family.yearly",   // up to 6 people: all four plans
    ]

    /// Products sold by earlier builds in separate Apple groups. They are never offered for a new purchase, but
    /// remain recognized forever so an existing subscriber keeps access through renewals, restores and Family Sharing.
    static let legacyProductIdsByItem: [String: Set<String>] = [
        "choose2_yearly": ["com.holysteps.app.choose2.yearly"],
        "faith_monthly": ["com.holysteps.app.calm.monthly"],
        "faith_yearly": ["com.holysteps.app.calm.yearly"],
        "fitness_monthly": ["com.holysteps.app.fitness.monthly"],
        "fitness_yearly": ["com.holysteps.app.fitness.yearly"],
        "cycle_monthly": ["com.holysteps.app.cycle.monthly"],
        "cycle_yearly": ["com.holysteps.app.cycle.yearly"],
        "wellness_monthly": ["com.holysteps.app.wellness.monthly"],
        "wellness_yearly": ["com.holysteps.app.wellness.yearly"],
        "couple_yearly": ["com.holysteps.app.couple.yearly"],
        "family_yearly": ["com.holysteps.app.family.yearly"],
    ]

    static let itemIdByProductId: [String: String] = {
        var result = Dictionary(uniqueKeysWithValues: productIdsByItem.map { ($0.value, $0.key) })
        // Keep receipt recognition independent of the new-purchase catalog.
        for (item, id) in chooseTwoProductIdsByItem { result[id] = item }
        for (itemId, productIds) in legacyProductIdsByItem {
            for productId in productIds { result[productId] = itemId }
        }
        return result
    }()
    static let allProductIds = Array(itemIdByProductId.keys).sorted()
    static func itemId(forProductId productId: String) -> String? { itemIdByProductId[productId] }
    static let singleItemIds: Set<String> = Set(["faith", "fitness", "cycle", "wellness"].flatMap { ["\($0)_monthly", "\($0)_yearly"] })
    static let individualItemIds = singleItemIds.union(["choose2_monthly", "choose2_yearly", "complete_monthly", "complete_yearly"])
    static let subscriptionItemIds = Set(itemIdByProductId.values)

    @Published private(set) var products: [String: Product] = [:]   // keyed by the Apple product id
    @Published private(set) var missingOffers = Set<String>()
    @Published private(set) var loadingCatalog = false
    private var purchasing = false

    static func missingItems(in returned: Set<String>) -> Set<String> {
        Set(productIdsByItem.compactMap { item, id in
            forSaleInApp(item) && !returned.contains(id) ? item : nil
        })
    }
    /// The plan items (e.g. "complete_yearly") this Apple ID holds right now, bought or shared through Family Sharing.
    /// PlansView uses it so nobody pays twice for the same content (Guideline 3.1.2).
    @Published private(set) var ownedItems: Set<String> = []
    /// The actual Apple product ids behind ownedItems. Keeping the original id matters during the migration because
    /// a legacy product and its canonical replacement deliberately belong to different subscription groups.
    @Published private(set) var ownedProductIds: Set<String> = []

    private var startedUpdatesListener = false
    @Published private(set) var promotedOffer: CompletePromotion?
    private var promotedProduct: Product?
    private var intentListener: Task<Void, Never>?

    func listenForPromotions() {
        guard intentListener == nil else { return }
        intentListener = Task { @MainActor [weak self] in
            for await intent in PurchaseIntent.intents {
                guard let self else { return }
                let product = intent.product
                guard product.type == .autoRenewable, product.subscription != nil,
                      let offer = CompletePromotion.match(product.id), !self.purchasing else { continue }
                self.promotedProduct = product
                self.promotedOffer = offer
            }
        }
    }

    func clearPromotion() {
        promotedOffer = nil
        promotedProduct = nil
    }

    /// One App Store entitlement on this phone, verified by StoreKit 2 (Apple's signature, checked on the iPhone).
    struct Entitlement: Equatable {
        let itemId: String
        let productId: String
        /// Until when it opens its plans: its expiry, or the end of Apple's billing grace period while in grace.
        let accessUntil: Date
        /// In the App Store introductory offer (HolySteps' free week).
        let introOffer: Bool
        /// Renews by itself (no "ends" reminder).
        let willRenew: Bool
        /// Apple's original transaction id: shown only in the diagnostic summary the person sends to support themselves.
        var originalId: UInt64 = 0
    }

    /// Every HolySteps entitlement this Apple ID holds now, bought or shared through Family Sharing.
    @Published private(set) var entitlements: [Entitlement] = []
    /// Items whose newest App Store transaction was refunded or revoked (they lock at once, with no offline grace).
    @Published private(set) var revokedItems: Set<String> = []
    /// A payment problem the App Store reports (billing retry or grace period), plan-lapse M5.
    @Published private(set) var paymentIssue: AccountStore.PaymentIssue?

    /// Whether everything this Apple ID holds is in its introductory offer (the free week).
    var onlyIntroOffer: Bool { !entitlements.isEmpty && entitlements.allSatisfy(\.introOffer) }

    /// The plans an item opens. Couple: Faith, Cycle and Wellness. Choose 2: the pair chosen on this phone.
    nonisolated static func plans(forItem itemId: String, chosenPair: [String]? = nil) -> Set<Plan> {
        if itemId.hasPrefix("complete") || itemId.hasPrefix("family") { return Set(Plan.allCases) }
        if itemId.hasPrefix("couple") { return [.faith, .cycle, .wellness] }
        if itemId.hasPrefix("choose2") {
            let pair = chosenPair ?? (UserDefaults.hs.stringArray(forKey: chooseTwoKey) ?? [])
            let valid = Set(pair.compactMap(Plan.init(rawValue:)))
            return pair.count == 2 && valid.count == 2 ? valid : []
        }
        for p in Plan.allCases where itemId.hasPrefix(p.rawValue) { return [p] }
        return []
    }
    nonisolated static let chooseTwoKey = "chooseTwoPlans"

    /// Call once at launch: listens for renewals, refunds and Family Sharing changes StoreKit learns about on its own,
    /// for App Store messages (a billing problem, plan-lapse M5), and loads the product catalog.
    func start() {
        guard !startedUpdatesListener else { return }
        startedUpdatesListener = true
        Task.detached { [weak self] in
            for await update in Transaction.updates {
                await self?.handleUpdate(update)
            }
        }
        // The App Store's own messages (a billing problem, a price increase): shown as Apple designed them.
        Task { @MainActor in
            for await message in StoreKit.Message.messages {
                guard let scene = UIApplicationSharedScene else { continue }
                try? message.display(in: scene)
            }
        }
        Task { await loadProducts() }
    }

    func loadProducts() async {
        guard !loadingCatalog else { return }
        loadingCatalog = true
        // StoreKit can return a partial catalog without throwing. Retry only absent
        // offers, never the purchase. Keep retired products for ownership checks.
        let current = Set(Self.productIdsByItem.filter { Self.forSaleInApp($0.key) }.values)
        var fetched = [String: Product]()
        for attempt in 0..<2 {
            let needed = current.subtracting(fetched.keys)
            if needed.isEmpty { break }
            if attempt == 1 { try? await Task.sleep(nanoseconds: 500_000_000) }
            if let batch = try? await Product.products(for: needed) {
                for item in batch where item.type == .autoRenewable && item.subscription != nil {
                    fetched[item.id] = item
                }
            }
        }
        let legacy = Set(Self.legacyProductIdsByItem.values.flatMap { $0 })
        if let previous = try? await Product.products(for: legacy) {
            for item in previous { fetched[item.id] = item }
        }
        if !fetched.isEmpty { PlanClock.noteOnline() }
        products = fetched
        missingOffers = Self.missingItems(in: Set(fetched.keys))
        loadingCatalog = false
        await AccountStore.shared.refreshAccount()
    }

    /// Reads which HolySteps subscriptions this Apple ID holds now (no password prompt, nothing sent anywhere), with
    /// their renewal state: a subscription in Apple's billing grace period stays open until the grace ends (plan-lapse M6).
    func refreshOwned() async {
        // Renewal state per subscription group (needs the catalog; without it, expiry dates alone decide).
        var graceUntil: [UInt64: Date] = [:]
        var renews: Set<UInt64> = []
        var issue: AccountStore.PaymentIssue?
        let groups = Set(products.values.compactMap { $0.subscription?.subscriptionGroupID })
        for g in groups {
            guard let statuses = try? await Product.SubscriptionInfo.status(for: g) else { continue }
            for s in statuses {
                guard case .verified(let t) = s.transaction, case .verified(let r) = s.renewalInfo else { continue }
                if r.willAutoRenew { renews.insert(t.originalID) }
                if s.state == .inGracePeriod {
                    let until = r.gracePeriodExpirationDate ?? t.expirationDate
                    if let until { graceUntil[t.originalID] = until }
                    issue = .init(inGrace: true, accessUntil: until)
                } else if s.state == .inBillingRetryPeriod || r.isInBillingRetry {
                    if issue == nil { issue = .init(inGrace: false, accessUntil: nil) }
                }
            }
        }
        var owned: Set<String> = []
        var productIds: Set<String> = []
        var list: [Entitlement] = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.grantsAccess(t), t.revocationDate == nil,
                  let itemId = Self.itemId(forProductId: t.productID) else { continue }
            PlanClock.noteTrusted(t.signedDate)
            let until = max(t.expirationDate ?? .distantFuture, graceUntil[t.originalID] ?? .distantPast)
            guard until > Date(timeIntervalSince1970: Double(PlanClock.nowMs()) / 1000) else { continue }
            owned.insert(itemId)
            productIds.insert(t.productID)
            list.append(Entitlement(itemId: itemId, productId: t.productID, accessUntil: until,
                                    introOffer: t.offerType == .introductory, willRenew: renews.contains(t.originalID),
                                    originalId: t.originalID))
        }
        // Refunds and revocations (Family Sharing stopped, Apple refunded): the newest signed transaction says so.
        var revoked: Set<String> = []
        for pid in Self.allProductIds {
            guard let latest = await Transaction.latest(for: pid), case .verified(let t) = latest, t.revocationDate != nil,
                  let itemId = Self.itemId(forProductId: pid) else { continue }
            revoked.insert(itemId)
        }
        revokedItems = revoked.subtracting(owned)
        ownedItems = owned
        ownedProductIds = productIds
        entitlements = list
        paymentIssue = issue
    }

    func product(for itemId: String) -> Product? {
        guard let sku = Self.productIdsByItem[itemId] else { return nil }
        if let promotedProduct, promotedProduct.id == sku { return promotedProduct }
        return products[sku]
    }

    /// Apple only treats a single/Choose 2/Complete change as one subscription when both products are in the same
    /// group. Never start a second subscription when App Store Connect is misconfigured or the catalog is incomplete.
    func canChangeIndividualSubscription(to targetItemId: String) -> Bool {
        guard !ownedProductIds.isEmpty,
              let targetGroup = product(for: targetItemId)?.subscription?.subscriptionGroupID else { return false }
        return ownedProductIds.allSatisfy { products[$0]?.subscription?.subscriptionGroupID == targetGroup }
    }

    var ownedIndividualItems: Set<String> { ownedItems.intersection(Self.individualItemIds) }
    var ownedSubscriptionItems: Set<String> { ownedItems.intersection(Self.subscriptionItemIds) }

    enum PurchaseOutcome { case granted, pending, cancelled, failed(String) }

    /// Buys the App Store product behind a plan-item id (e.g. "fitness_yearly"). StoreKit 2 verifies Apple's signature
    /// on this iPhone and the plan switches on at once. No account token is attached: the purchase isn't linked to any
    /// HolySteps id (LOCAL-ONLY-CONTRACT 4.2, owner decision 1).
    func purchase(_ itemId: String, chosenPlans: Set<Plan> = [], present: @MainActor (Product) async throws -> Product.PurchaseResult) async -> PurchaseOutcome {
        guard Self.forSaleInApp(itemId) else { return .failed(tr("Not available in the iPhone app yet. Already have it? Tap Restore purchases.")) }
        // Teen Mode: no Couple plan (partner features are adult-only).
        if TeenProfile.isTeen && itemId.hasPrefix("couple") { return .failed(tr("This plan isn't part of Teen Mode.")) }
        guard !purchasing else { return .cancelled }
        purchasing = true
        defer { purchasing = false }
        guard StoreKit.AppStore.canMakePayments else {
            return .failed(tr("In-app purchases are restricted on this device. Check Screen Time settings."))
        }
        if product(for: itemId) == nil { await loadProducts() }
        guard let product = product(for: itemId) else {
            return .failed(tr("That plan isn't available from the App Store right now. Try again in a moment."))
        }
        var pair: [String]?
        if itemId.hasPrefix("choose2_") {
            // Teen Mode never offers purchases of Choose 2.
            if TeenProfile.isTeen { return .failed(tr("This plan isn't part of Teen Mode.")) }
            guard let valid = ChooseTwo.validPair(chosenPlans) else { return .failed(tr("Choose exactly two plans.")) }
            // Recorded before the store purchase; if a sign-in exists and the server refuses, nothing is bought.
            if case .refused(let message) = await ChooseTwo.reserve(valid) { return .failed(message) }
            pair = valid
        }
        do {
            UsageEvents.checkoutStarted(item: itemId)   // usage counts: the purchase sheet opens (plan group and the feature that led here)
            let result = try await present(product)
            switch result {
            case .success(let verification):
                // The pair is kept only once the purchase went through (a cancelled sheet leaves an earlier pair alone);
                // EntPass.refresh sends it with the signed transaction so the server binds exactly these two plans.
                if let pair, case .verified(let transaction) = verification,
                   transaction.productID == product.id, transaction.revocationDate == nil {
                    UserDefaults.hs.set(pair, forKey: Self.chooseTwoKey)
                }
                let outcome = await apply(verification)
                if case .granted = outcome { UsageEvents.purchased() }
                await AccountStore.shared.refreshAccount()
                return outcome
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failed(tr("Something went wrong with that purchase. Try again."))
            }
        } catch StoreKitError.userCancelled {
            return .cancelled
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Restore purchases: re-syncs with the App Store and reads what this Apple ID holds again.
    func restore() async -> String? {
        // StoreKit.AppStore, spelled out: this module also has its own unrelated `AppStore` (Store.swift).
        do { try await StoreKit.AppStore.sync() } catch { return tr("Couldn't reach the App Store. Check your connection and try again.") }
        PlanClock.noteOnline()
        await AccountStore.shared.refreshAccount()
        let any = !entitlements.isEmpty
        await EntPass.refreshFromStore(force: true)
        return any ? nil : tr("No HolySteps purchases were found for this Apple ID.")
    }

    /// Reads the entitlements again without asking for a password (after a backup restore).
    func resyncEntitlements() async {
        await AccountStore.shared.refreshAccount()
    }

    /// Apple's own subscription management sheet: the one place an App Store subscription can be changed or cancelled,
    /// and where a payment problem is fixed.
    func showManageSubscriptions() async {
        guard let scene = UIApplicationSharedScene else { return }
        try? await StoreKit.AppStore.showManageSubscriptions(in: scene)
    }

    // MARK: - Internals

    /// Both ownership types unlock the plan: .purchased and .familyShared (Couple or Family shared through Apple Family
    /// Sharing, which is how Family and Couple members get their plan, owner decision 1).
    nonisolated static func grantsAccess(_ t: Transaction) -> Bool {
        t.ownershipType == .purchased || t.ownershipType == .familyShared
    }

    /// A transaction verified on the phone is finished at once: nothing waits on HolySteps' server any more.
    nonisolated static func finishesTransaction(verified: Bool) -> Bool { verified }

    private func apply(_ verification: VerificationResult<Transaction>) async -> PurchaseOutcome {
        guard case .verified(let transaction) = verification else {
            return .failed(tr("Couldn't verify that purchase with Apple. Try again."))
        }
        PlanClock.noteTrusted(transaction.signedDate)
        await transaction.finish()
        await refreshOwned()
        // Paid content downloads use a short-lived pass the server mints from this signed transaction and forgets.
        await EntPass.refresh(jws: verification.jwsRepresentation, productId: transaction.productID)
        return .granted
    }

    /// Renewals, refunds and Family Sharing changes StoreKit learns about by itself.
    /// A refund or revocation locks the item's plans at once (no grace); then StoreKit and the server's live check run.
    private func handleUpdate(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = update else { return }
        await transaction.finish()
        PlanClock.noteTrusted(transaction.signedDate)
        if transaction.revocationDate != nil, let itemId = Self.itemId(forProductId: transaction.productID) {
            EntitlementGate.setRevoked(EntitlementGate.revokedPlans.union(Self.plans(forItem: itemId)))
        }
        await AccountStore.shared.refreshAccount()
        if Self.allProductIds.contains(transaction.productID), Self.grantsAccess(transaction), transaction.revocationDate == nil {
            await EntPass.refresh(jws: update.jwsRepresentation, productId: transaction.productID)
            await AccountStore.shared.refreshAccount()
        }
    }
}

/// The foreground UIWindowScene AppStore.showManageSubscriptions(in:) needs — there's no SwiftUI-native call for it.
private var UIApplicationSharedScene: UIWindowScene? {
    UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
}
