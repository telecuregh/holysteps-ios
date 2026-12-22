import SwiftUI

/// The five tabs with Android's Harmony tab bar (navigation/Navigation.kt HolyStepsTabBar): icons only, on a plum
/// gradient with a hairline gold edge; the chosen tab glows violet behind a peach icon, with a gold line above it.
/// Each tab has its own navigation, and the bar stays on every screen, as on Android.
struct RootTabView: View {
    @ObservedObject private var nightChoice = NightChoice.shared
    @EnvironmentObject var i18n: I18n
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var appearance: Appearance
    @ObservedObject private var router = TabRouter.shared
    @SealedStorage("lifeStage") private var lifeStage = "CYCLING"
    /// Wellness mode: the second tab is "Mind" with a neutral icon, never "Faith" with a cross (Android Navigation.kt).
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue
    private var tab: Int { router.tab }
    /// Bumped once when the tabs first appear, so every page is built fresh outside any launch animation.
    @State private var pagesBuilt = 0
    private var tabs: [(label: String, symbol: String)] {
        [("Home", "house.fill"), contentMode == ContentMode.wellness.rawValue ? ("Mind", "figure.mind.and.body") : ("Faith", "cross"), ("Fitness", "figure.run"),
         TeenProfile.isTeen ? (store.gender == "female" ? ("My Cycle", "arrow.triangle.2.circlepath") : ("Body & Mind", "figure.mind.and.body"))
            : store.gender == "male" ? ("Men", "dumbbell")
            : lifeStage == "POSTMENOPAUSE" ? ("Vitality", "leaf") : ("Cycle", "arrow.triangle.2.circlepath"),
         ("Profile", "person")]
    }

    var body: some View {
        GeometryReader { window in
            let wide = UIDevice.current.userInterfaceIdiom == .pad && window.size.width >= 1000
            HStack(spacing: 0) {
                if wide {
                    sidebar.frame(width: min(250, window.size.width * 0.21))
                        .zIndex(2)
                    Divider()
                }
                // Keep all navigation stacks in the same place when the window resizes.
                tabContent(showBar: !wide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
        }
        .fullScreenCover(item: $router.quick) { QuickRouteScreen(route: $0).environmentObject(store).environmentObject(i18n).environmentObject(appearance) }
        // The activity timeline starts on the tab showing (TabRouter.tab's didSet only notes the later switches).
        .onAppear {
            AppTelemetry.tab(router.tab, faithSection: router.faithTab)
            if pagesBuilt == 0 { DispatchQueue.main.async { var t = Transaction(); t.disablesAnimations = true; withTransaction(t) { pagesBuilt = 1 } } }
        }
    }

    private var sidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                T("HolySteps").font(.hs(26, .bold)).foregroundStyle(HS.text)
                    .padding(.vertical, 24).padding(.horizontal, 12)
                ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                    Button { router.tab = i } label: {
                        Label(tr(t.label), systemImage: t.symbol == "cross" ? "cross.fill" : t.symbol)
                            .font(.hs(17, .semibold))
                            .foregroundStyle(tab == i ? HS.peach : HS.text)
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 14).fill(tab == i ? HS.peach.opacity(0.14) : Color.clear))
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("sidebar-\(i)")
                    .accessibilityAddTraits(tab == i ? .isSelected : [])
                    .buttonStyle(.plain)
                }
            }.padding(12)
        }.background(HS.bgBottom.ignoresSafeArea())
    }

    private func tabContent(showBar: Bool) -> some View {
        // The screens sit above the bar, never under it (Android's Scaffold gives them the bar's height as padding).
        VStack(spacing: 0) {
            ZStack {
                HSBackground()
                // All five pages stay alive (each keeps its own navigation and scroll place, and the UI tests rely on it);
                // the chosen one is on top. Building only the chosen page (Dec 10) made a switch show the wrong page in CI,
                // so this is back to the shape that passes. What blanked the hidden pages on an upgraded iPhone was the
                // first build happening inside the age gate's closing animation: the pages are now rebuilt once, right
                // after the tabs appear (pagesBuilt), outside any animation, and the gate closes without one.
                ForEach(0..<5, id: \.self) { i in
                    page(i)
                        .opacity(tab == i ? 1 : 0)
                        // The shown tab sits on top, so its own navigation (pushing a screen) works.
                        .zIndex(tab == i ? 1 : 0)
                        .allowsHitTesting(tab == i)
                        .accessibilityHidden(tab != i)
                }
                .id(pagesBuilt)
            }
            .frame(maxHeight: .infinity)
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
            if showBar { bar.zIndex(2) }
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
        let light = HS.isLight
        let labelled = false   // Pearl, the only look that used a labelled bar, is retired; every current look is icons only.
        return HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                let on = tab == i
                Button { router.tab = i } label: {
                    Group {
                        if labelled {
                            VStack(spacing: 4) {
                                icon(t.symbol, size: 22)
                                    .frame(width: 64, height: 32)
                                    .background(Capsule().fill(on ? Color(hex: 0xEAE3D8) : .clear))
                                T(t.label).font(.hs(11, on ? .semibold : .medium)).lineLimit(1)
                            }
                            .foregroundStyle(on ? Color(hex: 0x1F1B16) : HS.textMuted)
                            .frame(height: 56)
                        } else {
                            VStack(spacing: 3) {
                                ZStack {
                                    if on {
                                        // The selected tab's soft halo: warm gold on the rich looks (no violet), violet on the others.
                                        Circle().fill(RadialGradient(colors: [HS.isRich ? HS.goldButton.opacity(0.22) : Color(hex: 0x9D7FEA).opacity(0.45), .clear], center: .center, startRadius: 0, endRadius: 28))
                                            .frame(width: 48, height: 48)
                                        Rectangle().fill(HS.goldButton.opacity(0.8)).frame(width: 48 * 0.7, height: 1.5).offset(y: -24 - 10 + 0.75)
                                    }
                                    icon(t.symbol, size: 22)
                                        .foregroundStyle(on ? (light ? Color(hex: 0x8A6534) : HS.peach) : HS.textMuted)
                                }
                                .frame(width: 48, height: 36)
                                T(t.label).font(.hs(10, on ? .semibold : .medium)).lineLimit(1)
                                    .foregroundStyle(on ? (light ? Color(hex: 0x8A6534) : HS.peach) : HS.textMuted)
                            }
                            .frame(height: 56)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("bottom-\(i)")
                .accessibilityLabel(tr(t.label))
                .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
            }
        }
        .padding(.top, 12).padding(.bottom, 4)
        .background(barFill.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(labelled ? Color(hex: 0xE4DCCF) : (light ? Color.white.opacity(0.9) : HS.gold.opacity(0.24))).frame(height: 1)
        }
    }

    private var barFill: LinearGradient {
        switch appearance.mode {
        case .dark, .canvasLight: LinearGradient(colors: [HS.tabBarTop, HS.tabBarBottom], startPoint: .top, endPoint: .bottom)
        case .sea: LinearGradient(colors: [Color(hex: 0x222C37).opacity(0.92), Color(hex: 0x1B242E).opacity(0.97)], startPoint: .top, endPoint: .bottom)
        case .canvasDark: LinearGradient(colors: [HS.bgMid.opacity(0.90), HS.bgBottom.opacity(0.97)], startPoint: .top, endPoint: .bottom)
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
    @Published var tab = 0 { didSet { if tab != oldValue { FeatureUse.shared.use(Self.tabKey(tab)); AppTelemetry.tab(tab, faithSection: faithTab) } } }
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

    func open(tab: Int, faith: Int? = nil) { if let faith { faithTab = faith }; self.tab = tab }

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
