import SwiftUI
import StoreKit

/// Android's WebPlansPaywall: why this is locked, then two plans first (the one that fits what was tapped, and
/// Complete), and "See all plans" for the rest, Couple and Family. The free week is never offered here; someone already
/// in it sees "Free week · ends Dec 17" and nothing more. Yearly prices carry "Save NN%" from the real prices.
/// Every paid plan shown here is a real In-App Purchase (App Review Guideline 3.1.1): Complete, the four single plans,
/// Couple and Family. Choose 2 (any two plans, one subscription) sits between the singles and Complete; never in Teen Mode. The 2-year Complete term has no Apple product (Apple's longest auto-renewable term is one
/// year), so it isn't offered in the iPhone app at all, and nothing here links out to pay on the website.
struct PlansView: View {
    var feature: Feature? = nil
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var prices = StorePrices.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var yearly = true
    @State private var busy: String?
    @State private var note: String?
    @State private var showAll = false
    @State private var chosenTwo: Set<Plan> = []
    @State private var showCode = false
    @ObservedObject private var iap = StoreKitManager.shared

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground().appScreen(feature == nil ? "plans" : "paywall")
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        T(headline).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                        if showsChooseTwo {
                            T("Choose one plan, any two, or Complete. Your home screen shows only the areas you use.")
                                .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        }
                        T("After you pay, your plan switches on here by itself.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        // The free week, told to the person who has it: what it is and when it ends. Never an offer or a button.
                        if let end = account.freeWeekEnd { FreeWeekLine(end: end) }
                        if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }

                        Picker("", selection: $yearly) {
                            D(tr("Monthly")).tag(false)
                            D(tr("Yearly")).tag(true)
                        }.pickerStyle(.segmented)

                        // The two primary plans first: the plan that fits what was tapped (Faith otherwise) and Complete.
                        // Choose 2 sits between the single plan and Complete (not in Teen Mode).
                        if feature?.suggestedPlan != nil {
                            planCard(primaryPlan)
                            if showsChooseTwo { chooseTwoCard }
                            completeCard
                        } else {
                            if showsChooseTwo { chooseTwoCard }
                            completeCard
                            planCard(primaryPlan)
                        }
                        // Teen Mode: App Store prices only, and only what a teen can have (no Couple, no other apps' prices).
                        if TeenProfile.isTeen {
                            T("You buy only through the App Store. With Ask to Buy, your parent gets the request and decides.")
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                        } else { compareCard }
                        if showAll {
                            T("Or just the plan you use").font(.hs(15, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                            ForEach(otherPlans) { planCard($0) }
                            // Couple shows only once it's for sale here, or to someone who already has it (Active). No card for a
                            // plan the reviewer can't buy (Guidelines 2.1 and 3.1.1); Restore purchases below still brings it back.
                            if !TeenProfile.isTeen && (StoreKitManager.forSaleInApp("couple_yearly") || ownsAny(["couple_yearly"])) {
                                simpleCard("couple_yearly", "Couple", "Faith, Cycle and Wellness for two people, with partner coaching")
                            }
                            simpleCard("family_yearly", "Family", "All four plans for up to 6 people in your home, shared through Apple Family Sharing")
                        } else {
                            Button { showAll = true } label: {
                                T("See all plans").font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }

                        restoreLink
                        // A code redeems onto this HolySteps account (Teen Mode too; never in a Kids Profile).
                        if !KidsMode.active { codeLink }
                        manageLink
                        Group {
                            T("Auto-renews until canceled. Cancel anytime in Settings at least 24 hours before renewal.")
                                .font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary)
                            T(StoreKitManager.coupleForSale
                              ? "Complete, Faith, Fitness, Cycle, Wellness, Couple and Family are billed through your Apple ID at the price shown and renew automatically for the same length unless you turn off auto-renew at least 24 hours before the current period ends. Manage or cancel any time in Settings on your iPhone, under your name then Subscriptions."
                              : "Complete, Faith, Fitness, Cycle, Wellness and Family are billed through your Apple ID at the price shown and renew automatically for the same length unless you turn off auto-renew at least 24 hours before the current period ends. Manage or cancel any time in Settings on your iPhone, under your name then Subscriptions.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            if showsChooseTwo {
                                T("Choose 2 is billed the same way: one subscription for the two plans you pick, at the price shown for monthly or yearly.")
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            T(StoreKitManager.coupleForSale ? "Couple and Family can be shared with the people in your Apple Family Sharing group."
                              : "Family can be shared with the people in your Apple Family Sharing group.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            // The website's own words (FreeForever), each item free on iPhone too; Wellness mode leaves out the faith items.
                            T(FreeForever.sentence(faith: ContentMode.isFaith)).font(.hs(12)).foregroundStyle(HS.textMuted)
                            T("Groups and circles come with any plan; your church with Complete.").font(.hs(12)).foregroundStyle(HS.textMuted)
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
            .sheet(isPresented: $showCode) {
                RedeemCodeSheet { if let feature, account.canUse(feature) { showCode = false; dismiss() } }
            }
            .onAppear { UsageEvents.lock(feature) }   // Plans opened for a locked feature (once per screen open)
            .task {
                let started = Date()
                chooseDefaultsIfNeeded()
                await prices.refresh(); await iap.loadProducts(); await iap.refreshOwned()
                UsageEvents.slow("plans", since: started)   // usage counts: slow to show its plans
            }
            .onChange(of: phase) { _, p in if p == .active { Task { await account.refreshAccount(); if let feature, account.canUse(feature) { dismiss() } } } }
        }
    }

    private var headline: String { feature?.lockMessage ?? "Choose what you need" }

    /// Personal plans follow the profile: Cycle for women, Wellness for men. Complete still grants all
    /// four on the server, while the app keeps the opposite personal-health area out of that person's navigation.
    private var availablePlans: [Plan] {
        switch UserDefaults.hs.string(forKey: "gender") ?? "" {
        case "male": Plan.allCases.filter { $0 != .cycle }
        case "female": Plan.allCases.filter { $0 != .wellness }
        default: Plan.allCases
        }
    }
    private var primaryPlan: Plan {
        if let suggested = feature?.suggestedPlan, availablePlans.contains(suggested) { return suggested }
        return availablePlans.contains(.faith) ? .faith : availablePlans[0]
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
                if let c = prices.shown("complete_yearly") {
                    HStack {
                        T("HolySteps Complete").font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                        Spacer()
                        D(c.text + tr("/yr")).font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                    }
                    .padding(.top, 4)
                }
                T(ContentMode.isFaith
                  ? "And separate apps don't talk to each other. Here one walk counts for your prayer life, your body and your goals, and your devotional, walk and rest follow your day."
                  : "And separate apps don't talk to each other. Here one walk counts for your calm, your body and your goals, and your sessions, walk and rest follow your day.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                T("Published US yearly prices of the best-known apps, December 2026.").font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }

    /// Choose 2 is sold on iPhone, but never to a teen (Teen Mode offers no Choose 2 purchase).
    private var showsChooseTwo: Bool { StoreKitManager.chooseTwoForSale && !TeenProfile.isTeen }

    private var chooseTwoCard: some View {
        let id = yearly ? "choose2_yearly" : "choose2_monthly"
        let active = ownsAny(["choose2_monthly", "choose2_yearly"])
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T("Choose 2").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                    Spacer()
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
                    .disabled(active)
                }
                if !active && chosenTwo.count != 2 {
                    T("Choose exactly two plans to continue.").font(.hs(12)).foregroundStyle(HS.peach)
                }
                priceLine(id)
                if active {
                    T("Active · Your two plans are shown above and on your home screen.")
                        .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                } else {
                    subscriptionAction(id, enabled: chosenTwo.count == 2)
                }
            }
        }
    }

    private var completeCard: some View {
        let id = yearly ? "complete_yearly" : "complete_monthly"
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T("HolySteps Complete").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    T("Best value").font(.hs(11, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 8).padding(.vertical, 3).background(GoldSatin(shape: Capsule()))
                }
                T("All four plans, working together").font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(Plan.everyPlanPerks, id: \.self) { bullet($0) }
                priceLine(id)
                if ownsAny(["complete_monthly", "complete_yearly", "family_yearly"]) {
                    T("Active").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                } else if !paidSingles.isEmpty {
                    subscriptionAction(id)
                } else {
                    subscriptionAction(id)
                }
            }
        }
    }

    // MARK: Overlapping subscriptions (Guideline 3.1.2)

    /// The App Store subscriptions this Apple ID holds now.
    private func ownsAny(_ items: [String]) -> Bool { !iap.ownedItems.isDisjoint(with: items) }

    /// Single plans already covered by a paid bundle this person has: Complete and Family cover all four, Couple covers
    /// Faith, Cycle and Wellness. A bundle bought elsewhere (website, Android) shows as all four plans running outside the
    /// free week. The free week itself never hides a buy button.
    private func coveredByBundle(_ p: Plan) -> Bool {
        if ownsAny(["complete_monthly", "complete_yearly", "family_yearly"]) { return true }
        if ownsAny(["couple_yearly"]) && p != .fitness { return true }
        return !account.trialRunning && account.runningPlans.isSuperset(of: Plan.allCases)
    }

    /// The single plans this person pays for now (not the free week, not a bundle).
    private var paidSingles: [Plan] {
        if account.trialRunning || Plan.allCases.contains(where: coveredByBundle) { return [] }
        return Plan.allCases.filter { account.runningPlans.contains($0) }
    }

    private var manageLink: some View {
        Button {
            Task { await iap.showManageSubscriptions() }
        } label: {
            T("Manage subscriptions").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
    }

    private func planCard(_ p: Plan) -> some View {
        let id = "\(p.rawValue)_\(yearly ? "yearly" : "monthly")"
        // The free week never hides Subscribe (a reviewer on a fresh install sees every buy button); only a paid plan does.
        let running = account.runningPlans.contains(p) && !account.trialRunning
        let included = coveredByBundle(p)
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    D(p.emoji + " " + tr(p.name)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                    Spacer()
                    if included { T("Included in your plan").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                    else if running { T("Active").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                }
                T(p.tagline).font(.hs(13)).foregroundStyle(HS.textSecondary)
                ForEach(p.features.prefix(feature?.suggestedPlan == p ? 99 : 4), id: \.self) { bullet($0) }
                priceLine(id)
                if !running && !included { subscriptionAction(id) }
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
                    priceLine(id)
                    T("Active").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                } else if StoreKitManager.forSaleInApp(id) {
                    priceLine(id)
                    subscriptionAction(id)
                } else {
                    T("Not available in the iPhone app yet. Already have it? Tap Restore purchases.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
        }
    }

    private func bullet(_ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark").font(.scaled(11, weight: .bold)).foregroundStyle(HS.gold).padding(.top, 3).accessibilityHidden(true)
            T(s).font(.hs(13)).foregroundStyle(HS.text)
        }
    }

    @ViewBuilder private func priceLine(_ id: String) -> some View {
        if let product = iap.product(for: id) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                D(product.displayPrice).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                D(id.hasSuffix("_yearly") ? tr("/year") : tr("/month")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                saveBadge(id)
            }
        } else if !iap.loadFailed {
            // Only the App Store's price is ever shown here.
            T("Loading the App Store price…").font(.hs(13)).foregroundStyle(HS.textMuted)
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
    @ViewBuilder private func subscriptionAction(_ id: String, enabled: Bool = true) -> some View {
        if !iap.ownedSubscriptionItems.isEmpty && !iap.canChangeIndividualSubscription(to: id) {
            GoldButton(title: tr("Change plan in App Store")) { Task { await iap.showManageSubscriptions() } }
                .disabled(busy != nil)
            T("HolySteps found subscriptions outside one Apple subscription group, so it will not start overlapping billing. Change the plan in Apple's subscription manager.")
                .font(.hs(12)).foregroundStyle(HS.textSecondary)
        } else {
            buy(id, enabled: enabled)
            if !iap.ownedSubscriptionItems.isEmpty {
                T("Apple keeps this as one HolySteps subscription and applies its upgrade or downgrade rules.")
                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
            }
        }
    }

    @ViewBuilder private func buy(_ id: String, enabled: Bool = true) -> some View {
        if iap.loadFailed && iap.product(for: id) == nil {
            T("Couldn't load this plan from the App Store. Check your connection and try again.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
        } else {
            GoldButton(title: buyTitle(id)) { purchase(id) }.disabled(busy != nil || !enabled)
            if let product = iap.product(for: id) {
                D(product.displayPrice + (id.hasSuffix("_yearly") ? tr(" per year") : tr(" per month")) + ". "
                  + tr("Auto-renews until canceled. Cancel anytime in Settings at least 24 hours before renewal."))
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private func buyTitle(_ id: String) -> String { busy == id ? tr("Purchasing…") : tr("Subscribe") }

    private func purchase(_ id: String) {
        busy = id
        Task {
            switch await iap.purchase(id, chosenPlans: id.hasPrefix("choose2_") ? chosenTwo : []) {
            case .granted:
                note = nil
                if let feature, account.canUse(feature) { dismiss() }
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
        guard chosenTwo.count != 2 else { return }
        let running = Set(availablePlans.filter { account.runningPlans.contains($0) })
        if running.count == 2 { chosenTwo = running; return }
        var defaults: [Plan] = [primaryPlan]
        defaults.append(contentsOf: availablePlans.filter { $0 != primaryPlan })
        chosenTwo = Set(defaults.prefix(2))
    }

    private var codeLink: some View {
        Button { showCode = true } label: {
            T("Have a code?").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity).padding(.vertical, 6)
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

/// "Have a code?" (owner decision, Dec 17): a code redeems onto this HolySteps account, then the account pass is asked
/// for again. Typed codes are upper-cased; a pasted link with `?code=` works too. A redeemed code or an admin's grant is
/// a "Gift". Nothing here mentions a price, a website or buying anywhere else (Guideline 3.1.1).
/// A code can also be scanned (the app's own QRScanSheet, the camera wording it already has): a scanned code fills
/// the field and is redeemed the same way as the Redeem button. `prefill` is a code Home's scanner already read.
struct RedeemCodeSheet: View {
    /// A code to start with (Home's "Scan a QR code" read a gift code). The person still taps Redeem.
    var prefill = ""
    var onRedeemed: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var showScan = false
    @State private var busy = false
    @State private var error: String?
    @State private var success: String?
    @State private var sponsor = ""

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        T("Have a code?").font(.hs(24, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        T("Enter the code you were given. It opens plans on your HolySteps account.")
                            .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        TextField(tr("Code"), text: $text)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.scaled(17, design: .monospaced))
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                            .onChange(of: text) { _, v in
                                // Typed codes are upper-cased as they're typed; a pasted link is left as it is.
                                let up = v.uppercased()
                                if up != v && !v.contains("/") && !v.contains("=") { text = up }
                            }
                            .submitLabel(.done)
                            .onSubmit { redeem() }
                            .disabled(busy || success != nil)
                            .accessibilityIdentifier("redeem-code-field")
                        if success == nil {
                            Button { showScan = true } label: {
                                Label(tr("Scan QR code"), systemImage: "qrcode.viewfinder").font(.hs(14, .semibold))
                                    .foregroundStyle(HS.gold).frame(minHeight: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(busy)
                            .accessibilityIdentifier("redeem-code-scan")
                        }
                        if let success {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 8) {
                                    Image(systemName: "gift").foregroundStyle(HS.gold).accessibilityHidden(true)
                                    T("Gift").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                }
                                D(success).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                if !sponsor.isEmpty {
                                    D(tr("From {0}").replacingOccurrences(of: "{0}", with: sponsor)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                            GoldButton(title: "Done") { onRedeemed(); dismiss() }
                        } else {
                            if let error { D(error).font(.hs(13)).foregroundStyle(HS.peach) }
                            GoldButton(title: busy ? "Redeeming…" : "Redeem") { redeem() }
                                .disabled(busy || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(20)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Close")) { dismiss() } } }
            .onAppear { if text.isEmpty, !prefill.isEmpty { text = prefill } }
            .sheet(isPresented: $showScan) {
                // linkCodes false: a computer's code is not opened from here, it is simply not a code.
                QRScanSheet(linkCodes: false, onFound: { found in
                    showScan = false
                    scanned(found)
                })
            }
        }
    }

    /// What the camera read: a code fills the field and is redeemed; anything else says so and changes nothing.
    private func scanned(_ found: String) {
        guard !busy, success == nil else { return }
        guard let code = LicenseCode.normalize(found) else {
            error = tr("That QR code isn't a code for HolySteps. You can type your code instead."); return
        }
        text = code
        redeem(code)
    }

    /// `scannedCode`: the code the camera just read (the field holds the same text); nil for the Redeem button.
    private func redeem(_ scannedCode: String? = nil) {
        guard !busy, success == nil else { return }
        guard let code = LicenseCode.normalize(scannedCode ?? text) else {
            error = tr(LicenseCode.message(for: "not_found")); return
        }
        busy = true
        error = nil
        Task {
            switch await LicenseCode.redeem(code) {
            case .applied(let activeUntil, let from, _):
                let until = AccountPass.giftUntil(now: PlanClock.nowMs()) ?? activeUntil
                success = Self.successLine(untilMs: until)
                sponsor = from
            case .refused(let reason): error = tr(LicenseCode.message(for: reason))
            case .offline: error = tr(LicenseCode.message(for: "offline"))
            case .failed: error = tr(LicenseCode.message(for: "server"))
            }
            busy = false
        }
    }

    /// "Your plans are open until December 31, 2027" (or without a date when the server gave none).
    static func successLine(untilMs: Int64) -> String {
        guard untilMs > 0 else { return tr("Your plans are open.") }
        let date = Date(timeIntervalSince1970: Double(untilMs) / 1000).formatted(date: .long, time: .omitted)
        return tr("Your plans are open until {0}").replacingOccurrences(of: "{0}", with: date)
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
                        AdminGrantBadge(expiry: Date(timeIntervalSince1970: Double(until) / 1000))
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
            .onAppear { UsageEvents.lock(feature) }   // usage counts: a plan lock was shown here (once per screen open)
            .sheet(isPresented: $showPlans) { PlansView(feature: feature) }
        case .teenHidden:
            TeenNotHereView(reason: "adult")
        case .card:
            PremiumLockCard(feature: feature) { showPlans = true }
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
