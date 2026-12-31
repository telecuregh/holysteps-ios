import SwiftUI
import UIKit
import AVFoundation

/// Home, as one scroll (the clarity plan): the greeting with the avatar, search and theme switch; the "Right now" pick
/// and first-week steps; today's rings; today's verse; four big tiles (Faith, Fitness, Wellness or Cycle,
/// Sleep); "This week" from day 7; and safety help at the bottom. Everything longer lives on the tabs.
/// "Show everything" on the night Home, for this run of the app.
@MainActor final class NightChoice: ObservableObject {
    static let shared = NightChoice()
    @Published var night = ""
}

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var appearance: Appearance
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var week = FirstWeek.shared
    /// The first-week path is the free week's: it shows only while the free week is on.
    @ObservedObject private var account = AccountStore.shared
    @ObservedObject private var sermons = SermonWeek.shared
    @ObservedObject private var log = ActivityLog.shared
    @ObservedObject private var router = TabRouter.shared
    @ObservedObject private var devState = DevotionalState.shared
    @ObservedObject private var checkIns = CheckInStore.shared
    @ObservedObject private var learning = Learning.shared
    @SealedStorage("cycleGoal") private var cycleGoal = "WELLNESS"
    @SealedStorage(OutcomeJourneys.doneKey) private var outcomeDoneRaw = ""
    @SealedStorage(OutcomeJourneys.startedKey) private var outcomeStartedRaw = ""
    @State private var learned: Learning.Analysis?
    /// The feelings' order for this visit (Living Home): decided once when Home opens, so it never jumps while in view.
    @State private var feelingOrder: [String] = []
    @SealedStorage("homeLayout.faith") private var faithLayout = ""
    @SealedStorage("homeLayout.wellness") private var wellnessLayout = ""
    private var homeBlocks: [HomeBlock] {
        HomeBlock.read(ContentMode.isFaith ? faithLayout : wellnessLayout, faith: ContentMode.isFaith)
    }
    @State private var moreToday = false
    @State private var visionPinned = VisionPin.enabled
    @State private var shortcutKeys: [String] = []
    @State private var showScan = false
    @State private var scanned: String?
    @State private var showDailyCoach = false
    @State private var showCheckIn = false
    @State private var showSearch = false
    @State private var showVerseImage = false
    @State private var showNotifications = false
    @ObservedObject private var inbox = NotificationInbox.shared
    @State private var route: HomeRoute?
    /// Today's verse in the Bible translation she chose (when it's on this phone): ref → (text, translation id).
    @State private var verseInTranslation: (ref: String, text: String, id: String)?
    @State private var playing: Sermon?
    @ObservedObject private var nightResume = NightResume.shared
    @State private var showGoal = false
    @Environment(\.openURL) private var openURL
    @State private var clock = Date()
    /// "Show everything" at night (Android's showAllAtNight): kept as the night it was tapped on, so it survives the
    /// Home view being rebuilt (tab switches, the minute timer, a language or look change) and ends with the night.
    @SealedStorage("homeShowAllNight") private var showAllNightKey = ""
    /// Set by the button itself, so the full Home appears on the same tap even before the saved night is read back.
    @State private var showAllTapped = false
    /// The same choice held outside the view, so it also survives Home's own state being rebuilt on the tap.
    @ObservedObject private var nightChoice = NightChoice.shared
    private var showAllAtNight: Bool {
        showAllTapped || showAllNightKey == Self.nightKey(clock) || nightChoice.night == Self.nightKey(clock)
    }
    /// The night a moment belongs to: after midnight counts as the evening before (9 PM–5 AM is one night).
    static func nightKey(_ d: Date) -> String {
        let c = Calendar.current
        let day = c.component(.hour, from: d) < 5 ? (c.date(byAdding: .day, value: -1, to: d) ?? d) : d
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: day)
    }

    enum HomeRoute: Hashable, Identifiable {
        case sleep, recap, prayer, journal, quiz, calmCheck, walk, memory, devotional, sanctuary, faithCoach, circles, season(String), bible(String?, Int?, Int?)
        case feature(String), aboutYou, yearReview, dailyTruth
        var id: String { "\(self)" }
    }

    /// The activity timeline's name for a screen Home opens (AppTelemetry masks the health ones; features go by title).
    static func screenName(_ r: HomeRoute) -> String {
        switch r {
        case .sleep: return "sleep"
        case .recap: return "your_week"
        case .prayer: return "prayer_list"
        case .journal: return "prayer"
        case .quiz: return "quiz"
        case .calmCheck: return "calm_check"
        case .walk, .season: return "walk"
        case .memory: return "verse_memory"
        case .devotional: return "devotionals"
        case .sanctuary: return "sanctuary"
        case .faithCoach: return "faith"
        case .circles: return "circles"
        case .bible: return "bible_reader"
        case .feature(let title): return AppTelemetry.titles[title] ?? title
        case .aboutYou: return "about_you"
        case .yearReview: return "year_review"
        case .dailyTruth: return "daily_truth"
        }
    }

    private var male: Bool { store.gender == "male" }
    private var name: String { store.name.isEmpty ? tr(ContentMode.isFaith && ["male", "female"].contains(store.gender) ? (male ? "Brother" : "Sister") : "Friend") : store.name }
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 12 ? "Good morning, {0}" : (h < 17 ? "Good afternoon, {0}" : "Good evening, {0}")
        return tr(part).replacingOccurrences(of: "{0}", with: name)
    }

    var body: some View {
        // Teen Mode has its own Home (TeenHomeView, the owner's Dec 10 design): no adult cards, no night screen.
        Group {
            if TeenProfile.isTeen { TeenHomeView() }
            else { adultHome }
        }
        .safeAreaInset(edge: .top, spacing: 0) { RestoreRetryBar() }
    }

    private var adultHome: some View {
        ZStack {
            dashboard
            // 9 PM to 5 AM: a calming screen over the full dashboard (Android's Habits.Window.NIGHT / NightHome).
            // It sits outside the dashboard's navigation stack: inside it, the stack didn't redraw its root when
            // "Show everything" was tapped, so the night screen stayed. Its screens open from the dashboard's covers.
            if isNightNow && !showAllAtNight {
                nightHome
                    .ignoresSafeArea(edges: .top)
                    .background(HSBackground())
                    .transition(.opacity)
            }
        }
    }

    private var dashboard: some View {
        NavigationStack {
            Group {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // Only what this person does: the one thing for right now, what they usually do about now, today's
                        // four steps, the shortcuts they use most, and today's verse. Everything else lives on the tabs.
                        // Living Home: today's tailoring variables and four steps, gathered once per drawing.
                        let live = living()
                        if appearance.mode == .dark {
                            signatureHome(live.today, target: live.target)
                        } else {
                            hero(live.today)
                        }
                        EditHomeButton(faith: ContentMode.isFaith)
                        ForEach(homeBlocks) { block in
                            homeBlock(block, live: live)
                        }
                        // Only an install from before the age gate, and only until its age group is answered (non-blocking).
                        AgeCatchUpCard()
                        if activeOutcomeJourney != nil { outcomeJourneyCard.padding(.horizontal, 16) }
                        Button { moreToday.toggle() } label: {
                            HStack {
                                T(moreToday ? "Show less" : "More for today")
                                Image(systemName: moreToday ? "chevron.up" : "chevron.down")
                            }.frame(maxWidth: .infinity, minHeight: 44)
                        }.foregroundStyle(HS.gold)
                        .accessibilityIdentifier("home-more-today")
                        .accessibilityLabel(Text(tr(moreToday ? "Show less" : "More for today")))
                        if moreToday {
                            if appearance.mode == .dark { optionalDetails(live.today, target: live.target) }
                            DailyTruthHomeCard(onOpen: { route = .dailyTruth }, onAction: performTruthAction)
                                .padding(.horizontal, 16)
                            // Home follows the day (HomeOrder, same as Android): what fits this part of the day comes first,
                            // and as the day moves on the cards move with it. A new person's first week always leads; the week
                            // and the help footer always end it.
                            // At most three smart cards, the most useful first (Android's HomeRanking); the feelings question always shows.
                            let cards = smartCards
                            if cards.contains("firstWeek"), let day = week.step {
                                VStack(spacing: 12) {
                                    FirstWeekCard(day: day) { go(firstWeek: $0) }
                                    if day == 7 { FreeWeekPanel() }
                                }
                                .padding(.horizontal, 16)
                            }
                            // Day 6 of a new account's first week: what they used most and the plans that keep it.
                            WeekRecapCard().padding(.horizontal, 16)
                            // December 15 through January: the year in review (Android YearReviewHomeCard).
                            if YearReviewHomeCard.shows() { YearReviewHomeCard { route = .yearReview }.padding(.horizontal, 16) }
                            // The order is read from the minute timer's clock, so it changes when the hour's window does.
                            let order: [HomeOrder.Section] = HomeOrder.forHour(homeHour).filter {
                                $0 != .shortcuts && $0 != .verse && ($0 != .feeling || checkIns.today == nil)
                                    && $0 != .steps
                            }
                            ForEach(order, id: \.self) { section in
                                homeSection(section, live: live, cards: cards)
                            }
                            // Insights from this phone's own data (steps, sleep, cycle, patterns), each only with enough to say.
                            HomeInsights().padding(.horizontal, 16)
                        }
                        footer.padding(.horizontal, 16).padding(.bottom, 24)
                    }
                }
                .scrollIndicators(.hidden)
            }
            .ignoresSafeArea(edges: .top)
            .background(HSBackground())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear { visionPinned = VisionPin.enabled }
            .onReceive(NotificationCenter.default.publisher(for: VisionPin.changed)) { _ in visionPinned = VisionPin.enabled }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now in
                if Int(now.timeIntervalSince1970 / 300) != Int(clock.timeIntervalSince1970 / 300) {
                    learned = learning.analyze(store: store)
                }
                if !Calendar.current.isDate(now, equalTo: clock, toGranularity: .hour) {
                    shortcutKeys = learning.shortcuts(gender: store.gender)
                }
                clock = now
            }
            .onChange(of: isNightNow) { stillNight in if !stillNight { showAllNightKey = ""; showAllTapped = false; nightChoice.night = "" } }
            // Home's screens open full screen with their own navigation and a back button.
            .fullScreenCover(item: $route) { r in
                NavigationStack {
                    Group {
                        switch r {
                        case .sleep: SleepView()
                        case .recap: WeeklyRecapView()
                        case .prayer: PrayerListView()
                        case .journal: PrayerJournalView(section: 1)
                        case .quiz: BibleQuizView()
                        case .calmCheck: CalmCheckView()
                        case .walk: WalkSetupView()
                        case .memory: VerseMemoryView()
                        case .devotional: DevotionalView()
                        case .sanctuary: AudioPrayerView()
                        case .faithCoach: FaithCoachView()
                        case .circles: CirclesView()
                        case .season(let id): if let w = SeasonWalks.all.first(where: { $0.id == id }) { SeasonWalkView(walk: w) }
                        case .bible(let b, let c, let v): BibleReaderView(startBook: b, startCh: c, startVerse: v)
                        case .feature(let title):
                            if let f = AppFeature.all(gender: store.gender).first(where: { $0.title == title }), case .view(let make) = f.target { make() }
                        case .aboutYou: AboutYouView()
                        case .yearReview: YearReviewView()
                        case .dailyTruth: DailyTruthView(onAction: performTruthAction)
                        }
                    }
                    .onAppear { if case .feature(let title) = r { AppTelemetry.screen(title: title) } else { AppTelemetry.screen(Self.screenName(r)) } }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button { route = nil } label: { Image(systemName: "chevron.left").font(.scaled(17, weight: .semibold)) }
                                .accessibilityLabel(tr("Back"))
                        }
                    }
                }
                .environmentObject(store)
                .environmentObject(appearance)
                .environmentObject(I18n.shared)
            }
            .sheet(isPresented: $showSearch) { AppSearchView(isOpen: $showSearch) }
            .modifier(QRScanFlow(show: $showScan, scanned: $scanned))
            .sheet(isPresented: $showVerseImage) { VerseImageView(card: verseCardData) }
            .sheet(isPresented: $showNotifications) { NotificationsView() }
            .sheet(isPresented: $showGoal) { StepGoalSheet() }
            .sheet(isPresented: $showDailyCoach) { TrainingStudioView().environmentObject(store) }
            .sheet(isPresented: $showCheckIn) { CheckInSheet() }
            .fullScreenCover(item: $playing) { s in SermonPlayerView(sermon: s) }
            .task {
                // What's learned is on this phone: show it first, before anything waits on the network or Health.
                learned = learning.analyze(store: store)
                if feelingOrder.isEmpty {
                    feelingOrder = LivingHome.feelingOrder(Self.feelingLabels, context: LivingHome.feelingContext(living().today),
                                                           taps: LivingHome.feelingTaps())
                }
                shortcutKeys = learning.shortcuts(gender: store.gender)
                await inbox.refresh()
                await steps.refresh()
                week.refresh(store: store, stepsToday: steps.today)
                learned = learning.analyze(store: store)
            }
            .onChange(of: learning.events.count) { _ in learned = learning.analyze(store: store) }
            .onChange(of: checkIns.all.count) { _ in learned = learning.analyze(store: store) }
            .onChange(of: log.days) { _ in week.refresh(store: store, stepsToday: steps.today) }
            .onChange(of: account.doc?.trialUsedAt) { _ in week.refresh(store: store, stepsToday: steps.today) }
            .onChange(of: steps.today) { _ in week.refresh(store: store, stepsToday: steps.today) }
            .onChange(of: store.journal.count) { _ in week.refresh(store: store, stepsToday: steps.today) }
            .onChange(of: store.periodStarts.count) { _ in week.refresh(store: store, stepsToday: steps.today) }
        }
    }

    // MARK: Sections (in HomeOrder's order for the hour)

    /// The hour Home is ordered for. UI tests run at any hour on the CI's clock: "-hs_dayHome YES" orders it as 9 AM
    /// (Android's forced hour), so their buttons are where the tests look for them.
    private var homeHour: Int {
        if UserDefaults.hs.bool(forKey: "hs_dayHome") { return 9 }
        if let h = Self.testHour { return h }
        return Calendar.current.component(.hour, from: clock)
    }

    /// "-hs_hour 18" (UI tests only): Home runs as if it were that hour on the phone's clock, e.g. the evening a tester
    /// saw a bug in. The night screen follows it too (21 to 4).
    static var testHour: Int? {
        guard UserDefaults.hs.object(forKey: "hs_hour") != nil else { return nil }
        let h = UserDefaults.hs.integer(forKey: "hs_hour")
        return (0...23).contains(h) ? h : nil
    }

    @ViewBuilder
    private func homeBlock(_ block: HomeBlock, live: (today: LivingHome.Today, steps: [LivingHome.Step], target: Int)) -> some View {
        switch block {
        case .shortcuts: shortcuts.padding(.horizontal, 16)
        case .verse: homeSection(.verse, live: live, cards: [])
        case .plan:
            dailyPlanCard(live.steps, target: live.target, today: live.today)
                .padding(.horizontal, 16).onAppear { SharedCounts.shared.today() }
        case .week: weekStrip(live.today.faith).padding(.horizontal, 16)
        case .rings: rings.padding(.horizontal, 16)
        case .season: SeasonHomeCard { route = .season($0.id) }.padding(.horizontal, 16)
        default:
            Button {
                switch block {
                case .devotion: route = .devotional
                case .bible: route = .bible(nil, nil, nil)
                case .prayer: route = .prayer
                case .walk: route = .walk
                case .wellness: router.open(tab: 3)
                case .fitness: router.open(tab: 2)
                case .journal: route = .journal
                case .sleep: route = .sleep
                case .checkIn: showCheckIn = true
                default: break
                }
            } label: {
                GlassCard(warm: true) {
                    HStack {
                        Text(tr(block.title)).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(HS.gold)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }
            }.buttonStyle(.plain).padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func homeSection(_ section: HomeOrder.Section, live: (today: LivingHome.Today, steps: [LivingHome.Step], target: Int), cards: [String]) -> some View {
        switch section {
        case .verse:
            // Wellness mode: no Bible verse on Home (the Mind tab has today's plain reflection).
            if ContentMode.isFaith {
                let v = todaysVerse(live.today)
                verseCard(v).padding(.horizontal, 16)
                    .task(id: v.ref + "|" + BibleState.shared.translationId) {
                        verseInTranslation = await VerseInTranslation.find(ref: v.ref, translationId: BibleState.shared.translationId).map { (ref: v.ref, text: $0, id: BibleState.shared.translationId) }
                    }
            }
        case .steps:
            EmptyView()
        case .rightNow:
            if cards.contains("next") { nextUp.padding(.horizontal, 16) }
        case .feeling:
            feelingCard.padding(.horizontal, 16)
        case .suggestions:
            Group {
                if cards.contains("reflection") { SermonReflectionCard().padding(.horizontal, 16) }
                if cards.contains("session") { rhythmCard.padding(.horizontal, 16) }
                // Freedom's optional day count (never what it's about), or its one-time invitation.
                FreedomHomeCards { route = .feature("Freedom") }.padding(.horizontal, 16)
                if !homeBlocks.contains(.season) && cards.contains("season") { SeasonHomeCard { route = .season($0.id) }.padding(.horizontal, 16) }
                if cards.contains("forYou") { forYou.padding(.horizontal, 16) }
            }
        case .rings:
            if !homeBlocks.contains(.rings) { rings.padding(.horizontal, 16) }
        case .shortcuts:
            shortcuts.padding(.horizontal, 16)
        }
    }

    // MARK: Greeting

    private func homeControls(light: Bool, ink: Color, chip: Color, chipEdge: Color) -> some View {
                HStack(spacing: 6) {
                    if appearance.mode == .dark {
                        Image("brand_logo").resizable().scaledToFit().frame(width: 29, height: 29)
                            .clipShape(Circle()).accessibilityHidden(true)
                        D("HolySteps").font(.system(size: 18, weight: .semibold, design: .serif))
                            .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    } else {
                        HolyStepsMark().frame(width: 22, height: 22)
                        D("HolySteps").font(.hs(17)).foregroundStyle(light ? Color(hex: 0x3A3135) : Color.white.opacity(0.88))
                    }
                    Spacer()
                    chipButton(ink: ink, fill: chip, edge: chipEdge, label: "Search") { showSearch = true } content: {
                        Image(systemName: "magnifyingglass").font(.scaled(15))
                    }
                    // Scan a QR code: invites, links, anything. A link shows its full address before it opens.
                    chipButton(ink: ink, fill: chip, edge: chipEdge, label: "Scan a QR code") { showScan = true } content: {
                        Image(systemName: "qrcode.viewfinder").font(.scaled(15))
                    }
                    let all = ThemeMode.allCases
                    let next = all[((all.firstIndex(of: appearance.mode) ?? 0) + 1) % all.count]
                    chipButton(ink: ink, fill: chip, edge: chipEdge, label: "Switch theme") { appearance.mode = next } content: {
                        Image(systemName: next.symbol).font(.scaled(14))
                    }
                    chipButton(ink: ink, fill: chip, edge: chipEdge, label: inbox.unseen > 0 ? "Notifications, new" : "Notifications") { showNotifications = true } content: {
                        Image(systemName: "bell").font(.scaled(15))
                            .overlay(alignment: .topTrailing) {
                                if inbox.unseen > 0 {
                                    Circle().fill(RadialGradient(colors: [Color(hex: 0xFBE7B4), Color(hex: 0xD9AE5E), Color(hex: 0xB88A42)],
                                                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 5))
                                        .frame(width: 8, height: 8).offset(x: 3, y: -2)
                                }
                            }
                    }
                }
                .padding(.top, safeTop).padding(.leading, 20).padding(.trailing, 16)
    }

    @ViewBuilder private func signatureHome(_ today: LivingHome.Today, target: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            homeControls(light: false, ink: .white, chip: HS.chipFill, chipEdge: HS.chipEdge)
            VStack(alignment: .leading, spacing: 13) {
                VStack(alignment: .leading, spacing: 0) {
                    if greeting.hasSuffix(name) && !name.isEmpty {
                        D(String(greeting.dropLast(name.count)).trimmingCharacters(in: .whitespaces))
                        D(name).font(.system(size: 39, weight: .medium, design: .serif).italic())
                    } else { D(greeting) }
                }
                .font(.system(size: 33, weight: .medium, design: .serif))
                .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                D(tr(LivingHome.heroLine(today))).font(.hs(15)).foregroundStyle(.white)
                if target > 0 && !today.bodyRest && !today.flareOrPain && !today.shortNight &&
                    !today.lowCheckIn && (today.energy ?? 5) > 2 && (5...19).contains(homeHour) &&
                    account.canUse(.walkPlus) && !today.workedOutToday && !TeenProfile.isTeen {
                    SignatureAction(label: "Daily coach", symbol: "dumbbell") { showDailyCoach = true }
                } else if target > 0 && !today.bodyRest && !today.flareOrPain && !today.shortNight &&
                    !today.lowCheckIn && (today.energy ?? 5) > 2 && (5...19).contains(homeHour) {
                    SignatureAction(label: "Start a walk", symbol: "figure.walk") { route = .walk }
                } else {
                    SignatureAction(label: "Check in", symbol: "heart") { showCheckIn = true }
                }
            }.padding(.top, 32).padding(.horizontal, 20).padding(.bottom, 43)
                .frame(maxWidth: 400, minHeight: 228, alignment: .leading)
        }.frame(maxWidth:.infinity, alignment:.leading).background(SignaturePhoto(name: TrainerClips.art(store.gender)))
    }

    @ViewBuilder private func optionalDetails(_ today: LivingHome.Today, target: Int) -> some View {
        HomeWeekChart(faith: today.faith, target: today.bodyRest || today.flareOrPain ? 0 : target) { route = .recap }.padding(.horizontal,14)
        WeeklyPatterns().padding(.horizontal,14)
        SignatureSummary(goal: today.bodyRest || today.flareOrPain ? 0 : target, recap: { route = .recap }).padding(.horizontal,16)
        LazyVGrid(columns:[GridItem(.adaptive(minimum: 300),spacing:10)],spacing:10) {
            SignatureTile(art:TrainerClips.art(store.gender),label:"Fitness",detail:tr("My training"),symbol:"dumbbell") { router.open(tab:2) }
        }.padding(.horizontal,16)
    }

    private func hero(_ today: LivingHome.Today) -> some View {
        let light = HS.isLight
        let ink = light ? Color(hex: 0x3A3135) : Color.white
        let chip = HS.chipFill
        let chipEdge = HS.chipEdge
        return ZStack(alignment: .bottom) {
            // The photo fills the width without widening the page (an image's own size never sets the layout).
            Color.clear.frame(height: 318 + safeTop).frame(maxWidth: .infinity)
                .overlay(alignment: .trailing) {
                    Image(uiImage: UIImage(named: "prem_" + TrainerClips.art(store.gender) + ".jpg") ?? UIImage())
                        .resizable().scaledToFill()
                }
                .overlay {
                    let shade = light ? Color.white : Color.black
                    LinearGradient(colors: [shade.opacity(light ? 0.86 : 0.76), shade.opacity(0.48), .clear], startPoint: .leading, endPoint: .trailing)
                }
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.5), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            LinearGradient(stops: [.init(color: light ? Color.white.opacity(0.45) : (HS.isRich ? Color(hex: 0x05080F, alpha: 0.55) : Color.black.opacity(0.5)), location: 0),
                                   .init(color: .clear, location: light ? 0.25 : 0.28)], startPoint: .top, endPoint: .bottom)
                .accessibilityHidden(true)
            if HS.isRich && !light {
                // The photo settles into the navy page.
                LinearGradient(stops: [.init(color: .clear, location: 0.55), .init(color: Color(hex: 0x0D111B, alpha: 0.35), location: 1)], startPoint: .top, endPoint: .bottom)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                homeControls(light: light, ink: ink, chip: chip, chipEdge: chipEdge)
                Spacer()
                VStack(spacing: 4) {
                    D(greeting).font(.hs(14, light ? .semibold : .regular)).tracking(0.4)
                        .foregroundStyle(light ? Color(hex: 0x2E2529) : Color.white.opacity(0.85))
                        .padding(.horizontal, light ? 14 : 0).padding(.vertical, light ? 4 : 0)
                        .background(Capsule().fill(light ? Color.white.opacity(0.85) : .clear))
                    // One plain line about today, from the person's own data (Living Home).
                    D(tr(LivingHome.heroLine(today)))
                        .font(.hs(18)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(light ? Color(hex: 0x3A3135) : Color.white.opacity(0.92))
                    // The week at a glance (steps against the goal, days they prayed or listened), in place of the old tagline.
                    HomeWeekChart(faith: today.faith) { route = .recap }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.bottom, 10)
            }
        }
        .frame(height: 318 + safeTop)
    }

    private var safeTop: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.safeAreaInsets.top ?? 0
    }

    private func chipButton<C: View>(ink: Color, fill: Color, edge: Color, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content().foregroundStyle(ink)
                .frame(width: 32, height: 32)
                .background(Circle().fill(fill))
                .overlay(Circle().strokeBorder(edge, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr(label))
    }

    // MARK: Next up

    @ViewBuilder private var nextUp: some View {
        RightNowCard { openRightNow($0) }
    }

    // MARK: For you

    /// What HolySteps has learned about this person (Learning, on this phone only), kept to one small block:
    /// up to three things they usually do about now, the strongest pattern in their own days, and a reminder offer.
    /// Until there's enough to go on, how far along the learning is and a 10-second check-in to teach it.
    @ViewBuilder private var forYou: some View {
        if let a = learned ?? Optional(learning.analysisForHome(store: store)), a.on {
            let labels = Learning.labels(gender: store.gender)
            let finding = a.findings.first
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T(a.now.isEmpty ? "For you" : "For you now").font(.hs(16, .bold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { route = .aboutYou } label: { T("About you ›").font(.hs(12, .semibold)).foregroundStyle(HS.faith) }
                }
                if !a.now.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(a.now, id: \.id) { r in
                                if let l = labels[r.key] {
                                    Button { openLearned(r.key) } label: {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Image(systemName: l.symbol).foregroundStyle(HS.mind)
                                                T(l.title).font(.hs(14, .semibold)).foregroundStyle(HS.text).lineLimit(1)
                                            }
                                            D(tr("Usually") + " " + RhythmsLogic.clock(r.minute)).font(.hs(11)).foregroundStyle(HS.textMuted)
                                        }
                                        .padding(12).frame(minWidth: 132, alignment: .leading)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(HS.mind.opacity(0.14)))
                                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.mind.opacity(0.35)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                if let f = finding {
                    Button { route = .aboutYou } label: {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 4) {
                                D(tr("WHAT YOUR DAYS SHOW") + " · " + tr(f.confidence.label).uppercased()).font(.hs(10, .semibold)).tracking(1).foregroundStyle(HS.faith)
                                D(tr(f.title)).font(.hs(15, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                                D(tr(f.detail)).font(.hs(13)).foregroundStyle(HS.textSecondary).lineLimit(3).multilineTextAlignment(.leading)
                                if let tip = f.suggestion { D(tr("Try:") + " " + tr(tip)).font(.hs(13)).foregroundStyle(HS.text).multilineTextAlignment(.leading) }
                                T("Learned on this phone only · see everything ›").font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                } else if a.offer == nil && a.now.isEmpty {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            T("Getting to know you").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            D(a.daysLearned <= 1
                              ? tr("Use HolySteps as you normally do and check in once a day. In about a week, what helps you, your routines and your best times show up right here.")
                              : tr("Day {0} of learning. Keep checking in: the more days it sees, the more it can tell you about what helps you.")
                                .replacingOccurrences(of: "{0}", with: "\(a.daysLearned)"))
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                            HStack(spacing: 10) {
                                Button { showCheckIn = true } label: {
                                    T("Check in (10 sec)").font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                        .padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 12)))
                                }
                                Button { route = .aboutYou } label: { T("About you").font(.hs(14)).foregroundStyle(HS.faith) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if let r = a.offer, let l = labels[r.key] {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "bell").font(.scaled(13)).foregroundStyle(HS.gold).accessibilityHidden(true)
                                T(l.title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            }
                            D(tr("You've done this around {0} on {1} of the last 28 days. Want a gentle reminder then?")
                                .replacingOccurrences(of: "{0}", with: RhythmsLogic.clock(r.minute)).replacingOccurrences(of: "{1}", with: "\(r.days)"))
                                .font(.hs(13)).foregroundStyle(HS.textSecondary)
                            HStack(spacing: 10) {
                                Button { learning.remind(r, title: l.title); learned = learning.analyze(store: store) } label: {
                                    T("Yes, remind me").font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                        .padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 12)))
                                }
                                Button { learning.decline(r.id); learned = learning.analyze(store: store) } label: { T("No thanks").font(.hs(14)).foregroundStyle(HS.textMuted) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func usualIcon(_ symbol: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.scaled(16)).foregroundStyle(HS.gold)
                .frame(width: 40, height: 40)
                .background {
                    if HS.isRich {
                        Circle().fill(HS.circleFill).overlay(Circle().strokeBorder(HS.circleEdge, lineWidth: 1))
                    } else {
                        Circle().fill(HS.overlay(0.08))
                    }
                }
            T(title).font(.hs(10)).foregroundStyle(HS.textSecondary).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var shortcuts: some View {
        let labels = Learning.labels(gender: store.gender)
        let keys = learning.settings.on ? Array((shortcutKeys.isEmpty ? learning.shortcuts(gender: store.gender) : shortcutKeys).filter { labels[$0] != nil }.prefix(visionPinned ? 4 : 5)) : []
        if !keys.isEmpty || visionPinned {
            VStack(alignment: .leading, spacing: 8) {
                T("Your usual").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted)
                HStack(spacing: 6) {
                    ForEach(keys, id: \.self) { k in
                        if let l = labels[k] {
                            Button { openLearned(k) } label: {
                                usualIcon(l.symbol, l.title)
                            }.buttonStyle(.plain)
                        }
                    }
                    if visionPinned {
                        VisionBoardLauncher { usualIcon("target", "Vision Board") }
                    }
                    ForEach(0..<max(0, 5 - keys.count - (visionPinned ? 1 : 0)), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
    }

    /// Which smart cards Home shows now: reflection waiting, session due, season walk, then next-up and for-you; three at most.
    private var smartCards: [String] {
        var out: [String] = []
        if ContentMode.isFaith, let s = SermonWeek.shared.current(), SermonReflection.followUp(current: s.id) != nil || SermonReflection.shouldInvite(s.id) { out.append("reflection") }
        // The due listening session, or else due declarations: one card, in the session's place.
        if listenDue || DeclarationPlanner.due() != nil { out.append("session") }
        // Android's HomeRanking order: reflection, session, first week, season walk, right now, for you; three at most.
        if week.step != nil && account.trialRunning { out.append("firstWeek") }
        if SeasonHomeCard.style() != .hidden { out.append("season") }
        out += ["next", "forYou"]
        return Array(out.prefix(3))
    }

    /// The unfinished outcome path Home should bring back. Real progress wins; catalog order breaks ties so the card
    /// stays stable and never rotates unexpectedly.
    private var activeOutcomeJourney: (journey: OutcomeJourney, done: Int, next: OutcomeJourney.Step)? {
        let started = OutcomeJourneys.values(outcomeStartedRaw)
        let doneValues = OutcomeJourneys.values(outcomeDoneRaw)
        var best: (journey: OutcomeJourney, done: Int, next: OutcomeJourney.Step)?
        for journey in OutcomeJourneys.all where started.contains(journey.id) {
            let complete = journey.steps.filter { doneValues.contains(OutcomeJourneys.key(journey, $0)) }.count
            guard complete < journey.steps.count,
                  let next = journey.steps.first(where: { !doneValues.contains(OutcomeJourneys.key(journey, $0)) }) else { continue }
            if best == nil || complete > best!.done { best = (journey, complete, next) }
        }
        return best
    }

    private var outcomeJourneyCard: some View {
        Group {
            if let active = activeOutcomeJourney {
                NavigationLink { OutcomeJourneyView(journey: active.journey) } label: {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                D(active.journey.emoji).font(.scaled(28))
                                VStack(alignment: .leading, spacing: 2) {
                                    T("CONTINUE YOUR JOURNEY").font(.hs(10, .bold)).tracking(1).foregroundStyle(HS.gold)
                                    T(active.journey.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                                    D(tr("Next: {0}").replacingOccurrences(of: "{0}", with: tr(active.next.title)))
                                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                D("\(active.done)/\(active.journey.steps.count)").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                            }
                            ProgressView(value: Double(active.done), total: Double(active.journey.steps.count)).tint(HS.gold)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The morning, midday or evening session is at its time: that rhythm is on (or already a habit) and not heard today.
    private var listenDue: Bool {
        let slot = ListenPlanner.Slot.now()
        let nowMin = Calendar.current.component(.hour, from: Date()) * 60 + Calendar.current.component(.minute, from: Date())
        return slot.range.contains(nowMin) && (ListenPlanner.isOn(slot) || ListenPlanner.isHabit(slot)) && !ListenPlanner.listenedToday(slot)
    }

    /// The morning, midday or evening session at its time: only when that rhythm is on (or already a habit) and not heard today.
    /// Otherwise the declarations of this part of the day, on the same terms (DeclarationPlanner.due); the session wins.
    @ViewBuilder private var rhythmCard: some View {
        let slot = ListenPlanner.Slot.now()
        if listenDue, let s = ListenPlanner.pick(slot) {
            dueSessionCard(emoji: slot.emoji, label: slot.label, session: s)
        } else if let due = DeclarationPlanner.due() {
            dueSessionCard(emoji: due.slot.emoji, label: due.slot.label, session: due.session)
        }
    }

    /// Tapping opens the Sanctuary, which starts the session (the "listen.autoplay" handoff).
    private func dueSessionCard(emoji: String, label: String, session s: AudioPrayerSession) -> some View {
        Button { UserDefaults.hs.set(s.id, forKey: "listen.autoplay"); route = .sanctuary } label: {
            GlassCard(padding: 14) {
                HStack(spacing: 12) {
                    T(emoji).font(.scaled(22)).foregroundStyle(HS.gold).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        T(label).font(.hs(12, .semibold)).foregroundStyle(HS.textMuted)
                        T(s.title).font(.hs(15, .semibold)).foregroundStyle(HS.text).lineLimit(1)
                        D(s.durationLabel).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    Image(systemName: "play.circle.fill").font(.scaled(30)).foregroundStyle(HS.gold)
                }
            }
        }.buttonStyle(.plain)
    }

    /// "How are you feeling?": one tap and the right audio starts (Android's FeelingCard). One row of slim pills that
    /// scrolls sideways, each with a small gold symbol (gold is the one accent); a suggestion, when there is one, is a
    /// single gold line with a satin play dot.
    private var feelingCard: some View {
        let light = HS.isLight
        return GlassCard(glow: light ? Color(hex: 0xFFE2AA) : Color(hex: 0x788CDC), glowAt: .topTrailing,
                         glowOpacity: HS.isRich ? (light ? 0.45 : 0.16) : 0, padding: 14) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    T("How are you feeling?").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    T("Tap one and the right audio starts.").font(.hs(12)).foregroundStyle(HS.textMuted)
                }
                if let sug = ListenPlanner.suggestion(), let s = ListenPlanner.forFeeling(sug.category) {
                    Button { UserDefaults.hs.set(s.id, forKey: "listen.autoplay"); route = .sanctuary } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                GoldSatin(shape: Circle())
                                Image(systemName: "play.fill").font(.scaled(8, weight: .bold)).foregroundStyle(HS.onGold).offset(x: 0.5)
                            }
                            .frame(width: 20, height: 20)
                            .accessibilityHidden(true)
                            D(tr(sug.why) + " · " + tr(s.title) + ", " + s.durationLabel + " ›")
                                .font(.hs(12.5, .medium)).foregroundStyle(HS.gold).lineLimit(1).truncationMode(.tail)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // (label, SF Symbol, the feeling's own color, where it goes). After a workout always; Period days for
                // women tracking a cycle; Menopause symptoms in perimenopause or menopause (Android's visibleMoments).
                let all: [(String, String, UInt32, String?)] = [("Anxious", "heart", 0x6E96EB, "Crisis"), ("Overwhelmed", "wind", 0x56BEC8, nil),
                                                                ("Need strength", "checkmark.shield", 0xE6BA68, "Strength"),
                                                                ("Hurting in a relationship", "heart.slash", 0xE27896, "Relationships"),
                                                                ("Just worked out", "dumbbell", 0x5AD2A0, "After a workout"),
                                                                ("Period days", "drop", 0xD278AA, "Cycle care"),
                                                                ("Menopause symptoms", "leaf", 0x8CBE78, "Menopause care")]
                    .filter { Self.feelingShows($0.0, gender: store.gender, tracksCycle: !store.periodStarts.isEmpty, lifeStage: Profile.lifeStage) }
                // Today's order (Living Home), decided when Home opened.
                let chips = inFeelingOrder(all) { $0.0 }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chips, id: \.0) { c in
                            Button {
                                LivingHome.recordFeeling(c.0)
                                if let cat = c.3, let s = ListenPlanner.forFeeling(cat) { UserDefaults.hs.set(s.id, forKey: "listen.autoplay"); route = .sanctuary }
                                else { route = .feature("Breath prayer") }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: c.1).font(.scaled(14, weight: .medium)).foregroundStyle(HS.gold)
                                        .accessibilityHidden(true)
                                    T(c.0).font(.hs(12, .semibold)).foregroundStyle(HS.isRich ? HS.pillText : HS.text).lineLimit(1)
                                }
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .frame(minHeight: 30)
                                .hsPill(RoundedRectangle(cornerRadius: 18, style: .continuous), fallback: HS.overlay(0.06))
                                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                // Edge to edge inside the card, so the row visibly scrolls under its rounded sides.
                .padding(.horizontal, -14)
                .padding(.top, 2)
            }
        }
    }

    /// The feelings on Home, in their default order.
    static let feelingLabels = ["Anxious", "Overwhelmed", "Need strength", "Hurting in a relationship",
                                "Just worked out", "Period days", "Menopause symptoms"]

    /// Whether a feeling is offered to this person (Android's visibleMoments): Period days only for women tracking a
    /// cycle, Menopause symptoms only in perimenopause or menopause; the rest for everyone.
    static func feelingShows(_ label: String, gender: String, tracksCycle: Bool, lifeStage: String) -> Bool {
        switch label {
        case "Period days": return gender == "female" && lifeStage == "CYCLING" && tracksCycle
        case "Menopause symptoms": return gender == "female" && (lifeStage == "PERIMENOPAUSE" || lifeStage == "POSTMENOPAUSE")
        default: return true
        }
    }

    /// `list` in today's feelings order (unchanged until the order is decided).
    private func inFeelingOrder<Item>(_ list: [Item], name: (Item) -> String) -> [Item] {
        let order = feelingOrder
        guard !order.isEmpty else { return list }
        return list.sorted { a, b in
            let ia = order.firstIndex(of: name(a)) ?? list.count
            let ib = order.firstIndex(of: name(b)) ?? list.count
            return ia < ib
        }
    }

    /// Opens a learned shortcut the way search would.
    private func openLearned(_ key: String) {
        if key == "move:walk" { route = .walk; return }
        let title = String(key.dropFirst("open:".count))
        Learning.shared.recordOpen(title)
        guard let f = AppFeature.all(gender: store.gender).first(where: { $0.title == title }) else { return }
        switch f.target {
        case .tab(let t, let faith): router.open(tab: t, faith: faith)
        case .sleep: route = .sleep
        case .view: route = .feature(title)
        }
    }

    private struct RingItem: Identifiable { let label: String; let value: String; let hex: UInt32; let progress: Double; var id: String { label } }

    /// Where each "Right now" pick goes. Android's guided-audio screen isn't on iPhone yet, so "audio" opens Faith → Listen.
    private func openRightNow(_ r: RightNow.Route) {
        switch r {
        case .verses: ActivityLog.shared.add(.verse); openVerse(AppContent.verseOfTheDay().ref)
        case .audio: router.open(tab: 1, faith: 3)
        case .faith: router.open(tab: 1, faith: 0)
        case .calmCheck: route = .calmCheck
        case .walk: route = .walk
        case .journal: route = .journal
        case .sleep: route = .sleep
        case .morningLight: route = .feature("Morning light")
        }
    }

    private func performTruthAction(_ action: DailyTruth.Action) {
        switch action {
        case .checkIn:
            route = nil
            DispatchQueue.main.async { showCheckIn = true }
        case .calm: route = .calmCheck
        case .walk: route = .walk
        case .pray: route = .prayer
        case .morningLight: route = .feature("Morning light")
        case .journal: route = .journal
        }
    }

    private func go(firstWeek day: Int) {
        switch day {
        case 1:
            if !log.did(.verse, on: AppStore.dayKey()) { listenToVerse() }
            else { router.open(tab: 2) }
        case 2: playing = SleepLibrary.byId(SleepLibrary.shortPrayer)
        case 3: route = .sleep
        case 4: if store.gender == "female" { router.open(tab: 3) } else { showGoal = true }
        case 5: playing = sermons.current()
        case 6: route = QuizLog.shared.log[AppStore.dayKey()] == nil ? .quiz : .journal
        default: route = .recap
        }
    }

    // MARK: Night

    /// 9 PM to 5 AM: Android's "before sleep" window (Habits.windowOf — every hour outside 5...20). A calming
    /// screen in place of the full dashboard: today's numbers, what usually helps about now, and a way through
    /// to everything, rather than workout prompts and stat grids at 2 am.
    private var isNightNow: Bool {
        // UI tests run at any hour on the CI's clock: "-hs_dayHome YES" keeps the full dashboard for them.
        // "-hs_nightHome YES" (UI tests only) shows the night screen at any hour.
        if UserDefaults.hs.bool(forKey: "hs_nightHome") { return true }
        if UserDefaults.hs.bool(forKey: "hs_dayHome") { return false }
        let h = Self.testHour ?? Calendar.current.component(.hour, from: clock)
        return h >= 21 || h < 5
    }

    /// Minutes since 9 PM, continuing past midnight (so 1:30 AM is 1650), for the wind-down dial — Android's nowMin.
    private var nightMinutesNow: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: clock)
        let h = c.hour ?? 0, m = c.minute ?? 0
        return h * 60 + m + (h < 5 ? 1440 : 0)
    }

    private struct NightPick { let emoji: String; let title: String; let subtitle: String; let usualMinute: Int?; let action: () -> Void }

    /// Android's NightHome "Tonight": up to two things this person usually does about now (the learned habits),
    /// or, with nothing learned yet, Sleep ("Stories, sounds and your night"). The first is the gold "Begin" row.
    private var tonightPicks: [NightPick] {
        var out: [NightPick] = []
        let labels = Learning.labels(gender: store.gender)
        for r in learned?.now ?? [] where out.count < 2 {
            guard let l = labels[r.key] else { continue }
            out.append(NightPick(emoji: "✨", title: tr(l.title), subtitle: r.days >= 7 ? tr("You usually open this around now") : tr("Usually") + " " + RhythmsLogic.clock(r.minute),
                                 usualMinute: r.minute) { openLearned(r.key) })
        }
        if out.isEmpty {
            out = [NightPick(emoji: "🌙", title: tr("Sleep"), subtitle: tr("Stories, sounds and your night"), usualMinute: nil) { route = .sleep }]
        }
        // Bedtime declarations due now (on or a habit, not heard today) come first, still two rows at most.
        if let due = DeclarationPlanner.due() {
            let s = due.session
            let declarations = NightPick(emoji: due.slot.emoji, title: tr(due.slot.label), subtitle: tr(s.title) + " · " + s.durationLabel,
                                         usualMinute: nil) { UserDefaults.hs.set(s.id, forKey: "listen.autoplay"); route = .sanctuary }
            out = [declarations] + Array(out.prefix(1))
        }
        return out
    }

    /// One area of the day for the night panel (Android's NightStat). progress nil: nothing to measure.
    struct NightStat: Identifiable { let label: String; let value: String; let sub: String; let progress: Double?; let open: () -> Void; var id: String { label } }

    /// Android's dayStats, in its order: Readiness, Sleep, Activity, Faith, the cycle/men/vitality area, resting heart rate.
    private var nightStats: [NightStat] {
        var out: [NightStat] = []
        let wear = WearableModel.shared
        let sleepMin = steps.sleepLastNight.flatMap { $0 > 0 ? $0 : nil }
        // HealthLogic.readiness: short sleep, resting heart rate 5+ above usual, or HRV 15% under usual → take it easy.
        let shortSleep = (sleepMin ?? 999) < 360
        let rhrHigh = wear.restingHR.flatMap { r in wear.restingHRUsual.map { r - $0 >= 5 } } ?? false
        let hrvLow = wear.hrv.flatMap { h in wear.hrvUsual.map { $0 > 0 && Double($0 - h) / Double($0) >= 0.15 } } ?? false
        let anyHealth = sleepMin != nil || wear.restingHR != nil || wear.hrv != nil
        if anyHealth {
            let easy = shortSleep || rhrHigh || hrvLow
            out.append(NightStat(label: "Readiness", value: easy ? "Easy" : "Steady", sub: easy ? "go gently tomorrow" : "like your usual", progress: nil) { route = .feature("Rings & watches") })
        }
        if let m = sleepMin { out.append(NightStat(label: "Sleep", value: "\(m / 60)h \(m % 60)m", sub: "last night", progress: min(1, Double(m) / 480)) { route = .sleep }) }
        let goal = max(1, store.stepGoal)
        out.append(NightStat(label: "Activity", value: steps.today.formatted(), sub: tr("of {0} steps").replacingOccurrences(of: "{0}", with: goal.formatted()),
                             progress: min(1, Double(steps.today) / Double(goal))) { router.open(tab: 2) })
        let prayed = store.prayerDoneToday.filter { $0 }.count
        let streak = store.prayerStreak
        out.append(NightStat(label: "Faith", value: "\(streak) " + tr(streak == 1 ? "day" : "days"), sub: prayed > 0 ? "prayed today" : "not yet today",
                             progress: Double(prayed) / 4) { router.open(tab: 1) })
        let rhythm = Rhythm(store: store)
        if male {
            out.append(NightStat(label: "Men", value: tr(rhythm.mens.label), sub: checkIns.today != nil ? "checked in today" : "check in tomorrow", progress: nil) { router.open(tab: 3) })
        } else if rhythm.postMeno {
            out.append(NightStat(label: "Vitality", value: tr(Vitality.focus().label), sub: "today's focus", progress: nil) { router.open(tab: 3) })
        } else if cycleGoal == "PREGNANT" {
            let week = WorkoutSafety.pregnancyWeek
            out.append(NightStat(label: "Pregnancy", value: week.map { tr("Week {0}").replacingOccurrences(of: "{0}", with: "\($0)") } ?? tr("Set due date"),
                                 sub: "pregnancy-safe plan", progress: week.map { min(1, Double($0) / 40) }) { router.open(tab: 3) })
        } else if cycleGoal == "POSTPARTUM" {
            out.append(NightStat(label: "Postpartum", value: "Recovery", sub: checkIns.today != nil ? "checked in today" : "a gentle check-in",
                                 progress: nil) { router.open(tab: 3) })
        } else if let day = rhythm.cycleDay, let phase = rhythm.phase {
            out.append(NightStat(label: "Cycle", value: tr("Day {0}").replacingOccurrences(of: "{0}", with: "\(day)"), sub: phase.label,
                                 progress: min(1, Double(day) / Double(max(1, store.cycleLength)))) { router.open(tab: 3) })
        } else if store.gender == "female" {
            out.append(NightStat(label: "Cycle", value: "Set up", sub: "add your last period", progress: nil) { router.open(tab: 3) })
        }
        if let hr = wear.restingHR {
            out.append(NightStat(label: "Heart rate", value: "\(hr)", sub: wear.restingHRUsual.map { tr("bpm · usual") + " \($0)" } ?? tr("bpm resting"), progress: nil) { route = .feature("Rings & watches") })
        }
        return out
    }

    @ViewBuilder private var nightHome: some View {
        let picks = tonightPicks
        // The usual wind-down time on the dial: the first learned pick's minute, counted from 9 PM like Android's nowMin.
        let usual = picks.first(where: { $0.usualMinute != nil })?.usualMinute.map { $0 < 300 ? $0 + 1440 : $0 }
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    D(tr("Good night, {0}").replacingOccurrences(of: "{0}", with: name)).font(.hs(26, .light)).foregroundStyle(HS.text)
                    if let m = steps.sleepLastNight, m > 0, m < 360 {
                        D(tr("Short night last night ({0}h {1}m). An earlier night will help.")
                            .replacingOccurrences(of: "{0}", with: "\(m / 60)").replacingOccurrences(of: "{1}", with: "\(m % 60)"))
                            .font(.hs(13)).foregroundStyle(HS.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, safeTop + 56)

                let stats = nightStats
                if !stats.isEmpty {
                    NightTogetherPanel(stats: stats).padding(.top, 16)
                }

                NightDial(nowMinutes: nightMinutesNow, usualMinutes: usual).padding(.horizontal, 8).padding(.top, 4)

                VStack(alignment: .leading, spacing: 0) {
                    T("Tonight").font(.hs(13)).foregroundStyle(HS.textMuted).tracking(0.6).padding(.bottom, 4)
                    if let r = nightResume.resume {
                        Button { if let story = nightResume.arm() { playing = story } } label: {
                            HStack(spacing: 14) {
                                D("🎧").font(.scaled(18))
                                VStack(alignment: .leading, spacing: 2) {
                                    D(tr("Continue") + " " + tr(r.title)).font(.hs(15, .medium)).foregroundStyle(HS.onGold).lineLimit(1).truncationMode(.tail)
                                    T("Pick up where you fell asleep").font(.hs(12)).foregroundStyle(HS.onGold.opacity(0.7)).lineLimit(1)
                                }
                                Spacer()
                                T("Play").font(.hs(13, .semibold)).foregroundStyle(HS.onGold)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 16)
                            .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 28)))
                            .contentShape(RoundedRectangle(cornerRadius: 28))
                        }
                        .buttonStyle(.plain).padding(.vertical, 6)
                    }
                    ForEach(Array(picks.enumerated()), id: \.offset) { i, p in
                        let first = i == 0 && nightResume.resume == nil
                        Button { p.action() } label: {
                            HStack(spacing: 14) {
                                D(p.emoji).font(.scaled(18)).foregroundStyle(first ? HS.onGold : HS.textSecondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    D(p.title).font(.hs(15, .medium)).foregroundStyle(first ? HS.onGold : HS.text).lineLimit(1)
                                    D(p.subtitle).font(.hs(12)).foregroundStyle(first ? HS.onGold.opacity(0.7) : HS.textMuted).lineLimit(1)
                                }
                                Spacer()
                                D(first ? tr("Begin") : "›").font(.hs(first ? 13 : 20, .semibold)).foregroundStyle(first ? HS.onGold : HS.textMuted)
                            }
                            .padding(.horizontal, 20).padding(.vertical, 16)
                            .background {
                                if first { GoldSatin(shape: RoundedRectangle(cornerRadius: 28)) }
                                else { RoundedRectangle(cornerRadius: 28).fill(HS.cardFill) }
                            }
                            .overlay(RoundedRectangle(cornerRadius: 28).strokeBorder(first ? Color.clear : HS.gold.opacity(0.28)))
                            .contentShape(RoundedRectangle(cornerRadius: 28))
                        }
                        .buttonStyle(.plain).padding(.vertical, 6)
                    }

                    showEverythingButton.padding(.top, 28)
                }
                .padding(.horizontal, 24).padding(.top, 30)

                Spacer().frame(height: 100)
            }
        }
        .scrollIndicators(.hidden)
    }

    /// Android: a full-width outlined button that swaps in the full Home until the night ends.
    private var showEverythingButton: some View {
        Button { showEverything() } label: {
            HStack(spacing: 8) { T("Show everything").font(.hs(16, .semibold)); D("›").font(.scaled(20)) }
                .foregroundStyle(HS.text).frame(maxWidth: .infinity, minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(0.35)))
                .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain).padding(.horizontal, 20)
        .accessibilityIdentifier("night-show-everything")
    }

    /// "Show everything": the full Home for the rest of this night (kept by night, so it survives Home being rebuilt).
    private func showEverything() {
        let now = Date()
        showAllNightKey = Self.nightKey(now)
        clock = now
        showAllTapped = true
        nightChoice.night = Self.nightKey(now)   // RootTabView rebuilds Home on this, so the full Home shows at once
    }

    // MARK: Rings

    /// Today's four numbers for the harmony rings and the night recap strip: steps, prayer, and whichever third
    /// thing applies (post-menopause Vitality, cycle day, or — with neither — last night's sleep).
    private func todayRingItems() -> [RingItem] {
        let goal = max(1, store.stepGoal)
        let prayers = store.prayerDoneToday.filter { $0 }.count
        let rhythm = Rhythm(store: store)
        var items: [RingItem] = [
            RingItem(label: "Steps", value: steps.today.formatted(), hex: 0xE2BE76, progress: min(1, Double(steps.today) / Double(goal))),
            RingItem(label: "Prayer", value: prayers > 0 ? tr("Prayed") : tr("Not yet"), hex: 0xE2BE76, progress: prayers > 0 ? 1 : 0),
        ]
        if rhythm.postMeno {
            // Past menopause: the week's Vitality targets (strength, balance, active minutes), Android's vitalityProgress.
            let w = Vitality.week()
            let p = [Double(w.strengthDays) / Double(Vitality.strengthTarget), Double(w.balance) / Double(Vitality.balanceTarget),
                     Double(w.minutes) / Double(Vitality.activeMinutesTarget)].map { min(1, $0) }.reduce(0, +) / 3
            items.append(RingItem(label: "Vitality", value: tr(Vitality.focus().label), hex: 0xE2BE76, progress: p))
        } else if cycleGoal == "PREGNANT" {
            let week = WorkoutSafety.pregnancyWeek
            items.append(RingItem(label: "Pregnancy", value: week.map { tr("Week {0}").replacingOccurrences(of: "{0}", with: "\($0)") } ?? tr("Set up"),
                                  hex: 0xE2BE76, progress: min(1, Double(week ?? 0) / 40)))
        } else if cycleGoal == "POSTPARTUM" {
            let checked = CheckInStore.shared.today != nil
            items.append(RingItem(label: "Postpartum", value: checked ? tr("Checked in") : tr("Check in"), hex: 0xE2BE76, progress: checked ? 1 : 0))
        } else if !male, let day = rhythm.cycleDay, let phase = rhythm.phase {
            items.append(RingItem(label: phase.label, value: tr("Day {0}").replacingOccurrences(of: "{0}", with: "\(day)"), hex: 0xE2BE76,
                                  progress: min(1, Double(day) / Double(max(1, store.cycleLength)))))
        } else if let m = steps.sleepLastNight {
            items.append(RingItem(label: "Sleep", value: "\(m / 60)h \(String(format: "%02d", m % 60))m", hex: 0xE2BE76, progress: min(1, Double(m) / 480)))
        }
        return items
    }

    /// Today's rings, without the ones still at zero (no wall of zeros on a new day); nothing at all while every ring is.
    @ViewBuilder private var rings: some View {
        let items = todayRingItems().filter { $0.progress > 0 || $0.label == "Prayer" }
        if !items.isEmpty { ringsCard(items) }
    }

    private func ringsCard(_ items: [RingItem]) -> some View {
        GlassCard(warm: true) {
            VStack(spacing: 14) {
                T("TODAY, IN PLAIN WORDS").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach).frame(maxWidth: .infinity)
                HStack(alignment: .top, spacing: 0) {
                    ForEach(items) { it in
                        VStack(spacing: 8) {
                            ZStack {
                                if HS.isRich {
                                    // The Flagship rings: a fine metallic gold arc on a faint track.
                                    Circle().inset(by: 2).stroke(HS.ringTrack, lineWidth: 3.5)
                                    Circle().inset(by: 2).trim(from: 0, to: max(0.001, it.progress))
                                        .stroke(HS.goldRing, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                } else {
                                    Circle().stroke(HS.goldButton.opacity(0.14), lineWidth: 12)
                                    Circle().stroke(HS.overlay(0.08), lineWidth: 5)
                                    Circle().trim(from: 0, to: max(0.001, it.progress)).stroke(HS.goldButton.opacity(0.7 + 0.3 * it.progress), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                }
                                D(it.value).font(.hs(14, .semibold).monospacedDigit()).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 10)
                            }
                            .frame(width: 84, height: 84)
                            T(it.label).font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .combine)
                    }
                }
                if steps.available && steps.asked {
                    AppleHealthBadge(text: steps.sleepLastNight != nil ? "Steps and sleep from Apple Health" : "Steps from Apple Health")
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    // MARK: Daily Plan

    private struct PlanRow: Identifiable {
        let id: Int
        let emoji: String; let title: String; let subtitle: String; let done: Bool
        let action: () -> Void
    }

    /// Android's sabbath: the chosen weekday has no step goal (Fitness › Sabbath).
    private var sabbathToday: Bool {
        let d = UserDefaults.hs.integer(forKey: "sabbathDay")
        return d != 0 && Calendar.current.component(.weekday, from: Date()) == d
    }

    // MARK: Living Home

    /// Today's tailoring variables and the four steps chosen from them (LivingHome, on this phone only).
    private func living() -> (today: LivingHome.Today, steps: [LivingHome.Step], target: Int) {
        let a = learned ?? learning.analysisForHome(store: store)
        var t = LivingHome.today(store: store, findings: a.findings, doneCount: 0)
        let input = LivingHome.stepsInput(store: store, today: t, routines: a.routines)
        let list = LivingHome.steps(input)
        t.doneCount = list.filter(\.done).count
        return (t, list, input.sabbath ? 0 : input.target)
    }

    /// Where each of today's steps goes when tapped.
    private func action(for s: LivingHome.Step) -> () -> Void {
        switch s.kind {
        case .pray: return { router.open(tab: 1, faith: 0) }
        case .devotional: return { route = .devotional }
        case .bible(let book, let ch): return { route = .bible(book, ch, nil) }
        case .journal: return { route = .journal }
        case .walk: return { route = .walk }
        case .workout: return { router.open(tab: 2) }
        case .cycleLog: return { router.open(tab: 3) }
        case .checkIn:
            if s.done { return { route = .feature("Life & Wellness Trends") } }
            return { showCheckIn = true }
        }
    }

    /// Today's four steps (faith, learn, move, care), each fitted to the person; a done row says one true thing.
    private func dailyPlanCard(_ steps: [LivingHome.Step], target: Int, today: LivingHome.Today) -> some View {
        let items: [PlanRow] = steps.enumerated().map { i, s in
            PlanRow(id: i, emoji: s.emoji, title: s.title, subtitle: s.subtitle, done: s.done, action: action(for: s))
        }
        let doneCount = items.filter { $0.done }.count
        let perfect = doneCount == items.count
        let gentle = today.shortNight || today.lowCheckIn || (today.energy ?? 5) <= 2 || today.bodyRest || today.flareOrPain || target <= 0
        let minute = homeHour * 60 + Calendar.current.component(.minute, from: clock)
        let usual = (learned?.routines ?? []).filter { abs($0.minute - minute) <= 60 }
            .sorted { abs($0.minute - minute) < abs($1.minute - minute) }.map(\.key)
        let candidates = steps.filter { step in
            switch step.kind {
            case .walk, .workout: return !gentle && !today.workedOutToday && homeHour < 21 && homeHour >= 5
            default: return true
            }
        }
        let next = LivingHome.holyStep(candidates, hour: homeHour, careFirst: gentle, routines: usual)
        let visible = moreToday ? items : items.filter { steps[$0.id].kind == next?.kind }
        var highlights = items.filter { $0.done }.map { tr($0.title) }
        if today.workedOutToday && !steps.contains(where: { $0.kind == .workout && $0.done }) { highlights.append(tr("Workout")) }
        let summary = highlights.isEmpty ? tr("Start at your own pace.") : tr("Completed") + " · " + highlights.joined(separator: " · ")
        return GlassCard {
            VStack(spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        T("Your day so far")
                            .font(.hs(15, .semibold)).foregroundStyle(HS.gold)
                        D(summary)
                            .font(.hs(14)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                        T(target > 0 && !today.bodyRest && !today.flareOrPain ? "\(self.steps.today.formatted()) / \(target.formatted()) steps" : "\(self.steps.today.formatted()) steps · Rest day")
                            .font(.hs(13)).foregroundStyle(HS.gold)
                    }
                    Spacer()
                    ZStack {
                        if HS.isRich {
                            Circle().inset(by: 2).stroke(HS.ringTrack, lineWidth: 4)
                            Circle().inset(by: 2).trim(from: 0, to: CGFloat(doneCount) / 4)
                                .stroke(HS.goldRing, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        } else {
                            Circle().stroke(HS.gold.opacity(0.18), lineWidth: 6)
                            Circle().trim(from: 0, to: CGFloat(doneCount) / 4)
                                .stroke(HS.gold.opacity(0.8), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        if doneCount == 0 {
                            Image(systemName: "sunrise").font(.scaled(15)).foregroundStyle(HS.gold).accessibilityHidden(true)
                        } else {
                            T("\(doneCount)/4").font(.hs(12, .semibold)).foregroundStyle(HS.text)
                        }
                    }.frame(width: 48, height: 48)
                }
                if !moreToday && !visible.isEmpty {
                    T(gentle ? "Take it easy" : homeHour < 12 ? "This morning" : homeHour < 17 ? "This afternoon" : "This evening")
                        .font(.hs(12, .semibold)).foregroundStyle(HS.gold).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(visible) { item in
                    Button(action: item.action) {
                        HStack(spacing: 12) {
                            ZStack {
                                if HS.isRich {
                                    // Done: a lit emerald bead with a dark check; not yet: a quiet navy (sand) mark.
                                    if item.done {
                                        Circle().fill(HS.doneCheck)
                                    } else {
                                        Circle().fill(HS.stepFill)
                                        Circle().strokeBorder(HS.stepEdge, lineWidth: 1)
                                    }
                                } else {
                                    Circle().fill(item.done ? HS.body.opacity(0.18) : HS.overlay(0.06))
                                    Circle().strokeBorder(item.done ? HS.body.opacity(0.6) : HS.overlay(0.15), lineWidth: 1)
                                }
                                T(item.done ? "✓" : item.emoji)
                                    .font(item.done ? .hs(13, .bold) : .hs(12))
                                    .foregroundStyle(item.done ? (HS.isRich ? HS.doneCheckInk : HS.body) : HS.text)
                            }.frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                T(item.title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                T(item.subtitle).font(.hs(11)).foregroundStyle(item.done && HS.isRich ? HS.doneSub : HS.textMuted)
                            }
                            Spacer()
                            if !item.done {
                                T("›").font(.hs(20)).foregroundStyle(HS.textMuted)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background { planRowFace(done: item.done) }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        // A Perfect Day is remembered by date, so tomorrow's Home can say so.
        .task(id: perfect) { if perfect { LivingHome.mark("perfect") } }
    }

    /// A row of today's plan: rich navy, deep emerald when done (Sea and Canvas Dark keep their soft tints).
    @ViewBuilder private func planRowFace(done: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        if HS.isRich {
            shape.fill(done ? HS.doneFill : HS.rowFill)
                .overlay(shape.strokeBorder(done ? HS.doneEdge : HS.rowEdge, lineWidth: 1))
        } else {
            shape.fill(done ? HS.body.opacity(0.08) : HS.overlay(0.04))
        }
    }

    // MARK: Verse

    /// Today's verse: chosen for the day from what today asks (comfort, rest, strength...), the usual rotation otherwise.
    /// Spanish and Wellness mode keep the usual rotation (the tagged list is King James only).
    struct TodaysVerse { let ref: String; let text: String; let recording: Int?; let reason: String? }

    private func todaysVerse(_ t: LivingHome.Today) -> TodaysVerse {
        let v = AppContent.verseOfTheDay()
        let usual = TodaysVerse(ref: v.ref, text: v.shown, recording: v.id, reason: nil)
        guard t.faith, !I18n.shared.spanish, let c = LivingHome.chosenVerse(need: LivingHome.verseNeed(t)) else { return usual }
        // Grace's recording only when it reads exactly this text.
        let rec = DailyVerses.all.first { $0.ref == c.verse.ref && $0.text == c.verse.text }?.id
        return TodaysVerse(ref: c.verse.ref, text: c.verse.text, recording: rec, reason: LivingHome.reasonLine(c.need))
    }

    private var verseCardData: VerseCard {
        let v = todaysVerse(living().today)
        if let m = verseInTranslation, m.ref == v.ref {
            return VerseCard(text: m.text, ref: tr(v.ref), translation: m.id, attribution: "", label: "Today's verse")
        }
        return VerseCard(text: v.text, ref: tr(v.ref), translation: I18n.shared.spanish ? "RVES" : "KJV", attribution: "", label: "Today's verse")
    }

    private func verseCard(_ given: TodaysVerse) -> some View {
        // The verse of the day in her chosen translation, when that translation is on this phone; KJV otherwise.
        let mine = verseInTranslation.flatMap { $0.ref == given.ref ? $0 : nil }
        let v = mine.map { TodaysVerse(ref: given.ref, text: $0.text, recording: nil, reason: given.reason) } ?? given
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("TODAY'S VERSE").font(.hs(11, .semibold)).tracking(1.4).foregroundStyle(HS.peach)
                if let reason = v.reason {
                    D(tr(reason)).font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                }
                D("“\(v.text)”").font(.hs(19)).foregroundStyle(HS.text).lineSpacing(5)
                HStack(spacing: 14) {
                    D("— \(tr(v.ref))").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    Spacer(minLength: 4)
                    ShareLink(item: VerseShare.text(v.text, tr(v.ref))) { T("Share ↗").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                        .simultaneousGesture(TapGesture().onEnded { ActivityLog.shared.add(.verse) })
                    Button { route = .memory } label: { T("Memorize →").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                        .buttonStyle(.plain)
                }
                HStack(spacing: 10) {
                    verseButton("Open", "book") { ActivityLog.shared.add(.verse); openVerse(v.ref) }
                    verseButton("Listen", "speaker.wave.2") { listenToVerse(v) }
                    verseButton("Image", "photo") { ActivityLog.shared.add(.verse); showVerseImage = true }
                }
            }
        }
    }

    private func verseButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { T(title) } icon: { Image(systemName: symbol).foregroundStyle(HS.isRich ? HS.gold : HS.text) }
                .font(.hs(13, .semibold)).foregroundStyle(HS.isRich ? HS.pillText : HS.text)
                .frame(maxWidth: .infinity).padding(.vertical, 9)
                .hsPill(Capsule(), fallback: HS.overlay(0.07), edge: HS.gold.opacity(0.3))
        }
        .buttonStyle(.plain)
    }

    private func openVerse(_ ref: String) {
        // "Psalm 121:1-2" → Psalms, 121, 1
        let parts = ref.split(separator: " ")
        guard let last = parts.last else { return }
        var book = parts.dropLast().joined(separator: " ")
        if book == "Psalm" { book = "Psalms" }
        let cv = last.split(separator: ":")
        let ch = Int(cv.first ?? "")
        let verse = cv.count > 1 ? Int(cv[1].split(separator: "-").first ?? "") : nil
        route = .bible(Bible.canonNames.contains(book) ? book : nil, ch, verse)
    }

    private func listenToVerse() {
        ActivityLog.shared.add(.verse)
        let v = AppContent.verseOfTheDay()
        VerseSpeaker.shared.speak("\(v.shown) \(tr(v.ref))", recording: "verse_\(v.id)_\(I18n.shared.spanish ? "es" : "en")")
    }

    /// Today's chosen verse read aloud: Grace's recording when there is one for this text; otherwise the verse opens
    /// in the Bible, where it can be heard (the phone's own voice is never used).
    private func listenToVerse(_ v: TodaysVerse) {
        guard let id = v.recording else { ActivityLog.shared.add(.verse); openVerse(v.ref); return }
        ActivityLog.shared.add(.verse)
        VerseSpeaker.shared.speak("\(v.text) \(tr(v.ref))", recording: "verse_\(id)_\(I18n.shared.spanish ? "es" : "en")")
    }

    // MARK: Tiles

    private var tiles: some View {
        let cycleTitle = male ? "Men" : Vitality.isOn ? "Vitality" : "Cycle"
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                tile("Faith", "Pray, read and listen", "heart.fill", HS.peachHex, 0xC77D92) { router.open(tab: 1, faith: 0) }
                tile("Fitness", "Steps and walks", "figure.walk", HS.goldEdgeHex, HS.goldEdgeHex) { router.open(tab: 2) }
            }
            HStack(spacing: 14) {
                tile(cycleTitle, male ? "Strength and energy" : Vitality.isOn ? "Strength, balance and this season" : "Your rhythm, day by day",
                     male ? "dumbbell" : Vitality.isOn ? "leaf" : "camera.macro", 0xE57A9E, 0xD27C86) { router.open(tab: 3) }
                tile("Sleep", "Stories and night prayers", "moon.stars", 0x64A5E8, 0x5FA3A8) { route = .sleep }
            }
        }
    }

    @ViewBuilder
    private func tile(_ title: String, _ sub: String, _ symbol: String, _ tint: UInt32, _ glow: UInt32, sleepLink: Bool = false, action: @escaping () -> Void = {}) -> some View {
        if sleepLink {
            NavigationLink { SleepView() } label: { tileFace(title, sub, symbol, tint, glow) }.buttonStyle(.plain)
        } else {
            Button(action: action) { tileFace(title, sub, symbol, tint, glow) }.buttonStyle(.plain)
        }
    }

    private func tileFace(_ title: String, _ sub: String, _ symbol: String, _ tint: UInt32, _ glow: UInt32) -> some View {
        Group {
            GlassCard(glow: Color(hex: glow)) {
                VStack(alignment: .leading, spacing: 0) {
                    IconBadge(symbol: symbol, size: 40, tint: tint)
                    T(title).font(.hs(17, .semibold)).foregroundStyle(HS.text).padding(.top, 14)
                    T(sub).font(.hs(12)).foregroundStyle(HS.textMuted).lineLimit(2).padding(.top, 2)
                }
                .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            }
        }
    }

    // MARK: Quick Access

    private struct ShortcutItem: Identifiable {
        let id: Int; let emoji: String; let label: String; let action: () -> Void
    }

    private var quickAccess: some View {
        let items: [ShortcutItem] = [
            ShortcutItem(id: 0, emoji: "💬", label: "Faith Chat",  action: { route = .faithCoach }),
            ShortcutItem(id: 1, emoji: "🎧", label: "Sanctuary",   action: { route = .sanctuary }),
            ShortcutItem(id: 2, emoji: "🚶", label: "Prayer Walk", action: { route = .walk }),
            ShortcutItem(id: 3, emoji: "📋", label: "Prayer List", action: { route = .prayer }),
            ShortcutItem(id: 4, emoji: "📔", label: "Journal",     action: { route = .journal }),
            ShortcutItem(id: 5, emoji: "⭕", label: "Circles",     action: { route = .circles }),
        ]
        return GlassCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                T("Quick Access").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(items) { item in
                        Button(action: item.action) {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.08))
                                    T(item.emoji).font(.hs(22))
                                }.frame(height: 48)
                                T(item.label).font(.hs(11, .medium)).foregroundStyle(HS.text).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: This week and help

    private func weekStrip(_ faith: Bool) -> some View {
        let today = AppStore.dayKey()
        let summary = LivingHome.weekSummary(faith: faith, prayedDays: LivingHome.count(store.prayerDays, days: 7, today: today),
                                             stepsByDay: LivingHome.stepHistory(), today: today)
        return Button { route = .recap } label: {
            GlassCard(padding: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.clock").font(.scaled(20)).foregroundStyle(HS.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        T("This week").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        // The last 7 days against the 7 before (Living Home).
                        D(tr(summary)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    D("›").font(.hs(22)).foregroundStyle(HS.gold)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "phone").font(.scaled(13)).foregroundStyle(HS.textMuted)
            Button { router.open(tab: 1, faith: 4) } label: { T("Safety help").font(.hs(13)).foregroundStyle(HS.textMuted) }
            Spacer()
        }
        .padding(.horizontal, 6)
    }
}

/// Reads a verse aloud in the app's language: Grace's Kokoro recording when the app ships one for it
/// (Resources/verses, made by tools/gen_verses.py), never the phone's own voice.
@MainActor
final class VerseSpeaker {
    static let shared = VerseSpeaker()
    private var player: AVAudioPlayer?
    func speak(_ text: String, recording: String? = nil) {
        SermonPlayer.shared.stop(); MusicPlayer.shared.stop(); BibleListening.shared.stop()
        player?.stop(); player = nil
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let name = recording, let url = Bundle.main.url(forResource: name, withExtension: "mp3"),
           let p = try? AVAudioPlayer(contentsOf: url) {
            player = p
            p.play()
            return
        }
        // No recording of this verse: nothing is spoken (the phone's own voice is never used).
    }
}

/// Day 4 of the first week for men (and anyone who hasn't set a gender): a daily step goal.
struct StepGoalSheet: View {
    @SealedStorage("stepGoal") private var goal = 8000
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: "Your step goal") {
            VStack(spacing: 18) {
                D(goal.formatted()).font(.hs(40, .semibold)).foregroundStyle(HS.text)
                T("steps a day").font(.hs(14)).foregroundStyle(HS.textMuted)
                Stepper(tr("Daily goal"), value: $goal, in: 2000...30000, step: 500).foregroundStyle(HS.text)
                GoldButton(title: "Save") { ActivityLog.shared.add(.tracker); dismiss() }
            }
            .padding(24)
        }
        .presentationDetents([.medium])
    }
}

/// Android's HarmonyRingsGraphic: the day's score on a gold outer ring, with four overlapping rings for faith, body,
/// cycle and mind (gold, champagne, slate and navy blue), and the percentage in the middle.
struct HarmonyRings: View {
    let score: Int
    let faith: Double, steps: Double, mind: Double, cycle: Double

    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let cx = size.width / 2, cy = size.height / 2
                let outerR = cx * 0.90
                let light = HS.isLight
                let outer = Path(ellipseIn: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2))
                ctx.stroke(outer, with: .color(light ? Color(hex: 0xD9CAC4) : Color.white.opacity(0.10)), lineWidth: 4)
                let sweep = Double(min(100, max(0, score))) / 100 * 360
                if sweep > 0 {
                    var arc = Path()
                    arc.addArc(center: CGPoint(x: cx, y: cy), radius: outerR, startAngle: .degrees(-90), endAngle: .degrees(-90 + sweep), clockwise: false)
                    ctx.stroke(arc, with: .conicGradient(Gradient(colors: [Color(hex: 0xF7E3B0), Color(hex: 0xEBC984), Color(hex: 0xBD914C), Color(hex: 0xF7E3B0)]),
                                                         center: CGPoint(x: cx, y: cy), angle: .degrees(0)),
                               style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
                let subR = cx * 0.40, off = cx * 0.23, stroke = 4.2
                let rings: [(CGPoint, UInt32, Double)] = [
                    // Gold and champagne for faith and steps, muted slate and navy blue for cycle and mind.
                    (CGPoint(x: cx - off, y: cy - off), 0xE2BE76, faith),
                    (CGPoint(x: cx + off, y: cy - off), 0xE8CC93, steps),
                    (CGPoint(x: cx + off, y: cy + off), 0x8A93A8, cycle),
                    (CGPoint(x: cx - off, y: cy + off), 0x5B7BB0, mind),
                ]
                for (c, hex, p) in rings {
                    let a = 0.70 + 0.30 * min(1, max(0, p))
                    let circle = Path(ellipseIn: CGRect(x: c.x - subR, y: c.y - subR, width: subR * 2, height: subR * 2))
                    ctx.stroke(circle, with: .color(Color(hex: hex).opacity(0.18 * a)), lineWidth: stroke * 3)
                    ctx.stroke(circle, with: .color(Color(hex: hex).opacity(a)), lineWidth: stroke)
                }
                let inner = Path(ellipseIn: CGRect(x: cx - cx * 0.27, y: cy - cx * 0.27, width: cx * 0.54, height: cx * 0.54))
                ctx.fill(inner, with: .color(light ? Color.white.opacity(0.85) : HS.deepInk.opacity(0.92)))
                ctx.stroke(inner, with: .color(light ? Color(hex: 0xE2D2CC) : Color.white.opacity(0.16)), lineWidth: 1)
            }
            D("\(score)%").font(.hs(18)).foregroundStyle(HS.text).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Today's harmony") + " \(score)%")
    }
}

/// Android's StatRing inside the glass look: a thin peach ring (gold on Light) with the value in the middle.
struct StatRing: View {
    let progress: Double
    let value: String
    var body: some View {
        ZStack {
            Circle().stroke(HS.overlay(0.10), lineWidth: 2.7)
            Circle().trim(from: 0, to: min(1, max(0, progress)))
                .stroke(HS.isLight ? Color(hex: 0xC9A14A) : HS.peachTone, style: StrokeStyle(lineWidth: 2.7, lineCap: .round))
                .rotationEffect(.degrees(-90))
            D(value).font(.hs(16)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}

/// The small pulse line on "Find Your Calm".
struct PulseWaveSpark: View {
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height, mid = h * 0.55
            var p = Path()
            p.move(to: CGPoint(x: 0, y: mid))
            for (x, y) in [(0.22, mid / h), (0.34, 0.15), (0.48, 0.90), (0.62, 0.25), (0.74, mid / h), (1.0, mid / h)] {
                p.addLine(to: CGPoint(x: w * x, y: h * y))
            }
            ctx.stroke(p, with: .color(HS.peach.opacity(0.75)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// Android's HolyStepsMark: two flames in a pink → violet → blue and pink → green gradient.
struct HolyStepsMark: View {
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            func flame(_ dx: CGFloat, _ dy: CGFloat) -> Path {
                func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x + dx) * w, y: (y + dy) * h) }
                var p = Path()
                p.move(to: pt(0.40, 0.10))
                p.addCurve(to: pt(0.34, 0.54), control1: pt(0.16, 0.22), control2: pt(0.14, 0.40))
                p.addCurve(to: pt(0.38, 0.94), control1: pt(0.52, 0.66), control2: pt(0.50, 0.80))
                p.addCurve(to: pt(0.48, 0.47), control1: pt(0.64, 0.82), control2: pt(0.68, 0.62))
                p.addCurve(to: pt(0.40, 0.10), control1: pt(0.32, 0.36), control2: pt(0.30, 0.22))
                p.closeSubpath()
                return p
            }
            let left = flame(-0.08, 0.04), right = flame(0.16, -0.04)
            let lg = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0xEFA4B8), Color(hex: 0xB28BE0), Color(hex: 0x7FA8EC)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
            let rg = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0xF0A6B9), Color(hex: 0xD8A9C9), Color(hex: 0x8FD0A8)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h))
            var glow = ctx
            glow.opacity = 0.25
            glow.stroke(left, with: lg, lineWidth: w * 0.10)
            glow.stroke(right, with: rg, lineWidth: w * 0.10)
            ctx.fill(left, with: lg)
            ctx.fill(right, with: rg)
        }
        .accessibilityHidden(true)
    }
}

/// Android's night clock face (HomeScreen.kt NightHome): a half circle from 9 PM to 5 AM with ticks at 9, 11, 1, 3
/// and 5, the lit arc for how much of the night has passed, a glowing dot for now, an open ring at the usual
/// wind-down time when one is known, and the big time in the middle.
struct NightDial: View {
    /// Minutes of the day, continuing past midnight (9 PM = 1260, 1:30 AM = 1650, 5 AM = 1740).
    let nowMinutes: Int
    var usualMinutes: Int? = nil

    static func frac(_ m: Int) -> Double { min(1, max(0, Double(m - 1260) / 480)) }
    static func clock(_ m: Int) -> String {
        let h24 = (m / 60) % 24, mm = m % 60
        let h12 = h24 % 12 == 0 ? 12 : h24 % 12
        return String(format: "%d:%02d %@", h12, mm, h24 < 12 ? "AM" : "PM")
    }

    var body: some View {
        let cream = HS.text, peach = HS.italic
        ZStack(alignment: .bottom) {
            Canvas { ctx, size in
                let r = min(size.width * 0.44, size.height - 60)
                let c = CGPoint(x: size.width / 2, y: size.height - 20)
                func at(_ f: Double, _ rr: CGFloat = r) -> CGPoint {
                    let a = Double.pi * (1 + f)
                    return CGPoint(x: c.x + rr * CGFloat(cos(a)), y: c.y + rr * CGFloat(sin(a)))
                }
                func arc(_ to: Double) -> Path {
                    var p = Path(); p.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * to), clockwise: false); return p
                }
                ctx.stroke(arc(1), with: .color(cream.opacity(0.18)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                let f = Self.frac(nowMinutes)
                if f > 0 { ctx.stroke(arc(f), with: .color(peach.opacity(0.65)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)) }
                if let u = usualMinutes {
                    let p = at(Self.frac(u))
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(cream.opacity(0.8)), lineWidth: 1.2)
                }
                for (tf, label) in [(0.0, "9 PM"), (0.25, "11 PM"), (0.5, "1 AM"), (0.75, "3 AM"), (1.0, "5 AM")] {
                    var tick = Path(); tick.move(to: at(tf, r - 5)); tick.addLine(to: at(tf, r + 5))
                    ctx.stroke(tick, with: .color(cream.opacity(0.35)), lineWidth: 1)
                    let lp = at(tf, r + 20)
                    let y = (tf == 0 || tf == 1) ? c.y + 16 : lp.y + 4
                    ctx.draw(Text(label).font(.hs(10)).foregroundColor(cream.opacity(0.59)), at: CGPoint(x: min(max(lp.x, 22), size.width - 22), y: y))
                }
                let p = at(f)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 18, y: p.y - 18, width: 36, height: 36)),
                         with: .radialGradient(Gradient(colors: [peach.opacity(0.45), .clear]), center: p, startRadius: 0, endRadius: 18))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(peach))
            }
            VStack(spacing: 0) {
                D(Self.clock(usualMinutes ?? nowMinutes)).font(.hs(40, .light)).tracking(-0.5).foregroundStyle(HS.text)
                T(usualMinutes != nil ? "your usual wind-down" : "time to slow down").font(.hs(13)).foregroundStyle(HS.textMuted)
                D(tr("now") + " " + Self.clock(nowMinutes)).font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.top, 2)
            }
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity).frame(height: 250)
        .accessibilityElement(children: .combine)
    }
}

/// Android's NightTogetherPanel: the day's main areas (Activity, Faith, and the cycle/men/vitality area) as one
/// heartbeat line that draws itself in, a beat per area as high as its progress, the value and label under each;
/// ring or watch readings (readiness, sleep, resting heart rate) on a quiet line beneath. Each part opens its area.
struct NightTogetherPanel: View {
    let stats: [HomeView.NightStat]
    @State private var reveal: CGFloat = 0
    private static let extraLabels: Set<String> = ["Readiness", "Sleep", "Heart rate"]

    var body: some View {
        let main = Array(stats.filter { !Self.extraLabels.contains($0.label) }.prefix(3))
        let extra = stats.filter { Self.extraLabels.contains($0.label) }
        if !main.isEmpty {
            let heights = main.map { CGFloat(min(1, max(0.08, $0.progress ?? 0.45))) }
            VStack(spacing: 0) {
                ZStack {
                    BeatLine(heights: heights).stroke(HS.goldButton.opacity(0.10), lineWidth: 1)
                    BeatLine(heights: heights).trim(from: 0, to: reveal)
                        .stroke(HS.goldButton, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    GeometryReader { g in
                        let seg = g.size.width / CGFloat(main.count)
                        ForEach(Array(heights.enumerated()), id: \.offset) { i, f in
                            if f >= 0.999 && reveal >= (CGFloat(i) + 0.6) / CGFloat(main.count) {
                                ZStack {
                                    Circle().fill(HS.italic.opacity(0.25)).frame(width: 12, height: 12)
                                    Circle().fill(HS.italic).frame(width: 5, height: 5)
                                }
                                .position(x: seg * CGFloat(i) + seg / 2, y: 4)
                            }
                        }
                    }
                    HStack(spacing: 0) {
                        ForEach(main) { s in
                            Button(action: s.open) { Color.clear.contentShape(Rectangle()) }.buttonStyle(.plain)
                                .accessibilityLabel(Text(tr("Open") + " " + tr(s.label)))
                        }
                    }
                }
                .frame(height: 64)
                HStack(spacing: 0) {
                    ForEach(main) { s in
                        Button(action: s.open) {
                            VStack(spacing: 0) {
                                D(tr(s.value)).font(.hs(13)).foregroundStyle(HS.text).lineLimit(1)
                                T(s.label).font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1)
                            }.frame(maxWidth: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if !extra.isEmpty {
                    HStack {
                        ForEach(Array(extra.enumerated()), id: \.offset) { i, s in
                            if i > 0 { Spacer() }
                            Button(action: s.open) {
                                HStack(spacing: 0) {
                                    D(tr(s.label == "Heart rate" ? "Resting" : s.label) + " ").font(.hs(11)).foregroundStyle(HS.textMuted)
                                    D(s.label == "Heart rate" ? s.value + " bpm" : tr(s.value)).font(.hs(11)).foregroundStyle(HS.text)
                                }.lineLimit(1).padding(.vertical, 2)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4).padding(.top, 10)
                }
            }
            .padding(.horizontal, 20)
            .onAppear { withAnimation(.timingCurve(0.4, 0, 0.2, 1, duration: 1.4)) { reveal = 1 } }
        }
    }
}

/// The heartbeat path behind NightTogetherPanel (Android's Path in NightTogetherPanel).
struct BeatLine: Shape {
    let heights: [CGFloat]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width, h = rect.height, base = h * 0.66
        let seg = w / CGFloat(max(1, heights.count))
        p.move(to: CGPoint(x: 0, y: base))
        for (i, f) in heights.enumerated() {
            let cx = seg * CGFloat(i) + seg / 2
            let up = (base - 4) * f
            let dip = (h - base - 4) * (0.35 + 0.65 * f)
            p.addLine(to: CGPoint(x: cx - 14, y: base))
            p.addLine(to: CGPoint(x: cx - 8, y: base - 6 * f))
            p.addLine(to: CGPoint(x: cx - 3, y: base + 4))
            p.addLine(to: CGPoint(x: cx, y: base - up))
            p.addLine(to: CGPoint(x: cx + 5, y: base + dip))
            p.addLine(to: CGPoint(x: cx + 10, y: base))
        }
        p.addLine(to: CGPoint(x: w, y: base))
        return p
    }
}

/// Home's QR scan: the camera sheet, then what the code held. A link shows its full address before it opens.
private struct QRScanFlow: ViewModifier {
    @Binding var show: Bool
    @Binding var scanned: String?
    @EnvironmentObject private var store: AppStore
    /// A computer's Link code: Link opens from Home itself once the camera sheet has gone.
    @State private var pendingLink: LinkBox?
    @State private var linkShown: LinkBox?
    private var link: URL? { scanned.flatMap { URL(string: $0) }.flatMap { ["https", "http"].contains($0.scheme?.lowercased() ?? "") ? $0 : nil } }
    private var ours: Bool { link?.host?.lowercased().hasSuffix("holysteps.org") == true }
    private var title: String { link == nil ? tr("QR code") : ours ? tr("HolySteps link") : tr("Open this link?") }
    private var message: String { (scanned ?? "") + (link != nil && !ours ? "\n\n" + tr("Only open links you trust.") : "") }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $show, onDismiss: { linkShown = pendingLink; pendingLink = nil }) {
                QRScanSheet(onFound: { text in show = false; scanned = text.trimmingCharacters(in: .whitespacesAndNewlines) },
                            onLink: { pendingLink = LinkBox(pairing: $0) })
            }
            .fullScreenCover(item: $linkShown) { box in
                QuickRouteScreen(route: .link(box.pairing))
                    .environmentObject(store).environmentObject(I18n.shared).environmentObject(Appearance.shared)
            }
            .alert(title, isPresented: Binding(get: { scanned != nil }, set: { if !$0 { scanned = nil } })) {
                if let u = link { Button(tr("Open")) { UIApplication.shared.open(u); scanned = nil } }
                else { Button(tr("Copy")) { UIPasteboard.general.string = scanned; scanned = nil } }
                Button(tr("Close"), role: .cancel) { scanned = nil }
            } message: { Text(message) }
    }
}


/// Today's verse in the translation chosen in the Bible reader: read from that translation's text when it's already
/// downloaded on this phone (no download just for this), or nil (the card keeps the KJV text).
enum VerseInTranslation {
    static func find(ref: String, translationId: String) async -> String? {
        guard translationId != "KJV", !I18n.shared.spanish else { return nil }
        guard await BibleRepository.shared.downloadedIds().contains(translationId),
              let t = try? await BibleRepository.shared.load(translationId) else { return nil }
        // "John 3:16", "Psalm 23:1-3", "1 John 4:19"
        let parts = ref.split(separator: " ")
        guard let last = parts.last else { return nil }
        var book = parts.dropLast().joined(separator: " ")
        if book == "Psalm" { book = "Psalms" }
        let cv = last.split(separator: ":")
        guard cv.count == 2, let ch = Int(cv[0]) else { return nil }
        let range = cv[1].replacingOccurrences(of: "–", with: "-").split(separator: "-").compactMap { Int($0) }
        guard let from = range.first else { return nil }
        let to = range.count > 1 ? range[1] : from
        let verses = t.chapter(book, ch)
        guard from >= 1, to >= from, to <= verses.count else { return nil }
        let text = verses[(from - 1)..<to].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

private struct RestoreRetryBar: View {
    @ObservedObject private var backup = BackupRunner.shared
    private var owner: String { UserDefaults.hs.string(forKey: Account.retryKey) ?? "" }
    @ObservedObject private var session = ServerAccount.shared
    @State private var confirm = false
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        if !owner.isEmpty, owner == session.uid, Account.status.signedIn {
            HStack {
                T(busy ? "Restoring…" : failed ? "Restore failed again." : "Couldn’t restore saved data.")
                Spacer()
                Button(tr("Retry restore")) { confirm = true }
                    .disabled(busy)
            }
            .font(.subheadline).padding(.horizontal).frame(minHeight: 44)
            .background(.regularMaterial)
            .alert(tr("Restore saved data?"), isPresented: $confirm) {
                Button(tr("Cancel"), role: .cancel) {}
                Button(tr("Restore"), role: .destructive) {
                    let uid = owner
                    busy = true
                    Task { @MainActor in
                        let restored = await Account.retryRestore(owner: uid)
                        failed = !restored
                        busy = false
                    }
                }
            } message: {
                T("Restoring can replace changes made on this phone since your last backup.")
            }
        }
    }
}
