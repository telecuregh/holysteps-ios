import SwiftUI
import UIKit

// Teen Mode's look: the same glass cards, gold icon badges, ring, strip, chips and spacing as the adult screens, so a
// teen's screens are as polished as the adult app's. Icons are SF Symbols tinted with the app's accents (no emoji, no
// sparkle icons). Nothing here loops or moves. Pure helpers (TeenCycleHero, TeenSymptom) are unit tested.

// MARK: - Haptics

/// One light tap for a chip or a switch, one soft success for a saved log. Nothing continuous.
enum TeenHaptics {
    static func select() { Task { @MainActor in UISelectionFeedbackGenerator().selectionChanged() } }
    static func saved() { Task { @MainActor in UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}

// MARK: - Layout pieces

/// A circle with a tinted SF Symbol: the teen screens' icon, the same gold as the adult app's.
struct TeenIconBadge: View {
    let symbol: String
    var size: CGFloat = 36
    var tint: Color = HS.gold
    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.16))
            Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1)
            Image(systemName: symbol).font(.scaled(size * 0.42, weight: .semibold)).foregroundStyle(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A numbered circle for a day of a challenge ("1", "2"...).
struct TeenDayBadge: View {
    let day: Int
    var size: CGFloat = 36
    var body: some View {
        ZStack {
            Circle().fill(HS.gold.opacity(0.16))
            Circle().strokeBorder(HS.gold.opacity(0.35), lineWidth: 1)
            D("\(day)").font(.hs(size * 0.42, .semibold).monospacedDigit()).foregroundStyle(HS.gold)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A tappable row: icon badge, title, a short line and a chevron, on the same glass card the adult lists use.
struct TeenRowCard: View {
    let symbol: String
    let title: String
    var subtitle: String? = nil
    /// False for text that is already in the person's language (content titles).
    var localized = true
    var showsChevron = true

    var body: some View {
        GlassCard(padding: 14) {
            HStack(spacing: 12) {
                TeenIconBadge(symbol: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    (localized ? T(title) : D(title)).font(.hs(15, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                    if let subtitle {
                        (localized ? T(subtitle) : D(subtitle)).font(.hs(12)).foregroundStyle(HS.textMuted)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 6)
                if showsChevron {
                    Image(systemName: "chevron.right").font(.scaled(13, weight: .semibold)).foregroundStyle(HS.textMuted).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// A section title, the same size as the adult SectionHeader, without its side padding (the screen pads once).
struct TeenSectionTitle: View {
    let text: String
    var body: some View {
        T(text).font(.hs(16, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
    }
}

/// A teen screen: the page background, the title, and one scrolling column with the adult screens' 20 pt sides.
struct TeenScreen<Content: View>: View {
    let screen: String
    var title: String? = nil
    var spacing: CGFloat = 14
    let content: Content

    init(_ screen: String, title: String? = nil, spacing: CGFloat = 14, @ViewBuilder content: () -> Content) {
        self.screen = screen; self.title = title; self.spacing = spacing; self.content = content()
    }

    var body: some View {
        ZStack {
            HSBackground().appScreen(screen)
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    if let title { ScreenTitle(text: title) }
                    content
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// A dot-led line, as in the adult "What helps you" card.
struct TeenBullet: View {
    let text: String
    var localized = true
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(HS.goldButton).frame(width: 5, height: 5).padding(.top, 7).accessibilityHidden(true)
            (localized ? T(text) : D(text)).font(.hs(13)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A teen guide card read in a sheet (the Body & Mind cards and the cycle's learn-more cards).
struct TeenCardSheet: View {
    let card: TeenContent.Card
    var body: some View {
        HSSheet(title: card.title) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(TeenContent.paragraphs(card.body), id: \.self) { p in D(p).font(.hs(15)).foregroundStyle(HS.text) }
                        }
                    }
                    if let src = card.sources, !src.isEmpty {
                        T("Sources").font(.hs(12, .semibold)).foregroundStyle(HS.textMuted)
                        ForEach(src, id: \.self) { D($0).font(.hs(11)).foregroundStyle(HS.textMuted) }
                    }
                    TeenReviewBadge(id: card.id)
                }
                .padding(20)
            }
        }
    }
}

/// "Reviewed by {name}, {credential}" under a teen health guide, once the clinician sign-off is recorded. Nothing before
/// that (the guides themselves are hidden until then, TeenContent.healthGuidesSignedOff).
struct TeenReviewBadge: View {
    let id: String
    var body: some View {
        if let line = TeenServer.reviewLine(for: id) {
            Label { D(line).font(.hs(11)) } icon: { Image(systemName: "stethoscope") }
                .foregroundStyle(HS.textMuted)
        }
    }
}

/// The guide cards of one section (for example "Period products"), each opening in a sheet.
struct TeenGuideSectionView: View {
    let section: String
    @State private var openCard: TeenContent.Card?
    var body: some View {
        TeenScreen("teen_body_mind", title: TeenContent.sectionTitle(section)) {
            if let pack = TeenContent.cards() {
                ForEach(pack.cards.filter { $0.section == section }) { c in
                    Button { openCard = c } label: { TeenRowCard(symbol: "book.pages", title: c.title, localized: false) }.buttonStyle(.plain)
                }
            } else {
                T("The guide is on its way in the next update.").font(.hs(14)).foregroundStyle(HS.textMuted)
            }
        }
        .sheet(item: $openCard) { TeenCardSheet(card: $0) }
    }
}

// MARK: - Symptoms (colored chips with icons)

/// The symptoms a teen can log today. The key is what is saved (it matches the adult list, so the history reads the
/// same); the chip draws an SF Symbol and the words, never the emoji.
struct TeenSymptom: Equatable {
    let key: String
    let symbol: String

    static let all: [TeenSymptom] = [
        .init(key: "😣 Cramps", symbol: "waveform.path.ecg"), .init(key: "😴 Tired", symbol: "battery.25"),
        .init(key: "✨ Energetic", symbol: "bolt.fill"), .init(key: "🌊 Bloating", symbol: "wind"),
        .init(key: "🤕 Headache", symbol: "brain.head.profile"), .init(key: "😢 Low mood", symbol: "cloud.rain"),
        .init(key: "😰 Anxious", symbol: "cloud.bolt"), .init(key: "😊 Happy", symbol: "sun.max"),
        .init(key: "😤 Irritable", symbol: "flame"), .init(key: "🌙 Poor sleep", symbol: "moon.zzz"),
        .init(key: "💧 Acne", symbol: "circle.dotted"), .init(key: "🔙 Back pain", symbol: "figure.stand"),
    ]

    /// The words only: drops a leading emoji and the space after it ("😣 Cramps" becomes "Cramps").
    static func words(_ s: String) -> String {
        guard let first = s.unicodeScalars.first, !first.isASCII, first.properties.isEmoji,
              let space = s.firstIndex(of: " ") else { return s }
        return String(s[s.index(after: space)...])
    }

    /// The chip's text in the app's language.
    static func label(_ key: String) -> String { words(tr(key)) }
}

/// Two chips per row, the adult chip look: a soft gold fill and edge when on, the symbol swapped for a check.
struct TeenSymptomChips: View {
    let selected: Set<String>
    let onToggle: (String) -> Void

    var body: some View {
        let items = TeenSymptom.all
        VStack(spacing: 0) {
            ForEach(0..<((items.count + 1) / 2), id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(Array(items[(row * 2)..<min(row * 2 + 2, items.count)]), id: \.key) { s in
                        let on = selected.contains(s.key)
                        Button { TeenHaptics.select(); onToggle(s.key) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: on ? "checkmark" : s.symbol).font(.scaled(12, weight: .semibold))
                                    .foregroundStyle(on ? HS.gold : HS.textMuted).accessibilityHidden(true)
                                D(TeenSymptom.label(s.key)).font(.hs(12)).foregroundStyle(on ? HS.text : HS.textSecondary)
                                    .lineLimit(1).minimumScaleFactor(0.85)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 10)
                            .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? HS.goldEdge : HS.goldEdge.opacity(0.22), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(TeenSymptom.label(s.key))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

// MARK: - Cycle: what the hero says (pure)

/// What the My Cycle hero shows, worked out from the logged periods only. Pure and tested.
enum TeenCycleHero {
    enum State: Equatable {
        /// The teen said her first period hasn't come yet: "Before your first period".
        case waitingForFirst
        /// Nothing logged and no first-period note: ask for the last period.
        case noneLogged
        /// Day N of this cycle (1 on the day a period started).
        case day(Int)
    }

    static func state(starts: [Date], noFirstYet: Bool, today: Date = Date(), calendar: Calendar = .current) -> State {
        guard let last = starts.max() else { return noFirstYet ? .waitingForFirst : .noneLogged }
        let d = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: today)).day ?? 0
        return .day(max(1, d + 1))
    }

    /// The usual cycle length from the gaps between logged periods (10 to 90 days count), kept inside the teen range of
    /// 21 to 45 days. Without two periods, the stored length (also kept in range).
    static func cycleLength(starts: [Date], fallback: Int, calendar: Calendar = .current) -> Int {
        let s = Array(Set(starts.map { calendar.startOfDay(for: $0) })).sorted()
        var gaps: [Int] = []
        if s.count >= 2 {
            for i in 1..<s.count { gaps.append(calendar.dateComponents([.day], from: s[i - 1], to: s[i]).day ?? 0) }
        }
        let usable = gaps.filter { $0 >= 10 && $0 <= 90 }
        let raw = usable.isEmpty ? fallback : Int((Double(usable.reduce(0, +)) / Double(usable.count)).rounded())
        return min(45, max(21, raw))
    }

    /// The ring has one slot per day, and never fewer than the day we are on.
    static func ringLength(day: Int, cycleLength: Int) -> Int { max(day, cycleLength) }

    /// Period days drawn on the ring, kept inside the ring.
    static func ringPeriod(stored: Int, ring: Int) -> Int { max(1, min(stored, ring)) }

    /// The strip draws one bar a day, so it only shows when the bars stay readable.
    static func stripVisible(length: Int) -> Bool { length >= 1 && length <= 60 }

    /// "Mar 3–7", or "Mar 30 – Apr 3" across months (and in Spanish, where the day comes first). A range, never a single date.
    static func rangeText(from a: Date, to b: Date, calendar: Calendar = .current, locale: Locale = I18n.shared.locale,
                          english: Bool = I18n.shared.language == "en") -> String {
        let f = DateFormatter()
        f.locale = locale
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("MMMd")
        if english && calendar.isDate(a, equalTo: b, toGranularity: .month) {
            return f.string(from: a) + "–" + "\(calendar.component(.day, from: b))"
        }
        return f.string(from: a) + " – " + f.string(from: b)
    }

    /// The average of the gaps as whole days, or nil with fewer than two periods.
    static func averageGap(starts: [Date], calendar: Calendar = .current) -> Int? {
        let s = Array(Set(starts.map { calendar.startOfDay(for: $0) })).sorted()
        guard s.count >= 2 else { return nil }
        var gaps: [Int] = []
        for i in 1..<s.count { gaps.append(calendar.dateComponents([.day], from: s[i - 1], to: s[i]).day ?? 0) }
        let usable = gaps.filter { $0 >= 10 && $0 <= 90 }
        guard !usable.isEmpty else { return nil }
        return Int((Double(usable.reduce(0, +)) / Double(usable.count)).rounded())
    }
}

// MARK: - Cycle strip

/// One bar a day of the cycle: period days in rose, the rest in muted blue, today taller. Drawn once, never animated.
struct TeenCycleStrip: View {
    let today: Int
    let length: Int
    let periodLength: Int

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...max(1, length), id: \.self) { d in
                    let c: Color = d <= periodLength ? HS.cycle : InsightStyle.follicular
                    RoundedRectangle(cornerRadius: 3).fill(d == today ? c : c.opacity(0.4))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(d == today ? HS.text : .clear, lineWidth: 1))
                        .frame(height: d == today ? 34 : 22)
                }
            }
            HStack(spacing: 16) {
                legend(HS.cycle, "Period")
                legend(InsightStyle.follicular, "Other days")
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Day {0} of about {1}").replacingOccurrences(of: "{0}", with: "\(today)").replacingOccurrences(of: "{1}", with: "\(length)"))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            T(text).font(.hs(10)).foregroundStyle(HS.textMuted)
        }
    }
}

// MARK: - Guide icons

/// The SF Symbol for each section of the teen guide.
enum TeenGuideIcon {
    static func symbol(_ section: String) -> String {
        switch section {
        case "whats_normal": "heart.text.square"
        case "cycle_basics": "arrow.triangle.2.circlepath"
        case "products": "bag"
        case "pms_and_cramps": "waveform.path.ecg"
        case "school_and_sports": "figure.run"
        case "first_years": "calendar"
        case "when_to_talk": "person.2"
        default: "book.pages"
        }
    }
}
