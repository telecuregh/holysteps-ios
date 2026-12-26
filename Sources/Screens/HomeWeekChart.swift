import SwiftUI

/// The week at a glance under Home's hero line (Android's HomeWeekChart, ui/screens/HomeParityCards.kt): seven progress
/// rings for the last seven days, oldest on the left and today on the right, each one that day's steps against the step
/// goal. A small gold dot sits below a day the person prayed or listened (Faith: a guided prayer, a sleep story, a sermon
/// or the prayer log), or listened (Wellness: a guided session or a sleep story). Tapping it opens the weekly recap.
struct HomeWeekChart: View {
    let faith: Bool
    let onOpen: () -> Void
    @EnvironmentObject var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var log = ActivityLog.shared
    @ObservedObject private var i18n = I18n.shared
    @ObservedObject private var appearance = Appearance.shared

    var body: some View {
        let light: Bool = appearance.mode.isLight
        let gold: Color = light ? Color(hex: 0x8A6A2E) : Color(hex: 0xE8C77A)
        let bar: Color = light ? Color(hex: 0x3A3135, alpha: 0.55) : Color.white.opacity(0.5)
        let label: Color = light ? Color(hex: 0x3A3135, alpha: 0.7) : Color.white.opacity(0.75)
        let goal: Int = max(1, store.stepGoal)
        // The saved step history (kept for 120 days) with this week's Health totals over it, so past bars show at once.
        let history: [String: Int] = LivingHome.stepHistory()
        let week: [Day] = Self.days(now: Date(), todaySteps: steps.today, stepsByDay: history, manual: steps.manual,
                                    activity: log.days, prayed: faith ? store.prayerDays : [], faith: faith)
        let letters: [String] = Self.letters(week, locale: i18n.locale)
        let atGoal: Int = Self.daysAtGoal(week, goal: goal)
        let summary: String = tr("This week: {0} of 7 days at your step goal").replacingOccurrences(of: "{0}", with: "\(atGoal)")
        return Button(action: onOpen) {
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<week.count, id: \.self) { i in
                    let isToday: Bool = i == week.count - 1
                    column(week[i], letter: letters[i], goal: goal, isToday: isToday, gold: gold, bar: bar, label: label)
                }
            }
            .frame(maxWidth: 340)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // One element for VoiceOver (a button merges its label): the week in words, and where a tap goes.
        .accessibilityLabel(summary)
        .accessibilityHint(tr("Open your week"))
    }

    private func column(_ d: Day, letter: String, goal: Int, isToday: Bool, gold: Color, bar: Color, label: Color) -> some View {
        let fraction = min(1, max(0, CGFloat(d.steps) / CGFloat(max(1,goal))))
        return VStack(spacing: 4) {
            ZStack {
                Circle().fill(isToday ? gold.opacity(0.18) : Color.clear)
                Circle().stroke(bar.opacity(0.35), lineWidth: 2.5)
                Circle().trim(from: 0, to: fraction)
                    .stroke(isToday || fraction == 1 ? gold : bar, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                D(letter).font(.hs(12, isToday ? .bold : .medium)).foregroundStyle(isToday ? gold : label)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }.aspectRatio(1, contentMode: .fit).frame(maxWidth: 32)
            Circle().fill(d.showedUp ? gold : Color.clear).frame(width: 4, height: 4)
        }.frame(maxWidth: .infinity)
    }
}

extension HomeWeekChart {
    /// One day of the chart.
    struct Day: Equatable {
        let key: String
        let date: Date
        let steps: Int
        /// Prayed or listened (Faith), or listened (Wellness).
        let showedUp: Bool
    }

    /// What counts as showing up (same as Android): a guided prayer, a sleep story or a sermon in Faith (plus the prayer
    /// log's days); a guided session or a sleep story in Wellness.
    static let faithEvents: Set<String> = Set([ActivityLog.Event.prayerAudio, .sleepStory, .sermon].map(\.rawValue))
    static let wellnessEvents: Set<String> = Set([ActivityLog.Event.prayerAudio, .sleepStory].map(\.rawValue))

    /// The last seven days, oldest first and today last. Today's steps come from `todaySteps` (the live count); the other
    /// days from the step history (Apple Health's per-day totals), or the walks logged by hand when it has nothing.
    static func days(now: Date, todaySteps: Int, stepsByDay: [String: Int], manual: [String: Int],
                     activity: [String: [String]], prayed: Set<String>, faith: Bool, calendar: Calendar = .current) -> [Day] {
        let events: Set<String> = faith ? faithEvents : wellnessEvents
        var out: [Day] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            let date: Date = calendar.date(byAdding: .day, value: -offset, to: now) ?? now
            let key: String = AppStore.dayKey(date)
            let n: Int = offset == 0 ? todaySteps : (stepsByDay[key] ?? manual[key] ?? 0)
            let did: Bool = (activity[key] ?? []).contains { events.contains($0) }
            let showedUp: Bool = did || (faith && prayed.contains(key))
            out.append(Day(key: key, date: date, steps: max(0, n), showedUp: showedUp))
        }
        return out
    }

    /// A bar's height: 3 points for nothing, up to 28 at the step goal (anything past the goal stays at 28).
    static func barHeight(steps: Int, goal: Int) -> CGFloat {
        let frac: Double = min(1, max(0, Double(steps) / Double(max(1, goal))))
        return CGFloat(3 + 25 * frac)
    }

    static func daysAtGoal(_ days: [Day], goal: Int) -> Int {
        days.filter { $0.steps >= max(1, goal) }.count
    }

    /// The narrow weekday letter for each day, in the app's language (S M T W T F S; D L M X J V S in Spanish).
    static func letters(_ days: [Day], locale: Locale, calendar: Calendar = .current) -> [String] {
        var named = Calendar(identifier: .gregorian)
        named.locale = locale
        let symbols: [String] = named.veryShortWeekdaySymbols
        return days.map { d in
            let weekday: Int = calendar.component(.weekday, from: d.date)
            return symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
        }
    }
}
