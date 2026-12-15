import SwiftUI

// Teen Mode's screens (teen-features.md top 10; teen-13plus.md §4A "What a teen sees instead"). Same look as the rest
// of the app: only the content changes. Nothing here talks to another person, and nothing a teen logs leaves the phone.

// MARK: - The guard every hidden screen carries

/// At the top of each screen Teen Mode hides (TeenProfile.hiddenScreens): in Teen Mode the screen doesn't draw, so it
/// can't be reached by any path (a card, a link, a reminder, a shortcut, search). Cards inside other screens just vanish.
struct TeenGuard<Content: View>: View {
    let screen: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        if TeenProfile.hides(screen: screen) {
            if TeenProfile.hiddenCards.contains(screen) { EmptyView() }
            else { TeenNotHereView(reason: TeenProfile.hiddenScreens[screen] ?? "adult") }
        } else {
            content()
        }
    }
}

/// What shows in place of a screen Teen Mode leaves out.
struct TeenNotHereView: View {
    let reason: String
    @State private var explainer = false

    private var line: String {
        switch reason {
        case "ai": "AI chat is for adults 18 and older. Everything else in HolySteps is still here for you."
        case "community", "partner", "location": "Groups, the Testimony & Prayer Wall, leagues, live rooms, duels and sharing your location aren't part of Teen Mode."
        case "account": "Teen Mode doesn't need an account, an email or a profile. Everything you do stays on this phone."
        case "money": "This isn't part of Teen Mode."
        default: "This is for adults, so it isn't part of Teen Mode."
        }
    }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(spacing: 14) {
                TeenIconBadge(symbol: "lock.shield", size: 72)
                T("Not in Teen Mode").font(.hs(22, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                T(line).font(.hs(15)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                Button { explainer = true } label: { T("What's in Teen Mode?").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                    .buttonStyle(.plain)
            }
            .padding(28)
        }
        .sheet(isPresented: $explainer) { TeenModeExplainerView() }
    }
}

// MARK: - Search entries for Teen Mode

enum TeenFeatures {
    static func all(gender: String) -> [AppFeature] {
        var list: [AppFeature] = [
            AppFeature(title: "For teens", symbol: "person.crop.rectangle.stack", words: "teen teens for you hub plan", target: .view { AnyView(TeenHubView()) }),
            AppFeature(title: "Grace for Teens", symbol: "sun.max", words: "grace teens devotional daily identity anxiety", target: .view { AnyView(TeenPackView(pack: TeenContent.gracePack)) }),
            AppFeature(title: "Walk & Pray", symbol: "figure.walk", words: "walk pray challenge seven days", target: .view { AnyView(TeenDaysView(pack: TeenContent.walkPrayPack)) }),
            AppFeature(title: "Phone Fast", symbol: "iphone.slash", words: "phone fast scroll sabbath screen time social", target: .view { AnyView(TeenDaysView(pack: TeenContent.phoneFastPack)) }),
            AppFeature(title: "School and sports seasons", symbol: "calendar", words: "school sports season finals tryouts game day", target: .view { AnyView(TeenSeasonsView()) }),
            AppFeature(title: "Exam Week Calm", symbol: "pencil.and.list.clipboard", words: "exam test finals study calm", target: .view { AnyView(TeenPackView(pack: TeenContent.examPack)) }),
            AppFeature(title: "Youth group code", symbol: "qrcode", words: "youth group code leader plan join", target: .view { AnyView(TeenYouthCodeView()) }),
            AppFeature(title: "Teen Body & Mind", symbol: "figure.mind.and.body",
                       words: TeenContent.healthGuidesSignedOff ? "puberty body mind period first image school stress sleep friends" : "body mind school stress exam calm help",
                       target: .view { AnyView(TeenBodyMindView()) }),
            AppFeature(title: "Family plan for teens", symbol: "person.3", words: "family plan seat parent ask buy", target: .view { AnyView(TeenFamilySeatView()) }),
            AppFeature(title: "Share with a parent", symbol: "square.and.arrow.up", words: "parent share mom dad guardian", target: .view { AnyView(TeenShareWithParentView()) }),
            AppFeature(title: "Teen sermon topics", symbol: "mic", words: "sermon topics teen identity friendship", target: .view { AnyView(TeenSermonTopicsView()) }),
            AppFeature(title: "What's in Teen Mode?", symbol: "lock.shield", words: "teen mode privacy what help", target: .view { AnyView(TeenModeExplainerView()) }),
        ]
        // The health guides (Teen Sleep here) only once a clinician's sign-off is recorded (TeenContent.healthGuidesSignedOff).
        if TeenContent.shows(TeenContent.sleepPack) {
            list.append(AppFeature(title: "Teen Sleep", symbol: "moon.stars", words: "sleep bedtime rest wind down", target: .view { AnyView(TeenPackView(pack: TeenContent.sleepPack)) }))
        }
        list.append(gender == "female"
                    ? AppFeature(title: "My Cycle", symbol: "arrow.triangle.2.circlepath", words: "cycle period first ready cramps", target: .tab(3, faith: nil))
                    : AppFeature(title: "Body & Mind", symbol: "figure.mind.and.body", words: "body mind puberty", target: .tab(3, faith: nil)))
        return list
    }
}

// MARK: - Shared bits

/// Teen copy for health questions and for danger (legal drafts §8): no numbers, ever.
enum TeenHelp {
    static let talk = "It might help to talk to a parent, a trusted adult, a school nurse or counselor, or your doctor."
    static let danger = "If you're ever in danger, contact local emergency services."
    static let crisisTitle = "You don't have to go through this alone."
    static let crisis = "If you're thinking about suicide or hurting yourself, please reach out now to a suicide and crisis hotline or crisis text line. They're free and confidential, and someone is there to listen. Find one near you: findahelpline.com"
    static let crisisDanger = "If you're in danger right now, contact local emergency services."
    static let crisisTeen = "For teens: please also tell a parent, a trusted adult or a school counselor today."
    static let pregnancy = "Pregnant or think you might be? Please talk to a parent, a trusted adult, a school nurse or a doctor."
    static let directory = URL(string: "https://findahelpline.com/countries/us")!
}

private struct TeenCardTitle: View {
    let text: String
    var body: some View { T(text).font(.hs(17, .semibold)).foregroundStyle(HS.text) }
}

/// "Part of the Faith plan. Ask a parent." Teens buy only in the App Store, where Ask to Buy sends the request to a parent.
private struct TeenLockedRow: View {
    let plan: Plan?
    @State private var plans = false
    var body: some View {
        Button { plans = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock").font(.scaled(13)).foregroundStyle(HS.textMuted).accessibilityHidden(true)
                D(tr("Part of the \(plan?.name ?? "Faith") plan. Ask a parent.")).font(.hs(13)).foregroundStyle(HS.textMuted)
                Spacer()
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $plans) { PlansView(feature: TeenPlanFeature.feature(for: plan)) }
    }
}

enum TeenPlanFeature {
    static func feature(for plan: Plan?) -> Feature {
        switch plan {
        case .fitness: .walkPlus
        case .wellness: .spiritStress
        case .cycle: .cycleInsights
        default: .devotionalPlans
        }
    }
}

// MARK: - Home card: gentle streak and "Done for today"

/// The teen's card on the Faith tab ("For you"). Home has its own teen screen (TeenHomeView).
struct TeenHomeCard: View {
    @ObservedObject private var teen = TeenStore.shared
    var body: some View {
        NavigationLink { TeenHubView() } label: {
            GlassCard(warm: true) {
                HStack(spacing: 12) {
                    TeenIconBadge(symbol: teen.doneToday ? "checkmark.circle" : "sun.max", size: 40)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            T("For you").font(.hs(17, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                            Spacer()
                            if !teen.streakHidden && teen.streak > 0 {
                                Label { D(tr("\(teen.streak) days")).font(.hs(13, .semibold)) } icon: { Image(systemName: "calendar").font(.scaled(11)) }
                                    .foregroundStyle(HS.gold)
                            }
                        }
                        if teen.doneToday {
                            T("You're done for today.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        } else {
                            T("Today's devotional, a walk to pray on, and your seasons.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Image(systemName: "chevron.right").font(.scaled(13, weight: .semibold)).foregroundStyle(HS.textMuted).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The hub

struct TeenHubView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var teen = TeenStore.shared
    @SealedStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue

    var body: some View {
        TeenScreen("teen_hub", title: "For you") {
            streakCard
            if let p = teen.youthPlan {
                GlassCard(glow: HS.goldButton) {
                    HStack(alignment: .top, spacing: 12) {
                        TeenIconBadge(symbol: "person.3", size: 36)
                        VStack(alignment: .leading, spacing: 6) {
                            T("Your group's plan").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                            D(tr(p.label ?? "Youth group")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                            if let w = p.welcome, !w.isEmpty { D(w).font(.hs(14)).foregroundStyle(HS.textSecondary) }
                            NavigationLink { TeenPackView(pack: TeenYouthCodeView.pack(for: p.plan)) } label: {
                                T("Open the plan").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            row("Grace for Teens", "sun.max", "A short devotional each day.") { TeenPackView(pack: TeenContent.gracePack) }
            if store.gender == "female" {
                row("My Cycle", "arrow.triangle.2.circlepath", "Your period, your symptoms, and what's normal.") { CycleLockGate { TeenCycleView() } }
            }
            row("Teen Body & Mind", "figure.mind.and.body", TeenContent.healthGuidesSignedOff ? "Puberty, your first period, body image, school stress and sleep." : TeenBodyMindView.shortLine) { TeenBodyMindView() }
            row("Walk & Pray", "figure.walk", "Seven days: walk, and pray for one thing each day.") { TeenDaysView(pack: TeenContent.walkPrayPack) }
            row("Phone Fast", "iphone.slash", "Take your evenings back, three days free.") { TeenDaysView(pack: TeenContent.phoneFastPack) }
            row("School and sports seasons", "calendar", "First week of school, finals, tryouts and game day.") { TeenSeasonsView() }
            row("Exam Week Calm", "pencil.and.list.clipboard", "Calm before a test, in three minutes.") { TeenPackView(pack: TeenContent.examPack) }
            if TeenContent.shows(TeenContent.sleepPack) {
                row("Teen Sleep", "moon.stars", "Wind down and rest.") { TeenPackView(pack: TeenContent.sleepPack) }
            }
            row("Teen sermon topics", "mic", "Identity, friendships, pressure and purpose.") { TeenSermonTopicsView() }
            row("Youth group code", "qrcode", "Got a code from your youth group? Enter it here.") { TeenYouthCodeView() }
            row("Family plan for teens", "person.3", "Your parent's Family plan can include you.") { TeenFamilySeatView() }
            row("Share with a parent", "square.and.arrow.up", "Send your parent what Teen Mode is.") { TeenShareWithParentView() }
            row("What's in Teen Mode?", "lock.shield", "What you get and how it stays private.") { TeenModeExplainerView() }
            row("I turned 18", "gift", "Choose adult features when you're ready.") { TeenTurned18View() }
        }
    }

    private var streakCard: some View {
        GlassCard(warm: true) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    TeenIconBadge(symbol: teen.doneToday ? "checkmark.circle.fill" : "sun.max", size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        if teen.doneToday {
                            T("You're done for today.").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                            T("Nothing else to do. See you tomorrow.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                        } else {
                            T("One thing today").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                            T("A devotional, a walk or a chapter. Then you're done.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !teen.streakHidden {
                    Rectangle().fill(HS.overlay(0.08)).frame(height: 0.5)
                    D(tr("Days you showed up: \(teen.streak)")).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    T("Missed a day? Grace covers it. Nothing to buy, nothing lost.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Toggle(isOn: Binding(get: { teen.streakHidden }, set: { TeenHaptics.select(); teen.setStreakHidden($0) })) {
                    T("Hide my day count").font(.hs(13)).foregroundStyle(HS.textSecondary)
                }.tint(HS.goldButton)
            }
        }
    }

    private func row<Dest: View>(_ title: String, _ symbol: String, _ sub: String, @ViewBuilder _ dest: @escaping () -> Dest) -> some View {
        NavigationLink { dest() } label: { TeenRowCard(symbol: symbol, title: title, subtitle: sub) }
            .buttonStyle(.plain)
    }
}

// MARK: - Teen Mode explainer (legal drafts §2)

struct TeenModeExplainerView: View {
    var body: some View {
        HSSheet(title: tr("Teen Mode")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Made for ages 13–17. Private by design.").font(.hs(20, .semibold)).foregroundStyle(HS.text)
                    section("What you get", "checkmark.circle", [
                        "Bible, reading plans, devotionals, prayer and teen sermons",
                        "Walks, steps, workouts and Form Coach",
                        TeenContent.healthGuidesSignedOff ? "My Cycle: log your period and symptoms, learn what's normal, and get tips for cramps and PMS"
                            : "My Cycle: log your period and symptoms, and see a range for your next one",
                        TeenContent.healthGuidesSignedOff ? "Teen Body & Mind: puberty, your first period, body image, school stress, sleep and friendships"
                            : "Teen Body & Mind: calm for exam week, and who to talk to",
                        "Sleep sounds, music and calm breathing"])
                    section("How we keep it private", "lock.shield", [
                        "Your cycle, journal and health notes stay on this phone. We never see them.",
                        "No ads. We don't sell or share your information.",
                        "You don't need an account, an email or a profile.",
                        "Nobody can find you, message you or see your activity."])
                    section("What's not in Teen Mode", "minus.circle", [
                        "Groups, the Testimony & Prayer Wall, leagues, live rooms and duels",
                        "AI chat",
                        "Sharing your location",
                        "Adult topics like pregnancy, fertility and menopause",
                        "Buying on our website (plans are available only through the App Store or Google Play, with a parent's OK)"])
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            InsightStyle.title("Need help?", "person.2")
                            T("Talk to a parent, a trusted adult, a school nurse or your doctor. If you're ever in danger, contact local emergency services.")
                                .font(.hs(14)).foregroundStyle(HS.textSecondary)
                        }
                    }
                    T("When you turn 18, you can choose which adult features to turn on. Nothing changes until you choose.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
    }

    private func section(_ title: String, _ symbol: String, _ lines: [String]) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                InsightStyle.title(title, symbol)
                ForEach(lines, id: \.self) { TeenBullet(text: $0) }
            }
        }
    }
}

// MARK: - Crisis card for teens (legal drafts §8)

struct TeenCrisisCard: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        GlassCard(glow: HS.peach, keepGlowColor: true) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "heart.text.square").font(.scaled(14, weight: .semibold)).foregroundStyle(HS.peach).accessibilityHidden(true)
                    T(TeenHelp.crisisTitle).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                }
                T(TeenHelp.crisis).font(.hs(13)).foregroundStyle(HS.textSecondary)
                T(TeenHelp.crisisDanger).font(.hs(13)).foregroundStyle(HS.textSecondary)
                T(TeenHelp.crisisTeen).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                Button { openURL(TeenHelp.directory) } label: { D("findahelpline.com").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44) }
                    .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - My Cycle for teens (Ready, feature F1)

/// The teen cycle tracker, built from the adult Cycle tab's own pieces: the ring, the strip, prediction cards, colored
/// symptom chips and the cycle history chart. Period days and flow, cramps, mood, energy, sleep, skin and headaches, an
/// honest range once there are two periods, and the "when to talk to a parent or doctor" list. No fertile window, no
/// sex log, no pregnancy tools or temperature charting, ever. Everything stays on this phone (left out of HolySteps'
/// backup too). Nothing here moves.
struct TeenCycleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var teen = TeenStore.shared
    @ObservedObject private var log = CycleLog.shared
    @State private var picking = false
    @State private var startDate = Date()

    private var state: TeenCycleHero.State {
        TeenCycleHero.state(starts: store.periodStarts, noFirstYet: teen.noFirstPeriodYet)
    }

    var body: some View {
        TeenScreen("cycle", title: "My Cycle") {
            hero
            if case .day(let day) = state {
                let length = TeenCycleHero.ringLength(day: day, cycleLength: TeenCycleHero.cycleLength(starts: store.periodStarts, fallback: store.cycleLength))
                if TeenCycleHero.stripVisible(length: length) {
                    TeenSectionTitle(text: "Your cycle map")
                    TeenCycleStrip(today: day, length: length, periodLength: TeenCycleHero.ringPeriod(stored: store.periodLength, ring: length))
                }
            }
            TeenSectionTitle(text: "Predictions")
            predictions
            if !store.periodStarts.isEmpty || !teen.noFirstPeriodYet {
                TeenSectionTitle(text: "How do you feel today?")
                symptomsHint
                TeenSymptomChips(selected: log.today) { log.toggle($0) }
            }
            if !CycleHistoryData.cycles(store.periodStarts).isEmpty {
                TeenSectionTitle(text: "Your cycle history")
                CycleHistoryCard(onLog: { startDate = Date(); picking = true })
            }
            TeenSectionTitle(text: "Learn more")
            learnMore
            redFlags
            privacyCard
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                Form { DatePicker(tr("First day"), selection: $startDate, in: ...Date(), displayedComponents: .date) }
                    .navigationTitle(tr("Log a period"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(tr("Save")) {
                                store.logPeriodStart(startDate); teen.setNoFirstPeriod(false); picking = false; TeenHaptics.saved()
                            }
                        }
                        ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { picking = false } }
                    }
            }.presentationDetents([.medium])
        }
    }

    // MARK: Hero

    @ViewBuilder private var hero: some View {
        let onPeriod = store.cycle.isOnPeriod()
        GlassCard(glow: onPeriod ? HS.cycle : HS.goldButton, warm: true, glowOpacity: onPeriod ? 0.10 : nil, keepGlowColor: onPeriod) {
            VStack(spacing: 0) {
                switch state {
                case .waitingForFirst: waitingForFirst
                case .noneLogged: noneLogged
                case .day(let day): dayHero(day, onPeriod: onPeriod)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var waitingForFirst: some View {
        VStack(spacing: 8) {
            TeenIconBadge(symbol: "drop", size: 64)
            T("Before your first period").font(.hs(12, .semibold)).foregroundStyle(HS.gold).padding(.top, 6)
            T("Waiting for your first period").font(.hs(20, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
            T(TeenContent.healthGuidesSignedOff ? "Most people get their first period between 12 and 13, and almost everyone by 15. Here's what to expect and what to keep in your school bag."
              : "Most people get their first period between 12 and 13, and almost everyone by 15.")
                .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            // The Ready guide only once a clinician's sign-off is recorded (TeenContent.healthGuidesSignedOff).
            if TeenContent.shows(TeenContent.readyPack) {
                NavigationLink { TeenGuideSectionView(section: "whats_normal") } label: {
                    T("Read the guide").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                }
            }
            GoldButton(title: "Log my first period") { startDate = Date(); picking = true }
            Button { teen.setNoFirstPeriod(false) } label: {
                T("I've had my period before").font(.hs(13)).foregroundStyle(HS.textMuted).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }

    private var noneLogged: some View {
        VStack(spacing: 8) {
            TeenIconBadge(symbol: "drop", size: 64)
            T("Log your period").font(.hs(20, .bold)).foregroundStyle(HS.text).padding(.top, 6)
            T("Log the first day of your last period to start your ring and see a range for your next one.")
                .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            GoldButton(title: "Log period") { startDate = Date(); picking = true }.padding(.top, 6)
            Button { teen.setNoFirstPeriod(true) } label: {
                T("I haven't had my first period yet").font(.hs(13)).foregroundStyle(HS.textMuted).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private func dayHero(_ day: Int, onPeriod: Bool) -> some View {
        let length = TeenCycleHero.ringLength(day: day, cycleLength: TeenCycleHero.cycleLength(starts: store.periodStarts, fallback: store.cycleLength))
        let period = TeenCycleHero.ringPeriod(stored: store.periodLength, ring: length)
        CycleRing(day: day, length: length, periodLength: period, ovulation: nil, lineWidth: 12, showsLuteal: false,
                  caption: tr("of this cycle"))
            .frame(width: 184, height: 184)
        CycleRingLegend(showsOvulation: false).padding(.top, 12)
        T(onPeriod ? "On your period" : "Between periods").font(.hs(20, .bold)).foregroundStyle(HS.peach).padding(.top, 10)
        T("Flow today").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 14)
        flowChips.padding(.top, 6)
        GoldButton(title: "Log period") { startDate = Date(); picking = true }.padding(.top, 14)
        Button { startDate = Date(); picking = true } label: {
            T("Log a period that started earlier").font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private static let flows: [(key: String, symbol: String, label: String)] = [("Spotting", "circle.dotted", "Spotting"), ("Light", "drop", "Light flow"),
                                                                              ("Medium", "drop.halffull", "Medium flow"), ("Heavy", "drop.fill", "Heavy flow")]

    private var flowChips: some View {
        HStack(spacing: 8) {
            ForEach(Self.flows, id: \.key) { f in
                let on = log.flow[AppStore.dayKey()] == f.key
                Button {
                    TeenHaptics.select()
                    log.setFlow(f.key)
                    store.setPeriodFlow(f.key.lowercased(), on: Date())
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: f.symbol).font(.scaled(15, weight: .semibold)).foregroundStyle(on ? HS.cycle : HS.textMuted).accessibilityHidden(true)
                        T(f.label).font(.hs(12)).foregroundStyle(on ? HS.text : HS.textSecondary).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.cycle.opacity(0.18) : HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.cycle.opacity(0.7) : HS.goldEdge.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(f.label))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    // MARK: Predictions (a range, never a single date)

    @ViewBuilder private var predictions: some View {
        if let r = TeenCycleRange.next(starts: store.periodStarts) {
            let usual: String = TeenCycleHero.averageGap(starts: store.periodStarts).map { tr("About {0} days").replacingOccurrences(of: "{0}", with: "\($0)") }
                ?? tr("21 to 45 days")
            HStack(spacing: 12) {
                CyclePredCard(symbol: "drop", label: "Your next period", value: TeenCycleHero.rangeText(from: r.from, to: r.to), range: tr("A range, not one date"))
                CyclePredCard(symbol: "arrow.triangle.2.circlepath", label: "Your usual cycle", value: usual, range: tr("Changes a lot at first"))
            }
        } else {
            GlassCard {
                HStack(spacing: 12) {
                    TeenIconBadge(symbol: "drop", size: 36)
                    T("Log two periods and HolySteps will show a range.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        T("In the first years after your first period, cycles are often irregular, and that's normal. Most teen cycles are 21 to 45 days.")
            .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Symptoms

    private var symptomsHint: some View {
        let n = log.today.count
        return (n == 0 ? T("Tap everything that applies. It stays on this phone.")
                : D(tr("{0} logged for today").replacingOccurrences(of: "{0}", with: "\(n)")))
            .font(.hs(12)).foregroundStyle(n == 0 ? HS.textMuted : HS.body)
    }

    // MARK: Learn more (products, cramps and PMS, the whole guide)

    private var learnMore: some View {
        VStack(spacing: 12) {
            // The Ready guide's sections only once a clinician's sign-off is recorded (TeenContent.healthGuidesSignedOff).
            if TeenContent.shows(TeenContent.readyPack) {
                NavigationLink { TeenGuideSectionView(section: "products") } label: {
                    TeenRowCard(symbol: TeenGuideIcon.symbol("products"), title: TeenContent.sectionTitle("products"),
                                subtitle: "Pads, tampons, cups, and your school-bag kit.")
                }.buttonStyle(.plain)
                NavigationLink { TeenGuideSectionView(section: "pms_and_cramps") } label: {
                    TeenRowCard(symbol: TeenGuideIcon.symbol("pms_and_cramps"), title: TeenContent.sectionTitle("pms_and_cramps"),
                                subtitle: "What helps before and during your period.")
                }.buttonStyle(.plain)
            }
            NavigationLink { TeenBodyMindView() } label: {
                TeenRowCard(symbol: "figure.mind.and.body", title: "Teen Body & Mind",
                            subtitle: TeenContent.healthGuidesSignedOff ? "Your first period, cramps, PMS, products, and what's normal." : TeenBodyMindView.shortLine)
            }.buttonStyle(.plain)
        }
    }

    private var redFlags: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                InsightStyle.title("When to talk to a parent or doctor", "person.2")
                ForEach(TeenCycleRange.redFlags, id: \.self) { TeenBullet(text: $0) }
                T("Tell a parent or trusted adult, a school nurse or your doctor.").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T(TeenHelp.danger).font(.hs(12)).foregroundStyle(HS.textMuted)
                TeenReviewBadge(id: "when_to_talk")
            }
        }
    }

    private var privacyCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                InsightStyle.title("Stays on this phone", "lock")
                T("Your cycle is never sent to HolySteps and isn't in HolySteps' backup. You can lock it with Face ID in Profile.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                T(TeenHelp.pregnancy).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }
}

/// The teen range (ACOG CO 651): pure, tested.
enum TeenCycleRange {
    static let redFlags = [
        "No period by 15, or 3 years after your breasts started to develop",
        "A period that lasts more than 7 days",
        "Soaking a pad or tampon every 1 to 2 hours",
        "Periods more than 90 days apart, or less than 21 days apart",
        "Pain bad enough to keep you home from school",
        "A fever or rash while using a tampon",
    ]

    /// Nil until two periods; then the last start plus the average length, widened by a week either way and kept
    /// inside 21 to 45 days.
    static func next(starts: [Date], calendar: Calendar = .current) -> (from: Date, to: Date)? {
        let s = starts.sorted()
        guard s.count >= 2, let last = s.last else { return nil }
        var gaps: [Int] = []
        for i in 1..<s.count { gaps.append(calendar.dateComponents([.day], from: s[i - 1], to: s[i]).day ?? 0) }
        let usable = gaps.filter { $0 >= 10 && $0 <= 90 }
        guard !usable.isEmpty else { return nil }
        let avg = usable.reduce(0, +) / usable.count
        let lo = max(21, avg - 7), hi = min(45, avg + 7)
        guard lo <= hi, let from = calendar.date(byAdding: .day, value: lo, to: last), let to = calendar.date(byAdding: .day, value: hi, to: last) else { return nil }
        return (from, to)
    }
}

// MARK: - Teen Body & Mind (the Ready guide, body image, and help)

struct TeenBodyMindView: View {
    @State private var openCard: TeenContent.Card?
    var body: some View {
        // The Ready guide, body image and Teen Sleep only once a clinician's sign-off is recorded; until then this screen
        // has Exam Week Calm and who to talk to (TeenContent.healthGuidesSignedOff).
        let guides = TeenContent.healthGuidesSignedOff
        let pack = guides ? TeenContent.cards() : nil
        TeenScreen("teen_body_mind", title: "Teen Body & Mind") {
            if !guides {
                T(Self.shortLine).font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            } else if let pack {
                if let about = pack.about { D(about).font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true) }
                ForEach(sections(pack), id: \.self) { sec in
                    TeenSectionTitle(text: TeenContent.sectionTitle(sec))
                    ForEach(pack.cards.filter { $0.section == sec }) { c in
                        Button { openCard = c } label: { TeenRowCard(symbol: TeenGuideIcon.symbol(sec), title: c.title, localized: false) }
                            .buttonStyle(.plain)
                    }
                }
            } else {
                T("The guide is on its way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted)
            }
            TeenSectionTitle(text: "More for you")
            if guides {
                NavigationLink { TeenPackView(pack: TeenContent.bodyImagePack) } label: { TeenRowCard(symbol: "person.crop.circle", title: "Made on Purpose: Body Image") }.buttonStyle(.plain)
            }
            NavigationLink { TeenPackView(pack: TeenContent.examPack) } label: { TeenRowCard(symbol: "pencil.and.list.clipboard", title: "Exam Week Calm") }.buttonStyle(.plain)
            if guides {
                NavigationLink { TeenPackView(pack: TeenContent.sleepPack) } label: { TeenRowCard(symbol: "moon.stars", title: "Teen Sleep") }.buttonStyle(.plain)
            }
            GlassCard {
                HStack(alignment: .top, spacing: 12) {
                    TeenIconBadge(symbol: "person.2", size: 36)
                    VStack(alignment: .leading, spacing: 6) {
                        T(TeenHelp.talk).font(.hs(13)).foregroundStyle(HS.textSecondary)
                        T(TeenHelp.danger).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                }
            }
            TeenCrisisCard()
        }
        .sheet(item: $openCard) { TeenCardSheet(card: $0) }
    }

    /// The screen's line while the health guides wait for a clinician's sign-off.
    static let shortLine = "Calm for exam week, and who to talk to when things feel hard."

    private func sections(_ p: TeenContent.CardPack) -> [String] {
        var seen: [String] = p.sections ?? []
        for c in p.cards where !seen.contains(c.section) { seen.append(c.section) }
        return seen
    }
}

// MARK: - Narrated packs (Grace for Teens, seasons, Exam Week, Teen Sleep, Body Image)

struct TeenPackView: View {
    let pack: String
    @ObservedObject private var account = AccountStore.shared
    var body: some View {
        let p = TeenContent.narrated(pack)
        TeenScreen("teen_pack", spacing: 12) {
            D(p?.title ?? tr("For you")).font(.hs(26)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            if let about = p?.about { D(about).font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true) }
            if let p {
                ForEach(p.studies) { s in
                    if TeenContent.isOpen(free: s.free, plan: s.plan) {
                        NavigationLink { TeenSessionView(session: s) } label: { sessionRow(s, open: true) }.buttonStyle(.plain)
                    } else {
                        VStack(alignment: .leading, spacing: 4) { sessionRow(s, open: false); TeenLockedRow(plan: TeenContent.plan(s.plan)) }
                    }
                }
            } else {
                T("This pack is on its way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted)
            }
        }
    }

    /// The adult studies' row: title, a short line, the minutes, and the gold play badge.
    private func sessionRow(_ s: TeenContent.Session, open: Bool) -> some View {
        GlassCard(padding: 14) {
            HStack(spacing: 12) {
                if let day = s.day { TeenDayBadge(day: day) }
                VStack(alignment: .leading, spacing: 2) {
                    D(s.title).font(.hs(15, .semibold)).foregroundStyle(open ? HS.text : HS.textMuted).multilineTextAlignment(.leading)
                    if let sub = s.subtitle { D(sub).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2).multilineTextAlignment(.leading) }
                    D(tr("\(s.minutes) min")).font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                Spacer(minLength: 6)
                if open { GoldPlayBadge(size: 30).accessibilityHidden(true) }
                else { Image(systemName: "lock").font(.scaled(14)).foregroundStyle(HS.textMuted).accessibilityHidden(true) }
            }
        }
    }
}

/// One session: read it, or listen to Grace's recording. Ends with "You're done for today" and suggests nothing more
/// (no autoplay of the next one).
struct TeenSessionView: View {
    let session: TeenContent.Session
    @ObservedObject private var teen = TeenStore.shared
    @State private var finished = false
    @State private var listening = false

    var body: some View {
        TeenScreen("teen_session", spacing: 12) {
            D(session.title).font(.hs(26)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            if let v = session.verses, !v.isEmpty {
                Label { D(v.joined(separator: " · ")).font(.hs(13)) } icon: { Image(systemName: "book.closed").font(.scaled(12)) }
                    .foregroundStyle(HS.gold)
            }
            // The sign-off line, on the health guides' sessions only (body image, Teen Sleep).
            if session.review != nil && (session.id.hasPrefix("teen_body_") || session.id.hasPrefix("teen_sleep_")) { TeenReviewBadge(id: session.id) }
            // Grace's recording (TEEN-CONTRACT §6): the Sanctuary player, pack "j_<item id>", af_heart in English and
            // es_heart in Spanish, lines cut and keyed as for the Bible studies. Access was checked before this page.
            if TeenNarration.isNarrated(session.id) {
                Button { listening = true } label: {
                    GlassCard(warm: true) {
                        HStack(spacing: 12) {
                            GoldPlayBadge(symbol: "headphones", size: 40).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                T("Listen with Grace").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                D(tr("\(session.minutes) min")).font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right").font(.scaled(13, weight: .semibold)).foregroundStyle(HS.textMuted).accessibilityHidden(true)
                        }
                    }
                }.buttonStyle(.plain)
            }

            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(TeenContent.paragraphs(session.script), id: \.self) { p in D(p).font(.hs(16)).foregroundStyle(HS.text).lineSpacing(3) }
                }
            }
            if finished || teen.doneToday {
                GlassCard(warm: true) {
                    HStack(spacing: 12) {
                        TeenIconBadge(symbol: "checkmark.circle.fill", size: 36)
                        T("That's today's. You're done.").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                    }
                }
            } else {
                GoldButton(title: "Done for today") {
                    if let d = session.day, session.id.hasPrefix("teen_dev") { teen.finishedGrace(day: d) } else { teen.markDone() }
                    finished = true
                    TeenHaptics.saved()
                }
            }
        }
        .fullScreenCover(isPresented: $listening) {
            AudioPlayerView(session: TeenNarration.session(session), isCompleted: teen.doneToday,
                            onComplete: { teen.markDone(); finished = true }, onClose: { listening = false })
        }
    }
}

/// The teen packs Grace narrates (TEEN-CONTRACT §6): every narrated_script_v2 item, played by its own id.
enum TeenNarration {
    static let idPattern = #"^teen_(dev|body|school|finals|game|tryout|loss|exam|sleep)_\d{2}$"#
    static func isNarrated(_ id: String) -> Bool { id.range(of: idPattern, options: .regularExpression) != nil }
    static func packId(_ id: String) -> String { "j_" + id }
    static func session(_ s: TeenContent.Session) -> AudioPrayerSession {
        AudioPrayerSession(id: s.id, title: s.title, durationSeconds: max(60, s.minutes * 60), category: "Teen", script: s.script, premium: !s.free)
    }
}

// MARK: - Day packs (Walk & Pray, Phone Fast)

struct TeenDaysView: View {
    let pack: String
    @ObservedObject private var teen = TeenStore.shared
    @SealedStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue
    /// Wellness mode has no faith anywhere: the walk challenge is the walk only (teen Home's "Walk challenge" tile).
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue
    @State private var walking = false
    @State private var shareImage: Image?

    var body: some View {
        let p = TeenContent.days(pack)
        let isWalk = pack == TeenContent.walkPrayPack
        let faithOff = fitnessFaith == FitnessFaith.off.rawValue || contentMode == ContentMode.wellness.rawValue
        TeenScreen(isWalk ? "teen_walk_pray" : "teen_phone_fast", title: isWalk ? (faithOff ? "Walk challenge" : "Walk & Pray") : "Phone Fast", spacing: 12) {
            if let about = p?.about, !(isWalk && faithOff) { D(about).font(.hs(13)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true) }
            if isWalk {
                GoldButton(title: "Start a walk") { walking = true }
                if let img = shareImage {
                    ShareLink(item: img, preview: SharePreview(tr("My walk"), image: img)) {
                        TeenRowCard(symbol: "square.and.arrow.up", title: "Share my walk card", showsChevron: false)
                    }.buttonStyle(.plain)
                    T("Your card shows steps, minutes and distance only: no map, no route, no time and no name.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            } else {
                fastPicker
            }
            if let p {
                ForEach(p.days) { d in dayCard(d, isWalk: isWalk, faithOff: faithOff) }
            } else {
                T("This challenge is on its way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted)
            }
        }
        .sheet(isPresented: $walking) { NavigationStack { WalkSetupView(prayer: !faithOff) } }
        .task(id: teen.walkPrayDays.count) { if isWalk { shareImage = TeenWalkCard.render(faith: !faithOff) } }
    }

    private var fastPicker: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                InsightStyle.title("Pick your fast", "iphone.slash")
                ForEach(["One social app", "No phone after 9 pm", "One evening a week"], id: \.self) { k in
                    let on = teen.fastKind == k
                    Button { TeenHaptics.select(); teen.startFast(k) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(HS.gold).accessibilityHidden(true)
                            T(k).font(.hs(14)).foregroundStyle(HS.text)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44).padding(.horizontal, 10)
                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.22), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if teen.fastKind != nil {
                    D(tr("\(teen.fastDays.count) evenings back")).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    T("Broke it? That's OK. Start again tonight.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
            }
        }
    }

    @ViewBuilder private func dayCard(_ d: TeenContent.Day, isWalk: Bool, faithOff: Bool) -> some View {
        let open = TeenContent.isOpen(free: d.free, plan: d.plan)
        let done = (isWalk ? teen.walkPrayDays : teen.fastDays).contains(AppStore.dayKey())
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    TeenDayBadge(day: d.day)
                    D(d.title).font(.hs(15, .semibold)).foregroundStyle(open ? HS.text : HS.textMuted)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(tr("Day \(d.day)") + " · " + d.title)
                if open {
                    if let w = d.walk { D(w).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    if let c = d.challenge { D(c).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    // Faith in Fitness Off: the walk only, with no prayer, verse or prompts that pray.
                    if !(isWalk && faithOff) {
                        if let v = d.verse {
                            Label { D(tr(v)).font(.hs(13)) } icon: { Image(systemName: "book.closed").font(.scaled(12)) }.foregroundStyle(HS.gold)
                        }
                        ForEach(d.prompts, id: \.self) { p in D(p.text).font(.hs(14)).foregroundStyle(p.isFaith ? HS.textSecondary : HS.text) }
                    }
                    if !done {
                        Button { TeenHaptics.saved(); if isWalk { teen.walkedAndPrayed() } else { teen.keptFast() } } label: {
                            Label { T(isWalk ? "I did today's walk" : "I kept my fast today").font(.hs(14, .semibold)) } icon: { Image(systemName: "checkmark.circle") }
                                .foregroundStyle(HS.gold).frame(maxWidth: .infinity, minHeight: 44)
                                .background(RoundedRectangle(cornerRadius: 12).fill(HS.goldButton.opacity(0.18)))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(0.4), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                } else {
                    TeenLockedRow(plan: TeenContent.plan(d.plan))
                }
            }
        }
    }
}

/// The teen walk share card (feature F4): steps, minutes and distance (mi or km), the day's verse and "HolySteps".
/// No map, no route, no start time and no name. Shared only through the phone's own share sheet.
enum TeenWalkCard {
    struct Numbers: Equatable { let steps: Int; let minutes: Int; let distance: String }

    /// Today's walks added up (pure, tested). Rounded, so the card can't be matched to an exact walk.
    static func numbers(walks: [WalkRecord], day: String = AppStore.dayKey(), km: Bool = usesKm) -> Numbers {
        let today = walks.filter { AppStore.dayKey($0.start) == day }
        let steps = today.reduce(0) { $0 + $1.steps } / 100 * 100
        let minutes = today.reduce(0) { $0 + $1.activeSec } / 60
        let meters = Double(today.reduce(0) { $0 + $1.distanceM })
        let dist = String(format: "%.1f %@", meters / (km ? 1000 : 1609.344), km ? "km" : "mi")
        return Numbers(steps: steps, minutes: minutes, distance: dist)
    }

    @MainActor static func render(faith: Bool) -> Image? {
        let n = numbers(walks: WalkStore.shared.walks)
        let v = DailyVerses.forDay()
        let es = I18n.shared.spanish
        let card = VStack(alignment: .leading, spacing: 14) {
            Text("HolySteps").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            HStack(spacing: 22) {
                stat("\(n.steps.formatted())", tr("steps"))
                stat("\(n.minutes)", tr("minutes"))
                stat(n.distance, "")
            }
            if faith {
                Text(es ? v.es : v.text).font(.system(size: 17)).foregroundStyle(.white.opacity(0.95))
                Text(es ? DailyVerses.spanishRef(v.ref) : v.ref).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xE9C98B))
            }
        }
        .padding(28)
        .frame(width: 360, alignment: .leading)
        .background(LinearGradient(colors: [Color(hex: 0x1B2A4A), Color(hex: 0x0E1730)], startPoint: .top, endPoint: .bottom))
        let r = ImageRenderer(content: card)
        r.scale = 3
        return r.uiImage.map { Image(uiImage: $0) }
    }

    private static func stat(_ v: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.system(size: 24, weight: .bold)).foregroundStyle(.white)
            if !label.isEmpty { Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)) }
        }
    }
}

// MARK: - Seasons (feature F7)

struct TeenSeasonsView: View {
    @SealedStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue
    private static let symbols: [String: String] = [
        "season_school_week": "backpack", "season_finals_week": "pencil.and.list.clipboard", "season_game_day": "figure.run",
        "season_tryouts": "figure.walk", "season_team_losses": "person.3",
    ]
    var body: some View {
        TeenScreen("teen_seasons", title: "School and sports seasons", spacing: 12) {
            // Sports seasons are faith content: hidden when Faith in Fitness is Off.
            ForEach(TeenContent.seasonPacks.filter { fitnessFaith != FitnessFaith.off.rawValue || !TeenContent.faithFitnessPacks.contains($0) }, id: \.self) { name in
                NavigationLink { TeenPackView(pack: name) } label: {
                    TeenRowCard(symbol: Self.symbols[name] ?? "calendar", title: TeenContent.narrated(name)?.title ?? tr("Coming soon"), localized: false)
                }.buttonStyle(.plain)
            }
            T("Check with your coach or doctor before a new training plan.").font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }
}

// MARK: - Teen sermon topics

struct TeenSermonTopicsView: View {
    var body: some View {
        let p = TeenContent.topics()
        TeenScreen("teen_sermons", title: p?.title ?? "Teen sermon topics", spacing: 12) {
            ForEach(p?.topics ?? []) { t in
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            TeenIconBadge(symbol: "mic", size: 32)
                            D(t.title).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                        }
                        ForEach(t.summary ?? [], id: \.self) { D($0).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                        if let v = t.key_verses, !v.isEmpty {
                            Label { D(v.joined(separator: " · ")).font(.hs(12)) } icon: { Image(systemName: "book.closed").font(.scaled(11)) }.foregroundStyle(HS.gold)
                        }
                        ForEach(t.takeaways ?? [], id: \.self) { TeenBullet(text: $0, localized: false) }
                    }
                }
            }
            if p == nil { T("Teen sermons are on their way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted) }
        }
    }
}

// MARK: - Youth-group code (feature F3, TEEN-CONTRACT §2.5)

struct TeenYouthCodeView: View {
    var initial: String = ""
    @ObservedObject private var teen = TeenStore.shared
    @State private var code = ""
    @State private var busy = false
    @State private var note: String?

    /// The pack a youth code's plan opens (the server's teenPlans ids); anything unknown opens Grace for Teens.
    static func pack(for planId: String) -> String {
        let known = TeenContent.allPackNames
        if known.contains(planId) { return planId }
        if let hit = known.first(where: { planId.hasPrefix($0) || $0.hasPrefix(planId) }) { return hit }
        return TeenContent.gracePack
    }

    var body: some View {
        TeenScreen("teen_youth_code", title: "Youth group code", spacing: 12) {
            T("Your youth leader can give you a code for a plan. You'll get the same plan and start day as your group. Your leader never sees your name or your progress.")
                .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
            TextField(tr("YG-XXXX-XXXX"), text: $code)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .padding(12).frame(minHeight: 48).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.goldEdge.opacity(0.22), lineWidth: 1))
            GoldButton(title: busy ? "Checking…" : "Join the plan") { Task { await redeem() } }
                .disabled(busy || TeenServer.normalizeYouthCode(code).isEmpty)
            if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }
            if let p = teen.youthPlan {
                GlassCard(glow: HS.goldButton) {
                    HStack(alignment: .top, spacing: 12) {
                        TeenIconBadge(symbol: "person.3", size: 36)
                        VStack(alignment: .leading, spacing: 6) {
                            D(tr(p.label ?? "Youth group")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                            if let w = p.welcome, !w.isEmpty { D(w).font(.hs(14)).foregroundStyle(HS.textSecondary) }
                            D(tr("Starts \(p.start)")).font(.hs(12)).foregroundStyle(HS.textMuted)
                            NavigationLink { TeenPackView(pack: Self.pack(for: p.plan)) } label: {
                                T("Open the plan").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                            }
                            Button { teen.setYouthPlan(nil) } label: { T("Leave this plan").font(.hs(12)).foregroundStyle(HS.textMuted).frame(minHeight: 44) }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onAppear { if code.isEmpty { code = initial } }
    }

    private func redeem() async {
        busy = true; note = nil
        defer { busy = false }
        switch await TeenServer.redeemYouthCode(code) {
        case .ok(let r):
            teen.setYouthPlan(.init(code: TeenServer.normalizeYouthCode(code), plan: r.planId, start: r.startDay, welcome: r.welcome, label: r.label ?? r.title))
            note = tr("You're in. The plan is on your For you page.")
            TeenHaptics.saved()
        case .notFound: note = tr("That code didn't work. Check it with your leader.")
        case .failed: note = tr("Couldn't connect. Try again in a moment.")
        }
    }
}

// MARK: - Family plan teen seat (P1) and the Phase 2 Parent Companion placeholder

/// App Review Guideline 3.1.1: on iPhone a teen gets the Family plan only through the App Store (Ask to Buy, or Apple
/// Family Sharing, which switches it on by itself). No code box: a code that turns on a plan bought elsewhere is the
/// kind of unlock 3.1.1 rules out, and the review notes say the app has no license codes.
struct TeenFamilySeatView: View {
    @State private var plans = false

    var body: some View {
        TeenScreen("teen_family", title: "Family plan for teens", spacing: 12) {
            GlassCard {
                HStack(alignment: .top, spacing: 12) {
                    TeenIconBadge(symbol: "person.3", size: 36)
                    T("The Family plan covers up to 6 people, teens included. If your parent has it through Apple Family Sharing, it switches on here by itself.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            GoldButton(title: "Ask a parent in the App Store") { plans = true }
            T("Buying is only through the App Store. With Ask to Buy, your parent gets the request and decides.")
                .font(.hs(12)).foregroundStyle(HS.textMuted)
            if TeenProfile.parentCompanionEnabled { ParentCompanionPlaceholder() }
        }
        .sheet(isPresented: $plans) { PlansView(feature: .devotionalPlans) }
    }
}

/// Phase 2 (a verified parent linked to the teen) is off until a lawyer signs off: TeenProfile.parentCompanionEnabled
/// is false, so this never shows in Phase 1.
struct ParentCompanionPlaceholder: View {
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                InsightStyle.title("Parent Companion", "person.2")
                T("Coming later: your parent can see your plan's topic, only if you choose. Never your cycle, journal or prayers.")
                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
            }
        }
    }
}

// MARK: - Share with a parent (Phase 1: the phone's own share sheet only)

struct TeenShareWithParentView: View {
    @ObservedObject private var teen = TeenStore.shared
    var body: some View {
        TeenScreen("teen_share_parent", title: "Share with a parent", spacing: 12) {
            GlassCard {
                HStack(alignment: .top, spacing: 12) {
                    TeenIconBadge(symbol: "square.and.arrow.up", size: 36)
                    T("Send your parent what Teen Mode is and what you're working on. You choose what to send, through your phone's own share sheet. HolySteps doesn't send anything and doesn't link your accounts.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            ShareLink(item: Self.message(plan: teen.youthPlan?.label)) {
                Label { T("Share").font(.hs(16, .semibold)) } icon: { Image(systemName: "square.and.arrow.up") }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(GoldSatin(shape: Capsule())).foregroundStyle(HS.onGold)
            }
            T("Your cycle, journal and prayers are never in what you share.").font(.hs(12)).foregroundStyle(HS.textMuted)
        }
    }

    /// What goes in the share (pure, tested): no cycle, journal, prayers, location or name.
    static func message(plan: String?) -> String {
        var s = tr("I'm using HolySteps in Teen Mode: Bible, prayer, walks and topics picked for teens. It has no chat, no groups, no ads and no location sharing, and my health notes stay on my phone.")
        if let plan, !plan.isEmpty { s += " " + tr("I'm doing a plan with my youth group: \(plan).") }
        s += " " + ShareLinks.text(.app)
        return s
    }
}

// MARK: - Turning 18 (TEEN-CONTRACT §2.2; nothing adult switches on by itself)

struct TeenTurned18View: View {
    @State private var month: Int?
    @State private var year: Int?
    @State private var busy = false
    @State private var note: String?

    var body: some View {
        TeenScreen("teen_turned18", title: "I turned 18", spacing: 12) {
            GlassCard {
                HStack(alignment: .top, spacing: 12) {
                    TeenIconBadge(symbol: "gift", size: 36)
                    T("Enter your month and year of birth again. We use it for this one check and don't keep it. After that, adult features stay off until you turn each one on.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            AgeGatePickers(month: $month, year: $year)
            GoldButton(title: busy ? "Checking…" : "Check") { Task { await check() } }
                .disabled(busy || month == nil || year == nil)
            if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }
        }
    }

    private func check() async {
        guard let m = month, let y = year else { return }
        busy = true; defer { busy = false }
        let r = await TeenServer.raise(year: y, month: m)
        month = nil; year = nil   // not kept
        switch r {
        case .adult: note = tr("You're all set. Adult features are off until you turn them on.")
        case .notYet: note = tr("Not quite yet. Try again after your 18th birthday month.")
        case .inconsistent: note = tr("That doesn't match what you entered before. Ask HolySteps support for help.")
        case .failed: note = tr("Couldn't connect. Try again in a moment.")
        }
    }
}
