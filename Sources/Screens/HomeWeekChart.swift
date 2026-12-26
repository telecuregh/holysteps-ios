import SwiftUI

/// The week at a glance under Home's hero line (Android's HomeWeekChart, ui/screens/HomeParityCards.kt): seven progress
/// rings for the last seven days, oldest on the left and today on the right, each one that day's steps against the step
/// goal. A small gold dot sits below a day the person prayed or listened (Faith: a guided prayer, a sleep story, a sermon
/// or the prayer log), or listened (Wellness: a guided session or a sleep story). Tapping it opens the weekly recap.
struct HomeWeekChart: View {
    let faith: Bool
    var target: Int? = nil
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
            if let target {
                DatedWeek(days: week, goal: store.stepGoal, target: target, locale: i18n.locale)
            } else {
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
        }
        .buttonStyle(.plain)
        // One element for VoiceOver (a button merges its label): the week in words, and where a tap goes.
        .accessibilityLabel(target == nil ? summary : tr("Your week"))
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

struct DatedWeek: View {
    let days: [HomeWeekChart.Day]
    let goal: Int
    let target: Int
    let locale: Locale
    var training = false
    private let gold = Color(hex:0xEFCC8C)
    private let mint = Color(hex:0x91D8BE)
    private func portion(_ i: Int) -> CGFloat {
        let limit = i == days.count-1 ? target : goal
        return limit > 0 ? min(1, CGFloat(days[i].steps)/CGFloat(limit)) : 0
    }
    private func formatted(_ index: Int, _ format: String) -> String {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(format)
        return f.string(from: days[index].date)
    }
    private var period: String {
        let same = Calendar.current.isDate(days[0].date, equalTo:days[6].date, toGranularity:.month)
        return formatted(0,"MMMd") + " – " + formatted(6,same ? "d" : "MMMd")
    }
    private func cell(_ i: Int) -> some View {
        let today = i == 6
        let progress = portion(i)
        return VStack(spacing:6) {
            D(formatted(i,"EEE")).font(.hs(11,.semibold)).foregroundStyle(today ? gold : Color(hex:0xB2C4BB))
                .lineLimit(1).minimumScaleFactor(0.7)
            ZStack {
                if today {
                    Circle().fill(LinearGradient(colors:[Color(hex:0xFFEDB7),Color(hex:0xDFA95A)],startPoint:.topLeading,endPoint:.bottomTrailing))
                } else {
                    Circle().stroke(Color(hex:0x3A4B43),lineWidth:2.5)
                    if progress > 0 {
                        Circle().trim(from:0,to:progress).stroke(progress == 1 ? mint : gold,style:StrokeStyle(lineWidth:2.5,lineCap:.round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                D(formatted(i,"d")).font(.hs(14,.bold)).foregroundStyle(today ? Color(hex:0x231806) : Color.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }.aspectRatio(1,contentMode:.fit).frame(maxWidth:35)
        }.frame(maxWidth:.infinity)
    }
    var body: some View {
        if days.count == 7 {
            let completed = days.indices.filter { portion($0) == 1 }.count
            let summary = training ? tr("Active days: {0} of 7").replacingOccurrences(of:"{0}", with:String(completed)) : completed == 1 ? tr("Step goal reached on 1 day") : tr("Step goal reached on {0} days").replacingOccurrences(of:"{0}",with:String(completed))
            let current = training ? tr(portion(6) == 1 ? "Trained today" : "No activity logged") : target > 0 ? String(Int((portion(6)*100).rounded())) + "% " + tr("today") : tr("Rest day")
            VStack(spacing:13) {
                HStack {
                    T(training ? "Training" : "Your week").font(.system(size:21,design:.serif)).foregroundStyle(Color.white)
                    Spacer()
                    D(period).font(.hs(12)).foregroundStyle(gold)
                    if !training { Image(systemName:"chevron.right").font(.caption2).foregroundStyle(gold) }
                }
                HStack(spacing:5) { ForEach(0..<7,id:\.self) { n in cell(n) } }
                Rectangle().fill(Color(hex:0x31413A)).frame(height:1)
                HStack(spacing:6) {
                    if completed > 0 { Image(systemName:"checkmark.circle.fill").foregroundStyle(mint) }
                    D(summary).font(.hs(12)).foregroundStyle(Color(hex:0xDAE6DD))
                    Spacer(minLength:4)
                    D(current).font(.hs(12,.semibold)).foregroundStyle(gold)
                }
            }.padding(15).frame(maxWidth:520)
                .background(LinearGradient(colors:[Color(hex:0x1B3029),Color(hex:0x0E1916)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:23))
                .overlay(RoundedRectangle(cornerRadius:23).stroke(Color(hex:0x32443B)))
                .accessibilityElement(children:.ignore).accessibilityLabel(summary + ", " + current)
        }
    }
}
