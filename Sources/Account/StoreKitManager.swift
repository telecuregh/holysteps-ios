import StoreKit
import Foundation
import UIKit

// Real Apple In-App Purchase (App Store Review Guideline 3.1.1) for HolySteps' subscriptions. Mirrors the server's
// appleCore.ts / apple.ts (HolySteps-admin): the same 10 Product IDs, the same "Apple's own expiresDate is the
// single authority" model, and the same appAccountToken bridge to this phone's HolySteps account.
//
// Couple, Family and the 2-year Complete term have no Apple product — StoreKit has no multi-seat subscription and
// Apple limits auto-renewable terms to at most one year — so those three stay sold on holysteps.org only, linked
// out the same low-key way PlansView already links out to "Bring HolySteps to your church" rather than sold with a
// one-tap in-app buy button (see PlansView.swift).
@MainActor
final class StoreKitManager: ObservableObject {
    static let shared = StoreKitManager()

    /// The website/Android plan-item id (used throughout StorePrices/PlansView) mapped to the real Product ID
    /// created in App Store Connect. "faith" is the plan's internal key; "calm" is its App Store-facing name (see
    /// HolySteps-admin's planInfo.ts calmName) — the same plan, named for the app's secular/wellness mode.
    static let productIdsByItem: [String: String] = [
        "complete_monthly": "com.holysteps.app.complete.monthly",
        "complete_yearly": "com.holysteps.app.complete.yearly",
        "faith_monthly": "com.holysteps.app.calm.monthly",
        "faith_yearly": "com.holysteps.app.calm.yearly",
        "fitness_monthly": "com.holysteps.app.fitness.monthly",
        "fitness_yearly": "com.holysteps.app.fitness.yearly",
        "cycle_monthly": "com.holysteps.app.cycle.monthly",
        "cycle_yearly": "com.holysteps.app.cycle.yearly",
        "wellness_monthly": "com.holysteps.app.wellness.monthly",
        "wellness_yearly": "com.holysteps.app.wellness.yearly",
    ]
    static let allProductIds = Array(productIdsByItem.values)

    @Published private(set) var products: [String: Product] = [:]   // keyed by the Apple product id
    @Published private(set) var loadFailed = false

    private var startedUpdatesListener = false

    /// This phone's own id for Product.PurchaseOption.appAccountToken(_:) (a Firebase uid isn't a valid UUID).
    /// Generated once and kept in the Keychain (see Account.swift) — Apple carries it forward onto every later
    /// transaction for the same subscription, renewals included, which is what lets the server's stateless
    /// notification webhook (no sign-in of its own) resolve a renewal or refund back to this account.
    private(set) lazy var appAccountToken: UUID = {
        if let s = Keychain.get("iapAccountToken"), let u = UUID(uuidString: s) { return u }
        let u = UUID()
        Keychain.set(u.uuidString, for: "iapAccountToken")
        return u
    }()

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
    }

    func product(for itemId: String) -> Product? {
        Self.productIdsByItem[itemId].flatMap { products[$0] }
    }

    enum PurchaseOutcome { case granted, pending, cancelled, failed(String) }

    /// Buys the real Apple product behind a website plan-item id (e.g. "fitness_yearly"), verifies it with
    /// HolySteps' server, and — once verified — refreshes the account so the plan switches on immediately.
    func purchase(_ itemId: String) async -> PurchaseOutcome {
        if products.isEmpty { await loadProducts() }
        guard let product = product(for: itemId) else {
            return .failed(tr("That plan isn't available from the App Store right now. Try again in a moment."))
        }
        do {
            let result = try await product.purchase(options: [.appAccountToken(appAccountToken)])
            switch result {
            case .success(let verification): return await apply(verification)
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
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, Self.allProductIds.contains(t.productID) else { continue }
            any = true
            // jwsRepresentation lives on the VerificationResult wrapper, not on the unwrapped Transaction.
            _ = await verifyWithServer(result.jwsRepresentation)
        }
        return any ? nil : tr("No HolySteps purchases were found for this Apple ID.")
    }

    /// Apple's own subscription management sheet — the one place an Apple-bought subscription can actually be
    /// changed or cancelled; holysteps.org/manage only knows about purchases made there.
    func showManageSubscriptions() async {
        guard let scene = UIApplicationSharedScene else { return }
        try? await StoreKit.AppStore.showManageSubscriptions(in: scene)
    }

    // MARK: - Internals

    private func apply(_ verification: VerificationResult<Transaction>) async -> PurchaseOutcome {
        guard case .verified(let transaction) = verification else {
            return .failed(tr("Couldn't verify that purchase with Apple. Try again."))
        }
        let outcome = await verifyWithServer(verification.jwsRepresentation)
        await transaction.finish()
        return outcome
    }

    /// Transaction.updates also delivers the transaction from a purchase just made in this same session — that's
    /// fine (and expected): the server call it triggers here is a harmless repeat of the one purchase() already
    /// made, same as a renewal or restore picked up independently.
    private func handleUpdate(_ update: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = update else { return }
        _ = await verifyWithServer(update.jwsRepresentation)
        await transaction.finish()
    }

    private func verifyWithServer(_ signedTransaction: String) async -> PurchaseOutcome {
        guard let tok = await AccountStore.shared.token(),
              let url = URL(string: AccountStore.site + "/holysteps/api/apple/verify") else {
            return .failed(tr("You're offline. Your purchase is saved with Apple and will apply automatically once you're connected."))
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(tok)", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "signedTransaction": signedTransaction,
            "appAccountToken": appAccountToken.uuidString.lowercased(),
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return .failed(tr("You're offline. Your purchase is saved with Apple and will apply automatically once you're connected."))
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) {
            await AccountStore.shared.refreshAccount()
            return .granted
        }
        let j = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return .failed((j["error"] as? String) ?? tr("Couldn't verify that purchase. Try again."))
    }
}

/// The foreground UIWindowScene AppStore.showManageSubscriptions(in:) needs — there's no SwiftUI-native call for it.
private var UIApplicationSharedScene: UIWindowScene? {
    UIApplication.shared.connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        ?? UIApplication.shared.connectedScenes.first as? UIWindowScene
}
