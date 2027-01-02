import SwiftUI

/// Focus limits the bottom bar. A card, search result or reminder may temporarily
/// open a different page without changing that preference.
struct RootTabs {
    let bar: [Int]
    let pages: [Int]
    let active: Int

    init(focus: Int, teen: Bool, target: Int, routedFocus: Int?) {
        let visible = !teen && (1...3).contains(focus) ? [0, focus, 4] : Array(0..<5)
        let temporary = routedFocus == focus && (1...3).contains(target) && !visible.contains(target)
        bar = visible
        pages = temporary ? (visible + [target]).sorted() : visible
        active = pages.contains(target) ? target : 0
    }
}

/// Adult focus mode keeps Home and Profile available alongside the chosen area.
/// Each page maintains its own navigation and scroll position.
struct RootTabView: View {
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var serverAccount = ServerAccount.shared
    @ObservedObject private var nightChoice = NightChoice.shared
    @EnvironmentObject var i18n: I18n
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var appearance: Appearance
    @ObservedObject private var router = TabRouter.shared
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"
    /// Wellness mode: the second tab is "Mind" with a neutral icon, never "Faith" with a cross (Android Navigation.kt).
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue
    @SealedStorage("focusedTab") private var focusedTab = 0
    private var layout: RootTabs {
        RootTabs(focus: focusedTab, teen: TeenProfile.isTeen, target: router.tab, routedFocus: router.routedFocus)
    }
    private var tab: Int { layout.active }
    /// Bumped once when the tabs first appear, so every page is built fresh outside any launch animation.
    @State private var pagesBuilt = 0
    private var tabs: [(label: String, symbol: String)] {
        [("Home", "house.fill"), contentMode == ContentMode.wellness.rawValue ? ("Mind", "leaf") : ("Faith", "cross"), ("Fitness", "shoeprints.fill"),
         TeenProfile.isTeen ? (store.gender == "female" ? ("My Cycle", "arrow.triangle.2.circlepath") : ("Body & Mind", "figure.mind.and.body"))
            : store.gender == "male" ? ("Men", "dumbbell")
            : store.gender != "female" ? ("Wellness", "heart")
            : lifeStage == "POSTMENOPAUSE" ? ("Vitality", "leaf") : ("Cycle", "arrow.triangle.2.circlepath"),
         ("Profile", "person")]
    }

    var body: some View {
        // Only the current owner can read a saved preference, and Home stays usable offline.
        // Keep one navigation surface across rotation and window resizing.
        tabContent
        .task(id: [serverAccount.uid ?? "", store.gender, phase == .active ? "active" : "away"]) {
            guard phase == .active, Account.status.signedIn else { return }
            await Account.syncWellness(into: store)
        }
        .fullScreenCover(item: $router.quick) { QuickRouteScreen(route: $0).environmentObject(store).environmentObject(i18n).environmentObject(appearance) }
        // Drop an old temporary route when switching focus. Keep Profile open while editing settings.
        .onChange(of: focusedTab) { _ in router.tab = tab }
        // The activity timeline starts on the tab showing. The router notes later switches.
        .onAppear {
            if router.tab != tab { router.tab = tab }
            AppTelemetry.tab(router.tab, faithSection: router.faithTab)
            if pagesBuilt == 0 { DispatchQueue.main.async { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { pagesBuilt = 1 } } }
        }
    }

    private var tabContent: some View {
        // The screens sit above the bar, never under it (Android's Scaffold gives them the bar's height as padding).
        VStack(spacing: 0) {
            // A child with a tall intrinsic size (including a hidden tab) must never
            // increase the height reported to the stack after an iPad rotation.
            Color.clear.overlay {
                ZStack {
                    HSBackground()
                    // The pages in the bar stay alive, each keeping its navigation and scroll position.
                    // A temporary destination joins them until the next tap. Building only the chosen page broke switching in CI,
                    // so this is back to the shape that passes. What blanked the hidden pages on an upgraded iPhone was the
                    // first build happening inside the age gate's closing animation: the pages are now rebuilt once, right
                    // after the tabs appear (pagesBuilt), outside any animation, and the gate closes without one.
                    ForEach(layout.pages, id: \.self) { i in
                        page(i)
                            .opacity(tab == i ? 1 : 0)
                            // The shown tab sits on top, so its own navigation (pushing a screen) works.
                            .zIndex(tab == i ? 1 : 0)
                            .allowsHitTesting(tab == i)
                            .accessibilityHidden(tab != i)
                    }
                    .id(pagesBuilt)
                }
            }
            .clipped()
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            // A soft scrim behind the clock and battery, so text scrolling up doesn't run under them.
            .overlay(alignment: .top) {
                GeometryReader { g in
                    LinearGradient(colors: [HS.bgTop.opacity(0.7), HS.bgTop.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: g.safeAreaInsets.top + 14)
                        .offset(y: -g.safeAreaInsets.top)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            // An ambient sound (rain, white noise) always shows here with Stop, so it never plays unseen.
            AmbientChip()
            NowPlayingBar()
            bar.layoutPriority(1).zIndex(2)
        }
        .background(HS.bgBottom.ignoresSafeArea())
        .environment(\.locale, i18n.locale)
        .environment(\.font, .hs(16))
        .id("\(i18n.language)-\(appearance.mode.rawValue)")   // redraw every screen in the new language or look
    } // end tabContent

    @ViewBuilder
    private func page(_ i: Int) -> some View {
        switch i {
        // Rebuilt when "Show everything" is tapped on the night Home: Home didn't redraw itself for that tap.
        case 0: HomeView().id(nightChoice.night)
        // Wellness mode: the Mind tab (no Bible, prayer or church content); Faith mode: the Faith tab.
        case 1:
            if contentMode == ContentMode.wellness.rawValue { MindView() } else { FaithView() }
        case 2: FitnessView()
        case 3: CycleView()
        default: ProfileView()
        }
    }

    private var bar: some View {
        let selected = HS.isLight ? Color(hex: 0x875207) : HS.peach
        return HStack(spacing: 0) {
            ForEach(layout.bar, id: \.self) { i in
                let item = tabs[i]
                let active = tab == i
                Button { router.tab = i } label: {
                    VStack(spacing: 4) {
                        icon(item.symbol, size: 20).frame(minHeight: 23)
                        T(item.label).font(.hs(11, active ? .bold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(active ? selected : HS.textMuted)
                    .padding(.top, 9).padding(.bottom, 4)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .overlay(alignment: .top) {
                        if active { Capsule().fill(selected).frame(width: 31, height: 3) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bottom-\(i)")
                .accessibilityLabel(tr(item.label))
                .accessibilityAddTraits(active ? [.isSelected, .isButton] : .isButton)
            }
        }
        .background(barFill.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(HS.text.opacity(0.1)).frame(height: 1) }
    }

    private var barFill: Color {
        switch appearance.mode {
        case .dark: Color(hex: 0x151D1A)
        case .canvasLight: Color(hex: 0xFFFDF9)
        case .sea, .canvasDark: HS.tabBarBottom
        }
    }

    @ViewBuilder
    private func icon(_ symbol: String, size: CGFloat) -> some View {
        if symbol == "cross" { CrossShape().stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round)).frame(width: size + 2, height: size + 2) }
        else { Image(systemName: symbol).font(.scaled(size, weight: .regular)) }
    }
}

/// Which tab is showing, so a card on one tab can open another (Android's onNavigate to a top-level route).
final class TabRouter: ObservableObject {
    static let shared = TabRouter()
    // Publish the requested page and its origin together. Startup and bar selections
    // are ordinary selections, never a request to reveal a hidden destination.
    @Published private var destination: (tab: Int, routedFocus: Int?) = (0, nil) {
        didSet {
            if destination.tab != oldValue.tab {
                FeatureUse.shared.use(Self.tabKey(tab))
                AppTelemetry.tab(tab, faithSection: faithTab)
            }
        }
    }
    var tab: Int {
        get { destination.tab }
        set { destination = (newValue, nil) }
    }
    var routedFocus: Int? { destination.routedFocus }
    /// The tab's name as Android's routes call it, so both apps count the same tab the same way.
    static func tabKey(_ i: Int) -> String {
        switch i {
        case 0: return "home"
        case 1: return "faith"
        case 2: return "walk"
        case 3:
            let d = UserDefaults.hs
            if TeenProfile.isTeen { return d.string(forKey: "gender") == "female" ? "cycle" : "teen_body_mind" }
            if d.string(forKey: "gender") == "male" { return "mens_health" }
            guard d.string(forKey: "gender") == "female" else { return "profile" }
            return d.string(forKey: "lifeStage") == "POSTMENOPAUSE" ? "vitality" : "cycle"
        default: return "profile"
        }
    }
    /// Faith's section: 0 Today, 1 Pray, 2 Bible, 3 Listen, 4 Mind, 5 Together.
    @Published var faithTab = 0 { didSet { if faithTab != oldValue && tab == 1 { AppTelemetry.faithSection(faithTab) } } }
    /// A screen a Siri shortcut, the Action button, a link or a tapped reminder asked for. In Teen Mode a screen Teen
    /// Mode hides is never opened this way (TeenProfile.allows).
    /// A link, Siri shortcut or tapped reminder opens nothing while a child's space (Kids mode) is open: it would go over
    /// it, or under it into the grown-up app, without the parent PIN.
    @Published var quick: QuickRoute? { didSet { if let q = quick, KidsMode.active || !TeenProfile.allows(q) { quick = nil } } }

    func open(tab: Int, faith: Int? = nil) {
        guard (0...4).contains(tab) else { return }
        if let faith { faithTab = faith }
        destination = (tab, UserDefaults.hs.integer(forKey: "focusedTab"))
    }

    /// Where a tapped notification goes (its userInfo "route"), like Android's open_route: "feature:<search title>",
    /// "tab:<n>", "walk", or the older "cycle" and "wellness" (the Women or Men tab).
    @MainActor func open(route: String) {
        if route == "cycle" || route == "wellness" { open(tab: 3); return }
        if route == "walk" { open(tab: 2); return }
        // A daily listening or declarations reminder: open the Audio Sanctuary and start that day's session.
        if route.hasPrefix("listen:") {
            UserDefaults.hs.set(String(route.dropFirst("listen:".count)), forKey: "listen.autoplay")
            open(route: "feature:Audio Sanctuary"); return
        }
        if route.hasPrefix("tab:"), let n = Int(route.dropFirst(4)), (0...4).contains(n) { open(tab: n); return }
        // A guided routine from Coach.routines, by id (the morning stretch nudge's "routine:wake_stretch").
        // A step milestone (StepMilestones): the Fitness tab, with the milestone's study card over it.
        if route.hasPrefix("milestone:") { open(tab: 2); quick = .stepMilestone(String(route.dropFirst("milestone:".count))); return }
        if route.hasPrefix("routine:") { quick = .routine(String(route.dropFirst("routine:".count))); return }
        guard route.hasPrefix("feature:") else { return }
        // Reminders scheduled before the rename still say "Sleep stories".
        let title = AppFeature.renamed(String(route.dropFirst("feature:".count)))
        let gender = UserDefaults.hs.string(forKey: "gender") ?? ""
        guard let f = AppFeature.all(gender: gender).first(where: { $0.title == title }) else { return }
        switch f.target {
        case .tab(let t, let faith): open(tab: t, faith: faith)
        case .sleep: quick = .feature("Bedtime stories")
        case .view: quick = .feature(title)
        }
    }
}

/// The thin outline cross Android draws for the Faith tab ("M12,3 L12,21 M6.5,8.5 L17.5,8.5" on a 24 grid).
struct CrossShape: Shape {
    func path(in r: CGRect) -> Path {
        let s = min(r.width, r.height) / 24
        var p = Path()
        p.move(to: CGPoint(x: r.minX + 12 * s, y: r.minY + 3 * s)); p.addLine(to: CGPoint(x: r.minX + 12 * s, y: r.minY + 21 * s))
        p.move(to: CGPoint(x: r.minX + 6.5 * s, y: r.minY + 8.5 * s)); p.addLine(to: CGPoint(x: r.minX + 17.5 * s, y: r.minY + 8.5 * s))
        return p
    }
}

/// Android's GlobalNowPlayingBar: what's playing anywhere in the app, with a stop button, above the tab bar.
struct NowPlayingBar: View {
    @ObservedObject private var sermon = SermonPlayer.shared
    @ObservedObject private var bible = BibleListening.shared
    @ObservedObject private var music = MusicPlayer.shared

    var body: some View {
        let item: (symbol: String, label: String, stop: () -> Void, open: (() -> Void)?)? = {
            if sermon.active && sermon.playing { return ("mic", tr(sermon.sermon?.title ?? "Audio"), { sermon.stop() }, nil) }
            if bible.active && bible.playing {
                // Tapping the bar goes back to what's being read: the ancient books have their own reader (it opens at
                // the chapter Grace is on); the Bible is Faith → Bible.
                let open: () -> Void = bible.translation == AncientWritings.id
                    ? { TabRouter.shared.quick = .feature("Other ancient writings") }
                    : { TabRouter.shared.open(tab: 1, faith: 2) }
                return ("book", bible.title.isEmpty ? tr("Bible") : bible.title, { bible.stop() }, open)
            }
            if music.active && music.playing { return ("headphones", tr(music.current?.title ?? "Music"), { music.stop() }, nil) }
            return nil
        }()
        if let item {
            HStack(spacing: 10) {
                Image(systemName: item.symbol).font(.scaled(17)).foregroundStyle(HS.textSecondary)
                VStack(alignment: .leading, spacing: 1) {
                    T("Now playing").font(.hs(10)).foregroundStyle(HS.textMuted)
                    D(item.label).font(.hs(13)).foregroundStyle(HS.text).lineLimit(1)
                }
                Spacer()
                if item.open != nil {
                    Image(systemName: "chevron.up").font(.scaled(13, weight: .semibold)).foregroundStyle(HS.textMuted)
                }
                Button(action: item.stop) {
                    Image(systemName: "stop.circle.fill").font(.scaled(24)).foregroundStyle(HS.peach).frame(width: 44, height: 44)
                }
                .accessibilityLabel(tr("Stop audio"))
            }
            .padding(.leading, 16).padding(.trailing, 4).padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { item.open?() }
            .accessibilityAction(named: tr("Open player")) { item.open?() }
            .background(HS.cardFill)
            .overlay(alignment: .bottom) { Rectangle().fill(HS.gold.opacity(0.25)).frame(height: 1) }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
