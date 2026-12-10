import SwiftUI
import AVFoundation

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
                Image(systemName: "lock.shield").font(.scaled(36)).foregroundStyle(HS.gold)
                T("Not in Teen Mode").font(.hs(22, .semibold)).foregroundStyle(HS.text)
                T(line).font(.hs(15)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                Button { explainer = true } label: { T("What's in Teen Mode?").font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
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
            AppFeature(title: "For teens", symbol: "sparkles.rectangle.stack", words: "teen teens for you hub plan", target: .view { AnyView(TeenHubView()) }),
            AppFeature(title: "Grace for Teens", symbol: "sun.max", words: "grace teens devotional daily identity anxiety", target: .view { AnyView(TeenPackView(pack: TeenContent.gracePack)) }),
            AppFeature(title: "Walk & Pray", symbol: "figure.walk", words: "walk pray challenge seven days", target: .view { AnyView(TeenDaysView(pack: TeenContent.walkPrayPack)) }),
            AppFeature(title: "Phone Fast", symbol: "iphone.slash", words: "phone fast scroll sabbath screen time social", target: .view { AnyView(TeenDaysView(pack: TeenContent.phoneFastPack)) }),
            AppFeature(title: "School and sports seasons", symbol: "calendar", words: "school sports season finals tryouts game day", target: .view { AnyView(TeenSeasonsView()) }),
            AppFeature(title: "Exam Week Calm", symbol: "pencil.and.list.clipboard", words: "exam test finals study calm", target: .view { AnyView(TeenPackView(pack: TeenContent.examPack)) }),
            AppFeature(title: "Teen Sleep", symbol: "moon.stars", words: "sleep bedtime rest wind down", target: .view { AnyView(TeenPackView(pack: TeenContent.sleepPack)) }),
            AppFeature(title: "Youth group code", symbol: "qrcode", words: "youth group code leader plan join", target: .view { AnyView(TeenYouthCodeView()) }),
            AppFeature(title: "Teen Body & Mind", symbol: "figure.mind.and.body", words: "puberty body mind period first image school stress sleep friends", target: .view { AnyView(TeenBodyMindView()) }),
            AppFeature(title: "Family plan for teens", symbol: "person.3", words: "family plan seat parent code ask buy", target: .view { AnyView(TeenFamilySeatView()) }),
            AppFeature(title: "Share with a parent", symbol: "square.and.arrow.up", words: "parent share mom dad guardian", target: .view { AnyView(TeenShareWithParentView()) }),
            AppFeature(title: "Teen sermon topics", symbol: "mic", words: "sermon topics teen identity friendship", target: .view { AnyView(TeenSermonTopicsView()) }),
            AppFeature(title: "What's in Teen Mode?", symbol: "lock.shield", words: "teen mode privacy what help", target: .view { AnyView(TeenModeExplainerView()) }),
        ]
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

private struct ReviewBadge: View {
    let id: String
    var body: some View {
        Label { D(TeenServer.reviewLine(for: id)).font(.hs(11)) } icon: { Image(systemName: "stethoscope") }
            .foregroundStyle(HS.textMuted)
    }
}

/// "Part of the Faith plan. Ask a parent." Teens buy only in the App Store, where Ask to Buy sends the request to a parent.
private struct TeenLockedRow: View {
    let plan: Plan?
    @State private var plans = false
    var body: some View {
        Button { plans = true } label: {
            HStack {
                Image(systemName: "lock").foregroundStyle(HS.textMuted)
                D(tr("Part of the \(plan?.name ?? "Faith") plan. Ask a parent.")).font(.hs(13)).foregroundStyle(HS.textMuted)
                Spacer()
            }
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

struct TeenHomeCard: View {
    @ObservedObject private var teen = TeenStore.shared
    var body: some View {
        NavigationLink { TeenHubView() } label: {
            GlassCard(warm: true) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        T("For you").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        if !teen.streakHidden && teen.streak > 0 {
                            D(tr("\(teen.streak) days")).font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                        }
                    }
                    if teen.doneToday {
                        T("You're done for today.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    } else {
                        T("Today's devotional, a walk to pray on, and your seasons.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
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
    @AppStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue

    var body: some View {
        ZStack {
            HSBackground().appScreen("teen_hub")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenTitle(text: "For you")
                    streakCard
                    if let p = teen.youthPlan {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("Your group's plan").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                                D(tr(p.label ?? "Youth group")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                if let w = p.welcome, !w.isEmpty { D(w).font(.hs(14)).foregroundStyle(HS.textSecondary) }
                                NavigationLink { TeenPackView(pack: TeenYouthCodeView.pack(for: p.plan)) } label: {
                                    T("Open the plan").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                                }
                            }
                        }
                    }
                    row("Grace for Teens", "sun.max", "A short devotional each day.") { TeenPackView(pack: TeenContent.gracePack) }
                    if store.gender == "female" {
                        row("My Cycle", "arrow.triangle.2.circlepath", "Your period, your symptoms, and what's normal.") { CycleLockGate { TeenCycleView() } }
                    }
                    row("Teen Body & Mind", "figure.mind.and.body", "Puberty, your first period, body image, school stress and sleep.") { TeenBodyMindView() }
                    row("Walk & Pray", "figure.walk", "Seven days: walk, and pray for one thing each day.") { TeenDaysView(pack: TeenContent.walkPrayPack) }
                    row("Phone Fast", "iphone.slash", "Take your evenings back, three days free.") { TeenDaysView(pack: TeenContent.phoneFastPack) }
                    row("School and sports seasons", "calendar", "First week of school, finals, tryouts and game day.") { TeenSeasonsView() }
                    row("Exam Week Calm", "pencil.and.list.clipboard", "Calm before a test, in three minutes.") { TeenPackView(pack: TeenContent.examPack) }
                    row("Teen Sleep", "moon.stars", "Wind down and rest.") { TeenPackView(pack: TeenContent.sleepPack) }
                    row("Teen sermon topics", "mic", "Identity, friendships, pressure and purpose.") { TeenSermonTopicsView() }
                    row("Youth group code", "qrcode", "Got a code from your youth group? Enter it here.") { TeenYouthCodeView() }
                    row("Family plan for teens", "person.3", "Your parent's Family plan can include you.") { TeenFamilySeatView() }
                    row("Share with a parent", "square.and.arrow.up", "Send your parent what Teen Mode is.") { TeenShareWithParentView() }
                    row("What's in Teen Mode?", "lock.shield", "What you get and how it stays private.") { TeenModeExplainerView() }
                    row("I turned 18", "gift", "Choose adult features when you're ready.") { TeenTurned18View() }
                }
                .padding(20)
            }
        }
    }

    private var streakCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                if teen.doneToday {
                    T("You're done for today.").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                    T("Nothing else to do. See you tomorrow.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                } else {
                    T("One thing today").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                    T("A devotional, a walk or a chapter. Then you're done.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                }
                if !teen.streakHidden {
                    D(tr("Days you showed up: \(teen.streak)")).font(.hs(13)).foregroundStyle(HS.gold)
                    T("Missed a day? Grace covers it. Nothing to buy, nothing lost.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                Toggle(isOn: Binding(get: { teen.streakHidden }, set: { teen.setStreakHidden($0) })) {
                    T("Hide my day count").font(.hs(13)).foregroundStyle(HS.textSecondary)
                }.tint(HS.goldButton)
            }
        }
    }

    private func row<Dest: View>(_ title: String, _ symbol: String, _ sub: String, @ViewBuilder _ dest: @escaping () -> Dest) -> some View {
        NavigationLink { dest() } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(HS.gold).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T(sub).font(.hs(12)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Teen Mode explainer (legal drafts §2)

struct TeenModeExplainerView: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        HSSheet(title: tr("Teen Mode")) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("Made for ages 13–17. Private by design.").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                    section("What you get", [
                        "Bible, reading plans, devotionals, prayer and teen sermons",
                        "Walks, steps, workouts and Form Coach",
                        "My Cycle: log your period and symptoms, learn what's normal, and get tips for cramps and PMS",
                        "Teen Body & Mind: puberty, your first period, body image, school stress, sleep and friendships",
                        "Sleep sounds, music and calm breathing"])
                    section("How we keep it private", [
                        "Your cycle, journal and health notes stay on this phone. We never see them.",
                        "No ads. We don't sell or share your information.",
                        "You don't need an account, an email or a profile.",
                        "Nobody can find you, message you or see your activity."])
                    section("What's not in Teen Mode", [
                        "Groups, the Testimony & Prayer Wall, leagues, live rooms and duels",
                        "AI chat",
                        "Sharing your location",
                        "Adult topics like pregnancy, fertility and menopause",
                        "Buying on our website (plans are available only through the App Store or Google Play, with a parent's OK)"])
                    T("Need help?").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    T("Talk to a parent, a trusted adult, a school nurse or your doctor. If you're ever in danger, contact local emergency services.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    T("When you turn 18, you can choose which adult features to turn on. Nothing changes until you choose.")
                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
    }

    private func section(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
            ForEach(lines, id: \.self) { l in
                HStack(alignment: .top, spacing: 8) { Text("•").foregroundStyle(HS.textMuted); T(l).font(.hs(14)).foregroundStyle(HS.textSecondary) }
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
                T(TeenHelp.crisisTitle).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                T(TeenHelp.crisis).font(.hs(13)).foregroundStyle(HS.textSecondary)
                T(TeenHelp.crisisDanger).font(.hs(13)).foregroundStyle(HS.textSecondary)
                T(TeenHelp.crisisTeen).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                Button { openURL(TeenHelp.directory) } label: { D("findahelpline.com").font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                    .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - My Cycle for teens (Ready, feature F1)

/// The teen cycle tracker: period days and flow, cramps, mood, energy, sleep, skin and headaches, an honest range once
/// there are two periods, and the "when to talk to a parent or doctor" list. No fertile window, ovulation day, sex log,
/// pregnancy tools or temperature charting, ever. Everything stays on this phone (left out of HolySteps' backup too).
struct TeenCycleView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var teen = TeenStore.shared
    @ObservedObject private var log = CycleLog.shared
    @State private var picking = false
    @State private var startDate = Date()

    static let symptoms = ["😣 Cramps", "😴 Tired", "✨ Energetic", "🌊 Bloating", "🤕 Headache", "😢 Low mood", "😰 Anxious",
                           "😊 Happy", "😤 Irritable", "🌙 Poor sleep", "💧 Acne", "🔙 Back pain"]

    var body: some View {
        ZStack {
            HSBackground().appScreen("cycle")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenTitle(text: "My Cycle")
                    if store.periodStarts.isEmpty && teen.noFirstPeriodYet { readyCard } else { trackerCard }
                    if !store.periodStarts.isEmpty || !teen.noFirstPeriodYet { symptomsCard }
                    rangeCard
                    NavigationLink { TeenBodyMindView() } label: {
                        GlassCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    T("Teen Body & Mind").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                    T("Your first period, cramps, PMS, products, and what's normal.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                }
                                Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                            }
                        }
                    }.buttonStyle(.plain)
                    redFlags
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("Stays on this phone").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            T("Your cycle is never sent to HolySteps and isn't in HolySteps' backup. You can lock it with Face ID in Profile.")
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                            T(TeenHelp.pregnancy).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $picking) {
            NavigationStack {
                Form { DatePicker(tr("First day"), selection: $startDate, in: ...Date(), displayedComponents: .date) }
                    .navigationTitle(tr("Log a period"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(tr("Save")) { store.logPeriodStart(startDate); teen.setNoFirstPeriod(false); picking = false } }
                        ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { picking = false } }
                    }
            }.presentationDetents([.medium])
        }
    }

    private var readyCard: some View {
        GlassCard(warm: true) {
            VStack(alignment: .leading, spacing: 10) {
                T("Ready for your first period").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                T("Most people get their first period between 12 and 13, and almost everyone by 15. Here's what to expect and what to keep in your school bag.")
                    .font(.hs(14)).foregroundStyle(HS.textSecondary)
                NavigationLink { TeenBodyMindView() } label: { T("Read the guide").font(.hs(15, .semibold)).foregroundStyle(HS.gold) }
                GoldButton(title: "Log my first period") { startDate = Date(); picking = true }
                Button { teen.setNoFirstPeriod(false) } label: { T("I've had my period before").font(.hs(13)).foregroundStyle(HS.textMuted) }
                    .buttonStyle(.plain)
            }
        }
    }

    private var trackerCard: some View {
        GlassCard(warm: true) {
            VStack(alignment: .leading, spacing: 10) {
                if store.cycle.isOnPeriod() {
                    T("On your period").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                } else if let last = store.periodStarts.max() {
                    D(tr("Day \(max(1, (Calendar.current.dateComponents([.day], from: last, to: Date()).day ?? 0) + 1)) since your last period started"))
                        .font(.hs(18, .semibold)).foregroundStyle(HS.text)
                } else {
                    T("Log your period").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                }
                T("Flow today").font(.hs(13, .semibold)).foregroundStyle(HS.textSecondary)
                HStack(spacing: 8) {
                    ForEach(["Spotting", "Light", "Medium", "Heavy"], id: \.self) { f in
                        let on = log.flow[AppStore.dayKey()] == f
                        Button {
                            log.setFlow(f)
                            store.setPeriodFlow(f.lowercased(), on: Date())
                        } label: {
                            T(f).font(.hs(13, on ? .semibold : .regular)).foregroundStyle(on ? HS.onGold : HS.text)
                                .padding(.vertical, 8).padding(.horizontal, 10)
                                .background(Capsule().fill(on ? HS.goldButton : HS.cardFill))
                        }.buttonStyle(.plain)
                    }
                }
                Button { startDate = Date(); picking = true } label: { T("Log a period that started earlier").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                    .buttonStyle(.plain)
                if store.periodStarts.isEmpty {
                    Button { teen.setNoFirstPeriod(true) } label: { T("I haven't had my first period yet").font(.hs(13)).foregroundStyle(HS.textMuted) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private var symptomsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("How you feel today").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110))], alignment: .leading, spacing: 8) {
                    ForEach(Self.symptoms, id: \.self) { s in
                        let on = log.today.contains(s)
                        Button { log.toggle(s) } label: {
                            T(s).font(.hs(13)).foregroundStyle(on ? HS.onGold : HS.text).lineLimit(1)
                                .padding(.vertical, 7).padding(.horizontal, 10).frame(maxWidth: .infinity)
                                .background(Capsule().fill(on ? HS.goldButton : HS.cardFill))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// No prediction until two periods are logged; then an honest range, never a single day.
    private var rangeCard: some View {
        let range = TeenCycleRange.next(starts: store.periodStarts)
        return GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Your next period").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                if let r = range {
                    D(tr("Could start between \(r.from.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale))) and \(r.to.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale))).")).font(.hs(14)).foregroundStyle(HS.textSecondary)
                } else {
                    T("Log two periods and HolySteps will show a range.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                }
                T("In the first years after your first period, cycles are often irregular, and that's normal. Most teen cycles are 21 to 45 days.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }

    private var redFlags: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("When to talk to a parent or doctor").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                ForEach(TeenCycleRange.redFlags, id: \.self) { f in
                    HStack(alignment: .top, spacing: 8) { Text("•").foregroundStyle(HS.textMuted); T(f).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }
                T("Tell a parent or trusted adult, a school nurse or your doctor.").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                T(TeenHelp.danger).font(.hs(12)).foregroundStyle(HS.textMuted)
                ReviewBadge(id: "when_to_talk")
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
        let pack = TeenContent.cards()
        ZStack {
            HSBackground().appScreen("teen_body_mind")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ScreenTitle(text: "Teen Body & Mind")
                    if let pack {
                        if let about = pack.about { D(about).font(.hs(14)).foregroundStyle(HS.textSecondary) }
                        ForEach(sections(pack), id: \.self) { sec in
                            T(TeenContent.sectionTitle(sec)).font(.hs(13, .semibold)).foregroundStyle(HS.gold).padding(.top, 4)
                            ForEach(pack.cards.filter { $0.section == sec }) { c in
                                Button { openCard = c } label: {
                                    HStack {
                                        D(c.title).font(.hs(15)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                                        Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                                    }
                                    .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                                }.buttonStyle(.plain)
                            }
                        }
                    } else {
                        T("The guide is on its way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted)
                    }
                    NavigationLink { TeenPackView(pack: TeenContent.bodyImagePack) } label: { packRow("Made on Purpose: Body Image") }.buttonStyle(.plain)
                    NavigationLink { TeenPackView(pack: TeenContent.examPack) } label: { packRow("Exam Week Calm") }.buttonStyle(.plain)
                    NavigationLink { TeenPackView(pack: TeenContent.sleepPack) } label: { packRow("Teen Sleep") }.buttonStyle(.plain)
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T(TeenHelp.talk).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            T(TeenHelp.danger).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    TeenCrisisCard()
                }
                .padding(20)
            }
        }
        .sheet(item: $openCard) { c in
            HSSheet(title: c.title) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(TeenContent.paragraphs(c.body), id: \.self) { p in D(p).font(.hs(15)).foregroundStyle(HS.text) }
                        if let src = c.sources, !src.isEmpty {
                            T("Sources").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted)
                            ForEach(src, id: \.self) { D($0).font(.hs(11)).foregroundStyle(HS.textMuted) }
                        }
                        ReviewBadge(id: c.id)
                    }.padding(20)
                }
            }
        }
    }

    private func sections(_ p: TeenContent.CardPack) -> [String] {
        var seen: [String] = p.sections ?? []
        for c in p.cards where !seen.contains(c.section) { seen.append(c.section) }
        return seen
    }

    private func packRow(_ title: String) -> some View {
        HStack {
            T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
            Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
        }
        .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
    }
}

// MARK: - Narrated packs (Grace for Teens, seasons, Exam Week, Teen Sleep, Body Image)

struct TeenPackView: View {
    let pack: String
    @ObservedObject private var account = AccountStore.shared
    var body: some View {
        let p = TeenContent.narrated(pack)
        ZStack {
            HSBackground().appScreen("teen_pack")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: p?.title ?? "For you")
                    if let about = p?.about { D(about).font(.hs(13)).foregroundStyle(HS.textMuted) }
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
                .padding(20)
            }
        }
    }

    private func sessionRow(_ s: TeenContent.Session, open: Bool) -> some View {
        HStack(spacing: 12) {
            D(s.day.map { String($0) } ?? "•").font(.hs(15, .semibold)).foregroundStyle(HS.gold).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                D(s.title).font(.hs(15, .semibold)).foregroundStyle(open ? HS.text : HS.textMuted)
                D(tr("\(s.minutes) min") + (s.subtitle.map { " · " + $0 } ?? "")).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer()
            if open { Image(systemName: "chevron.right").foregroundStyle(HS.textMuted) }
        }
        .padding(12).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
    }
}

/// One session: read it, or have the phone read it aloud (on-device voice, nothing streamed). Ends with "You're done
/// for today" and suggests nothing more (no autoplay of the next one).
struct TeenSessionView: View {
    let session: TeenContent.Session
    @StateObject private var reader = TeenReader()
    @ObservedObject private var teen = TeenStore.shared
    @State private var finished = false
    @State private var listening = false

    var body: some View {
        ZStack {
            HSBackground().appScreen("teen_session")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    D(session.title).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                    if let v = session.verses, !v.isEmpty { D(v.joined(separator: " · ")).font(.hs(13)).foregroundStyle(HS.gold) }
                    if session.review != nil { ReviewBadge(id: session.id) }
                    // Grace's recording (TEEN-CONTRACT §6): the Sanctuary player, pack "j_<item id>", af_heart in English and
                    // es_heart in Spanish, lines cut and keyed as for the Bible studies. Access was checked before this page.
                    if TeenNarration.isNarrated(session.id) {
                        Button { reader.stop(); listening = true } label: {
                            Label { T("Listen with Grace").font(.hs(15, .semibold)) } icon: { Image(systemName: "headphones") }
                                .foregroundStyle(HS.gold)
                        }.buttonStyle(.plain)
                    }
                    Button { reader.toggle(session.script) } label: {
                        Label { T(reader.speaking ? "Stop reading" : "Read it to me").font(.hs(14, .semibold)) } icon: {
                            Image(systemName: reader.speaking ? "stop.circle" : "play.circle")
                        }.foregroundStyle(HS.gold)
                    }.buttonStyle(.plain)
                    ForEach(TeenContent.paragraphs(session.script), id: \.self) { p in D(p).font(.hs(16)).foregroundStyle(HS.text) }
                    if finished || teen.doneToday {
                        GlassCard { T("That's today's. You're done.").font(.hs(16, .semibold)).foregroundStyle(HS.text) }
                    } else {
                        GoldButton(title: "Done for today") {
                            if let d = session.day, session.id.hasPrefix("teen_dev") { teen.finishedGrace(day: d) } else { teen.markDone() }
                            finished = true
                        }
                    }
                }
                .padding(20)
            }
        }
        .onDisappear { reader.stop() }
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

/// Reads text with the phone's own voice (AVSpeechSynthesizer): offline, nothing sent.
@MainActor
final class TeenReader: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var speaking = false
    private let synth = AVSpeechSynthesizer()
    override init() { super.init(); synth.delegate = self }
    func toggle(_ text: String) {
        if speaking { stop(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        let u = AVSpeechUtterance(string: TeenContent.spoken(text))
        u.voice = AVSpeechSynthesisVoice(language: I18n.shared.speechLanguage)
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synth.speak(u)
        speaking = true
    }
    func stop() { synth.stopSpeaking(at: .immediate); speaking = false }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) { Task { @MainActor in self.speaking = false } }
}

// MARK: - Day packs (Walk & Pray, Phone Fast)

struct TeenDaysView: View {
    let pack: String
    @ObservedObject private var teen = TeenStore.shared
    @AppStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue
    @State private var walking = false
    @State private var shareImage: Image?

    var body: some View {
        let p = TeenContent.days(pack)
        let isWalk = pack == TeenContent.walkPrayPack
        let faithOff = fitnessFaith == FitnessFaith.off.rawValue
        ZStack {
            HSBackground().appScreen(isWalk ? "teen_walk_pray" : "teen_phone_fast")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: isWalk ? (faithOff ? "Walk challenge" : "Walk & Pray") : "Phone Fast")
                    if let about = p?.about, !(isWalk && faithOff) { D(about).font(.hs(13)).foregroundStyle(HS.textMuted) }
                    if isWalk {
                        GoldButton(title: "Start a walk") { walking = true }
                        if let img = shareImage {
                            ShareLink(item: img, preview: SharePreview(tr("My walk"), image: img)) {
                                Label { T("Share my walk card").font(.hs(14, .semibold)) } icon: { Image(systemName: "square.and.arrow.up") }
                                    .foregroundStyle(HS.gold)
                            }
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
                .padding(20)
            }
        }
        .sheet(isPresented: $walking) { NavigationStack { WalkSetupView(prayer: !faithOff) } }
        .task(id: teen.walkPrayDays.count) { if isWalk { shareImage = TeenWalkCard.render(faith: !faithOff) } }
    }

    private var fastPicker: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Pick your fast").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                ForEach(["One social app", "No phone after 9 pm", "One evening a week"], id: \.self) { k in
                    Button { teen.startFast(k) } label: {
                        HStack {
                            Image(systemName: teen.fastKind == k ? "largecircle.fill.circle" : "circle").foregroundStyle(HS.gold)
                            T(k).font(.hs(14)).foregroundStyle(HS.text)
                        }
                    }.buttonStyle(.plain)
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
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                D(tr("Day \(d.day)") + " · " + d.title).font(.hs(15, .semibold)).foregroundStyle(open ? HS.text : HS.textMuted)
                if open {
                    if let w = d.walk { D(w).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    if let c = d.challenge { D(c).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    // Faith in Fitness Off: the walk only, with no prayer, verse or prompts that pray.
                    if !(isWalk && faithOff) {
                        if let v = d.verse { D(tr(v)).font(.hs(13)).foregroundStyle(HS.gold) }
                        ForEach(d.prompts, id: \.self) { p in D(p.text).font(.hs(14)).foregroundStyle(p.isFaith ? HS.textSecondary : HS.text) }
                    }
                    let done = (isWalk ? teen.walkPrayDays : teen.fastDays).contains(AppStore.dayKey())
                    if !done {
                        Button { if isWalk { teen.walkedAndPrayed() } else { teen.keptFast() } } label: {
                            T(isWalk ? "I did today's walk" : "I kept my fast today").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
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
    @AppStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue
    var body: some View {
        ZStack {
            HSBackground().appScreen("teen_seasons")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: "School and sports seasons")
                    // Sports seasons are faith content: hidden when Faith in Fitness is Off.
                    ForEach(TeenContent.seasonPacks.filter { fitnessFaith != FitnessFaith.off.rawValue || !TeenContent.faithFitnessPacks.contains($0) }, id: \.self) { name in
                        NavigationLink { TeenPackView(pack: name) } label: {
                            HStack {
                                D(TeenContent.narrated(name)?.title ?? tr("Coming soon")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                Spacer(); Image(systemName: "chevron.right").foregroundStyle(HS.textMuted)
                            }
                            .padding(14).background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                        }.buttonStyle(.plain)
                    }
                    T("Check with your coach or doctor before a new training plan.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
        }
    }
}

// MARK: - Teen sermon topics

struct TeenSermonTopicsView: View {
    var body: some View {
        let p = TeenContent.topics()
        ZStack {
            HSBackground().appScreen("teen_sermons")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: p?.title ?? "Teen sermon topics")
                    ForEach(p?.topics ?? []) { t in
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                D(t.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                ForEach(t.summary ?? [], id: \.self) { D($0).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                                if let v = t.key_verses, !v.isEmpty { D(v.joined(separator: " · ")).font(.hs(12)).foregroundStyle(HS.gold) }
                                ForEach(t.takeaways ?? [], id: \.self) { D("• " + $0).font(.hs(13)).foregroundStyle(HS.text) }
                            }
                        }
                    }
                    if p == nil { T("Teen sermons are on their way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted) }
                }
                .padding(20)
            }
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
        ZStack {
            HSBackground().appScreen("teen_youth_code")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: "Youth group code")
                    T("Your youth leader can give you a code for a plan. You'll get the same plan and start day as your group. Your leader never sees your name or your progress.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    TextField(tr("YG-XXXX-XXXX"), text: $code)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    GoldButton(title: busy ? "Checking…" : "Join the plan") { Task { await redeem() } }
                        .disabled(busy || TeenServer.normalizeYouthCode(code).isEmpty)
                    if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }
                    if let p = teen.youthPlan {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                D(tr(p.label ?? "Youth group")).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                if let w = p.welcome, !w.isEmpty { D(w).font(.hs(14)).foregroundStyle(HS.textSecondary) }
                                D(tr("Starts \(p.start)")).font(.hs(12)).foregroundStyle(HS.textMuted)
                                NavigationLink { TeenPackView(pack: Self.pack(for: p.plan)) } label: { T("Open the plan").font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                                Button { teen.setYouthPlan(nil) } label: { T("Leave this plan").font(.hs(12)).foregroundStyle(HS.textMuted) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(20)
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
        case .notFound: note = tr("That code didn't work. Check it with your leader.")
        case .failed: note = tr("Couldn't connect. Try again in a moment.")
        }
    }
}

// MARK: - Family plan teen seat (P1) and the Phase 2 Parent Companion placeholder

struct TeenFamilySeatView: View {
    @State private var code = ""
    @State private var busy = false
    @State private var note: String?
    @State private var plans = false

    var body: some View {
        ZStack {
            HSBackground().appScreen("teen_family")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: "Family plan for teens")
                    T("The Family plan covers up to 6 people, teens included. If your parent has it through Apple Family Sharing, it switches on here by itself.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    GoldButton(title: "Ask a parent in the App Store") { plans = true }
                    T("Buying is only through the App Store. With Ask to Buy, your parent gets the request and decides.")
                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                    T("Got a Family code from your parent?").font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.top, 6)
                    TextField(tr("Family code"), text: $code)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                    GoldButton(title: busy ? "Checking…" : "Use the code") { Task { await redeem() } }
                        .disabled(busy || code.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }
                    if TeenProfile.parentCompanionEnabled { ParentCompanionPlaceholder() }
                }
                .padding(20)
            }
        }
        .sheet(isPresented: $plans) { PlansView(feature: .devotionalPlans) }
    }

    private func redeem() async {
        busy = true; note = nil
        defer { busy = false }
        switch await TeenServer.redeemFamilySeat(code) {
        case .applied: note = tr("You're on the Family plan.")
        case .refused(let why): note = tr(why)
        case .failed: note = tr("Couldn't connect. Try again in a moment.")
        }
    }
}

/// Phase 2 (a verified parent linked to the teen) is off until a lawyer signs off: TeenProfile.parentCompanionEnabled
/// is false, so this never shows in Phase 1.
struct ParentCompanionPlaceholder: View {
    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Parent Companion").font(.hs(15, .semibold)).foregroundStyle(HS.text)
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
        ZStack {
            HSBackground().appScreen("teen_share_parent")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: "Share with a parent")
                    T("Send your parent what Teen Mode is and what you're working on. You choose what to send, through your phone's own share sheet. HolySteps doesn't send anything and doesn't link your accounts.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    ShareLink(item: Self.message(plan: teen.youthPlan?.label)) {
                        Label { T("Share").font(.hs(16, .semibold)) } icon: { Image(systemName: "square.and.arrow.up") }
                            .frame(maxWidth: .infinity).padding(14)
                            .background(Capsule().fill(HS.goldButton)).foregroundStyle(HS.onGold)
                    }
                    T("Your cycle, journal and prayers are never in what you share.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                .padding(20)
            }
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
        ZStack {
            HSBackground().appScreen("teen_turned18")
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ScreenTitle(text: "I turned 18")
                    T("Enter your month and year of birth again. We use it for this one check and don't keep it. After that, adult features stay off until you turn each one on.")
                        .font(.hs(14)).foregroundStyle(HS.textSecondary)
                    AgeGatePickers(month: $month, year: $year)
                    GoldButton(title: busy ? "Checking…" : "Check") { Task { await check() } }
                        .disabled(busy || month == nil || year == nil)
                    if let note { D(note).font(.hs(13)).foregroundStyle(HS.peach) }
                }
                .padding(20)
            }
        }
    }

    private func check() async {
        guard let m = month, let y = year else { return }
        busy = true; defer { busy = false }
        let r = await TeenServer.raise(birthYear: y, birthMonth: m)
        month = nil; year = nil   // not kept
        switch r {
        case .adult: note = tr("You're all set. Adult features are off until you turn them on.")
        case .notYet: note = tr("Not quite yet. Try again after your 18th birthday month.")
        case .inconsistent: note = tr("That doesn't match what you entered before. Ask HolySteps support for help.")
        case .failed: note = tr("Couldn't connect. Try again in a moment.")
        }
    }
}
