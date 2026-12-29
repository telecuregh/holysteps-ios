import SwiftUI
import StoreKit

enum PlanPurchaseControl: Equatable {
    case subscribe, loading, retry, manage

    // Access can come from a gift, code or trial. Only Apple ownership identifies a billed Apple plan.
    static func appleCovers(_ plan: Plan, owned: Set<String>) -> Bool {
        if !owned.isDisjoint(with: ["complete_monthly", "complete_yearly", "family_yearly"]) { return true }
        if owned.contains("couple_yearly") && plan != .fitness { return true }
        return owned.contains(plan.rawValue + "_monthly") || owned.contains(plan.rawValue + "_yearly")
    }

    static func resolve(hasPrice: Bool, loading: Bool, missing: Bool,
                        hasSubscription: Bool, canSwitch: Bool) -> Self {
        guard hasPrice else { return missing && !loading ? .retry : .loading }
        if hasSubscription && !canSwitch { return .manage }
        return .subscribe
    }
}

/// Android's WebPlansPaywall: why this is locked, then two plans first (the one that fits what was tapped, and
/// Complete), and "See all plans" for the rest, Couple and Family. The free week is never offered here; someone already
/// in it sees "Free week · ends Dec 17" and nothing more. Yearly prices carry "Save NN%" from the real prices.
/// Every paid plan shown here is a real In-App Purchase (App Review Guideline 3.1.1): Complete, the four single plans,
/// Couple and Family. Choose 2 (any two plans, one subscription) sits between the singles and Complete; never in Teen Mode. The 2-year Complete term has no Apple product (Apple's longest auto-renewable term is one
/// year), so it isn't offered in the iPhone app at all, and nothing here links out to pay on the website.
enum UpgradeChoice {
    case recording(String, String), widget, treadmill
    var source: String {
        switch self {
        case .recording: return "sleep"
        case .widget: return "widgets"
        case .treadmill: return "treadmill"
        }
    }
    var plan: Plan {
        switch self { case .treadmill: return .fitness; default: return .faith }
    }
    var title: String {
        switch self {
        case .recording(let title,_): return title
        case .widget: return "Make this widget yours"
        case .treadmill: return "Connect your treadmill"
        }
    }
    func detail(faith: Bool) -> String {
        switch self {
        case .recording(_,let length): return length + " · " + (faith ? "Faith" : "Stillness") + " unlocks this recording and the full sleep library. Free stories stay available."
        case .widget: return "Faith includes photo backgrounds, themed prayers, daily reminders and artwork to share."
        case .treadmill: return "Any plan unlocks live treadmill connections and imports. You can always enter a walk by hand."
        }
    }
}

struct PlansView: View {
    var feature: Feature? = nil
    var choice: UpgradeChoice? = nil
    var signup = false
    var promotion: CompletePromotion? = nil
    var body: some View {
        if #available(iOS 17, *) {
            ScenePlansView(feature: feature, choice: choice, signup: signup, promotion: promotion)
        } else {
            PlanContents(feature: feature, choice: choice, signup: signup, promotion: promotion) { product in try await product.purchase() }
        }
    }
}

@available(iOS 17, *)
private struct ScenePlansView: View {
    let feature: Feature?
    let choice: UpgradeChoice?
    let signup: Bool
    let promotion: CompletePromotion?
    @Environment(\.purchase) private var purchase
    var body: some View {
        PlanContents(feature: feature, choice: choice, signup: signup, promotion: promotion) { product in try await purchase(product) }
    }
}

private struct PlanContents: View {
    var feature: Feature? = nil
    var choice: UpgradeChoice? = nil
    var signup = false
    var promotion: CompletePromotion? = nil
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var prices = StorePrices.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let purchaseInScene: @MainActor (Product) async throws -> Product.PurchaseResult
    @State private var checkedOwnership = false
    @State private var bundleSize = 1
    @State private var yearly = false
    @State private var busy: String?
    @State private var note: String?
    @State private var showAll = false
    @State private var confirmOffer: String?
    @State private var chosenTwo: Set<Plan> = []
    @State private var showCode = false
    @ObservedObject private var iap = StoreKitManager.shared

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground().appScreen(feature == nil && choice == nil ? "plans" : "paywall")
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        T(headline).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                        if signup {
                            T("Pick only the areas you want. You can change your plan later in Profile.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                            Button { dismiss() } label: { T("Continue for free").frame(maxWidth: .infinity, minHeight: 44) }
                                .disabled(busy != nil)
                        } else if let choice {
                            D(choice.detail(faith:ContentMode.isFaith)).font(.hs(15)).foregroundStyle(HS.textSecondary)
                            if case .recording = choice {
                                Button(tr("Back to free stories")) { dismiss() }
                            }
                        } else if let feature, headline != feature.lockMessage {
                            T(feature.lockMessage).font(.hs(14)).foregroundStyle(HS.textSecondary)
                        } else if showsChooseTwo {
                            T("Choose only the areas you want.")
                                .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        }
                        T("After you pay, your plan switches on here by itself.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        // The free week, told to the person who has it: what it is and when it ends. Never an offer or a button.
                        if let end = account.freeWeekEnd { FreeWeekLine(end: end) }
                        accountRefreshLink
                        if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }

                        if let promotion {
                            if checkedOwnership {
                                completeOffer(promotion.rawValue)
                            } else {
                                ProgressView().accessibilityLabel(tr("Checking access…"))
                            }
                        } else {
                        Picker("", selection: $yearly) {
                            D(tr("Monthly")).tag(false)
                            D(tr("Yearly")).tag(true)
                        }.pickerStyle(.segmented)

                        if signup {
                            if bundleSize == 1 {
                                HStack {
                                    T("1 plan").font(.hs(17, .semibold))
                                    Spacer()
                                    Button(tr("More options")) { bundleSize = showsChooseTwo ? 2 : 3 }
                                }
                            } else {
                            Picker(tr("Choose a plan"), selection: $bundleSize) {
                                D(tr("1 plan")).tag(1)
                                if showsChooseTwo { D(tr("Choose 2")).tag(2) }
                                D(tr("Complete")).tag(3)
                            }.pickerStyle(.segmented)
                            }
                            if bundleSize == 3 { completeCard }
                            else if bundleSize == 2 && showsChooseTwo { chooseTwoCard }
                            else { ForEach(availablePlans) { planCard($0) } }
                        } else {
                        if showAll || account.runningPlans.isSuperset(of: Plan.allCases) || TeenProfile.isTeen {
                            if showsChooseTwo { chooseTwoCard }
                            completeCard
                        } else if ownsAny(["choose2_monthly","choose2_yearly"]) && showsChooseTwo {
                            chooseTwoCard
                        }
                        planCard(primaryPlan)
                        ForEach(otherPlans) { planCard($0) }
                        // Teen Mode: App Store prices only, and only what a teen can have (no Couple, no other apps' prices).
                        if TeenProfile.isTeen {
                            T("You buy only through the App Store. With Ask to Buy, your parent gets the request and decides.")
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        } else if yearly && showAll { compareCard }
                        if showAll {
                            // Couple shows only once it's for sale here, or to someone who already has it (Active). No card for a
                            // plan the reviewer can't buy (Guidelines 2.1 and 3.1.1); Restore purchases below still brings it back.
                            if !TeenProfile.isTeen && (StoreKitManager.forSaleInApp("couple_yearly") || ownsAny(["couple_yearly"])) {
                                simpleCard("couple_yearly", "Couple", "Faith, Cycle and Wellness for two people, with partner coaching")
                            }
                            simpleCard("family_yearly", "Family", "All four plans for up to 6 people in your home, shared through Apple Family Sharing")
                        } else {
                            Button { showAll = true } label: {
                                T("More options").font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }

                        }
                        }
                        restoreLink
                        // App Store offers use Apple’s redemption sheet.
                        if !KidsMode.active { codeLink }
                        manageLink
                        Group {
                            T("Auto-renews until canceled. Cancel anytime in Settings at least 24 hours before renewal.")
                                .font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary)
                            T("Your Apple ID is charged the displayed price for the selected billing period. Manage or cancel in Settings under your name, then Subscriptions.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            if showAll || bundleSize == 2 {
                                T("Choose 2 bills both selected areas as one subscription.").font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            // The website's own words (FreeForever), each item free on iPhone too; Wellness mode leaves out the faith items.
                            if ContentMode.isFaith { T("Faith includes custom verse widgets, prayers, reminders and shareable art.").font(.hs(12)) }
                            T(FreeForever.sentence(faith: ContentMode.isFaith)).font(.hs(12)).foregroundStyle(HS.textMuted)
                            T("Groups and circles come with any plan.").font(.hs(12)).foregroundStyle(HS.textMuted)
                            HStack(spacing: 20) {
                                Link(tr("Terms of Service"), destination: URL(string: "https://holysteps.org/terms")!)
                                Link(tr("Privacy Policy"), destination: URL(string: "https://holysteps.org/privacy")!)
                            }.font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        }
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            .alert(tr("You already have access"), isPresented: Binding(
                get: { confirmOffer != nil }, set: { if !$0 { confirmOffer = nil } }
            ), presenting: confirmOffer) { item in
                Button(tr("Continue")) { purchase(item) }
                Button(tr("Cancel"), role: .cancel) {}
            } message: { _ in
                T("An Apple subscription starts a separate payment. It won't cancel a plan purchased elsewhere.")
            }
            .offerCodeRedemption(isPresented: $showCode) { result in
                if case .success = result {
                    Task { @MainActor in
                        await account.refreshAccount()
                        await EntPass.refreshFromStore(force: true)
                    }
                }
            }
            .task {
                await AccountPass.refresh(watch: true)
                if !Task.isCancelled && unlocked { dismiss() }
            }
            .onChange(of: yearly) { _ in if bundleSize == 2 && !showsChooseTwo { bundleSize = 1 } }
            .onAppear { if let choice { UsageEvents.upgrade(choice.source) } else { UsageEvents.lock(feature) } }   // Plans opened for a locked feature (once per screen open)
            .task {
                let started = Date()
                if promotion != nil {
                    await iap.refreshOwned()
                    guard !Task.isCancelled else { return }
                    checkedOwnership = true
                }
                chooseDefaultsIfNeeded()
                await iap.loadProducts(); chooseDefaultsIfNeeded(); await prices.refresh()
                UsageEvents.slow("plans", since: started)   // usage counts: slow to show its plans
            }
            .onChange(of: iap.ownedItems) { _ in chooseDefaultsIfNeeded() }
            .onChange(of: phase) { p in if p == .active { Task { await AccountPass.refresh(watch: true); await account.refreshAccount(); if unlocked { dismiss() } } } }
        }
    }

    private var unlocked: Bool {
        if signup { return account.hasAnyPlan }
        if let choice {
            switch choice {
            case .treadmill: return account.hasAnyPlan
            case .widget: return account.runningPlans.contains(.faith)
            case .recording: return account.canUse(.sanctuaryFull)
            }
        }
        guard let feature else { return false }
        return account.canUse(feature)
    }
    private var headline: String {
        if promotion != nil { return "HolySteps Complete" }
        if signup { return "Choose your plan" }
        if let choice { return choice.title }
        switch feature {
        case .adaptiveCoach: return "Build a week of workouts with Adaptive Coach"
        case .formCoach: return "See your form as you train"
        case .wearableInsights: return "Explore your sleep and heart trends"
        case .cycleInsights: return "See patterns across your cycles"
        case .mensHealth: return "Get a daily movement, meal and mindset plan"
        case .devotionalPlans: return ContentMode.isFaith ? "Continue your guided devotional" : "Continue your guided plan"
        default: return feature?.lockMessage ?? "Choose what you need"
        }
    }

    /// Personal plans follow the profile: Cycle for women, Wellness for men. Complete still grants all
    /// four on the server, while the app keeps the opposite personal-health area out of that person's navigation.
    private var availablePlans: [Plan] {
        let gender = UserDefaults.hs.string(forKey: "gender") ?? ""
        let eligible = Plan.allCases.filter { plan in
            !(plan == .cycle && gender == "male") && !(plan == .wellness && gender == "female")
        }
        let male: Bool? = gender == "male" ? true : gender == "female" ? false : nil
        let focus = UserDefaults.hs.integer(forKey: "focusedTab")
        let interests: [EngagementStore.Persona]
        switch focus {
        case 1: interests = [.faith]
        case 2: interests = [.fitness]
        case 3 where male == true: interests = [.mensHealth]
        case 3 where male == false: interests = [.cycle]
        default: interests = EngagementStore.personas
        }
        let preferred = Profile.preferredPlans(male: male, faith: ContentMode.isFaith, interests: interests)
        return eligible.sorted {
            (preferred.firstIndex(of: $0) ?? Int.max) < (preferred.firstIndex(of: $1) ?? Int.max)
        }
    }
    private var primaryPlan: Plan {
        if let suggested = choice?.plan ?? feature?.suggestedPlan, availablePlans.contains(suggested) { return suggested }
        return availablePlans.first ?? .faith
    }
    private var otherPlans: [Plan] { availablePlans.filter { $0 != primaryPlan } }

    /// "Save 40%": how much less the yearly price is than twelve monthly payments, from the App Store's own prices.
    /// nil when there's no monthly price to compare or the saving is tiny.
    private func savePercent(_ base: String) -> Int? {
        // Only the App Store's own prices (in the person's currency) are compared; nothing is shown until they load.
        guard let m = iap.product(for: base + "_monthly"), let y = iap.product(for: base + "_yearly") else { return nil }
        let monthly = NSDecimalNumber(decimal: m.price).doubleValue
        let yearly = NSDecimalNumber(decimal: y.price).doubleValue
        guard monthly > 0, yearly > 0 else { return nil }
        let pct = Int(((1 - yearly / (monthly * 12)) * 100).rounded(.down))
        return pct >= 5 ? pct : nil
    }

    /// Android's CompareCard: four single-purpose apps a year against Complete (US prices, December 2026).
    private var compareCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                T("Four apps, or one that works together").font(.hs(16, .semibold)).foregroundStyle(HS.text).padding(.bottom, 4)
                ForEach(StorePrices.separateApps, id: \.0) { app in
                    HStack {
                        T(app.0).font(.hs(14)).foregroundStyle(HS.textMuted)
                        Spacer()
                        D(String(format: "$%.2f", app.1) + tr("/yr")).font(.hs(14)).foregroundStyle(HS.textMuted)
                    }
                }
                HStack {
                    T("Together").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    D(String(format: "$%.2f", StorePrices.separateAppsTotal) + tr("/yr")).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                }
                .padding(.top, 2)
                T(ContentMode.isFaith
                  ? "And separate apps don't talk to each other. Here one walk counts for your prayer life, your body and your goals, and your devotional, walk and rest follow your day."
                  : "And separate apps don't talk to each other. Here one walk counts for your calm, your body and your goals, and your sessions, walk and rest follow your day.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                T("Published US yearly prices of the best-known apps, December 2026.").font(.hs(12)).foregroundStyle(HS.textMuted)
                Divider().padding(.vertical, 8)
                T("HolySteps Complete").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                T("All four plans, working together").font(.hs(13)).foregroundStyle(HS.textSecondary)
                completeAction("complete_yearly")
            }
        }
    }

    /// Choose 2 is sold on iPhone, but never to a teen (Teen Mode offers no Choose 2 purchase).
    private var showsChooseTwo: Bool { StoreKitManager.chooseTwoForSale && !TeenProfile.isTeen &&
        (iap.product(for: yearly ? "choose2_yearly" : "choose2_monthly") != nil || ownsAny(["choose2_monthly","choose2_yearly"])) }

    private var chooseTwoCard: some View {
        let id = yearly ? "choose2_yearly" : "choose2_monthly"
        let active = ownsAny(["choose2_monthly", "choose2_yearly"])
        let needsPair = active && StoreKitManager.plans(forItem: id).count != 2
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 7) {
                offerRow {
                    T("Choose 2").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                } trailing: {
                    T("Flexible").font(.hs(11, .semibold)).foregroundStyle(HS.onGold)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(GoldSatin(shape: Capsule()))
                }
                T("Pick any two plans")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(availablePlans) { plan in
                    Button { toggleChosen(plan) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: chosenTwo.contains(plan) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(chosenTwo.contains(plan) ? HS.gold : HS.textMuted)
                            D(plan.emoji + " " + tr(plan.name)).font(.hs(14, .medium)).foregroundStyle(HS.text)
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled((active && !needsPair) || busy != nil)
                }
                if (!active || needsPair) && chosenTwo.count != 2 {
                    T("Choose exactly two plans to continue.").font(.hs(12)).foregroundStyle(HS.peach)
                }
                if needsPair {
                    Button(tr("Restore these two plans")) {
                        guard let pair = ChooseTwo.validPair(chosenTwo), ownsAny(["choose2_monthly","choose2_yearly"]) else { return }
                        UserDefaults.hs.set(pair, forKey: StoreKitManager.chooseTwoKey)
                        Task {
                            await account.refreshAccount()
                            await EntPass.refreshFromStore(force: true)
                            if unlocked { dismiss() }
                        }
                    }.disabled(chosenTwo.count != 2)
                } else if active {
                    manageLink
                    T("Active · Your two plans are shown above and on your home screen.")
                        .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                } else {
                    subscriptionAction(id, enabled: chosenTwo.count == 2)
                }
            }
        }
    }

    private var completeCard: some View {
        completeOffer(yearly ? "complete_yearly" : "complete_monthly")
    }

    private func completeOffer(_ id: String) -> some View {
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 7) {
                offerRow {
                    T("HolySteps Complete").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                } trailing: {
                    T("Best value").font(.hs(11, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 8).padding(.vertical, 3).background(GoldSatin(shape: Capsule()))
                }
                T("All four plans, working together").font(.hs(13)).foregroundStyle(HS.textSecondary)
                completeAction(id)
                featureList(Plan.everyPlanPerks)
            }
        }
    }

    @ViewBuilder private func completeAction(_ id: String) -> some View {
        if ownsAny(["complete_monthly", "complete_yearly", "family_yearly"]) {
            activeSubscription
        } else {
            subscriptionAction(id)
        }
    }

    // MARK: Overlapping subscriptions (Guideline 3.1.2)

    /// The App Store subscriptions this Apple ID holds now.
    private func ownsAny(_ items: [String]) -> Bool { !iap.ownedItems.isDisjoint(with: items) }

    private var manageLink: some View {
        Button {
            Task { await iap.showManageSubscriptions() }
        } label: {
            T("Manage subscriptions").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }

    private func planCard(_ p: Plan) -> some View {
        let id = "\(p.rawValue)_\(yearly ? "yearly" : "monthly")"
        let covered = PlanPurchaseControl.appleCovers(p, owned: iap.ownedItems)
        let running = account.runningPlans.contains(p) && !account.trialRunning
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 7) {
                offerRow {
                    D(p.emoji + " " + tr(p.name)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                } trailing: {
                    if covered { T("Included in your plan").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                    else if running { T("Active").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                }
                T(p.tagline).font(.hs(13)).foregroundStyle(HS.textSecondary)
                if covered {
                    manageLink
                } else {
                    subscriptionAction(id)
                }
                featureList(p.features)
            }
        }
    }

    /// Couple and Family: yearly only, bought in the app exactly like the other plans. Couple isn't for sale on iPhone
    /// yet (StoreKitManager.coupleForSale), so its card is drawn only for someone who has it (Active, after Restore
    /// purchases if needed); the note below is a fallback that the plans screen no longer reaches for Couple.
    private func simpleCard(_ id: String, _ title: String, _ sub: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T(title).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                T(sub).font(.hs(13)).foregroundStyle(HS.textSecondary)
                if ownsAny([id]) {
                    activeSubscription
                } else if StoreKitManager.forSaleInApp(id) {
                    subscriptionAction(id)
                } else {
                    T("Not available in the iPhone app yet. Already have it? Tap Restore purchases.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
        }
    }

    private func offerRow<A: View, B: View>(@ViewBuilder leading: () -> A, @ViewBuilder trailing: () -> B) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { leading(); trailing() }.fixedSize(horizontal: true, vertical: true)
            VStack(alignment: .leading, spacing: 4) { leading(); trailing() }.fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func featureList(_ lines: [String]) -> some View {
        ForEach(lines.prefix(lines.count > 5 ? 4 : lines.count), id: \.self) { bullet($0) }
        if lines.count > 5 {
            DisclosureGroup {
                ForEach(lines.dropFirst(4), id: \.self) { bullet($0) }
            } label: {
                T("More features").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
            }.tint(HS.gold)
        }
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark").font(.scaled(11, weight: .bold)).foregroundStyle(HS.gold).padding(.top, 3).accessibilityHidden(true)
            T(s).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var activeSubscription: some View {
        VStack(alignment: .leading, spacing: 4) {
            T("Active").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
            manageLink
        }
    }

    /// "Save NN%" next to a yearly price.
    @ViewBuilder private func saveBadge(_ id: String) -> some View {
        if id.hasSuffix("_yearly"), let pct = savePercent(String(id.dropLast("_yearly".count))) {
            D(tr("Save {0}%").replacingOccurrences(of: "{0}", with: "\(pct)"))
                .font(.hs(12, .semibold)).foregroundStyle(HS.onGold)
                .padding(.horizontal, 8).padding(.vertical, 3).background(GoldSatin(shape: Capsule()))
                .padding(.leading, 6)
        }
    }

    /// Every plan card is a real In-App Purchase, working the same in every country (Guideline 3.1.1).
    private func subscriptionAction(_ id: String, enabled: Bool = true) -> some View {
        let product = iap.product(for: id)
        let subscribed = !iap.ownedSubscriptionItems.isEmpty
        let control = PlanPurchaseControl.resolve(
            hasPrice: product != nil, loading: iap.loadingCatalog, missing: iap.missingOffers.contains(id),
            hasSubscription: subscribed, canSwitch: subscribed && iap.canChangeIndividualSubscription(to: id))
        return VStack(alignment: .leading, spacing: 8) {
            if control == .manage {
                manageLink
                T("HolySteps found subscriptions outside one Apple subscription group, so it will not start overlapping billing. Change the plan in Apple's subscription manager.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
            } else {
                Button {
                    guard control == .subscribe, enabled, busy == nil else { return }
                    let overlaps = account.runningPlans.contains { plan in
                        id.hasPrefix(plan.rawValue + "_") || id.hasPrefix("complete_") || id.hasPrefix("family_")
                    }
                    if overlaps && !account.trialRunning && !subscribed {
                        confirmOffer = id
                    } else {
                        purchase(id)
                    }
                } label: {
                    VStack(spacing: 3) {
                        Text(verbatim: busy == id ? tr("Purchasing…") : tr("Subscribe"))
                            .font(.hs(17, .bold))
                        if let product {
                            Text(verbatim: product.displayPrice + (id.hasSuffix("_yearly") ? tr(" per year") : tr(" per month")))
                                .font(.hs(16, .semibold))
                        }
                    }
                    .foregroundStyle(HS.onGold)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.vertical, 6)
                    .background(HS.goldButton, in: RoundedRectangle(cornerRadius: 15))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("plans.subscribe.\(id)")
                .disabled(control != .subscribe || !enabled || busy != nil)
                if control == .loading {
                    T("Loading the App Store price…").font(.hs(13)).foregroundStyle(HS.textMuted)
                } else if control == .retry {
                    T("Couldn't load this plan from the App Store. Check your connection and try again.")
                        .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    Button(tr("Try again")) { Task { await iap.loadProducts() } }
                        .disabled(busy != nil)
                } else {
                    saveBadge(id)
                    T("Auto-renews until canceled. Cancel anytime in Settings at least 24 hours before renewal.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    if subscribed {
                        T("Apple keeps this as one HolySteps subscription and applies its upgrade or downgrade rules.")
                            .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }
                }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func purchase(_ id: String) {
        guard busy == nil, iap.product(for: id) != nil, !iap.ownedItems.contains(id) else { return }
        if !iap.ownedSubscriptionItems.isEmpty && !iap.canChangeIndividualSubscription(to: id) {
            Task { await iap.showManageSubscriptions() }
            return
        }
        note = nil
        busy = id
        Task {
            switch await iap.purchase(id, chosenPlans: id.hasPrefix("choose2_") ? chosenTwo : [], present: { product in
                try await purchaseInScene(product)
            }) {
            case .granted:
                note = nil
                if promotion != nil || unlocked { dismiss() }
            case .pending:
                // Ask to Buy: a teen's purchase waits for a parent (Teen Mode buys only through the App Store).
                note = tr(TeenProfile.isTeen ? "Sent to your parent to approve. Your plan switches on as soon as they say yes."
                          : "Waiting on approval from Apple. Your plan switches on as soon as it's confirmed.")
            case .cancelled:
                break
            case .failed(let message):
                note = message
            }
            busy = nil
        }
    }

    private func toggleChosen(_ plan: Plan) {
        if chosenTwo.contains(plan) { chosenTwo.remove(plan); return }
        if chosenTwo.count == 2, let first = availablePlans.first(where: { chosenTwo.contains($0) }) {
            chosenTwo.remove(first)
        }
        chosenTwo.insert(plan)
    }

    private func chooseDefaultsIfNeeded() {
        guard ownsAny(["choose2_monthly", "choose2_yearly"]) else { return }
        chosenTwo = StoreKitManager.plans(forItem: "choose2_monthly")
    }

    @ViewBuilder private var accountRefreshLink: some View {
        if !KidsMode.active {
            Button {
                busy = "accountAccess"
                Task { @MainActor in
                    defer { busy = nil }
                    let outcome = await AccountPass.refresh(force: true)
                    switch outcome {
                    case .granted:
                        note = tr("Your account access has been updated.")
                        if unlocked { dismiss() }
                    case .empty:
                        note = tr("No active account grant found. Check which HolySteps account you’re signed in to.")
                    case .keep:
                        note = tr("Couldn’t confirm account access. Please try again.")
                    }
                }
            } label: {
                Label(tr(busy == "accountAccess" ? "Checking access…" : "Refresh account access"), systemImage: "arrow.clockwise")
                    .font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
            }.disabled(busy != nil).accessibilityIdentifier("refresh-account-access")
        }
    }

    private var codeLink: some View {
        Button { showCode = true } label: {
            T("Redeem an App Store offer code").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .disabled(busy != nil)
        .accessibilityIdentifier("have-a-code")
    }

    private var restoreLink: some View {
        Button {
            busy = "restore"
            Task { note = await iap.restore(); busy = nil }
        } label: {
            T(busy == "restore" ? "Restoring…" : "Restore purchases").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
        }.disabled(busy != nil)
    }
}

/// Android's Account screen: plan, end date, manage in the App Store, the account ID, and a gift on the account.
struct AccountView: View {
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var server = ServerAccount.shared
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
                            if let end = account.freeWeekEnd {
                                // The free week: no plan name and no renewal date, because nothing renews.
                                D(FreeWeekStatus.badge(end: end, spanish: I18n.shared.spanish)).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                                D(FreeWeekStatus.note(spanish: I18n.shared.spanish)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            } else {
                                D(tr(account.planName)).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                                if let end = account.latestEnd {
                                    D(tr("Renews or ends on") + " " + end.formatted(date: .long, time: .omitted)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                }
                            }
                        }
                    }
                    // A gift alone (AccountPass) has no App Store subscription to change or manage.
                    let paying = account.hasAnyPlan && account.freeWeekEnd == nil && !StoreKitManager.shared.ownedItems.isEmpty
                    GoldButton(title: paying ? "Change plan" : "See plans") { showPlans = true }
                    if paying {
                        Button {
                            Task { await StoreKitManager.shared.showManageSubscriptions() }
                        } label: {
                            T("Manage subscription in the App Store").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                        }
                        T("If you subscribed on another device or another platform, manage or cancel it where you subscribed.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Button {
                        restoring = true
                        Task { restoreNote = await StoreKitManager.shared.restore(); restoring = false }
                    } label: {
                        T(restoring ? "Restoring…" : "Restore purchases").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }.disabled(restoring)
                    if let restoreNote { D(restoreNote).font(.hs(13)).foregroundStyle(HS.peach) }
                    if let until = AccountPass.giftUntil(now: account.now) {
                        AdminGrantBadge(expiry: AccountDoc.displayEnd(until))
                    }
                    if let uid = server.uid {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("Account ID").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                D(uid).font(.scaled(13, design: .monospaced)).foregroundStyle(HS.text).textSelection(.enabled)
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

/// "Free week · ends Dec 17" and what it means, on the plans screen while the free week is all someone has. Words only.
struct FreeWeekLine: View {
    let end: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            D(FreeWeekStatus.badge(end: end, spanish: I18n.shared.spanish)).font(.hs(15, .semibold)).foregroundStyle(HS.text)
            D(FreeWeekStatus.note(spanish: I18n.shared.spanish)).font(.hs(13)).foregroundStyle(HS.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.goldEdge.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// Grandfathers a person who already had baby-tracker or body & energy records before those became paid
/// features (mirrors Android's AppViewModel.loadLegacyTrackers() / Navigation.kt's `legacy?.contains(...)`
/// checks). Decided once per install, from whatever data already existed at that point, and never
/// reconsidered later, so an existing user who was using either tracker for free keeps access to it.
@MainActor enum LegacyTrackers {
    private static let key = "legacyTrackers"
    static var granted: Set<String> {
        if let saved = UserDefaults.hs.array(forKey: key) as? [String] { return Set(saved) }
        var legacy: Set<String> = []
        if !BabyStore.shared.data.babies.isEmpty { legacy.insert("baby") }
        if !BodyEnergy.days.isEmpty { legacy.insert("body") }
        UserDefaults.hs.set(Array(legacy), forKey: key)
        return legacy
    }
}

/// Shows the content when this person's plan covers the feature, otherwise a premium lock card that opens the plans.
/// `legacyKey`, when set, also admits anyone grandfathered in by `LegacyTrackers` (see above), and a locked legacy
/// tracker gets the full-screen PlanLockView instead of the card (PlanLock.decide).
struct Gated<Content: View>: View {
    let feature: Feature
    var legacyKey: String? = nil
    @ViewBuilder var content: () -> Content
    @ObservedObject private var account = AccountStore.shared
    @State private var showPlans = false

    var body: some View {
        switch PlanLock.decide(canUse: account.canUse(feature), granted: LegacyTrackers.granted, legacyKey: legacyKey, teen: TeenProfile.isTeen) {
        case .content:
            content()
        case .lock(let info):
            // A screen that used to be free: the whole screen says what it is and how to get it (Android's PlanLockScreen).
            PlanLockView(info: info, onSeePlans: { showPlans = true }) {
                if legacyKey == "baby" { BabySafetyGuide() }
            }
            .task { _ = await AccountPass.refresh(watch: true) }
            .onAppear { UsageEvents.lock(feature) }   // usage counts: a plan lock was shown here (once per screen open)
            .sheet(isPresented: $showPlans) { PlansView(feature: feature) }
        case .teenHidden:
            TeenNotHereView(reason: "adult")
        case .card:
            PremiumLockCard(feature: feature) { showPlans = true }
                .task { _ = await AccountPass.refresh(watch: true) }
                .onAppear { UsageEvents.lock(feature) }   // usage counts: a plan lock was shown here (once per screen open)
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
                colors: [HS.goldEdge.opacity(0.14), .clear],
                center: .topLeading, startRadius: 0, endRadius: 220)
            .clipShape(RoundedRectangle(cornerRadius: 20))

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    ZStack {
                        Circle()
                            .fill(HS.goldEdge.opacity(0.14))
                            .frame(width: 52, height: 52)
                        Image(systemName: "crown.fill")
                            .font(.scaled(24))
                            .foregroundStyle(HS.goldText)
                    }
                    Spacer()
                    Text("PREMIUM")
                        .font(.scaled(10, weight: .bold, design: .rounded))
                        .foregroundStyle(HS.goldText)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(HS.goldEdge.opacity(0.14)))
                        .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.3), lineWidth: 1))
                        .padding(.top, 4)
                }

                T(feature.lockMessage)
                    .font(.hs(16, .semibold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    perk("Everything in the plan that includes this")
                    perk("Your information is never sold")
                    perk("Cancel anytime in Settings")
                }

                Button(action: onUnlock) {
                    HStack(spacing: 6) {
                        Image(systemName: "crown.fill").font(.scaled(12))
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
                .font(.scaled(13))
                .foregroundStyle(HS.goldText)
            T(text).font(.hs(13)).foregroundStyle(Color.white.opacity(0.75))
        }
    }
}
