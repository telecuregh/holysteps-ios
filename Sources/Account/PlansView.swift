import SwiftUI
import StoreKit

/// Android's WebPlansPaywall: why this is locked, Complete first, then each plan, family and couple, the free week.
/// On iOS, Complete and the four single plans are bought with real Apple In-App Purchase (App Store Guideline
/// 3.1.1) — see StoreKitManager. Couple, Family and the 2-year Complete term have no Apple product (no multi-seat
/// or 2-year subscription in StoreKit), so those stay a plain link to holysteps.org, the same low-key way the
/// Church tab links out to "Bring HolySteps to your church" rather than a one-tap in-app buy button. (No in-app
/// code redemption either — Apple's guideline 3.1.1 treats a promo/license code that unlocks a subscription as its
/// own payment mechanism; that entry point was removed here and still exists for Android and the website.)
struct PlansView: View {
    var feature: Feature? = nil
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var prices = StorePrices.shared
    @ObservedObject private var iap = StoreKitManager.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var yearly = true
    @State private var busy: String?
    @State private var note: String?

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        T(headline).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                        T("Buy with your Apple ID. Your plan switches on here by itself.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }

                        Picker("", selection: $yearly) {
                            D(tr("Monthly")).tag(false)
                            D(tr("Yearly")).tag(true)
                        }.pickerStyle(.segmented)

                        completeCard
                        T("Or just the plan you use").font(.hs(15, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        ForEach(orderedPlans) { planCard($0) }

                        if account.trialOpen { trialCard }
                        groupPlansLink
                        restoreLink
                        T("Payment is charged to your Apple ID when you confirm. Subscriptions auto-renew for the same length unless you turn auto-renew off at least 24 hours before the current period ends; your Apple ID is charged for renewal within 24 hours before that. Manage or cancel anytime in Settings on this iPhone, under your name, then Subscriptions. Free forever: steps and walks, the daily devotional, reading the prayer wall, hymns and worship songs, Freedom support, period tracking, a safety circle with SOS. Groups, duels and circles come with any plan; your church with Complete.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                        HStack(spacing: 14) {
                            Button { openURL(URL(string: AppLinks.site + "/terms")!) } label: { T("Terms of Use").font(.hs(11)).foregroundStyle(HS.textSubtle).underline() }
                            Button { openURL(URL(string: AppLinks.site + "/privacy")!) } label: { T("Privacy Policy").font(.hs(11)).foregroundStyle(HS.textSubtle).underline() }
                        }
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            .task { await prices.refresh() }
            .task { await iap.loadProducts() }
            .onChange(of: phase) { _, p in if p == .active { Task { await account.refreshAccount(); if let feature, account.canUse(feature) { dismiss() } } } }
        }
    }

    private var headline: String { feature?.lockMessage ?? "Choose what you need" }

    private var orderedPlans: [Plan] {
        guard let s = feature?.suggestedPlan else { return Plan.allCases }
        return [s] + Plan.allCases.filter { $0 != s }
    }

    private var completeCard: some View {
        let id = yearly ? "complete_yearly" : "complete_monthly"
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T("HolySteps Complete").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    T("Best value").font(.hs(11, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(HS.goldButton))
                }
                T("All four plans, working together").font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(Plan.everyPlanPerks, id: \.self) { bullet($0) }
                priceLine(id)
                buy(id)
            }
        }
    }

    private func planCard(_ p: Plan) -> some View {
        let id = "\(p.rawValue)_\(yearly ? "yearly" : "monthly")"
        let running = account.runningPlans.contains(p)
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    D(p.emoji + " " + tr(p.name)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    if running { T("Active").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                }
                T(p.tagline).font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(p.features.prefix(feature?.suggestedPlan == p ? 99 : 4), id: \.self) { bullet($0) }
                priceLine(id)
                if !running { buy(id) }
            }
        }
    }

    /// Couple, Family and the 2-year Complete term aren't Apple products (see the type comment above) — this links
    /// out to buy them on the website, the same low-key way the Church tab links out to "Bring HolySteps to your
    /// church", rather than a one-tap in-app buy button for something that isn't backed by an IAP purchase.
    private var groupPlansLink: some View {
        Link(destination: URL(string: AppLinks.site + "/?plan=couple&mode=faith#pricing")!) {
            T("Need Couple, Family or 2-year Complete? See those on holysteps.org").font(.hs(13, .semibold)).foregroundStyle(HS.peach)
        }
    }

    private var restoreLink: some View {
        Button {
            busy = "restore"
            Task { note = await iap.restore(); busy = nil }
        } label: {
            T(busy == "restore" ? "Checking…" : "Restore purchases").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
        }.disabled(busy != nil)
    }

    private var trialCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Try everything free for 7 days").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                T("All four plans. No card, nothing to cancel: after a week you're simply back on the free app, with everything you saved.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                GoldButton(title: busy == "trial" ? "Starting…" : "Start my free week") {
                    busy = "trial"
                    Task { note = await account.startTrial(); busy = nil }
                }.disabled(busy != nil)
            }
        }
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(HS.gold).padding(.top, 3).accessibilityHidden(true)
            T(s).font(.hs(13)).foregroundStyle(HS.text)
        }
    }

    /// The real App Store price (what the person is actually charged) once StoreKit has answered; the website's
    /// own price list only as a placeholder before that, so the card isn't blank.
    @ViewBuilder private func priceLine(_ id: String) -> some View {
        if let product = iap.product(for: id) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                D(product.displayPrice).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                if let per = prices.item(id)?.per { D(per).font(.hs(13)).foregroundStyle(HS.textSecondary) }
            }
        } else if let i = prices.item(id) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                D(i.priceText).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                D(i.per).font(.hs(13)).foregroundStyle(HS.textSecondary)
            }
        }
    }

    private func buy(_ id: String) -> some View {
        GoldButton(title: buyTitle(id)) { purchase(id) }.disabled(busy != nil || iap.product(for: id) == nil)
    }

    private func buyTitle(_ id: String) -> String {
        if busy == id { return "Purchasing…" }
        if iap.product(for: id) == nil { return iap.loadFailed ? "Unavailable — try again" : "Loading…" }
        return "Subscribe"
    }

    private func purchase(_ id: String) {
        busy = id
        Task {
            switch await iap.purchase(id) {
            case .granted: note = nil
            case .pending: note = tr("Waiting on approval (Ask to Buy) — it unlocks automatically once approved.")
            case .cancelled: break
            case .failed(let msg): note = msg
            }
            busy = nil
        }
    }
}

/// Android's Account screen: plan, end date, manage subscription, and the account ID. No in-app code redemption on
/// iOS — a subscription may only be unlocked through Apple's In-App Purchase or (US storefront) a link to our own
/// checkout; see PlansView. A license/gift code can still be applied for someone by HolySteps support, server-side.
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.openURL) private var openURL
    @State private var showPlans = false

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("Your plan").font(.hs(13)).foregroundStyle(HS.textSecondary)
                            D(tr(account.planName)).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                            if let end = account.latestEnd {
                                D(tr("Renews or ends on") + " " + end.formatted(date: .long, time: .omitted)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            }
                        }
                    }
                    GoldButton(title: account.hasAnyPlan ? "Change plan" : "See plans") { showPlans = true }
                    if account.hasAnyPlan {
                        // Apple requires its own manage/cancel sheet for anything bought with In-App Purchase. Kept
                        // alongside the website link for anyone still on a subscription they started there before
                        // the app used real IAP — Apple's sheet simply won't list those.
                        Button { Task { await StoreKitManager.shared.showManageSubscriptions() } } label: {
                            T("Manage or cancel subscription").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        Button { openURL(URL(string: AccountStore.site + "/manage")!) } label: {
                            T("Started on holysteps.org? Manage it there").font(.hs(12)).foregroundStyle(HS.textMuted).frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                    }
                    if let uid = account.uid {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("Account ID").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                D(uid).font(.system(size: 13, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
                                T("Share this only with HolySteps support if they ask for it.").font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
                    if !account.status.isEmpty { D(account.status).font(.hs(13)).foregroundStyle(HS.peach) }
                }
                .padding(20)
            }
        }
        .navigationTitle(tr("Plan and account"))
        .sheet(isPresented: $showPlans) { PlansView() }
        .task { await account.refreshAccount() }
    }
}

/// Shows the content when this person's plan covers the feature, otherwise a premium lock card that opens the plans.
struct Gated<Content: View>: View {
    let feature: Feature
    @ViewBuilder var content: () -> Content
    @ObservedObject private var account = AccountStore.shared
    @State private var showPlans = false

    var body: some View {
        if account.canUse(feature) {
            content()
        } else {
            PremiumLockCard(feature: feature) { showPlans = true }
                .sheet(isPresented: $showPlans) { PlansView(feature: feature) }
        }
    }
}

/// Premium paywall card shown whenever a Gated feature is locked.
struct PremiumLockCard: View {
    let feature: Feature
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(LinearGradient(
                    colors: [Color(hex: 0x251810), Color(hex: 0x180F08)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            RadialGradient(
                colors: [Color(hex: 0xD9B49F).opacity(0.14), .clear],
                center: .topLeading, startRadius: 0, endRadius: 220)
            .clipShape(RoundedRectangle(cornerRadius: 20))

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    ZStack {
                        Circle()
                            .fill(Color(hex: 0xD9B49F).opacity(0.14))
                            .frame(width: 52, height: 52)
                        Image(systemName: "crown.fill")
                            .font(.system(size: 24))
                            .foregroundStyle(Color(hex: 0xD9B49F))
                    }
                    Spacer()
                    Text("PREMIUM")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: 0xD9B49F))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: 0xD9B49F).opacity(0.14)))
                        .overlay(Capsule().strokeBorder(Color(hex: 0xD9B49F).opacity(0.3), lineWidth: 1))
                        .padding(.top, 4)
                }

                T(feature.lockMessage)
                    .font(.hs(16, .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    perk("Unlimited access, no interruptions")
                    perk("Synced across all your devices")
                    perk("New features added every month")
                }

                Button(action: onUnlock) {
                    HStack(spacing: 6) {
                        Image(systemName: "crown.fill").font(.system(size: 12))
                        T("Unlock now").font(.hs(15, .semibold))
                    }
                    .foregroundStyle(Color(hex: 0x180F08))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(LinearGradient(
                        colors: [Color(hex: 0xE8C4A0), Color(hex: 0xC99872)],
                        startPoint: .leading, endPoint: .trailing))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
    }

    private func perk(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: 0xD9B49F))
            T(text).font(.hs(13)).foregroundStyle(Color.white.opacity(0.75))
        }
    }
}
