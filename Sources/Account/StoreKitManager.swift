import StoreKit
import Foundation
import UIKit
import CryptoKit

// Real Apple In-App Purchase (App Store Review Guideline 3.1.1) for HolySteps' subscriptions. Mirrors the server's
// appleCore.ts / apple.ts (HolySteps-admin): the same Product IDs, the same "Apple's own expiresDate is the
// single authority" model, and the same appAccountToken bridge to this phone's HolySteps account.
//
// Every paid plan the iPhone app shows is an Apple product, Couple and Family included (both yearly). Family uses
// Apple Family Sharing; Couple must not use it because Apple sharing allows up to five additional people, not one.
// Only the 2-year Complete term has no Apple product (Apple limits auto-renewable terms to at most one year), so
// the iPhone app doesn't offer it at all. Churches are an organization service handled by contacting HolySteps,
// with no price or purchase in the app.
@MainActor
final class StoreKitManager: ObservableObject {
    static let shared = StoreKitManager()

    /// "Choose 2" (any two single plans) is not an approved plan. Its code stays, but while this is false it is not
    /// for sale: it isn't in the App Store catalog the app loads (productIdsByItem), PlansView doesn't show it, and
    /// purchase() can't find a product for it. Only the owner turns this on, together with its approved price.
    static let chooseTwoForSale = false

    /// Couple (Faith, Cycle and Wellness for two) can't be bought in the iPhone app until delivering the second seat
    /// is tested end to end (APP-STORE-SUBSCRIPTIONS.md). Its product stays in the catalog so a Couple bought elsewhere
    /// or earlier is still recognized, restored and renewed; only new purchases are off (PlansView shows no Subscribe,
    /// and purchase() refuses it). Only the owner turns this on.
    nonisolated static let coupleForSale = false
    nonisolated static func forSaleInApp(_ itemId: String) -> Bool { itemId != "couple_yearly" || coupleForSale }

    /// The Choose 2 products, kept apart from the catalog below until chooseTwoForSale is turned on.
    static let chooseTwoProductIdsByItem: [String: String] = [
        "choose2_monthly": "com.holysteps.app.choose2.monthly",
        "choose2_yearly": "com.holysteps.app.choose2.yearly",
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
        for (itemId, productIds) in legacyProductIdsByItem {
            for productId in productIds { result[productId] = itemId }
        }
        return result
    }()
    static let allProductIds = Array(itemIdByProductId.keys).sorted()
    static func itemId(forProductId productId: String) -> String? { itemIdByProductId[productId] }
    static let singleItemIds: Set<String> = Set(["faith", "fitness", "cycle", "wellness"].flatMap { ["\($0)_monthly", "\($0)_yearly"] })
    static let individualItemIds = singleItemIds.union(["choose2_monthly", "choose2_yearly", "complete_monthly", "complete_yearly"])
    static let subscriptionItemIds = Set(productIdsByItem.keys)

    @Published private(set) var products: [String: Product] = [:]   // keyed by the Apple product id
    @Published private(set) var loadFailed = false
    /// The plan items (e.g. "complete_yearly") this Apple ID holds right now, bought or shared through Family Sharing.
    /// PlansView uses it so nobody pays twice for the same content (Guideline 3.1.2).
    @Published private(set) var ownedItems: Set<String> = []
    /// The actual Apple product ids behind ownedItems. Keeping the original id matters during the migration because
    /// a legacy product and its canonical replacement deliberately belong to different subscription groups.
    @Published private(set) var ownedProductIds: Set<String> = []

    private var startedUpdatesListener = false

    /// The server's fixed namespace for appAccountToken (appleCore.ts APP_ACCOUNT_TOKEN_NAMESPACE).
    static let accountTokenNamespace = UUID(uuidString: "6f1c2b7e-1d0a-4b55-9b8e-2f6a3c9d4e10")!

    /// RFC 9562 name-based UUID, version 5 (SHA-1): the first 16 bytes of SHA-1(namespace bytes + name bytes), with
    /// the version and variant bits set. Matches appleCore.ts appAccountTokenFor.
    static func uuidV5(namespace: UUID, name: String) -> UUID {
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var h = Array(Insecure.SHA1.hash(data: data).prefix(16))
        h[6] = (h[6] & 0x0F) | 0x50   // version 5
        h[8] = (h[8] & 0x3F) | 0x80   // RFC 4122 variant
        return UUID(uuid: (h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8], h[9], h[10], h[11], h[12], h[13], h[14], h[15]))
    }

    /// The account's appAccountToken: UUIDv5 of the Firebase uid (UTF-8) in the server's namespace, so Apple stamps
    /// every transaction (renewals included) with the account that bought it and the server binds it to that account.
    static func appAccountToken(forUid uid: String) -> UUID { uuidV5(namespace: accountTokenNamespace, name: uid) }

    /// The random token older builds made and linked to this account on the server (never made any more). Sent with
    /// verify so those older purchases still bind; new purchases carry the uid-based token.
    private var legacyAccountToken: UUID? { Keychain.get("iapAccountToken").flatMap(UUID.init(uuidString:)) }

    /// The token for a purchase now: the uid-based one once the account is known, else (no account, development
    /// builds without Firebase) the older random one or a fresh UUID.
    private var appAccountToken: UUID {
        if let uid = AccountStore.shared.uid, !uid.isEmpty { return Self.appAccountToken(forUid: uid) }
        return legacyAccountToken ?? UUID()
    }

    /// Call once at launch: starts listening for renewals/refunds StoreKit learns about on its own (so the app
    /// reflects them even if /apple/notifications hasn't reached the server yet) and loads the product catalog.
    func start() {
        guard !startedUpdatesListener else { return }
        startedUpdatesListener = true
        Task.detached { [weak self] in
            for await update in Transaction.updates {
                await self?.handleUpdate(update)
            }
        }
        Task { await loadProducts() }
    }

    func loadProducts() async {
        guard let items = try? await Product.products(for: Self.allProductIds), !items.isEmpty else {
            loadFailed = true
            return
        }
        products = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        loadFailed = false
        await refreshOwned()
    }

    /// Reads which HolySteps subscriptions this Apple ID holds now (no password prompt, nothing sent anywhere).
    func refreshOwned() async {
        var owned: Set<String> = []
        var productIds: Set<String> = []
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.grantsAccess(t), t.revocationDate == nil,
                  (t.expirationDate ?? .distantFuture) > Date() else { continue }
            guard let itemId = Self.itemId(forProductId: t.productID) else { continue }
            owned.insert(itemId)
            productIds.insert(t.productID)
        }
        ownedItems = owned
        ownedProductIds = productIds
    }

    func product(for itemId: String) -> Product? {
        Self.productIdsByItem[itemId].flatMap { products[$0] }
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

    /// Buys the real Apple product behind a website plan-item id (e.g. "fitness_yearly"), verifies it with
    /// HolySteps' server, and — once verified — refreshes the account so the plan switches on immediately.
    func purchase(_ itemId: String, chosenPlans: Set<Plan> = []) async -> PurchaseOutcome {
        guard Self.forSaleInApp(itemId) else { return .failed(tr("Couple isn't available in the iPhone app yet.")) }
        // Teen Mode: no Couple plan (partner features are adult-only).
        if TeenProfile.isTeen && itemId.hasPrefix("couple") { return .failed(tr("This plan isn't part of Teen Mode.")) }
        if products.isEmpty { await loadProducts() }
        guard let product = product(for: itemId) else {
            return .failed(tr("That plan isn't available from the App Store right now. Try again in a moment."))
        }
        // Make sure the account (and so its uid) is known before buying, so the purchase carries its token.
        _ = await AccountStore.shared.token()
        if itemId.hasPrefix("choose2_") {
            guard chosenPlans.count == 2 else { return .failed(tr("Choose exactly two plans.")) }
            if let error = await saveChooseTwo(chosenPlans) { return .failed(error) }
        }
        do {
            let result = try await product.purchase(options: [.appAccountToken(appAccountToken)])
            switch result {
            case .success(let verification):
                let outcome = await apply(verification)
                await refreshOwned()
                return outcome
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failed(tr("Something went wrong with that purchase. Try again."))
            }
        } catch {
            return .failed(tr("Something went wrong with that purchase. Try again."))
        }
    }

    /// Restores purchases for someone signed into a different Apple ID than before, or reinstalling: re-syncs with
    /// the App Store, then has the server re-verify every transaction currently granting this Apple ID something
    /// (harmless to repeat — see apple.ts: applying the same transaction twice changes nothing further).
    func restore() async -> String? {
        // StoreKit.AppStore, spelled out: this file's module also has its own unrelated `AppStore` (the app's main
        // ObservableObject state, Store.swift), which otherwise shadows StoreKit's type of the same name.
        do { try await StoreKit.AppStore.sync() } catch { return tr("Couldn't reach the App Store. Check your connection and try again.") }
        var any = false
        var refused: String?
        for await result in Transaction.currentEntitlements {
            // Includes transactions shared with this Apple ID through Family Sharing (ownershipType .familyShared),
            // which grant the plan exactly like ones bought here.
            guard case .verified(let t) = result, Self.allProductIds.contains(t.productID),
                  Self.grantsAccess(t) else { continue }
            any = true
            // jwsRepresentation lives on the VerificationResult wrapper, not on the unwrapped Transaction.
            // restore: true lets the server move a purchase here when the account that had it no longer exists.
            let outcome = await verifyWithServer(result.jwsRepresentation, restore: true)
            if case .failed(let why) = outcome { refused = why }
        }
        await refreshOwned()
        if let refused { return refused }
        return any ? nil : tr("No HolySteps purchases were found for this Apple ID.")
    }

    /// After a backup restore moved this person onto another account id: sends every App Store subscription this
    /// Apple ID already holds to the server again, so it links to the account now on this phone. Unlike restore() it
    /// never calls AppStore.sync(), so it never asks for an Apple ID password. Quiet: nothing happens if there are none.
    func resyncEntitlements() async {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.allProductIds.contains(t.productID), Self.grantsAccess(t) else { continue }
            _ = await verifyWithServer(result.jwsRepresentation)
        }
    }

    /// Apple's own subscription management sheet — the one place an Apple-bought subscription can actually be
    /// changed or cancelled; holysteps.org/manage only knows about purchases made there.
    func showManageSubscriptions() async {
        guard let scene = UIApplicationSharedScene else { return }
        try? await StoreKit.AppStore.showManageSubscriptions(in: scene)
    }

    // MARK: - Internals

    /// Both ownership types unlock the plan: .purchased (bought on this Apple ID) and .familyShared (Couple or Family
    /// shared by someone in this person's Apple family). Either way the signed transaction goes to the server's
    /// /apple/verify the same way; the server verifies Apple's signature and expiry itself.
    nonisolated static func grantsAccess(_ t: Transaction) -> Bool {
        t.ownershipType == .purchased || t.ownershipType == .familyShared
    }

    private func apply(_ verification: VerificationResult<Transaction>) async -> PurchaseOutcome {
        guard case .verified(let transaction) = verification else {
            return .failed(tr("Couldn't verify that purchase with Apple. Try again."))
        }
        let answer = await verify(verification.jwsRepresentation)
        // Unfinished, StoreKit hands it to Transaction.updates again at the next launch, which sends it once more: that
        // is what makes "will apply automatically once you're connected" true (iOS QA2-IAP-1).
        if Self.finishesTransaction(serverStatus: answer.status) { await transaction.finish() }
        return answer.outcome
    }

    /// Whether a transaction may be finished after the server's answer to /apple/verify. Only an answer that settles it
    /// (accepted, or refused for good: another account's purchase, a test purchase, bad data) finishes it. No answer,
    /// a sign-in that needs refreshing, "too many requests" or a server error leave it unfinished, so StoreKit delivers
    /// it again at the next launch and the plan still switches on without the person having to tap Restore.
    nonisolated static func finishesTransaction(serverStatus: Int?) -> Bool {
        guard let s = serverStatus else { return false }
        if (200..<300).contains(s) { return true }
        if [401, 408, 425, 429].contains(s) { return false }
        return (400..<500).contains(s)
    }

    /// Transaction.updates also delivers the transaction from a purchase just made in this same session — that's
    /// fine (and expected): the server call it triggers here is a harmless repeat of the one purchase() already
    /// made, same as a renewal or restore picked up independently.
    /// Family Sharing: when someone in the buyer's Apple family gets Couple or Family shared with them, their phone
    /// learns of it here (ownershipType .familyShared) and sends it to the server just like a purchase.
    private func handleUpdate(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = update else { return }
        var status: Int? = 200   // not a HolySteps plan: nothing to send, finish it as before
        if Self.allProductIds.contains(transaction.productID), Self.grantsAccess(transaction) {
            status = await verify(update.jwsRepresentation).status
        }
        if Self.finishesTransaction(serverStatus: status) { await transaction.finish() }
        await refreshOwned()
    }

    private func verifyWithServer(_ signedTransaction: String, restore: Bool = false) async -> PurchaseOutcome {
        await verify(signedTransaction, restore: restore).outcome
    }

    /// Sends a signed transaction to /apple/verify: the outcome to show, and the server's HTTP status (nil when no answer
    /// came back, or there was no sign-in to send it with).
    private func verify(_ signedTransaction: String, restore: Bool = false) async -> (outcome: PurchaseOutcome, status: Int?) {
        guard let tok = await AccountStore.shared.token(),
              let url = URL(string: AccountStore.site + "/holysteps/api/apple/verify") else {
            return (.failed(tr("You're offline. Your purchase is saved with Apple and will apply automatically once you're connected.")), nil)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        var body: [String: Any] = [
            "signedTransaction": signedTransaction,
            // An older build's linked token when there is one (lets its purchases bind); new purchases carry the
            // uid-based token, which the server recognizes for this account by itself.
            "appAccountToken": (legacyAccountToken ?? appAccountToken).uuidString.lowercased(),
        ]
        if restore { body["restore"] = true }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return (.failed(tr("You're offline. Your purchase is saved with Apple and will apply automatically once you're connected.")), nil)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) {
            await AccountStore.shared.refreshAccount()
            return (.granted, code)
        }
        let j = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        let why = j["code"] as? String ?? ""
        // 409: the purchase is bound to another HolySteps account (or its token isn't this account's).
        if code == 409 && (why == "owned_by_other_account" || why == "token_mismatch") {
            return (.failed(tr("This purchase belongs to another HolySteps account. Sign in to that account, or release it there first, then tap Restore purchases here.")), code)
        }
        // 403: a TestFlight or Xcode (sandbox) purchase, which doesn't unlock plans.
        if code == 403 && why == "sandbox_not_allowed" {
            return (.failed((j["error"] as? String) ?? tr("Test purchases (TestFlight or Xcode) don't unlock plans here.")), code)
        }
        return (.failed((j["error"] as? String) ?? tr("Couldn't verify that purchase. Try again.")), code)
    }

    /// Saves the dynamic pair before StoreKit opens. The server then attaches those two plans to the signed Apple
    /// transaction and keeps the same pair on renewals and restores; no selection is trusted from the receipt itself.
    private func saveChooseTwo(_ plans: Set<Plan>) async -> String? {
        guard plans.count == 2, let tok = await AccountStore.shared.serverToken(),
              let url = URL(string: AccountStore.site + "/holysteps/api/plans/choose-two") else {
            return tr("You're offline. Connect to the internet before choosing two plans.")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["plans": plans.map(\.rawValue).sorted()])
        guard let (data, response) = try? await URLSession.shared.data(for: req) else {
            return tr("You're offline. Connect to the internet before choosing two plans.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
            return (json["error"] as? String) ?? tr("Couldn't save your two plans. Try again.")
        }
        return nil
    }
}

/// The foreground UIWindowScene AppStore.showManageSubscriptions(in:) needs — there's no SwiftUI-native call for it.
private var UIApplicationSharedScene: UIWindowScene? {
    UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
}
