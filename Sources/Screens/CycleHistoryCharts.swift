import SwiftUI
import Charts

// The Cycle tab's Insights history: how long her cycles and periods have been, as rounded bars (the latest in gold, the
// ones before in muted navy) with her own average as a dashed rule. Built only from the periods she logged on this phone;
// nothing leaves it. With fewer than two logged periods there is no history to draw, and the card says so. Nothing moves.

/// Her logged cycles and periods as chart points (oldest first, at most the last eight).
enum CycleHistoryData {
    static let shown = 8

    /// Each finished cycle: the day it started and how many days it ran until the next period (15–90 days, as the
    /// predictions count them).
    static func cycles(_ starts: [Date]) -> [InsightPoint] {
        let s = Array(Set(starts.map { Calendar.current.startOfDay(for: $0) })).sorted()
        guard s.count >= 2 else { return [] }
        var out: [(Date, Int)] = []
        for i in 1..<s.count {
            let days = CycleLogic.days(s[i - 1], s[i])
            if (15...90).contains(days) { out.append((s[i - 1], days)) }
        }
        return points(Array(out.suffix(shown)))
    }

    /// Each finished period with at least two logged days (the same periods her usual period length is learned from).
    static func periods(_ days: [String: String], confirmed: Set<String>, today: Date = Date()) -> [InsightPoint] {
        let finished = PeriodDays.periods(days, confirmed: confirmed)
            .filter { $0.loggedDays >= 2 && CycleLogic.days($0.lastDay, today) >= 2 && (1...14).contains($0.length) }
            .sorted { $0.start < $1.start }
        return points(Array(finished.suffix(shown)).map { ($0.start, $0.length) })
    }

    private static func points(_ list: [(Date, Int)]) -> [InsightPoint] {
        list.enumerated().map { InsightPoint(index: $0.offset, date: $0.element.0, value: $0.element.1) }
    }

    static func average(_ points: [InsightPoint]) -> Int {
        guard !points.isEmpty else { return 0 }
        return Int((Double(points.map(\.value).reduce(0, +)) / Double(points.count)).rounded())
    }

    /// "Jan", "Feb"… in the app's language, under each bar (the month the cycle or period started).
    static func month(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = I18n.shared.locale
        f.dateFormat = "LLL"
        return f.string(from: date)
    }
}

/// Rounded bars, the latest in gold with its value on top, the ones before in muted navy, her average as a dashed rule
/// with a small label, and the month under each bar. No gridlines, no y axis.
struct CycleHistoryChart: View {
    let points: [InsightPoint]
    let average: Int
    let accessibility: String

    var body: some View {
        let lastIndex: Int = points.count - 1
        let top: Double = Double(max(points.map(\.value).max() ?? 0, average)) * 1.25
        let avgLabel: String = tr("Avg {0}").replacingOccurrences(of: "{0}", with: "\(average)")
        Chart {
            ForEach(points) { p in
                BarMark(x: .value("Cycle", Double(p.index)), y: .value("Days", Double(p.value)), width: .fixed(18))
                    .cornerRadius(6)
                    .foregroundStyle(p.index == lastIndex ? HS.goldButton : InsightStyle.muted)
                    .annotation(position: .top, spacing: 4) {
                        if p.index == lastIndex {
                            D("\(p.value)").font(.hs(11, .semibold).monospacedDigit()).foregroundStyle(HS.gold)
                        }
                    }
            }
            RuleMark(y: .value("Average", Double(average)))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(HS.textMuted.opacity(0.6))
                .annotation(position: .top, alignment: .leading, spacing: 2) {
                    D(avgLabel).font(.hs(10).monospacedDigit()).foregroundStyle(HS.textMuted)
                }
        }
        .chartXScale(domain: -0.6...(Double(lastIndex) + 0.6))
        .chartYScale(domain: 0...top)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: points.map { Double($0.index) }) { value in
                AxisValueLabel { label(value.as(Double.self)) }
            }
        }
        .frame(height: 132)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibility + ". " + avgLabel)
    }

    /// The month under a bar; the latest one in the text color.
    private func label(_ x: Double?) -> Text {
        guard let x, !points.isEmpty else { return Text(verbatim: "") }
        let i = min(points.count - 1, max(0, Int(x.rounded())))
        return D(CycleHistoryData.month(points[i].date)).font(.hs(10)).foregroundColor(i == points.count - 1 ? HS.text : HS.textMuted)
    }
}

/// "Cycle history": her average cycle (one big number, a label, the range as one short line) over the cycle length
/// bars, then the same for her period length below a hairline. With fewer than two logged periods: a quiet empty state
/// with one way to log.
struct CycleHistoryCard: View {
    @EnvironmentObject var store: AppStore
    var onLog: () -> Void = {}

    var body: some View {
        let starts: Int = Set(store.periodStarts.map { Calendar.current.startOfDay(for: $0) }).count
        let cycles: [InsightPoint] = CycleHistoryData.cycles(store.periodStarts)
        let periods: [InsightPoint] = CycleHistoryData.periods(store.periodDays, confirmed: store.confirmedStarts)
        GlassCard {
            VStack(alignment: .leading, spacing: 16) {
                InsightStyle.title("Cycle history", "chart.bar")
                if starts < 2 || cycles.isEmpty {
                    empty
                } else {
                    section(cycles, label: "average cycle", from: cycles.count == 1 ? "from 1 logged cycle" : "from {0} logged cycles",
                            accessibility: tr("Cycle length"))
                    if periods.count >= 2 {
                        Rectangle().fill(HS.overlay(0.08)).frame(height: 0.5)
                        section(periods, label: "average period", from: "from {0} logged periods", accessibility: tr("Period length"))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One big number, one label, one short line, then the bars.
    private func section(_ points: [InsightPoint], label: String, from: String, accessibility: String) -> some View {
        let avg: Int = CycleHistoryData.average(points)
        let lo: Int = points.map(\.value).min() ?? avg
        let hi: Int = points.map(\.value).max() ?? avg
        let range: String = lo == hi
            ? tr("{0} days").replacingOccurrences(of: "{0}", with: "\(lo)")
            : tr("Range {0}–{1} days").replacingOccurrences(of: "{0}", with: "\(lo)").replacingOccurrences(of: "{1}", with: "\(hi)")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                D(tr("{0} days").replacingOccurrences(of: "{0}", with: "\(avg)"))
                    .font(.hs(24, .semibold).monospacedDigit()).foregroundStyle(HS.text)
                T(label).font(.hs(12)).foregroundStyle(HS.textMuted)
                Spacer(minLength: 0)
            }
            D(range + " · " + tr(from).replacingOccurrences(of: "{0}", with: "\(points.count)"))
                .font(.hs(12).monospacedDigit()).foregroundStyle(HS.textSecondary)
            CycleHistoryChart(points: points, average: avg, accessibility: accessibility)
        }
    }

    /// Designed, not missing: a symbol, one line, one action.
    private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "calendar").font(.scaled(26, weight: .light)).foregroundStyle(HS.gold).accessibilityHidden(true)
            T("Log two periods and your cycle history appears here")
                .font(.hs(13)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onLog) {
                T("🌹 Log period").font(.hs(14, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}
