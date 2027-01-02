import SwiftUI
import Charts

// Insight cards for Home and Fitness, built only from what is already on this phone (Apple Health steps and sleep read
// by StepsModel, the cycle the person logged, and the patterns Learning finds in their own days). Each card shows only
// when there is enough data to say something true; with too little it isn't drawn at all. Patterns are worded as what
// goes together, never as a cause, and nothing here is medical advice. Nothing leaves the phone. Nothing moves or blinks.

/// One point of an insight chart: x is the slot (0 = oldest), so the axis can carry weekday initials.
struct InsightPoint: Identifiable {
    let index: Int
    let date: Date
    let value: Int
    var id: Int { index }
}

/// The shared look of the insight charts: gold for the line, the latest bar and the fertile days; a muted navy blue for
/// everything else, so the one accent stays gold on every look.
enum InsightStyle {
    /// Muted navy blue (a soft slate on Canvas Light) for bars and arcs that are not the highlight.
    static var muted: Color {
        switch HS.mode {
        case .canvasLight: return Color(hex: 0xBCC6D6)
        case .sea: return Color(hex: 0x51657B)
        default: return Color(hex: 0x3D5079)
        }
    }
    /// The muted blue of the follicular days on the cycle ring.
    static var follicular: Color { HS.isLight ? Color(hex: 0x8FA5C8) : Color(hex: 0x5B7BB0) }
    /// The muted slate of the luteal days on the Cycle tab's ring.
    static var luteal: Color { HS.isLight ? Color(hex: 0xC9CDD6) : Color(hex: 0x6B7488) }

    /// "M", "T", "W"… in the app's language.
    static func initial(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = I18n.shared.locale
        f.dateFormat = "EEEEE"
        return f.string(from: date)
    }

    /// "Monday" in the app's language.
    static func weekday(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = I18n.shared.locale
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    /// "7h 05m".
    static func duration(_ minutes: Int) -> String {
        "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    /// A card title with its small gold symbol.
    static func title(_ text: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.scaled(13, weight: .semibold)).foregroundStyle(HS.gold).accessibilityHidden(true)
            T(text).font(.hs(15, .semibold)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
        }
    }
}

// MARK: - Your last 7 days (steps)

/// The last seven days of steps (Apple Health plus walks logged by hand, today on the right).
enum StepsWeekData {
    @MainActor static func days(now: Date = Date()) -> [InsightPoint] {
        let cal = Calendar.current
        let history = LivingHome.stepHistory()
        let today = cal.startOfDay(for: now)
        return (0..<7).map { i in
            let date = cal.date(byAdding: .day, value: i - 6, to: today) ?? today
            return InsightPoint(index: i, date: date, value: max(0, history[AppStore.dayKey(date)] ?? 0))
        }
    }

    /// Enough to draw: steps on at least four of the seven days.
    static func enough(_ days: [InsightPoint]) -> Bool { days.filter { $0.value > 0 }.count >= 4 }
}

/// A smooth gold line over a soft gold area, the goal as a dashed rule, the best day as a ring dot with its value, and
/// weekday initials underneath. No gridlines, no y axis.
struct StepsWeekChart: View {
    let days: [InsightPoint]
    let goal: Int

    var body: some View {
        let best: InsightPoint? = days.max { $0.value < $1.value }
        let top: Double = Double(max(days.map(\.value).max() ?? 0, goal)) * 1.22
        let area = LinearGradient(colors: [HS.goldButton.opacity(0.30), HS.goldButton.opacity(0.0)], startPoint: .top, endPoint: .bottom)
        let goalLabel: String = tr("Goal {0}").replacingOccurrences(of: "{0}", with: goal.formatted())
        Chart {
            ForEach(days) { d in
                AreaMark(x: .value("Day", Double(d.index)), y: .value("Steps", Double(d.value)))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(area)
            }
            ForEach(days) { d in
                LineMark(x: .value("Day", Double(d.index)), y: .value("Steps", Double(d.value)))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(HS.goldButton)
            }
            RuleMark(y: .value("Goal", Double(goal)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(HS.textMuted.opacity(0.6))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    D(goalLabel).font(.hs(10)).foregroundStyle(HS.textMuted)
                }
            if let best, best.value > 0 {
                PointMark(x: .value("Day", Double(best.index)), y: .value("Steps", Double(best.value)))
                    .symbol {
                        Circle().fill(HS.card).frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(HS.goldButton, lineWidth: 2))
                    }
                    .annotation(position: .top, spacing: 4) {
                        D(best.value.formatted()).font(.hs(10, .semibold)).foregroundStyle(HS.gold)
                    }
            }
        }
        .chartXScale(domain: -0.4...6.4)
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: days.map { Double($0.index) }) { value in
                AxisValueLabel { label(value.as(Double.self)) }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Steps for the last 7 days"))
    }

    /// The weekday initial under a day; today's in the text color.
    private func label(_ x: Double?) -> Text {
        guard let x, !days.isEmpty else { return Text(verbatim: "") }
        let i = min(days.count - 1, max(0, Int(x.rounded())))
        return D(InsightStyle.initial(days[i].date)).font(.hs(10)).foregroundColor(i == days.count - 1 ? HS.text : HS.textMuted)
    }
}

/// The same days as rounded bars (Fitness › Progress): today in gold, the days before in muted navy, the best day's value
/// over its bar, the goal as a dashed rule, and weekday initials underneath. No gridlines, no y axis.
struct StepsWeekBars: View {
    let days: [InsightPoint]
    let goal: Int

    var body: some View {
        let lastIndex: Int = days.count - 1
        let best: InsightPoint? = days.max { $0.value < $1.value }
        let top: Double = Double(max(days.map(\.value).max() ?? 0, goal)) * 1.22
        let goalLabel: String = tr("Goal {0}").replacingOccurrences(of: "{0}", with: goal.formatted())
        Chart {
            ForEach(days) { d in
                BarMark(x: .value("Day", Double(d.index)), y: .value("Steps", Double(d.value)), width: .fixed(18))
                    .cornerRadius(6)
                    .foregroundStyle(d.index == lastIndex ? HS.goldButton : InsightStyle.muted)
                    .annotation(position: .top, spacing: 4) {
                        if let best, best.index == d.index, d.value > 0 {
                            D(d.value.formatted()).font(.hs(10, .semibold).monospacedDigit())
                                .foregroundStyle(d.index == lastIndex ? HS.gold : HS.textSecondary)
                        }
                    }
            }
            RuleMark(y: .value("Goal", Double(goal)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(HS.textMuted.opacity(0.6))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    D(goalLabel).font(.hs(10).monospacedDigit()).foregroundStyle(HS.textMuted)
                }
        }
        .chartXScale(domain: -0.6...(Double(max(0, lastIndex)) + 0.6))
        .chartYScale(domain: 0...max(1, top))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: days.map { Double($0.index) }) { value in
                AxisValueLabel { label(value.as(Double.self)) }
            }
        }
        .frame(height: 140)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Steps for the last 7 days"))
    }

    /// The weekday initial under a day; today's in the text color.
    private func label(_ x: Double?) -> Text {
        guard let x, !days.isEmpty else { return Text(verbatim: "") }
        let i = min(days.count - 1, max(0, Int(x.rounded())))
        return D(InsightStyle.initial(days[i].date)).font(.hs(10)).foregroundColor(i == days.count - 1 ? HS.text : HS.textMuted)
    }
}

/// "Your last 7 days": average a day and the best day, the chart, and one line of meaning. Only with four or more days
/// of steps.
struct StepsWeekInsightCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var model = StepsModel.shared

    var body: some View {
        let days: [InsightPoint] = StepsWeekData.days()
        if StepsWeekData.enough(days) {
            let goal: Int = max(1, store.stepGoal)
            let counted: [InsightPoint] = days.filter { $0.value > 0 }
            let average: Int = counted.map(\.value).reduce(0, +) / max(1, counted.count)
            let best: InsightPoint = days.max { $0.value < $1.value } ?? days[days.count - 1]
            let atGoal: Int = days.filter { $0.value >= goal }.count
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    InsightStyle.title("Your last 7 days", "figure.walk")
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        VStack(alignment: .leading, spacing: 1) {
                            D(average.formatted()).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                            T("steps a day on average").font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            D(best.value.formatted()).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                            D(tr("best day, {0}").replacingOccurrences(of: "{0}", with: InsightStyle.weekday(best.date)))
                                .font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    StepsWeekChart(days: days, goal: goal)
                    D(atGoal > 0
                      ? tr("At or above your goal on {0} of 7 days").replacingOccurrences(of: "{0}", with: "\(atGoal)")
                      : tr("A short walk after a meal is an easy way to add steps."))
                        .font(.hs(12)).foregroundStyle(HS.textSecondary)
                    if model.available && model.asked { AppleHealthBadge(text: "Steps from Apple Health and walks you logged") }
                }
            }
        }
    }
}

// MARK: - Last night's sleep

/// Nights of sleep from Apple Health (StepsModel keeps the last seven, keyed by the morning you woke).
enum SleepWeekData {
    @MainActor static func nights(now: Date = Date()) -> [InsightPoint] {
        let cal = Calendar.current
        let byDay = StepsModel.shared.sleepByDay
        let today = cal.startOfDay(for: now)
        var out: [InsightPoint] = []
        for back in stride(from: 6, through: 0, by: -1) {
            let date = cal.date(byAdding: .day, value: -back, to: today) ?? today
            if let m = byDay[AppStore.dayKey(date)], (60...960).contains(m) {
                out.append(InsightPoint(index: out.count, date: date, value: m))
            }
        }
        return out
    }

    /// Enough to compare: last night plus at least three other nights.
    static func enough(_ nights: [InsightPoint], now: Date = Date()) -> Bool {
        guard let last = nights.last, Calendar.current.isDate(last.date, inSameDayAs: now) else { return false }
        return nights.count >= 4
    }
}

/// Rounded bars, last night in gold and the nights before in muted navy, with the usual as a dashed rule.
struct SleepWeekChart: View {
    let nights: [InsightPoint]
    let usual: Int

    var body: some View {
        let top: Double = Double(max(nights.map(\.value).max() ?? 0, usual, 480)) / 60 * 1.15
        let lastIndex: Int = nights.count - 1
        Chart {
            ForEach(nights) { n in
                BarMark(x: .value("Night", Double(n.index)), y: .value("Hours", Double(n.value) / 60), width: .fixed(16))
                    .cornerRadius(5)
                    .foregroundStyle(n.index == lastIndex ? HS.goldButton : InsightStyle.muted)
            }
            RuleMark(y: .value("Usual", Double(usual) / 60))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(HS.textMuted.opacity(0.6))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    D(tr("Usual") + " " + InsightStyle.duration(usual)).font(.hs(10)).foregroundStyle(HS.textMuted)
                }
        }
        .chartXScale(domain: -0.6...(Double(lastIndex) + 0.6))
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: nights.map { Double($0.index) }) { value in
                AxisValueLabel { label(value.as(Double.self)) }
            }
        }
        .frame(height: 120)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Sleep for the last nights"))
    }

    /// The weekday initial under a night (the morning it ended); last night's in the text color.
    private func label(_ x: Double?) -> Text {
        guard let x, !nights.isEmpty else { return Text(verbatim: "") }
        let i = min(nights.count - 1, max(0, Int(x.rounded())))
        return D(InsightStyle.initial(nights[i].date)).font(.hs(10)).foregroundColor(i == nights.count - 1 ? HS.text : HS.textMuted)
    }
}

/// Last night's sleep against the person's own usual (the average of the other nights this week). Only with last night
/// and three or more other nights from Apple Health.
struct SleepInsightCard: View {
    @ObservedObject private var model = StepsModel.shared

    var body: some View {
        let nights: [InsightPoint] = SleepWeekData.nights()
        if SleepWeekData.enough(nights), let last = nights.last {
            let others: [Int] = nights.dropLast().map(\.value)
            let usual: Int = others.reduce(0, +) / max(1, others.count)
            let diff: Int = last.value - usual
            let line: String = abs(diff) < 20
                ? tr("About your usual of {0}").replacingOccurrences(of: "{0}", with: InsightStyle.duration(usual))
                : tr(diff > 0 ? "{0} more than your usual of {1}" : "{0} less than your usual of {1}")
                    .replacingOccurrences(of: "{0}", with: "\(abs(diff)) min")
                    .replacingOccurrences(of: "{1}", with: InsightStyle.duration(usual))
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    InsightStyle.title("Last night's sleep", "moon")
                    VStack(alignment: .leading, spacing: 1) {
                        D(InsightStyle.duration(last.value)).font(.hs(22, .semibold)).foregroundStyle(HS.text)
                        D(line).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    SleepWeekChart(nights: nights, usual: usual)
                    T("Most adults need 7 or more hours a night.").font(.hs(12)).foregroundStyle(HS.textSecondary)
                    AppleHealthBadge()
                }
            }
        }
    }
}

// MARK: - Your cycle

/// Today in her cycle from what she logged (the same cycle day and phase as the Cycle tab). Not shown for men, after
/// menopause, while predictions are paused (pregnancy, after birth or a loss), with the Cycle lock on, or before a
/// period is logged.
struct CycleInsightCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var lock = CycleLock.shared

    var body: some View {
        let rhythm = Rhythm(store: store)
        if !rhythm.male, !rhythm.postMeno, !CycleMode.pausesPredictions, !lock.enabled,
           let day = rhythm.cycleDay, let phase = rhythm.phase {
            let length: Int = max(day, max(1, store.cycleLength))
            let period: Int = max(1, min(store.periodLength, length))
            let left: Int = store.cycleLength - day + 1
            GlassCard {
                HStack(alignment: .center, spacing: 16) {
                    CycleRing(day: day, length: length, periodLength: period, ovulation: CycleModel.showsOvulation
                              ? CycleModel.ovulationDay(cycleLength: length, periodLength: period, luteal: CycleModel.luteal) : nil)
                        .frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 6) {
                        InsightStyle.title("Your cycle", "circle.dashed")
                        D(tr("Day {0} of about {1}").replacingOccurrences(of: "{0}", with: "\(day)").replacingOccurrences(of: "{1}", with: "\(length)"))
                            .font(.hs(13, .semibold)).foregroundStyle(HS.text)
                        T(Self.line(phase)).font(.hs(12)).foregroundStyle(HS.textSecondary).fixedSize(horizontal: false, vertical: true)
                        if left >= 2 && left <= 10 && phase != .menstrual {
                            D(tr("Next period in about {0} days").replacingOccurrences(of: "{0}", with: "\(left)"))
                                .font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// One general wellness line for the phase (what many people notice, never what she should feel).
    static func line(_ phase: CyclePhase) -> String {
        if CycleModel.hormonal { return "Go by how you feel today." }
        switch phase {
        case .menstrual: return "Period days. Many people feel better with gentler movement and extra rest."
        case .follicular: return "After a period, energy often starts to rise."
        case .ovulation: return "Your fertile window. Many people notice more energy around now."
        case .luteal: return "Before a period, you may want more rest and steady meals."
        }
    }
}

/// The cycle as a ring: period days in rose, the follicular days in muted blue, the fertile window in gold, the rest a
/// faint track (or, on the Cycle tab's big ring, the luteal days in muted slate), with a hairline gap between phases and
/// a dot on today. Drawn once, never animated.
struct CycleRing: View {
    let day: Int
    let length: Int
    let periodLength: Int
    /// The ovulation cycle day, or nil when there is none to show (hormonal methods).
    let ovulation: Int?
    /// How thick the ring is.
    var lineWidth: CGFloat = 9
    /// The luteal days drawn in muted slate instead of left as the track (the Cycle tab's big ring).
    var showsLuteal: Bool = false
    /// The short line under a big "Day N" ("of 28 · menstrual"). Nil keeps the small "Day" over the number (Home).
    var caption: String? = nil

    var body: some View {
        let L = Double(max(1, length))
        let fertileStart: Int? = ovulation.map { max(periodLength + 1, $0 - 5) }
        let fertileEnd: Int? = ovulation.map { min(length, $0 + 1) }
        let line: CGFloat = lineWidth
        GeometryReader { g in
            let size: CGFloat = min(g.size.width, g.size.height)
            let r: CGFloat = (size - line) / 2
            let angle: Double = (Double(min(day, length)) - 0.5) / L * 2 * .pi - .pi / 2
            ZStack {
                Circle().stroke(HS.ringTrack, lineWidth: line)
                arc(1, periodLength, L).stroke(HS.cycle, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                arc(periodLength + 1, (fertileStart ?? (length + 1)) - 1, L)
                    .stroke(InsightStyle.follicular, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                if let a = fertileStart, let b = fertileEnd, b >= a {
                    arc(a, b, L).stroke(HS.goldButton, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                    if showsLuteal {
                        arc(b + 1, length, L).stroke(InsightStyle.luteal, style: StrokeStyle(lineWidth: line, lineCap: .butt))
                    }
                }
                Circle().fill(HS.text).frame(width: line + 3, height: line + 3)
                    .overlay(Circle().strokeBorder(HS.card, lineWidth: 2))
                    .offset(x: r * CGFloat(cos(angle)), y: r * CGFloat(sin(angle)))
                if let caption {
                    VStack(spacing: 4) {
                        D(tr("Day {0}").replacingOccurrences(of: "{0}", with: "\(day)"))
                            .accessibilityIdentifier("cycle-ring-day")
                            .font(.hs(32, .semibold).monospacedDigit()).foregroundStyle(HS.text)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        D(caption).font(.hs(12)).foregroundStyle(HS.textMuted)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, line + 12)
                } else {
                    VStack(spacing: 0) {
                        T("Day").font(.hs(10)).foregroundStyle(HS.textMuted)
                        D("\(day)").font(.hs(20, .semibold).monospacedDigit()).foregroundStyle(HS.text)
                    }
                }
            }
            .padding(line / 2)
            .frame(width: size, height: size)
        }
        // The big ring keeps "Day N" and its caption as their own texts (VoiceOver reads them; the UI test finds "Day 1").
        .accessibilityElement(children: caption == nil ? AccessibilityChildBehavior.ignore : AccessibilityChildBehavior.contain)
        .accessibilityLabel(tr("Day {0} of about {1}").replacingOccurrences(of: "{0}", with: "\(day)").replacingOccurrences(of: "{1}", with: "\(length)"))
    }

    /// Days a...b of the cycle as a trimmed circle, starting at the top and going clockwise, with a hairline gap at each
    /// end so the phases read apart. Empty when b < a.
    private func arc(_ a: Int, _ b: Int, _ L: Double) -> some Shape {
        let gap: Double = 0.004
        let from: Double = b < a ? 0 : Double(a - 1) / L + gap
        let to: Double = b < a ? 0 : max(from, Double(b) / L - gap)
        return Circle().trim(from: CGFloat(from), to: CGFloat(to)).rotation(.degrees(-90))
    }
}

/// The small key under the Cycle tab's ring: a dot and a word for each part of the cycle shown.
struct CycleRingLegend: View {
    /// With ovulation shown: period, follicular, fertile and luteal. Without (hormonal methods): period and the rest.
    let showsOvulation: Bool

    var body: some View {
        let items: [(Color, String)] = showsOvulation
            ? [(HS.cycle, "Period"), (InsightStyle.follicular, "Follicular"), (HS.goldButton, "Fertile"), (InsightStyle.luteal, "Luteal")]
            : [(HS.cycle, "Period"), (InsightStyle.follicular, "Other days")]
        HStack(spacing: 16) {
            ForEach(items.indices, id: \.self) { i in
                HStack(spacing: 6) {
                    Circle().fill(items[i].0).frame(width: 7, height: 7)
                    T(items[i].1).font(.hs(11)).foregroundStyle(HS.textMuted).lineLimit(1)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What helps you

/// "What helps you": up to three patterns from the person's own days, each one line, worded as what goes together.
/// From Learning's findings (on this phone, with checks that the pattern held in earlier and later weeks) and, in Faith,
/// the steps on days they prayed against other days over the last 14 days.
struct WhatHelpsYouCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var consents = SealedKeyBox.box(Consents.storeKey)
    @ObservedObject private var learning = Learning.shared

    var body: some View {
        let lines: [String] = Self.lines(store: store)
        if !lines.isEmpty {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    InsightStyle.title("What helps you", "chart.line.uptrend.xyaxis")
                    ForEach(lines, id: \.self) { l in
                        HStack(alignment: .top, spacing: 8) {
                            Circle().fill(HS.goldButton).frame(width: 5, height: 5).padding(.top, 7).accessibilityHidden(true)
                            D(l).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    T("From your own days, on this phone. These show what goes together, not what causes what.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
        }
    }

    @MainActor static func lines(store: AppStore) -> [String] {
        let faith = ContentMode.isFaith
        var out: [String] = []
        if faith, let steps = prayerSteps(store: store) { out.append(steps) }
        let analysis = Learning.shared.analysisForHome(store: store)
        for f in analysis.findings where out.count < 3 {
            // Only patterns Home would also say in this mode (no prayer words in Wellness).
            guard LivingHome.patternLine(f.id, faith: faith) != nil else { continue }
            out.append(tr(f.detail))
        }
        return out
    }

    /// "You walk about 2,100 more steps on days you pray (last 14 days)": only with 4 or more days each way and a gap of
    /// at least 500 steps in favor of prayer days; today is left out because it isn't finished.
    @MainActor static func prayerSteps(store: AppStore, now: Date = Date()) -> String? {
        let cal = Calendar.current
        let history = LivingHome.stepHistory()
        let prayed = store.prayerDays
        var yes: [Int] = [], no: [Int] = []
        for back in 1...14 {
            guard let d = cal.date(byAdding: .day, value: -back, to: now) else { continue }
            let k = AppStore.dayKey(d)
            guard let s = history[k], s > 0 else { continue }
            if prayed.contains(k) { yes.append(s) } else { no.append(s) }
        }
        guard yes.count >= 4, no.count >= 4 else { return nil }
        let gap = yes.reduce(0, +) / yes.count - no.reduce(0, +) / no.count
        guard gap >= 500 else { return nil }
        let rounded = Int((Double(gap) / 100).rounded()) * 100
        return tr("You walk about {0} more steps on days you pray (last 14 days)").replacingOccurrences(of: "{0}", with: rounded.formatted())
    }
}

/// Home's insights, each only when there is enough data: the last 7 days of steps, last night's sleep, her cycle, and
/// what helps.
struct HomeInsights: View {
    var showCycle = true
    var body: some View {
        VStack(spacing: 16) {
            StepsWeekInsightCard()
            SleepInsightCard()
            if showCycle { CycleInsightCard() }
            WhatHelpsYouCard()
        }
    }
}
