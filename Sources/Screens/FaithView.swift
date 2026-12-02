import SwiftUI

/// The Faith tab, laid out like Android's FaithScreen.kt: the header with the stats pill, then sub-tabs (Today, Pray,
/// Bible, Listen, Mind). Together joins with community features (phase 4).
struct FaithView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var bible = BibleState.shared
    @ObservedObject private var router = TabRouter.shared
    @State private var image: VerseCard?

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ScreenPhoto(name: "screen_faith").id("top")
                            header
                            Spacer().frame(height: 4)
                            // The same six sections, in the same order, as Android's Faith tab (FaithScreen.kt).
                            SubTabs(tabs: ["Today", "Pray", "Bible", "Listen", "Mind", "Together"], selected: $router.faithTab)
                            Spacer().frame(height: 16)
                            switch router.faithTab {
                            case 0: today
                            case 1: pray
                            case 2: bibleTab
                            case 3: listen
                            case 4: mind
                            default: together
                            }
                            Spacer().frame(height: 100)
                        }
                    }
                    .ignoresSafeArea(edges: .top)
                    .onChange(of: router.faithTab) { _, _ in proxy.scrollTo("top", anchor: .top) }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .topTrailing) { TabSearchButton() }
            .sheet(isPresented: Binding(get: { image != nil }, set: { if !$0 { image = nil } })) {
                if let c = image { VerseImageView(card: c) }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                IconBadge(symbol: "hands.sparkles", size: 30, tint: 0x9D7FEA)
                T("Faith").font(.hs(13, .semibold)).tracking(0.6).foregroundStyle(HS.peach)
            }
            Spacer().frame(height: 10)
            T("Daily Devotion").font(.hs(26)).foregroundStyle(HS.text)
            ItalicAccent(text: "Grow closer to God, one day at a time", size: 17)
            Spacer().frame(height: 12)
            FaithStatsPill(prayerDays: store.prayerStreak, bibleDay: max(0, bible.readingDay - 1), points: Points.total)
        }
        .padding(.top, 44).padding(.horizontal, 20).padding(.bottom, 14)
    }

    // MARK: Today

    @ViewBuilder private var today: some View {
        // The faith tools this person really uses (3+ days), as small icons; nothing until something is learned.
        FaithYourTools()
        TodayStepCard(image: $image)
        Spacer().frame(height: 12)
        FriendStreakCard()
        Spacer().frame(height: 12)
        QuizRow()
        Spacer().frame(height: 16)
        SectionHeader(title: "Today's Scripture")
        let verse = AppContent.verseOfTheDay()
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                D("\"\(verse.shown)\"").font(.hs(16)).lineSpacing(10).foregroundStyle(HS.text)
                Spacer().frame(height: 12)
                HStack {
                    D("— " + tr(verse.ref)).font(.hs(13, .semibold)).foregroundStyle(HS.peach)
                    Spacer()
                    // Android's "Ask Faith Chat →" on today's Scripture (only while smart features are on); otherwise
                    // "Share as image" takes its place.
                    if aiOn {
                        NavigationLink { FaithCoachView() } label: { T("Ask Faith Chat →").font(.hs(13)).foregroundStyle(HS.peach).frame(minHeight: 44) }
                            .buttonStyle(.plain)
                    } else {
                        shareImage(verse, muted: false)
                    }
                }
                if aiOn {
                    HStack { Spacer(); shareImage(verse, muted: true) }
                }
            }
        }
        .padding(.horizontal, 20)
        Spacer().frame(height: 16)
        WeeklySermonCard(more: false)
        Spacer().frame(height: 16)
        SectionHeader(title: "Prayer Log")
        prayerLog
        Spacer().frame(height: 16)
        SectionHeader(title: "Bible Reading Plan")
        readingPlan
        Spacer().frame(height: 16)
        SectionHeader(title: "Prayer Streak")
        prayerWeek
        Spacer().frame(height: 16)
        InsightBubble(text: "\"The Lord is near to all who call on him, to all who call on him in truth.\" — Psalm 145:18")
    }

    private var prayerLog: some View {
        let prayers = [("Morning Prayer", "Start the day with God"), ("Gratitude", "Thank God for 3 things"),
                       ("Intercession", "Pray for others"), ("Evening Prayer", "Close the day with reflection")]
        let done = store.prayerDoneToday
        return VStack(spacing: 12) {
            ForEach(0..<2, id: \.self) { r in
                HStack(spacing: 12) {
                    ForEach(0..<2, id: \.self) { c in
                        let i = r * 2 + c
                        Button { store.togglePrayer(i) } label: {
                            GlassCard {
                                VStack(alignment: .leading, spacing: 0) {
                                    HStack {
                                        IconBadge(symbol: done[i] ? "checkmark.circle" : "hands.sparkles", size: 32, tint: 0x9D7FEA)
                                        Spacer()
                                        if done[i] { T("Done").font(.hs(11, .semibold)).foregroundStyle(HS.body) }
                                    }
                                    Spacer().frame(height: 10)
                                    T(prayers[i].0).font(.hs(14, .semibold)).foregroundStyle(done[i] ? HS.peach : HS.text)
                                    Spacer().frame(height: 2)
                                    T(prayers[i].1).font(.hs(12)).lineSpacing(2).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(tr(done[i] ? "Prayed" : "Mark as prayed"))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20)
    }

    private var readingPlan: some View {
        let day = bible.shownDay
        let readings = BiblePlan.chapters(day: day)
        let read = bible.bibleReadToday
        return GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    NavigationLink { BibleReaderView(startBook: readings.first?.book, startCh: readings.first?.ch) } label: {
                        VStack(alignment: .leading, spacing: 1) {
                            T(read ? "Day \(day) · done today" : "Day \(day)").font(.hs(12, .semibold)).foregroundStyle(HS.peach)
                            T(BiblePlan.reading(day: day)).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                            T("Whole Bible in a year • \(readings.count) \(readings.count == 1 ? "chapter" : "chapters") · tap to read")
                                .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { bible.completeBibleReading(store: store) } label: {
                        Image(systemName: read ? "checkmark" : "book")
                            .font(.system(size: 17, weight: read ? .bold : .regular))
                            .foregroundStyle(read ? HS.onGold : HS.peach)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(read ? HS.goldButton : HS.cardFill))
                            .overlay(Circle().strokeBorder(read ? .clear : HS.gold.opacity(0.35), lineWidth: 1))
                    }
                    .accessibilityLabel(tr(read ? "Completed" : "Mark read"))
                }
                Spacer().frame(height: 12)
                HSProgressBar(progress: Double(day) / 365)
                Spacer().frame(height: 6)
                T("\(day) of 365 days").font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
        .padding(.horizontal, 20)
    }

    private var prayerWeek: some View {
        let cal = Calendar.current
        let f = DateFormatter(); f.locale = I18n.shared.locale; f.dateFormat = "EEEEE"
        let days = store.prayerDays.union(store.readDays)
        return GlassCard {
            HStack(spacing: 8) {
                ForEach((0...6).reversed(), id: \.self) { ago in
                    let date = cal.date(byAdding: .day, value: -ago, to: Date()) ?? Date()
                    let filled = days.contains(AppStore.dayKey(date))
                    VStack(spacing: 4) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10).fill(filled ? HS.goldButton.opacity(0.25) : HS.overlay(0.05))
                            RoundedRectangle(cornerRadius: 10).strokeBorder(ago == 0 ? HS.peach : (filled ? HS.gold.opacity(0.45) : HS.overlay(0.10)), lineWidth: 1)
                            if filled { Image(systemName: "flame").font(.system(size: 14)).foregroundStyle(HS.peach) }
                            else { D("○").font(.hs(14)).foregroundStyle(HS.textMuted) }
                        }
                        .frame(height: 36)
                        D(ago == 0 ? tr("Today") : f.string(from: date)).font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private var aiOn: Bool { UserDefaults.standard.object(forKey: "aiFeaturesOn") as? Bool ?? true }

    /// "Share as image" on today's Scripture. Logged the same way HomeView's verse card does: the Habit Circles/Family
    /// Relay "read today's word" proof and the points-for-Scripture engagement both key off ActivityLog.
    private func shareImage(_ verse: Verse, muted: Bool) -> some View {
        Button {
            ActivityLog.shared.add(.verse)
            image = VerseCard(text: verse.shown, ref: tr(verse.ref), translation: "", attribution: "")
        } label: {
            T("Share as image").font(.hs(muted ? 12 : 13)).foregroundStyle(muted ? HS.textMuted : HS.peach).frame(minHeight: muted ? 40 : 44)
        }
        .buttonStyle(.plain)
    }

    // MARK: Other tabs

    @ViewBuilder private var pray: some View {
        let answered = store.prayers.filter(\.answered).count
        PrayerGardenCard().padding(.top, 4)
        SpiritStressCard().padding(.top, 12)
        Spacer().frame(height: 16)
        let tradition = Profile.traditions.first { $0.0 == Profile.tradition && $0.0 != "NON_DENOMINATIONAL" }
        ToolSection(title: "Ways to pray", items: (tradition.map { t in
            [ToolItem(symbol: "building.columns", color: HS.peach, title: tr("{0} practice").replacingOccurrences(of: "{0}", with: tr(t.2)),
                      sub: "Today's prayers from your tradition", badge: t.1, destination: AnyView(TraditionPracticeView()))]
        } ?? []) + [
            ToolItem(symbol: "hands.sparkles", color: HS.faith, title: "Pray about…", sub: "Sickness, a job, grief: words and verses to pray, for you or someone", badge: "New",
                     destination: AnyView(PrayAboutView())),
            ToolItem(symbol: "checklist", color: HS.peach, title: "Prayer List", sub: "\(store.prayers.count - answered) praying · \(answered) answered",
                     destination: AnyView(PrayerJournalView(section: 0))),
            ToolItem(symbol: "figure.walk", color: HS.body, title: "Prayer Walk", sub: tr("Pray as you walk") + " · " + tr("\(PrayerWalkCount.done) done"), badge: "+40 pts",
                     destination: AnyView(PrayerWalkView())),
            ToolItem(symbol: "map", color: HS.faith, title: "Prayer Walk Map", sub: "A prayer for each place you pass",
                     destination: AnyView(PrayerWalkMapView()), locked: AccountStore.shared.canUse(.prayerWalkMap) ? nil : Feature.prayerWalkMap.lockLabel),
        ], visible: 8)
        Spacer().frame(height: 10)
        ToolSection(title: "Practices", items: [
            ToolItem(symbol: "leaf", color: HS.body, title: "Fasting",
                     sub: FastStore.shared.start == nil ? "Set a fast and pray through it" : "Fast in progress",
                     destination: AnyView(FastingView())),
            ToolItem(symbol: "alarm", color: HS.peach, title: "Wake-up alarm", sub: "Wake to scripture and prayer", destination: AnyView(WakeAlarmView())),
        ])
    }

    /// Android's Together section: community, then family and friends.
    @ViewBuilder private var together: some View {
        // A church comes with Complete (or a seat on a church's plan); without it, it isn't shown.
        ToolSection(title: "Community", items: (AccountStore.shared.canUse(.church) ? [
            ToolItem(symbol: "building.columns", color: HS.peach, title: "My church", sub: "Follow the sermon: passages and outline", destination: AnyView(ChurchTab())),
        ] : []) + [
            ToolItem(symbol: "heart", color: HS.cycle, title: "Prayer Wall", sub: "Testimonies, requests and today's question", destination: AnyView(PrayerWallView())),
            ToolItem(symbol: "person.3", color: HS.faith, title: "Faith Leagues", sub: "Weekly board with your group", destination: AnyView(FaithGroupsView())),
            ToolItem(symbol: "bolt", color: HS.peach, title: "Scripture Duels", sub: "Head-to-head verse recall", destination: AnyView(DuelsView())),
        ])
        Spacer().frame(height: 10)
        ToolSection(title: "Family and friends", items: [
            ToolItem(symbol: "book", color: HS.mind, title: "Read together", sub: "A Bible plan with friends: see who has read today", badge: "Free",
                     destination: AnyView(ReadingTogetherView())),
            ToolItem(symbol: "flame", color: HS.cycle, title: "Family Faith Relay", sub: "Pass the baton daily", destination: AnyView(FamilyRelayView()), locked: AccountStore.shared.canUse(.familyRelay) ? nil : Feature.familyRelay.lockLabel),
            ToolItem(symbol: "person.2", color: HS.body, title: "Kids Profiles", sub: "A safe space for each child", badge: "New", destination: AnyView(KidsProfilesView())),
        ])
    }

    @ViewBuilder private var bibleTab: some View {
        let dev = DevotionalState.shared
        ToolSection(title: "Read", items: [
            ToolItem(symbol: "book", color: HS.peach, title: "Read the Bible", sub: "37 translations in 30 languages · works offline", badge: "New",
                     destination: AnyView(BibleReaderView())),
            ToolItem(symbol: "book", color: HS.faith, title: "Devotional Plans",
                     sub: !dev.hasActivePlan ? "21 and 30-day plans" : dev.readToday ? "Day \(max(1, dev.day - 1)) · done today" : "Day \(dev.day) · continue",
                     badge: dev.readToday ? "✓" : nil, destination: AnyView(DevotionalView()),
                     locked: !dev.hasActivePlan && !AccountStore.shared.canUse(.devotionalPlans) ? Feature.devotionalPlans.lockLabel : nil),
            ToolItem(symbol: "figure.walk", color: HS.body, title: "Walk through the Bible", sub: BibleWalk.faithSubtitle, badge: "Free",
                     destination: AnyView(BibleWalkView())),
            ToolItem(symbol: "brain.head.profile", color: HS.gold, title: "Verse Memory", sub: "\(VerseMemory.mastered.count) of \(VerseMemory.all.count) mastered", badge: "+30 pts",
                     destination: AnyView(VerseMemoryView())),
            ToolItem(symbol: "highlighter", color: HS.body, title: "Highlights and notes", sub: "Every verse you marked, in one place",
                     destination: AnyView(HighlightsView())),
            ToolItem(symbol: "graduationcap", color: HS.peach, title: "Bible studies", sub: "61 studies read by Grace, with questions and a prayer", badge: "New",
                     destination: AnyView(BibleStudiesView())),
            ToolItem(symbol: "book", color: HS.peach, title: "Bible stories for hard days", sub: "Grace reads Scripture stories about anxiety, grief, burnout and more",
                     destination: AnyView(BibleHardDaysView())),
            // Kept apart from the 66 books, each with a note on who reads it as scripture.
            ToolItem(symbol: "books.vertical", color: HS.faith, title: "Other ancient writings", sub: "1 Enoch and the Apocrypha, kept apart from the Bible", badge: "New",
                     destination: AnyView(AncientWritingsView())),
        ])
        Spacer().frame(height: 12)
        ProgramsEntryCard().padding(.horizontal, 20)
        Spacer().frame(height: 16)
        ToolSection(title: "Reflect", items: [
            ToolItem(symbol: "book.closed", color: HS.body, title: "Faith Journal", sub: "\(store.journal.count) entries", badge: "+10 pts",
                     destination: AnyView(PrayerJournalView(section: 1))),
            ToolItem(symbol: "note.text", color: HS.peach, title: "Sermon notes", sub: "Private notes, kept on this phone",
                     destination: AnyView(SermonNotesView())),
        ] + (UserDefaults.standard.object(forKey: "aiFeaturesOn") as? Bool ?? true ? [faithChatItem] : []))
    }

    /// Android's Reflect › Faith Chat: the free questions left, or "Ask anything" with a plan.
    private var faithChatItem: ToolItem {
        let unlimited = AccountStore.shared.canUse(.aiUnlimited)
        return ToolItem(symbol: "bubble.left.and.text.bubble.right", color: HS.peach, title: "Faith Chat",
                        sub: unlimited ? "Ask anything about faith" : "\(FreeAiQuota.queriesLeft) free questions left",
                        badge: unlimited ? nil : "FREE", destination: AnyView(FaithCoachView()))
    }

    @ViewBuilder private var listen: some View {
        WeeklySermonCard(more: true)
        Spacer().frame(height: 16)
        ToolSection(title: "Audio", items: [
            ToolItem(symbol: "headphones", color: HS.mind, title: "Audio Sanctuary", sub: "Guided prayer and soundscapes", badge: "+15 pts", destination: AnyView(AudioPrayerView())),
            ToolItem(symbol: "moon.stars", color: HS.mind, title: "Bible Sleep Stories", sub: "Stories and night prayers for sleep", destination: AnyView(SleepView())),
            ToolItem(symbol: "music.note", color: HS.peach, title: "Hymns", sub: "Classic hymns like Amazing Grace, instrumental", destination: AnyView(MusicView(tab: 1, only: true))),
            ToolItem(symbol: "music.note", color: HS.peach, title: "Gospel songs", sub: "Songs on Bible passages, and your own music", destination: AnyView(MusicView(tab: 0, only: true))),
        ])
    }

    @ViewBuilder private var mind: some View {
        CrisisCard().padding(.horizontal, 20)
        ToolSection(title: "Check in", items: [
            ToolItem(symbol: "brain.head.profile", color: HS.mind, title: "Mood check-in", sub: "A private 1-minute check, kept on this phone", destination: AnyView(MoodCheckView())),
            ToolItem(symbol: "heart", color: HS.cycle, title: "Calm Check", sub: "See your heart settle as you pray", destination: AnyView(CalmCheckView())),
            ToolItem(symbol: "wind", color: HS.mind, title: "Breathing Pace", sub: "Count your breaths, then slow them", destination: AnyView(BreathPaceView())),
        ])
        Spacer().frame(height: 10)
        ToolSection(title: "Support", items: [
            ToolItem(symbol: "brain", color: HS.mind, title: "Mind tracks", sub: "Short daily tracks for what you're carrying", destination: AnyView(MindTracksView())),
            ToolItem(symbol: "shield", color: HS.body, title: "Freedom", sub: "Private help to break free", destination: AnyView(FreedomView())),
            ToolItem(symbol: "heart.text.square", color: HS.peach, title: "True stories", sub: "Real stories of coming through — and how it worked out",
                     destination: AnyView(TrueStoriesView())),
            // Sermons are weekly only (this week's sermon, on the Today and Listen tabs), so no sermon is picked here.
            ToolItem(symbol: "headphones", color: HS.mind, title: "Anxious moments", sub: "Guided audio to settle your heart",
                     destination: AnyView(AudioPrayerView())),
        ])
        Spacer().frame(height: 10)
        ToolSection(title: "Calm", items: [
            ToolItem(symbol: "hand.tap", color: HS.mind, title: "Breath prayer", sub: "Your phone breathes with you, eyes closed", badge: "New",
                     destination: AnyView(BreathPrayerView())),
            ToolItem(symbol: "headphones", color: HS.faith, title: "Spatial Sanctuary", sub: "Rain, creek and chapel bell all around you", badge: "New",
                     destination: AnyView(SpatialSanctuaryView())),
        ])
    }
}

/// Prayer, Bible and Points in one thin pill, each with a small ring (Android's FaithStatsPill).
struct FaithStatsPill: View {
    let prayerDays: Int
    let bibleDay: Int
    let points: Int

    var body: some View {
        let items: [(String, String, Color, Double)] = [
            ("\(prayerDays)", "Prayer", Color(hex: 0xC77D92), Double(min(prayerDays, 7)) / 7),
            ("\(bibleDay)", "Bible", Color(hex: 0x7FA86A), Double(min(bibleDay, 365)) / 365),
            ("\(points)", "Points", Color(hex: 0xD6AA6E), Double(points % 100) / 100),
        ]
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                if i > 0 { Rectangle().fill(HS.gold.opacity(0.35)).frame(width: 1, height: 14) }
                HStack(spacing: 0) {
                    ZStack {
                        Circle().stroke(it.2.opacity(0.3), lineWidth: 2)
                        Circle().trim(from: 0, to: it.3).stroke(it.2, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
                        Circle().fill(it.2).frame(width: 4, height: 4)
                    }
                    .frame(width: 13, height: 13)
                    Spacer().frame(width: 6)
                    D(it.0).font(.hs(13, .semibold)).foregroundStyle(HS.text)
                    Spacer().frame(width: 3)
                    T(it.1).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 32)
        .background(Capsule().fill(HS.overlay(0.06)))
        .overlay(Capsule().strokeBorder(HS.gold.opacity(0.45), lineWidth: 1))
    }
}

/// The prayer list and the journal.
struct PrayerJournalView: View {
    @EnvironmentObject var store: AppStore
    @State var section = 0
    @State private var draft = ""
    @State private var paywall = false
    @ObservedObject private var account = AccountStore.shared

    /// Android's visibleJournal: the last 7 days are free; any plan opens the whole journal (nothing is deleted).
    private var visibleJournal: [JournalEntry] {
        if account.canUse(.journalHistory) { return store.journal }
        let cutoff = Date().addingTimeInterval(-7 * 86400)
        return store.journal.filter { $0.created >= cutoff }
    }

    var body: some View {
        ZStack {
            HSBackground()
            VStack(alignment: .leading, spacing: 14) {
                SubTabs(tabs: ["Prayer list", "Journal"], selected: $section).padding(.horizontal, -20)
                HStack {
                    TextField(tr(section == 0 ? "Add a prayer request" : "Write a reflection"), text: $draft, axis: .vertical)
                        .font(.hs(15))
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(HS.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.10), lineWidth: 1))
                    Button { add() } label: {
                        T("Add").font(.hs(14, .semibold)).foregroundStyle(HS.onGold).padding(.horizontal, 16).padding(.vertical, 12)
                            .background(Capsule().fill(HS.goldButton))
                    }
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if section == 1 { JournalSuggestionButton(draft: $draft) }
                List {
                    if section == 0 {
                        ForEach($store.prayers) { $p in
                            HStack {
                                Button { p.answered.toggle() } label: {
                                    Image(systemName: p.answered ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(p.answered ? HS.body : HS.textMuted)
                                }
                                .buttonStyle(.plain)
                                D(p.text).font(.hs(15)).foregroundStyle(HS.text).strikethrough(p.answered)
                            }
                            .listRowBackground(HS.cardFill)
                        }
                        .onDelete { store.prayers.remove(atOffsets: $0) }
                    } else {
                        let visible = visibleJournal
                        ForEach(visible) { e in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(e.created, style: .date).font(.hs(12)).foregroundStyle(HS.peach)
                                D(e.text).font(.hs(15)).foregroundStyle(HS.text)
                            }
                            .listRowBackground(HS.cardFill)
                        }
                        .onDelete { offs in let ids = offs.map { visible[$0].id }; store.journal.removeAll { ids.contains($0.id) } }
                        let hidden = store.journal.count - visible.count
                        if hidden > 0 {
                            Button { paywall = true } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    D(hidden == 1 ? tr("👑 1 older entry") : tr("👑 \(hidden) older entries")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                    T("Free shows your last 7 days. Everything you wrote is safe on this phone, and any plan opens your whole journal.")
                                        .font(.hs(13)).foregroundStyle(HS.textMuted)
                                }
                            }
                            .listRowBackground(HS.goldButton.opacity(0.16))
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .padding(20)
        }
        .sheet(isPresented: $paywall) { PlansView(feature: .journalHistory) }
        .navigationTitle(tr(section == 0 ? "Prayer List" : "Faith Journal"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if section == 0 { store.prayers.insert(PrayerItem(text: t), at: 0) }
        else { store.journal.insert(JournalEntry(text: t), at: 0) }
        draft = ""
    }
}

/// Android's FaithYourTools: "Your usual", the faith tools this person really opens (on 3 or more of the last 28 days,
/// recent use counting more), as up to five small icons. Nothing shows until something is learned.
struct FaithYourTools: View {
    private struct Tool { let title: String; let symbol: String; let make: () -> AnyView }

    /// Faith tools by the names they're opened under (their Faith tile, or their name in search).
    private static let tools: [Tool] = [
        Tool(title: "Read the Bible", symbol: "book") { AnyView(BibleReaderView()) },
        Tool(title: "Highlights and notes", symbol: "highlighter") { AnyView(HighlightsView()) },
        Tool(title: "Bible Quiz", symbol: "questionmark.circle") { AnyView(BibleQuizView()) },
        Tool(title: "Walk through the Bible", symbol: "figure.walk") { AnyView(BibleWalkView()) },
        Tool(title: "Breathing Pace", symbol: "wind") { AnyView(BreathPaceView()) },
        Tool(title: "Breath prayer", symbol: "hand.tap") { AnyView(BreathPrayerView()) },
        Tool(title: "Calm Check", symbol: "heart") { AnyView(CalmCheckView()) },
        Tool(title: "My church", symbol: "building.columns") { AnyView(ChurchTab()) },
        Tool(title: "Scripture Duels", symbol: "bolt") { AnyView(DuelsView()) },
        Tool(title: "Faith Leagues", symbol: "person.3") { AnyView(FaithGroupsView()) },
        Tool(title: "Family Faith Relay", symbol: "flame") { AnyView(FamilyRelayView()) },
        Tool(title: "Fasting", symbol: "leaf") { AnyView(FastingView()) },
        Tool(title: "Freedom", symbol: "shield") { AnyView(FreedomView()) },
        Tool(title: "Kids Profiles", symbol: "person.2") { AnyView(KidsProfilesView()) },
        Tool(title: "Mind tracks", symbol: "brain") { AnyView(MindTracksView()) },
        Tool(title: "Gospel songs", symbol: "music.note") { AnyView(MusicView(tab: 0, only: true)) },
        Tool(title: "Hymns", symbol: "music.note") { AnyView(MusicView(tab: 1, only: true)) },
        Tool(title: "Pray about…", symbol: "hands.sparkles") { AnyView(PrayAboutView()) },
        Tool(title: "Prayer garden", symbol: "leaf.circle") { AnyView(PrayerGardenView()) },
        Tool(title: "Prayer List", symbol: "checklist") { AnyView(PrayerJournalView(section: 0)) },
        Tool(title: "Prayer Walk", symbol: "figure.walk") { AnyView(PrayerWalkView()) },
        Tool(title: "Read together", symbol: "book") { AnyView(ReadingTogetherView()) },
        Tool(title: "Sermon notes", symbol: "note.text") { AnyView(SermonNotesView()) },
        Tool(title: "Bible Sleep Stories", symbol: "moon.stars") { AnyView(SleepView()) },
        Tool(title: "Spatial Sanctuary", symbol: "headphones") { AnyView(SpatialSanctuaryView()) },
        Tool(title: "Prayer Wall", symbol: "heart") { AnyView(PrayerWallView()) },
        Tool(title: "Your practice", symbol: "building.columns") { AnyView(TraditionPracticeView()) },
        Tool(title: "True stories", symbol: "heart.text.square") { AnyView(TrueStoriesView()) },
        Tool(title: "Verse Memory", symbol: "brain.head.profile") { AnyView(VerseMemoryView()) },
        Tool(title: "Wake-up alarm", symbol: "alarm") { AnyView(WakeAlarmView()) },
        Tool(title: "Faith Journal", symbol: "book.closed") { AnyView(PrayerJournalView(section: 1)) },
        Tool(title: "Audio Sanctuary", symbol: "headphones") { AnyView(AudioPrayerView()) },
        Tool(title: "Devotional Plans", symbol: "book") { AnyView(DevotionalView()) },
        Tool(title: "Faith Chat", symbol: "bubble.left.and.text.bubble.right") { AnyView(FaithCoachView()) },
        Tool(title: "Mood check-in", symbol: "brain.head.profile") { AnyView(MoodCheckView()) },
    ]
    /// Other names the same tools are opened under (search, Home).
    private static let aliases: [String: String] = [
        "Scripture duels": "Scripture Duels", "Groups": "Faith Leagues", "Weekly league": "Faith Leagues",
        "Reading together": "Read together", "Kids profiles": "Kids Profiles", "Sleep stories": "Bible Sleep Stories",
        "Prayer Walk Map": "Prayer Walk", "Prayer Log": "Prayer List",
    ]

    var body: some View {
        let learned = Self.learned()
        if !learned.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                T("Your usual").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted)
                HStack(spacing: 6) {
                    ForEach(learned, id: \.title) { t in
                        NavigationLink { t.make().onAppear { Learning.shared.recordOpen(t.title) } } label: {
                            VStack(spacing: 4) {
                                Image(systemName: t.symbol).font(.system(size: 16)).foregroundStyle(HS.gold)
                                    .frame(width: 40, height: 40).background(Circle().fill(HS.overlay(0.08)))
                                T(t.title).font(.hs(10)).foregroundStyle(HS.textSecondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(0..<max(0, 5 - learned.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 8)
        }
    }

    @MainActor private static func learned() -> [Tool] {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000), window = Int64(RhythmsLogic.windowDays) * 86_400_000
        let half = 14.0 * 86_400_000
        var score: [String: Double] = [:], days: [String: Set<Int64>] = [:]
        for e in Learning.shared.allEvents() where e.ms >= nowMs - window && e.key.hasPrefix("open:") {
            var title = String(e.key.dropFirst(5))
            title = aliases[title] ?? title
            guard tools.contains(where: { $0.title == title }) else { continue }
            score[title, default: 0] += exp(-Double(nowMs - e.ms) / half * log(2))
            days[title, default: []].insert(e.ms / 86_400_000)
        }
        let top = score.filter { (days[$0.key]?.count ?? 0) >= 3 }.sorted { $0.value > $1.value }.prefix(5).map(\.key)
        return top.compactMap { t in tools.first { $0.title == t } }
    }
}
