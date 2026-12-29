import SwiftUI
import StoreKit

/// Only the two current Complete products are advertised. An intent is a request
/// to see an offer, never a receipt or permission to charge the customer.
enum CompletePromotion: String, Identifiable, Equatable {
    case monthly = "complete_monthly"
    case yearly = "complete_yearly"
    var id: String { rawValue }

    @MainActor static func match(_ productID: String) -> Self? {
        guard let item = StoreKitManager.itemId(forProductId: productID),
              StoreKitManager.productIdsByItem[item] == productID,
              StoreKitManager.forSaleInApp(item) else { return nil }
        return Self(rawValue: item)
    }
}

struct CompletePromotionPresenter: ViewModifier {
    @ObservedObject private var store = StoreKitManager.shared
    @ObservedObject private var lock = AppLock.shared
    @Environment(\.scenePhase) private var phase
    @Binding var signup: Bool
    let eligible: Bool
    @State private var presented: CompletePromotion?

    private var ready: Bool {
        eligible && !lock.locked && phase == .active && !KidsMode.active
    }

    private func openIfReady() {
        guard ready, presented == nil, let offer = store.promotedOffer else { return }
        signup = false
        presented = offer
    }

    func body(content: Content) -> some View {
        content
            .onAppear { openIfReady() }
            .onChange(of: ready) { _ in openIfReady() }
            .onChange(of: store.promotedOffer) { _ in openIfReady() }
            .onChange(of: eligible) { allowed in
                if !allowed, presented != nil { presented = nil; store.clearPromotion() }
            }
            .sheet(item: $presented, onDismiss: { store.clearPromotion() }) { offer in
                PlansView(promotion: offer).appLockCover()
            }
            .sheet(isPresented: Binding(
                get: { signup && store.promotedOffer == nil && presented == nil },
                set: { signup = $0 }
            )) { PlansView(signup: true) }
    }
}
