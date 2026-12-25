import WidgetKit
import SwiftUI

/// Today's verse on the Home Screen and Lock Screen, in the Navy Glass design (the same as the shared verse image).
/// It changes at midnight, in step with the app's daily verse; Spanish when the phone is in Spanish. Tapping it opens
/// the app. Works offline: the verses are part of the widget.
///
/// Wellness mode (Faith content off) never shows Bible text: in place of the verse the widget shows Android's
/// reflection for the part of the day (WellnessWords, from 5, 12 and 17 o'clock), in the app's language.
///
/// Daily motivation (chosen at sign-up or in Profile, MotivationSettings in the app): when it's on, the widget also
/// shows a short message from the chosen topics, in the app's language, the way Android's widget does
/// (MotivationPicker): the large size shows the verse (or reflection) and a new message every part of the day; the
/// other sizes take turns, the message every other part of the day and the verse (or reflection) otherwise. When daily
/// motivation is off in Faith mode, the widget is exactly as before.
struct MotivationLine: Hashable {
    let header: String
    let text: String
    /// A verse's reference ("Salmo 46:1"), or the topic's name.
    let footer: String
}

struct VerseEntry: TimelineEntry {
    let date: Date
    let verse: DailyVerse
    var art: FaithArt? = nil
    var artSlot = 0
    /// Wellness mode: the reflection shown instead of the verse (never nil in Wellness mode).
    var reflection: MotivationLine? = nil
    /// The message for the large size (a new one every part of the day).
    var motivation: MotivationLine? = nil
    /// The message for the sizes that take turns, on a motivation turn; nil on the verse's turn.
    var turnMotivation: MotivationLine? = nil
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
        let (slot, day) = MotivationPicker.slotNow(date, calendar: calendar)
        var e = VerseEntry(date: date, verse: verse)
        if !settings.wellness, !settings.teen, let art = FaithArt.widget, art.active, date.timeIntervalSince1970 < art.until {
            let card = art.current(day:day,slot:slot.rawValue)
            e.art = art
            e.artSlot = slot.rawValue
            e.turnMotivation = MotivationLine(header:art.kind,text:art.message(card,spanish:settings.lang.hasPrefix("es")),footer:card[0])
            return e
        }
        if settings.wellness {
            let w = WellnessWords.word(slot, day: day), lang = settings.lang
            let slotName = WellnessWords.tr(["Morning", "Afternoon", "Evening"][slot.rawValue], lang)
            let locale = Locale(identifier: lang)
            e.reflection = MotivationLine(header: "\(slotName.uppercased(with: locale)) · \(WellnessWords.tr("Reflection", lang).uppercased(with: locale))",
                                          text: WellnessWords.tr(w.text, lang), footer: WellnessWords.tr(w.label, lang))
        }
        guard settings.on, let lib = library else { return e }
        let topics = lib.effectiveTopics(chosen: settings.topics, faith: !settings.wellness, teen: settings.teen)
        guard let every = MotivationPicker.pick(lib, topics: topics, counter: MotivationPicker.slotIndex(slot, day: day)) else { return e }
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
        e.motivation = line(every)
        e.turnMotivation = turn.map(line)
        return e
    }

    func placeholder(in context: Context) -> VerseEntry { VerseEntry(date: Date(), verse: DailyVerses.forWidget()) }
    func getSnapshot(in context: Context, completion: @escaping (VerseEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Self.entry(at: Date(), settings: MotivationShared.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VerseEntry>) -> Void) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let settings = MotivationShared.read()
        let expires = Date(timeIntervalSince1970: FaithArt.widget?.until ?? 0)
        guard settings.on || settings.wellness || expires > Date() else {
            // Faith mode, daily motivation off: today's verse and the next two days', as always.
            let entries = (0..<3).compactMap { d -> VerseEntry? in
                guard let day = cal.date(byAdding: .day, value: d, to: start) else { return nil }
                return VerseEntry(date: d == 0 ? Date() : day, verse: DailyVerses.forWidget(day))
            }
            completion(Timeline(entries: entries, policy: .atEnd))
            return
        }
        // An entry now, at midnight (the new verse) and at each part of the day (5, 12 and 17 o'clock), for two days.
        let now = Date()
        var dates = [now]
        for d in 0...2 {
            guard let day = cal.date(byAdding: .day, value: d, to: start) else { continue }
            for h in [0] + MotivationPicker.DaySlot.allCases.map(\.startHour) {
                if let t = cal.date(bySettingHour: h, minute: 0, second: 0, of: day), t > now { dates.append(t) }
            }
        }
        if let last = dates.last, expires > now, expires < last { dates.append(expires); dates.sort() }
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
        if let art = entry.art, let m = entry.turnMotivation, family != .accessoryInline, family != .accessoryRectangular {
            FaithLettering(kind:m.header,message:m.text,reference:m.footer)
                .hsWidgetBackground { FaithBackdrop(art:art,slot:entry.artSlot) }
        } else if family == .systemLarge, let m = entry.motivation {
            motivationView(m, withWord: true)
        } else if let m = entry.turnMotivation {
            motivationView(m, withWord: false)
        } else if let r = entry.reflection {
            motivationView(r, withWord: false)
        } else {
            verseView
        }
    }

    @ViewBuilder private func motivationView(_ m: MotivationLine, withWord: Bool) -> some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(m.header).font(.caption2.weight(.semibold)).widgetAccentable().lineLimit(1)
                Text(m.text).font(.caption).lineLimit(3)
            }
            .hsWidgetBackground { Color.clear }
        case .accessoryInline:
            Text(m.text)
                .hsWidgetBackground { Color.clear }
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
            .hsWidgetBackground { NavyGlassBackground() }
        case .systemMedium:
            NavyGlassMotivationCard(line: m, scale: 0.5, textSize: 30)
                .hsWidgetBackground { NavyGlassBackground() }
        default:
            Group {
                if withWord {
                    // Both: the verse (or Wellness mode's reflection) above, the message below, each in its own glass card.
                    VStack(spacing: 10) {
                        if let r = entry.reflection {
                            NavyGlassMotivationCard(line: r, scale: 0.5, textSize: 28, showFooter: false)
                        } else {
                            NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.5, verseSize: 30)
                        }
                        NavyGlassMotivationCard(line: m, scale: 0.5, textSize: 26, showFooter: false)
                    }
                    .padding(12)
                } else {
                    NavyGlassMotivationCard(line: m, scale: 0.62, textSize: 36)
                }
            }
            .frame(maxHeight: .infinity)
            .hsWidgetBackground { NavyGlassBackground() }
        }
    }

    @ViewBuilder private var verseView: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(ref(entry.verse)).font(.caption2.weight(.semibold)).widgetAccentable()
                Text(text(entry.verse)).font(.caption).lineLimit(3)
            }
            .hsWidgetBackground { Color.clear }
        case .accessoryInline:
            Text("\(ref(entry.verse)) · \(text(entry.verse))")
                .hsWidgetBackground { Color.clear }
        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                Text(header).font(.custom("Inter-SemiBold", size: 8)).tracking(2).foregroundStyle(NavyGlass.gold)
                Text("“\(text(entry.verse))”").font(.custom("PlayfairDisplay-Italic", size: 15))
                    .foregroundStyle(NavyGlass.ink).minimumScaleFactor(0.55)
                Spacer(minLength: 0)
                Text(ref(entry.verse)).font(.custom("Inter-SemiBold", size: 11)).foregroundStyle(NavyGlass.gold).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .hsWidgetBackground { NavyGlassBackground() }
        case .systemMedium:
            NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.5, verseSize: 34)
                .hsWidgetBackground { NavyGlassBackground() }
        default:
            NavyGlassVerseCard(header: header, text: text(entry.verse), ref: ref(entry.verse), scale: 0.62, verseSize: 40)
                .frame(maxHeight: .infinity)
                .hsWidgetBackground { NavyGlassBackground() }
        }
    }
}

/// The glass card for a motivational message or a Wellness reflection: the same frame as the verse card, the words in
/// Inter, and under them in gold the verse's reference, the topic's name or the reflection's kind.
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

extension View {
    @ViewBuilder func hsWidgetBackground<B: View>(@ViewBuilder content: () -> B) -> some View {
        if #available(iOS 17, *) {
            self.containerBackground(for: .widget) { content() }
        } else {
            self.background(content())
        }
    }
}
