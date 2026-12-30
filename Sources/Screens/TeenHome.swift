import SwiftUI

// Teen Mode's Home (the owner's design, Dec 10): "Hi, {name}" with the Teen Mode pill; today's teen verse on a gold-edged
// glass card (a short reset line in Wellness mode); one short step for today; the gentle day count; four tiles; Bible,
// Prayer List and Sleep Sounds; the youth group code; and "More for you" for the rest. Nothing here moves or loops,
// nothing opens by itself, and nothing a teen does here leaves the phone. What it shows is decided in TeenHomeLayout
// (pure, TeenHomeTests).

// MARK: - What Home shows (pure, tested)

enum TeenHomeLayout {
    /// Every place teen Home opens: the 2×2 tiles, the row of three, and the "More for you" chips.
    enum Place: String, CaseIterable {
        case cycle, bodyMind, sleep, sermons, walk, phoneFast
        case bible, prayerList, sleepSounds
        case seasons, exam, everything, search
    }

    /// Four tiles, always: My Cycle (girls), Teen Body & Mind, Teen Sleep and Teen Sermons (Faith mode). Where a boy
    /// or Wellness mode leaves a gap, the walk challenge, then Phone Fast, then Exam Week Calm fill it, so the grid stays
    /// full. Teen Sleep is a health guide: it shows only once a clinician's sign-off is recorded ([guides],
    /// TeenContent.healthGuidesSignedOff).
    static func tiles(female: Bool, faith: Bool, guides: Bool = true) -> [Place] {
        var list: [Place] = female ? [.cycle] : []
        list += guides ? [.bodyMind, .sleep] : [.bodyMind]
        if faith { list.append(.sermons) }
        for fill in [Place.walk, Place.phoneFast, Place.exam] where list.count < 4 { list.append(fill) }
        return list
    }

    /// The row of three under the tiles.
    static let smallTiles: [Place] = [.bible, .prayerList, .sleepSounds]

    /// "More for you": what teens had on Home before that isn't a tile, so nothing disappears.
    static func chips(tiles: [Place]) -> [Place] {
        [Place.walk, .phoneFast, .seasons, .exam, .everything, .search].filter { !tiles.contains($0) }
    }

    /// The title, in English (the screen translates it).
    static func title(_ p: Place, faith: Bool) -> String {
        switch p {
        case .cycle: "My Cycle"
        case .bodyMind: "Teen Body & Mind"
        case .sleep: "Teen Sleep"
        case .sermons: "Teen Sermons"
        case .walk: faith ? "Walk & Pray" : "Walk challenge"
        case .phoneFast: "Phone Fast"
        case .bible: "Bible"
        case .prayerList: "Prayer List"
        case .sleepSounds: "Sleep Sounds"
        case .seasons: "Seasons"
        case .exam: "Exam Week Calm"
        case .everything: "Everything for you"
        case .search: "Search"
        }
    }

    /// The muted line under a tile's title ([guides]: the health guides are shown, see tiles).
    static func subtitle(_ p: Place, guides: Bool = true) -> String? {
        switch p {
        case .cycle: return "Log period & mood • On-device"
        case .bodyMind: return guides ? "Puberty, stress, sleep & friends" : "Exam calm & who to talk to"
        case .sleep: return "Wind down for 8–10 hours"
        case .sermons: return "Identity, anxiety & purpose"
        case .walk: return "14 days, 15–30 minutes"
        case .phoneFast: return "Take your evenings back"
        case .exam: return "Calm before a test"
        default: return nil
        }
    }

    /// SF Symbols only (no emoji, no sparkles).
    static func symbol(_ p: Place) -> String {
        switch p {
        case .cycle: "calendar"
        case .bodyMind: "figure.mind.and.body"
        case .sleep: "moon.stars"
        case .sermons: "headphones"
        case .walk: "figure.walk"
        case .phoneFast: "iphone.slash"
        case .bible: "book.closed"
        case .prayerList: "list.bullet.clipboard"
        case .sleepSounds: "waveform"
        case .seasons: "calendar.badge.clock"
        case .exam: "pencil.and.list.clipboard"
        case .everything: "square.grid.2x2"
        case .search: "magnifyingglass"
        }
    }

    /// "Hi, Ava", or "Hi there" with no name.
    static func greeting(name: String, translate: (String) -> String = tr) -> String {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? translate("Hi there") : translate("Hi, {0}").replacingOccurrences(of: "{0}", with: n)
    }

    /// The gentle day count (GentleStreak: a missed day is covered by grace).
    static func streakKey(_ n: Int) -> String { n == 1 ? "1 day showing up" : "{0} days showing up" }
    static func streakText(_ n: Int, translate: (String) -> String = tr) -> String {
        translate(streakKey(n)).replacingOccurrences(of: "{0}", with: "\(n)")
    }

    static func todayTitle(faith: Bool) -> String { faith ? "Today: Grace for Teens" : "Today: A short reset" }

    /// Wellness mode's line for the hero card, one a day: no verse, no prayer.
    static let resetLines: [String] = [
        "You don't have to have it all figured out today.",
        "Breathe out slowly. You're doing better than you think.",
        "One small step today is still a step.",
        "You are more than your grades, your likes or your looks.",
        "It's okay to rest. Rest is part of growing.",
        "Be as kind to yourself as you would be to a good friend.",
        "Hard days don't last forever. Neither do hard feelings.",
    ]
    static func resetLine(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let day = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        return resetLines[day % resetLines.count]
    }

    /// Where a teen verse sits in the Bible, for saving it to the highlights ("Psalm 139:14" is Psalms 139:14).
    static func bibleSpot(_ ref: String) -> (book: String, ch: Int, v: Int)? {
        guard let space = ref.lastIndex(of: " ") else { return nil }
        var book = String(ref[..<space])
        if book == "Psalm" { book = "Psalms" }
        let cv = ref[ref.index(after: space)...].split(separator: ":")
        guard cv.count == 2, let ch = Int(cv[0]), let first = cv[1].split(separator: "-").first, let v = Int(first),
              Bible.canonNames.contains(book) else { return nil }
        return (book, ch, v)
    }

    /// Every English line teen Home adds (TeenHomeTests checks each has Spanish in ios_es_teen.json).
    static var newLines: [String] {
        var out: [String] = ["Hi there", "Hi, {0}", "Teen Mode • private on this phone", "Teen Mode, private on this phone",
                             "Save this verse", "Today's reset", "Today: Grace for Teens", "Today: A short reset",
                             "3–5 minutes. Then you're done for today.", "Start • 3–5 min", "Start, 3 to 5 minutes",
                             "You're done for today", "1 day showing up", "{0} days showing up", "Grace days active",
                             "Show my days", "Youth Group Code", "Got a code from your youth leader? Enter it here."]
        for p in Place.allCases {
            out.append(title(p, faith: true))
            out.append(title(p, faith: false))
            if let s = subtitle(p) { out.append(s) }
            if let s = subtitle(p, guides: false), !out.contains(s) { out.append(s) }
        }
        return out + resetLines
    }
}

// MARK: - The screen

struct TeenHomeView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var teen = TeenStore.shared
    @ObservedObject private var bible = BibleState.shared
    @SealedStorage(ContentMode.key) private var contentMode = ContentMode.faith.rawValue
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showTeenMode = false
    @State private var showSearch = false

    private var faith: Bool { contentMode != ContentMode.wellness.rawValue }
    private var female: Bool { store.gender == "female" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    hero.padding(.top, 4)
                    todayCard
                    streakRow
                    tileGrid
                    smallTileRow
                    youthCodeCard
                    moreForYou
                }
                .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(HSBackground())
            .toolbar(.hidden, for: .navigationBar)
            // Both open only when tapped (UI tests start from -uiTestReset with nothing on top).
            .sheet(isPresented: $showTeenMode) { TeenModeExplainerView() }
            .sheet(isPresented: $showSearch) { AppSearchView(isOpen: $showSearch).environmentObject(store) }
        }
    }

    // MARK: Header

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                hello
                Spacer(minLength: 8)
                teenModePill
            }
            VStack(alignment: .leading, spacing: 10) {
                hello
                teenModePill
            }
        }
    }

    private var hello: some View {
        D(TeenHomeLayout.greeting(name: store.name)).font(.hs(30, .bold)).foregroundStyle(HS.text)
            .lineLimit(2).accessibilityAddTraits(.isHeader)
    }

    private var teenModePill: some View {
        Button { showTeenMode = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "lock.fill").font(.scaled(13, weight: .semibold)).foregroundStyle(HS.goldButton)
                    .accessibilityHidden(true)
                T("Teen Mode • private on this phone").font(.hs(13)).foregroundStyle(HS.textSecondary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Capsule().fill(HS.cardFill.opacity(0.55)))
            .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.35), lineWidth: 1))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Teen Mode, private on this phone"))
        .accessibilityHint(tr("What's in Teen Mode?"))
    }

    // MARK: Verse hero

    @ViewBuilder private var hero: some View {
        let v: DailyVerse = DailyVerses.teenForDay()
        let es: Bool = I18n.shared.spanish
        if faith {
            TeenVerseHero(text: es ? v.es : v.text, ref: es ? DailyVerses.spanishRef(v.ref) : v.ref,
                          saved: savedHighlight(v) != nil, onBookmark: { toggleSaved(v) })
        } else {
            TeenVerseHero(text: tr(TeenHomeLayout.resetLine()), ref: tr("Today's reset"), saved: nil, onBookmark: {})
        }
    }

    /// The verse's entry in the Bible highlights, when it is highlighted.
    private func savedHighlight(_ v: DailyVerse) -> Highlight? {
        guard let spot = TeenHomeLayout.bibleSpot(v.ref) else { return nil }
        let key = "\(spot.book)|\(spot.ch)|\(spot.v)"
        return bible.highlights.first { (h: Highlight) -> Bool in h.key == key && h.isHighlighted }
    }

    /// Saves the verse to the highlights (gold), or takes it off again (a note on it stays).
    private func toggleSaved(_ v: DailyVerse) {
        TeenHaptics.select()
        if let h = savedHighlight(v) { bible.toggleHighlight(h); return }
        guard let spot = TeenHomeLayout.bibleSpot(v.ref) else { return }
        let es = I18n.shared.spanish
        bible.toggleHighlight(Highlight(book: spot.book, ch: spot.ch, v: spot.v, color: .GOLD, text: es ? v.es : v.text,
                                        translation: es ? "RVES" : "KJV", atMs: BibleState.nowMs))
    }

    // MARK: Today

    private var todayCard: some View {
        GlassCard(padding: 16) {
            if teen.doneToday {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.scaled(26)).foregroundStyle(HS.goldButton)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        T("You're done for today").font(.hs(18, .semibold)).foregroundStyle(HS.text)
                        T("Nothing else to do. See you tomorrow.").font(.hs(13)).foregroundStyle(HS.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            } else {
                let layout: AnyLayout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                layout {
                    VStack(alignment: .leading, spacing: 4) {
                        T(TeenHomeLayout.todayTitle(faith: faith)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        T("3–5 minutes. Then you're done for today.").font(.hs(13)).foregroundStyle(HS.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    startButton
                }
            }
        }
    }

    private var startButton: some View {
        NavigationLink { TeenPackView(pack: TeenContent.gracePack) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill").font(.scaled(13, weight: .bold)).accessibilityHidden(true)
                T("Start • 3–5 min").font(.hs(15, .semibold)).lineLimit(1)
            }
            .foregroundStyle(HS.onGold)
            .padding(.horizontal, 18).frame(minHeight: 44)
            .background(GoldSatin(shape: Capsule()))
            .shadow(color: HS.goldButton.opacity(0.30), radius: 8)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(tr("Start, 3 to 5 minutes"))
    }

    // MARK: The day count

    @ViewBuilder private var streakRow: some View {
        if teen.streakHidden {
            Button { TeenHaptics.select(); teen.setStreakHidden(false) } label: {
                Label { T("Show my monthly count").font(.hs(13, .semibold)) } icon: { Image(systemName: "eye").font(.scaled(12)) }
                    .foregroundStyle(HS.textMuted).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        } else {
            let count: String = MonthDays.text(teen.streak, spanish: I18n.shared.spanish)
            let grace: String = tr("No reset when you miss a day")
            HStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "info.circle.fill").font(.scaled(15)).foregroundStyle(HS.goldButton).accessibilityHidden(true)
                    streakLine(count: count, grace: grace).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(count + ". " + grace)
                .accessibilityHint(tr("Missed a day? Nothing is lost."))
                Button { TeenHaptics.select(); teen.setStreakHidden(true) } label: {
                    T("Hide").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted).frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Hide my monthly count"))
            }
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(HS.cardFill.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HS.goldEdge.opacity(0.18), lineWidth: 1))
        }
    }

    /// "4 days showing up" in gold, then " • Grace days active", wrapping as one line of text.
    private func streakLine(count: String, grace: String) -> Text {
        let gold: Text = D(count).font(.hs(14, .semibold)).foregroundColor(HS.gold)
        let rest: Text = D(" • " + grace).font(.hs(14)).foregroundColor(HS.textSecondary)
        return gold + rest
    }

    // MARK: Tiles

    private var tileGrid: some View {
        let guides: Bool = TeenContent.healthGuidesSignedOff
        let tiles: [TeenHomeLayout.Place] = TeenHomeLayout.tiles(female: female, faith: faith, guides: guides)
        return VStack(spacing: 12) {
            ForEach(0..<((tiles.count + 1) / 2), id: \.self) { (row: Int) in
                HStack(spacing: 12) {
                    ForEach(Array(tiles[(row * 2)..<min(row * 2 + 2, tiles.count)]), id: \.self) { (p: TeenHomeLayout.Place) in
                        NavigationLink { destination(p) } label: {
                            TeenHomeTile(symbol: TeenHomeLayout.symbol(p), title: TeenHomeLayout.title(p, faith: faith),
                                         subtitle: TeenHomeLayout.subtitle(p, guides: guides) ?? "")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var smallTileRow: some View {
        HStack(spacing: 12) {
            ForEach(TeenHomeLayout.smallTiles, id: \.self) { (p: TeenHomeLayout.Place) in
                NavigationLink { destination(p) } label: {
                    TeenHomeSmallTile(symbol: TeenHomeLayout.symbol(p), title: TeenHomeLayout.title(p, faith: faith))
                }
                .buttonStyle(.plain)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Youth group code

    private var youthCodeCard: some View {
        NavigationLink { TeenYouthCodeView() } label: {
            GlassCard(padding: 16) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        T("Youth Group Code").font(.hs(18, .bold)).foregroundStyle(HS.text)
                        T("Got a code from your youth leader? Enter it here.").font(.hs(13)).foregroundStyle(HS.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right.to.line").font(.scaled(17, weight: .medium)).foregroundStyle(HS.text)
                        .frame(width: 56, height: 40)
                        .background(Capsule().fill(HS.overlay(0.06)))
                        .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.35), lineWidth: 1))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
            }
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
    }

    // MARK: More for you

    private var moreForYou: some View {
        let chips: [TeenHomeLayout.Place] = TeenHomeLayout.chips(tiles: TeenHomeLayout.tiles(female: female, faith: faith, guides: TeenContent.healthGuidesSignedOff))
        return VStack(alignment: .leading, spacing: 6) {
            T("More for you").font(.hs(13, .semibold)).foregroundStyle(HS.textMuted).accessibilityAddTraits(.isHeader)
            ChipLayout(spacing: 8) {
                ForEach(chips, id: \.self) { (p: TeenHomeLayout.Place) in
                    if p == .search {
                        Button { showSearch = true } label: { chipFace(p) }.buttonStyle(.plain)
                    } else {
                        NavigationLink { destination(p) } label: { chipFace(p) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 6)
    }

    private func chipFace(_ p: TeenHomeLayout.Place) -> some View {
        HStack(spacing: 6) {
            Image(systemName: TeenHomeLayout.symbol(p)).font(.scaled(12, weight: .semibold)).foregroundStyle(HS.gold)
                .accessibilityHidden(true)
            T(TeenHomeLayout.title(p, faith: faith)).font(.hs(13, .medium)).foregroundStyle(HS.text).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Capsule().fill(HS.cardFill))
        .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(0.25), lineWidth: 1))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    // MARK: Where each place opens

    @ViewBuilder private func destination(_ p: TeenHomeLayout.Place) -> some View {
        switch p {
        case .cycle: CycleLockGate { TeenCycleView() }
        case .bodyMind: TeenBodyMindView()
        case .sleep: TeenPackView(pack: TeenContent.sleepPack)
        case .sermons: TeenSermonTopicsView()
        case .walk: TeenDaysView(pack: TeenContent.walkPrayPack)
        case .phoneFast: TeenDaysView(pack: TeenContent.phoneFastPack)
        case .bible: BibleReaderView()
        case .prayerList: PrayerListView()
        case .sleepSounds: SleepView(startTab: 1)
        case .seasons: TeenSeasonsView()
        case .exam: TeenPackView(pack: TeenContent.examPack)
        case .everything: TeenHubView()
        case .search: EmptyView()   // a sheet (showSearch), never pushed
        }
    }
}

// MARK: - Pieces

/// Today's verse (or Wellness mode's reset line) in large gold serif on the warm glass card, with a glowing gold edge
/// that is drawn once and never moves. The bookmark saves the verse to the Bible highlights.
struct TeenVerseHero: View {
    let text: String
    let ref: String
    /// nil: no bookmark (a reset line isn't a verse).
    let saved: Bool?
    let onBookmark: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        GlassCard(warm: true, padding: 22) {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 14) {
                    D("“" + text + "”").font(.custom("Fraunces-SemiBold", size: 30)).foregroundStyle(HS.gold)
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    D(ref).font(.hs(16, .medium)).foregroundStyle(HS.gold.opacity(0.9))
                }
                .padding(.trailing, saved == nil ? 0 : 34)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if let saved {
                    Button(action: onBookmark) {
                        Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.scaled(20)).foregroundStyle(HS.gold)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 12, y: -10)
                    .accessibilityLabel(tr("Save this verse"))
                    .accessibilityValue(saved ? tr("Saved") : "")
                    .accessibilityAddTraits(saved ? .isSelected : [])
                }
            }
        }
        .overlay(shape.strokeBorder(LinearGradient(colors: [HS.goldEdge.opacity(0.55), HS.goldButton, HS.goldEdge.opacity(0.55)],
                                                   startPoint: .leading, endPoint: .trailing), lineWidth: 1.5))
        .background(shape.stroke(HS.goldButton.opacity(0.45), lineWidth: 3).blur(radius: 7).accessibilityHidden(true))
    }
}

/// A 2×2 tile: the gold line icon at the top left, the title in bold and a muted line.
struct TeenHomeTile: View {
    let symbol: String
    let title: String
    let subtitle: String

    var body: some View {
        GlassCard(padding: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: symbol).font(.scaled(28, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
                Spacer(minLength: 14)
                T(title).font(.hs(17, .bold)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty {
                    T(subtitle).font(.hs(13)).foregroundStyle(HS.textMuted).padding(.top, 3).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 100, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of the row of three: the gold icon centered over its label.
struct TeenHomeSmallTile: View {
    let symbol: String
    let title: String

    var body: some View {
        GlassCard(padding: 12) {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.scaled(26, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
                T(title).font(.hs(15, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
    }
}
