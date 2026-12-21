import SwiftUI

/// Plan-lapse M4 and M5 (audit/plan-lapse/PLAN-LAPSE-AUDIT.md):
///  - the first launch after a plan ends shows, once, what is now locked and that every record is kept;
///  - while the App Store reports a payment problem (billing retry or grace period), a card says so and opens Apple's
///    subscription settings, so nobody buys twice instead of fixing the card.
struct PlanStatusNotices: ViewModifier {
    @ObservedObject private var account = AccountStore.shared
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var box = SealedKeyBox.box(PlanLapseNotice.pendingKey)
    @ObservedObject private var router = TabRouter.shared
    @State private var showPlans = false
    @State private var showExport = false

    func body(content: Content) -> some View {
        // The card sits above the app in a plain stack. It was a top safeAreaInset whose content is empty almost always:
        // with the tabs' own stack inside it, SwiftUI crashed while laying out (InsetViewLayout, iOS 26 simulator: 9 of
        // 13 UI smoke tests). A stack gives the same look: the card under the status bar, the app below it.
        VStack(spacing: 8) {
            if ConfigGate.locked, !KidsMode.active { updateCard }
            else if let issue = account.paymentIssue, !TeenProfile.isTeen, !KidsMode.active { paymentCard(issue) }
            else if !account.plansInGrace.isEmpty, !KidsMode.active {
                // A plan ended while this phone was offline: open 3 more days, then locked until Apple can confirm it.
                T(PlanClock.checkInMessage).font(.hs(13)).foregroundStyle(HS.text).padding(12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.solidSurface)).padding(.horizontal, 12)
            }
            content
        }
            .sheet(isPresented: Binding(get: { !PlanLapseNotice.pendingPlans.isEmpty && !KidsMode.active && (!Account.signedInToExisting || router.tab == 4) },
                                        set: { if !$0 { PlanLapseNotice.dismiss() } })) { lapseSheet.environmentObject(store) }
    }

    /// GET /v2/config said this build is too old or blocked: paid features lock, everything saved stays.
    private var updateCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(HS.gold).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                T(ConfigGate.message).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T("Paid features are locked until then. Everything you saved stays on this phone.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(tr("Update")) { if let u = URL(string: AppLinks.appStore) { UIApplication.shared.open(u) } }
                .font(.hs(13, .semibold))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.solidSurface))
        .padding(.horizontal, 12)
    }

    private func paymentCard(_ issue: AccountStore.PaymentIssue) -> some View {
        let es = I18n.shared.spanish
        let until = issue.accessUntil.map { FreeWeekStatus.longDate($0, spanish: es) }
        let line = es
            ? "Hay un problema con tu pago. Actualízalo en los ajustes del App Store." + (until.map { " Tu plan sigue abierto hasta el \($0)." } ?? "") + " Todo lo que guardaste se queda aquí."
            : "There's a problem with your payment. Update it in App Store settings." + (until.map { " Your plan stays open until \($0)." } ?? "") + " Everything you saved stays here."
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "creditcard.trianglebadge.exclamationmark").foregroundStyle(HS.gold).accessibilityHidden(true)
            D(line).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(es ? "Actualizar" : "Update") { Task { await StoreKitManager.shared.showManageSubscriptions() } }
                .font(.hs(13, .semibold))
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.solidSurface))
        .padding(.horizontal, 12)
    }

    private var lapseSheet: some View {
        let es = I18n.shared.spanish
        let plans = PlanLapseNotice.pendingPlans.map { tr($0.name) }.joined(separator: ", ")
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    D(es ? "Tu plan terminó" : "Your plan has ended").font(.hs(24, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    D(es ? "Ahora están cerradas las funciones de pago de: \(plans)." : "The paid features of these plans are now locked: \(plans).")
                        .font(.hs(15)).foregroundStyle(HS.textSecondary)
                    D(es ? "Todo lo que guardaste sigue aquí, y todo vuelve en cuanto elijas un plan de nuevo."
                         : "Everything you saved is still here, and it all comes back the moment you pick a plan again.")
                        .font(.hs(15)).foregroundStyle(HS.text)
                    GoldButton(title: es ? "Ver los planes" : "See plans") { PlanLapseNotice.dismiss(); showPlans = true }
                    MyDataExportRow()
                    Button(es ? "Listo" : "Done") { PlanLapseNotice.dismiss() }
                }
                .padding(20)
            }
            .background(HSBackground())
        }
        .sheet(isPresented: $showPlans) { PlansView() }
    }
}

extension View {
    func planStatusNotices() -> some View { modifier(PlanStatusNotices()) }
}
