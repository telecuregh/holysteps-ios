import SwiftUI
import StoreKit

/// Android's WebPlansPaywall: why this is locked, Complete first, then each plan, Family, church, the free week.
/// Complete and the four single plans are real In-App Purchases; Family and the 2-year Complete plan still pay on
/// holysteps.org (US only) and the plan switches on here by itself once paid. Couple is retired (not sold).
struct PlansView: View {
    var feature: Feature? = nil
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var prices = StorePrices.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var yearly = true
    @State private var busy: String?
    @State private var note: String?
    @ObservedObject private var region = StoreRegion.shared
    @ObservedObject private var iap = StoreKitManager.shared

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        T(headline).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                        T("After you pay, your plan switches on here by itself.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }

                        Picker("", selection: $yearly) {
                            D(tr("Monthly")).tag(false)
                            D(tr("Yearly")).tag(true)
                        }.pickerStyle(.segmented)

                        completeCard
                        T("Or just the plan you use").font(.hs(15, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        ForEach(orderedPlans) { planCard($0) }
                        if let f = prices.item(yearly ? "family_yearly" : "family_monthly") { simpleCard(f, "Family", "All four plans for two people") }
                        churchCard

                        if account.trialOpen { trialCard }
                        restoreLink
                        Group {
                            T("Complete, Faith, Fitness, Cycle and Wellness are billed through your Apple ID at the price shown and renew automatically for the same length unless you turn off auto-renew at least 24 hours before the current period ends. Manage or cancel any time in Settings on your iPhone, under your name then Subscriptions.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            if region.isUS {
                                T("Family and the 2-year Complete plan are paid by card on holysteps.org (secure checkout by Stripe) and renew until you cancel. Cancel anytime at holysteps.org/manage and keep your plan to the end of the time you've paid for.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            T("Free forever: steps and walks, the daily devotional, reading the prayer wall, hymns and worship songs, Scripture duels, Freedom support, period tracking, a safety circle with SOS. Groups and circles come with any plan; your church with Complete.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            HStack(spacing: 20) {
                                Link(tr("Terms of Use"), destination: URL(string: AccountStore.site + "/terms")!)
                                Link(tr("Privacy Policy"), destination: URL(string: AccountStore.site + "/privacy")!)
                            }.font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        }
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            .task { await region.refresh(); await prices.refresh(); await iap.loadProducts() }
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
                if region.isUS, yearly, let two = prices.item("complete_2yr") {
                    Button { checkout(two.id) } label: {
                        D(tr("Or 2 years for") + " " + two.priceText).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    }
                }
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

    private func simpleCard(_ item: StoreItem, _ title: String, _ sub: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T(title).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                T(sub).font(.hs(13)).foregroundStyle(HS.textSecondary)
                priceLine(item.id)
                buy(item.id)
            }
        }
    }

    /// Church plans are arranged with us directly: no price or buy button in the app.
    private var churchCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("For your church").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                T("HolySteps for a whole congregation. Contact us and we'll set it up with you.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                Button { openURL(URL(string: "mailto:support@holysteps.org?subject=HolySteps%20for%20our%20church")!) } label: {
                    T("Contact support").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                }
            }
        }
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

    @ViewBuilder private func priceLine(_ id: String) -> some View {
        if let product = iap.product(for: id) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                D(product.displayPrice).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                D(id.hasSuffix("_yearly") ? tr("/year") : tr("/month")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                if id.hasPrefix("family_") { D(tr("2 people")).font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
        } else if let i = prices.item(id) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                D(i.priceText).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                D(i.per).font(.hs(13)).foregroundStyle(HS.textSecondary)
                if i.seats > 1 { D("· \(i.seats) " + tr("people")).font(.hs(12)).foregroundStyle(HS.textMuted) }
            }
        }
    }

    /// Complete and the four single plans are real In-App Purchases, working the same in every country.
    /// Family and the 2-year Complete plan have no Apple product yet, so they still rely on the Guideline 3.1.1(a)
    /// carve-out that lets a US-storefront app link out to pay.
    @ViewBuilder private func buy(_ id: String) -> some View {
        if StoreKitManager.productIdsByItem[id] != nil {
            if iap.loadFailed && iap.product(for: id) == nil {
                T("Couldn't load this plan from the App Store. Check your connection and try again.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            } else {
                GoldButton(title: buyTitle(id)) { purchase(id) }.disabled(busy != nil)
            }
        } else if region.isUS {
            GoldButton(title: busy == id ? "Opening checkout…" : "Finish on our website") { checkout(id) }.disabled(busy != nil)
        } else {
            T("This plan can't be bought in the app in your country yet. A plan you already have works here.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }

    private func buyTitle(_ id: String) -> String { busy == id ? tr("Purchasing…") : tr("Subscribe") }

    private func purchase(_ id: String) {
        busy = id
        Task {
            switch await iap.purchase(id) {
            case .granted:
                note = nil
                if let feature, account.canUse(feature) { dismiss() }
            case .pending:
                note = tr("Waiting on approval from Apple. Your plan switches on as soon as it's confirmed.")
            case .cancelled:
                break
            case .failed(let message):
                note = message
            }
            busy = nil
        }
    }

    private var restoreLink: some View {
        Button {
            busy = "restore"
            Task { note = await iap.restore(); busy = nil }
        } label: {
            T(busy == "restore" ? "Restoring…" : "Restore purchases").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
        }.disabled(busy != nil)
    }

    private func checkout(_ id: String) {
        busy = id
        Task {
            let (url, why) = await account.checkoutURL(planId: id)
            note = why
            busy = nil
            openURL(url)
        }
    }
}

/// Android's Account screen: plan, end date, manage on the website or in the App Store, and the account ID.
/// iOS has no "I have a code" redeem flow: Guideline 3.1.1 names license keys among the unlock mechanisms an app
/// may not use in place of In-App Purchase, so a code that pays for or unlocks a plan can't be offered here.
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @Environment(\.openURL) private var openURL
    @State private var showPlans = false
    @State private var restoring = false
    @State private var restoreNote: String?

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
                        Button {
                            Task { await StoreKitManager.shared.showManageSubscriptions() }
                        } label: {
                            T("Manage subscription in the App Store").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        Button { openURL(URL(string: AccountStore.site + "/manage")!) } label: {
                            T("Manage or cancel on holysteps.org").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                    }
                    Button {
                        restoring = true
                        Task { restoreNote = await StoreKitManager.shared.restore(); restoring = false }
                    } label: {
                        T(restoring ? "Restoring…" : "Restore purchases").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }.disabled(restoring)
                    if let restoreNote { D(restoreNote).font(.hs(13)).foregroundStyle(HS.peach) }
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

/// Grandfathers a person who already had baby-tracker or body & energy records before those became paid
/// features (mirrors Android's AppViewModel.loadLegacyTrackers() / Navigation.kt's `legacy?.contains(...)`
/// checks). Decided once per install, from whatever data already existed at that point, and never
/// reconsidered later, so an existing user who was using either tracker for free keeps access to it.
@MainActor enum LegacyTrackers {
    private static let key = "legacyTrackers"
    static var granted: Set<String> {
        if let saved = UserDefaults.standard.array(forKey: key) as? [String] { return Set(saved) }
        var legacy: Set<String> = []
        if !BabyStore.shared.data.babies.isEmpty { legacy.insert("baby") }
        if !BodyEnergy.days.isEmpty { legacy.insert("body") }
        UserDefaults.standard.set(Array(legacy), forKey: key)
        return legacy
    }
}

/// Shows the content when this person's plan covers the feature, otherwise a premium lock card that opens the plans.
/// `legacyKey`, when set, also admits anyone grandfathered in by `LegacyTrackers` (see above).
struct Gated<Content: View>: View {
    let feature: Feature
    var legacyKey: String? = nil
    @ViewBuilder var content: () -> Content
    @ObservedObject private var account = AccountStore.shared
    @State private var showPlans = false

    var body: some View {
        if account.canUse(feature) || (legacyKey.map { LegacyTrackers.granted.contains($0) } ?? false) {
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
                            .foregroundStyle(HS.ink(0xD9B49F))
                    }
                    Spacer()
                    Text("PREMIUM")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(HS.ink(0xD9B49F))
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
                    .foregroundStyle(HS.ink(0x180F08))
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
                .foregroundStyle(HS.ink(0xD9B49F))
            T(text).font(.hs(13)).foregroundStyle(Color.white.opacity(0.75))
        }
    }
}

/// Which App Store country this phone uses. Apple allows a link to checkout on our website only on the United States
/// storefront (App Review Guideline 3.1.1(a)) for the plans that have no Apple product (Couple, Family, 2-year
/// Complete); everywhere else those plans show with no way to buy them, while Complete and the four single plans
/// still work everywhere through real In-App Purchase.
@MainActor
final class StoreRegion: ObservableObject {
    static let shared = StoreRegion()
    /// True until the App Store says otherwise (it gives no answer when the phone isn't signed in to the store).
    @Published private(set) var isUS = true
    func refresh() async {
        if let code = await Storefront.current?.countryCode { isUS = code == "USA" }
    }
}
