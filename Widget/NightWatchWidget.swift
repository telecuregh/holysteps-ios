import WidgetKit
import SwiftUI

/// Night Watch, made for StandBy (iPhone on its side while charging): today's verse large enough to read from the
/// nightstand, with your prayer and steps for the day. In StandBy's night mode the system tints it red.
/// Comes with the Faith plan; without it, the widget says so and opens the app. In Wellness mode (Faith content off)
/// it shows no Bible text and no prayer: the evening's Wellness reflection (WellnessWords.nightWord) and your steps.
struct NightEntry: TimelineEntry {
    let date: Date
    let verse: DailyVerse
    let steps: Int, goal: Int, prayed: Bool, streak: Int, faith: Bool
    /// Wellness mode: the reflection and its label in the app's language, shown instead of the verse; nil in Faith mode.
    var reflection: (text: String, label: String)? = nil
}

struct NightProvider: TimelineProvider {
    private func entry(_ date: Date) -> NightEntry {
        var e = NightEntry(date: date, verse: DailyVerses.forDay(date), steps: SharedState.steps, goal: SharedState.stepGoal,
                           prayed: SharedState.prayedToday, streak: SharedState.streak, faith: SharedState.faith(at: date))
        let s = MotivationShared.read()
        if SharedState.wellness {
            let w = WellnessWords.nightWord(at: date)
            e.reflection = (WellnessWords.tr(w.text, s.lang), WellnessWords.tr(w.label, s.lang))
        }
        return e
    }
    func placeholder(in context: Context) -> NightEntry {
        NightEntry(date: Date(), verse: DailyVerses.forDay(), steps: 6200, goal: 8000, prayed: true, streak: 5, faith: true)
    }
    func getSnapshot(in context: Context, completion: @escaping (NightEntry) -> Void) { completion(context.isPreview ? placeholder(in: context) : entry(Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NightEntry>) -> Void) {
        let cal = Calendar.current
        let next = cal.startOfDay(for: Date().addingTimeInterval(86400))
        // 5 AM: Wellness mode's night reflection moves on then.
        var dates = [Date(), next]
        if let five = cal.date(bySettingHour: 5, minute: 0, second: 0, of: Date()), five > Date() { dates.insert(five, at: 1) }
        // The moment the Faith plan ends, Night Watch closes even if the app isn't opened (plan-lapse M2).
        if let end = SharedState.faithUntil, end > Date(), end < next { dates.append(end.addingTimeInterval(1)) }
        completion(Timeline(entries: dates.sorted().map { entry($0) }, policy: .after(Date().addingTimeInterval(30 * 60))))
    }
}

private var spanish: Bool { (Locale.preferredLanguages.first ?? "en").lowercased().hasPrefix("es") }

struct NightWatchView: View {
    let entry: NightEntry

    var body: some View {
        Group {
            if entry.faith || entry.reflection != nil {
                VStack(alignment: .leading, spacing: 6) {
                    if let r = entry.reflection {
                        Text(r.text)
                            .font(.custom("Inter-SemiBold", size: 15)).foregroundStyle(NavyGlass.ink)
                            .minimumScaleFactor(0.5)
                        Text(r.label)
                            .font(.custom("Inter-SemiBold", size: 10)).foregroundStyle(NavyGlass.gold).lineLimit(1)
                    } else {
                        Text("“\(spanish ? entry.verse.es : entry.verse.text)”")
                            .font(.custom("PlayfairDisplay-Italic", size: 17)).foregroundStyle(NavyGlass.ink)
                            .minimumScaleFactor(0.5)
                        Text(spanish ? DailyVerses.spanishRef(entry.verse.ref) : entry.verse.ref)
                            .font(.custom("Inter-SemiBold", size: 10)).foregroundStyle(NavyGlass.gold).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 10) {
                        // Prayer is faith content: Wellness mode shows only the steps.
                        if entry.reflection == nil {
                            Label(entry.prayed ? (spanish ? "Oraste" : "Prayed") : (spanish ? "Ora" : "Pray"),
                                  systemImage: entry.prayed ? "checkmark.circle.fill" : "heart")
                            if entry.streak > 1 { Text("🔥\(entry.streak)") }
                        }
                        Spacer(minLength: 0)
                        Label("\(entry.steps.formatted())", systemImage: "figure.walk")
                    }
                    .font(.custom("Inter-Medium", size: 10)).foregroundStyle(NavyGlass.ink.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.7)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: "moon.stars").font(.title2).foregroundStyle(NavyGlass.gold)
                    Text(spanish ? "Vigilia nocturna" : "Night Watch").font(.custom("Inter-SemiBold", size: 14)).foregroundStyle(NavyGlass.ink)
                    // Wellness mode: just today's steps (no verse, prayer or Faith plan).
                    Text(SharedState.wellness
                         ? (spanish ? "\(entry.steps.formatted()) pasos hoy" : "\(entry.steps.formatted()) steps today")
                         : (spanish ? "Viene con el plan Fe. Toca para abrir HolySteps." : "Comes with the Faith plan. Tap to open HolySteps."))
                        .font(.custom("Inter-Medium", size: 11)).foregroundStyle(NavyGlass.ink.opacity(0.8))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { NavyGlassBackground() }
    }
}

struct NightWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NightWatch", provider: NightProvider()) { NightWatchView(entry: $0) }
            .configurationDisplayName(spanish ? "Vigilia nocturna" : "Night Watch")
            .description(spanish ? "Para StandBy: el versículo de hoy, tu oración y tus pasos." : "For StandBy: today's verse, your prayer and your steps.")
            .supportedFamilies([.systemSmall])
    }
}
