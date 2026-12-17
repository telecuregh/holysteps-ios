import WidgetKit
import SwiftUI

/// Today's verse on the Home Screen and Lock Screen, in the Navy Glass design (the same as the shared verse image).
/// It changes at midnight, in step with the app's daily verse; Spanish when the phone is in Spanish. Tapping it opens
/// the app. Works offline: the verses are part of the widget.
///
/// Daily motivation (chosen at sign-up or in Profile, MotivationSettings in the app): when it's on, the widget also
/// shows a short message from the chosen topics, in the app's language, the way Android's widget does
/// (MotivationPicker): the day has three parts (from 5, 12 and 17 o'clock). The large size shows the verse and a new
/// message every part of the day; the other sizes take turns, the message every other part of the day and the verse
/// otherwise. In Wellness mode it shows only messages. When daily motivation is off, the widget is exactly as before.
struct MotivationLine: Hashable {
    let header: String
    let text: String
    /// A verse's reference ("Salmo 46:1"), or the topic's name.
    let footer: String
}

struct VerseEntry: TimelineEntry {
    let date: Date
    let verse: DailyVerse
    /// Wellness mode (SharedState.wellness): a plain line for the day instead of the verse (when daily motivation is off).
    var thought: DailyThought? = nil
    /// The message for the large size (a new one every part of the day), and for Wellness mode.
    var motivation: MotivationLine? = nil
    /// The message for the sizes that take turns, on a motivation turn; nil on the verse's turn.
    var turnMotivation: MotivationLine? = nil
    /// Wellness mode: messages only, never a verse.
    var motivationOnly = false
}

extension DailyVerses {
    /// The widget's verse: the teen pool in Teen Mode (SharedState.teen).
    static func forWidget(_ date: Date = Date()) -> DailyVerse { SharedState.teen ? teenForDay(date) : forDay(date) }
}

struct VerseProvider: TimelineProvider {
    private static let library = MotivationLibrary.bundled()

    /// The entry for a moment, from the app's choice in the app group.
    static func entry(at date: Date, settings: MotivationShared.Settings, calendar: Calendar = .current) -> VerseEntry {
        let verse = DailyVerses.forWidget(date)
        let thought: DailyThought? = SharedState.wellness ? DailyThoughts.forDay(date) : nil
        guard settings.on, let lib = library else { return VerseEntry(date: date, verse: verse, thought: thought) }
        let topics = lib.effectiveTopics(chosen: settings.topics, faith: !settings.wellness, teen: settings.teen)
        let (slot, day) = MotivationPicker.slotNow(date, calendar: calendar)
        guard let every = MotivationPicker.pick(lib, topics: topics, counter: MotivationPicker.slotIndex(slot, day: day)) else {
            return VerseEntry(date: date, verse: verse, thought: thought)
        }
        let turn = MotivationPicker.motivationTurn(slot, day: day)
            ? MotivationPicker.pick(lib, topics: topics, counter: MotivationPicker.counter(slot, day: day)) : nil
        func line(_ m: MotivationLibrary.Message) -> MotivationLine {
            let text = MotivationLibrary.text(m.text, settings.lang)
            let ref = m.ref.flatMap { $0.isEmpty ? nil : $0 }
            return MotivationLine(header: settings.header.isEmpty ? MotivationShared.header(settings.lang) : settings.header,
                                  text: ref == nil ? text : "“\(text)”",
                                  footer: ref.map { MotivationRef.shown($0, lang: settings.lang) }
                                      ?? lib.topic(m.topic).map { MotivationLibrary.text($0.label, settings.lang) } ?? "")
        }
        return VerseEntry(date: date, verse: verse, thought: thought, motivation: line(every), turnMotivation: turn.map(line), motivationOnly: settings.wellness)
    }

    func placeholder(in context: Context) -> VerseEntry { VerseEntry(date: Date(), verse: DailyVerses.forWidget(), thought: SharedState.wellness ? DailyThoughts.forDay() : nil) }
    func getSnapshot(in context: Context, completion: @escaping (VerseEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Self.entry(at: Date(), settings: MotivationShared.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VerseEntry>) -> Void) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let settings = MotivationShared.read()
        guard settings.on else {
            // Daily motivation off: today's verse and the next two days', as always.
            let entries = (0..<3).compactMap { d -> VerseEntry? in
                guard let day = cal.date(byAdding: .day, value: d, to: start) else { return nil }
                return VerseEntry(date: d == 0 ? Date() : day, verse: DailyVerses.forWidget(day), thought: SharedState.wellness ? DailyThoughts.forDay(day) : nil)
            }
            completion(Timeline(entries: entries, policy: .atEnd))
            return
        }
        // On: an entry now, at midnight (the new verse) and at each part of the day (5, 12 and 17 o'clock), for two days.
        let now = Date()
        var dates = [now]
        for d in 0...2 {
            guard let day = cal.date(byAdding: .day, value: d, to: start) else { continue }
            for h in [0] + MotivationPicker.DaySlot.allCases.map(\.startHour) {
                if let t = cal.date(bySettingHour: h, minute: 0, second: 0, of: day), t > now { dates.append(t) }
            }
        }
        completion(Timeline(entries: dates.map { Self.entry(at: $0, settings: settings, calendar: cal) }, policy: .atEnd))
    }
}

private var spanish: Bool { (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es") }
private func text(_ v: DailyVerse) -> String { spanish ? v.es : v.text }
private func ref(_ v: DailyVerse) -> String { spanish ? DailyVerses.spanishRef(v.ref) : v.ref }
private var header: String { spanish ? "VERSÍCULO DE HOY" : "TODAY'S VERSE" }

struct VerseWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: VerseEntry

    var body: some View {
        if family == .systemLarge, let m = entry.motivation {
            motivationView(m, withVerse: !entry.motivationOnly)
        } else if let m = entry.motivationOnly ? entry.motivation : entry.turnMotivation {
            motivationView(m, withVerse: false)
        } else if let t = entry.thought {
            thoughtView(spanish ? t.es : t.text)
        } else {
            verseView
        }
    }

    @ViewBuilder private func motivationView(_ m: MotivationLine, withVerse: Bool) -> some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(m.header).font(.caption2.weight(.semibold)).widgetAccentable().lineLimit(1)
                Text(m.text).font(.caption).lineLimit(3)
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryInline:
            Text(m.text)
                .containerBackground(.clear, for: .widget)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                Text(m.header).font(.custom("Inter-SemiBold", size: 8)).tracking(2).foregroundStyle(NavyGlass.gold).lineLimit(1).minimumScaleFactor(0.7)
                Text(m.text).font(.custom("Inter-SemiBold", size: 14))
                    .foregroundStyle(NavyGlass.ink).minimumScaleFactor(0.55)
                Spacer(minLength: 0)
                if !m.footer.isEmpty {
                    Text(m.footer).font(.custom("Inter-SemiBold", size: 11)).foregroundStyle(NavyGlass.gold).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { NavyGlassBackground() }
        case .systemMedium:
            NavyGlassMotivationCard(line: m, scale: 0.5, textSize: 30)
                .containerBackground(for: .widget) { NavyGlassBackground() }
        default:
            Group {
                if withVerse {
                    // Both: the verse above, the message below, each in its own glass card.
                    VStack(spacing: 10) {
                        NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.5, verseSize: 30)
                        NavyGlassMotivationCard(line: m, scale: 0.5, textSize: 26, showFooter: false)
                    }
                    .padding(12)
                } else {
                    NavyGlassMotivationCard(line: m, scale: 0.62, textSize: 36)
                }
            }
            .frame(maxHeight: .infinity)
            .containerBackground(for: .widget) { NavyGlassBackground() }
        }
    }

    /// Wellness mode, daily motivation off: the day's plain line, in the same design, with no reference.
    @ViewBuilder private func thoughtView(_ line: String) -> some View {
        let title = spanish ? "PARA HOY" : "FOR TODAY"
        switch family {
        case .accessoryRectangular, .accessoryInline:
            Text(line).font(.caption).lineLimit(3)
                .containerBackground(.clear, for: .widget)
        default:
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.custom("Inter-SemiBold", size: 8)).tracking(2).foregroundStyle(NavyGlass.gold)
                Text(line).font(.custom("PlayfairDisplay-Italic", size: family == .systemSmall ? 15 : 22))
                    .foregroundStyle(NavyGlass.ink).minimumScaleFactor(0.55)
                Spacer(minLength: 0)
            }
            .padding(family == .systemSmall ? 0 : 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { NavyGlassBackground() }
        }
    }

    @ViewBuilder private var verseView: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(ref(entry.verse)).font(.caption2.weight(.semibold)).widgetAccentable()
                Text(text(entry.verse)).font(.caption).lineLimit(3)
            }
            .containerBackground(.clear, for: .widget)
        case .accessoryInline:
            Text("\(ref(entry.verse)) · \(text(entry.verse))")
                .containerBackground(.clear, for: .widget)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                Text(header).font(.custom("Inter-SemiBold", size: 8)).tracking(2).foregroundStyle(NavyGlass.gold)
                Text("“\(text(entry.verse))”").font(.custom("PlayfairDisplay-Italic", size: 15))
                    .foregroundStyle(NavyGlass.ink).minimumScaleFactor(0.55)
                Spacer(minLength: 0)
                Text(ref(entry.verse)).font(.custom("Inter-SemiBold", size: 11)).foregroundStyle(NavyGlass.gold).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { NavyGlassBackground() }
        case .systemMedium:
            NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.5, verseSize: 34)
                .containerBackground(for: .widget) { NavyGlassBackground() }
        default:
            NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.62, verseSize: 40)
                .frame(maxHeight: .infinity)
                .containerBackground(for: .widget) { NavyGlassBackground() }
        }
    }
}

/// The glass card for a motivational message: the same frame as the verse card, the message in Inter, and under it in
/// gold the verse's reference or the topic's name.
struct NavyGlassMotivationCard: View {
    let line: MotivationLine
    var scale: CGFloat = 1
    var textSize: CGFloat = 30
    var showFooter = true

    var body: some View {
        VStack(spacing: 22 * scale) {
            Text(line.header).font(.custom("Inter-SemiBold", size: 11 * scale)).tracking(4 * scale).foregroundStyle(NavyGlass.gold)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(line.text).font(.custom("Inter-SemiBold", size: textSize * scale)).lineSpacing(textSize * scale * 0.2)
                .foregroundStyle(NavyGlass.ink).multilineTextAlignment(.center).minimumScaleFactor(0.4)
            if showFooter || !line.footer.isEmpty {
                Rectangle().fill(NavyGlass.gold.opacity(0.35)).frame(height: 1)
                HStack {
                    if !line.footer.isEmpty {
                        Text(line.footer).font(.custom("Inter-SemiBold", size: 14 * scale)).foregroundStyle(NavyGlass.gold).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer(minLength: 8)
                    if showFooter {
                        Text("HOLYSTEPS").font(.custom("Inter-SemiBold", size: 11 * scale)).tracking(3 * scale).foregroundStyle(NavyGlass.ink.opacity(0.7))
                    }
                }
            }
        }
        .padding(.top, 40 * scale).padding(.horizontal, 40 * scale).padding(.bottom, 36 * scale)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 24 * scale).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 24 * scale).strokeBorder(NavyGlass.gold.opacity(0.6), lineWidth: 1))
    }
}

struct VerseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HolyStepsVerse", provider: VerseProvider()) { VerseWidgetView(entry: $0) }
            .configurationDisplayName(spanish ? "Versículo de hoy" : "Today's verse")
            .description(spanish ? "El versículo del día de HolySteps." : "HolySteps' verse of the day.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

@main
struct HolyStepsWidgets: WidgetBundle {
    var body: some Widget {
        VerseWidget()
        NightWatchWidget()
        HolyStepsLiveActivity()
    }
}
