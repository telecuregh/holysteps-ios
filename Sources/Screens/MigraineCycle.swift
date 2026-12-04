import SwiftUI

/// Android's MenstrualMigraine.kt: the headache log matched against her real period starts. ICHD-3 (appendix A1.1.1–
/// A1.1.2) counts an attack as menstrual when it starts between 2 days before and 3 days after the first day of
/// bleeding, and calls the pattern menstrual migraine when that happens in at least 2 of 3 cycles. It describes a
/// pattern; it never diagnoses.
enum MenstrualMigraine {
    enum Phase: CaseIterable {
        case menstrual, premenstrual, mid, other
        var label: String {
            switch self {
            case .menstrual: return "Period window (day -2 to +3)"
            case .premenstrual: return "Week before"
            case .mid: return "Around ovulation"
            case .other: return "Other days"
            }
        }
    }
    enum Kind { case notEnoughData, pure, related, noLink }
    static let windowBefore = 2, windowAfter = 3

    struct Summary {
        let headacheDays: Int
        let byPhase: [Phase: Int]
        let cyclesChecked: Int
        let cyclesWithWindowAttack: Int
        let windowLift: Double
        let avgPainWindow: Double?, avgPainOther: Double?
        let avgMoodWindow: Double?, avgMoodOther: Double?
        let kind: Kind
        var hasPattern: Bool { kind == .pure || kind == .related }
    }

    private static func key(_ d: Date) -> String { AppStore.dayKey(d) }
    private static func plus(_ k: String, _ n: Int) -> String { BodyEnergy.plus(k, n) }
    private static func between(_ a: String, _ b: String) -> Int {
        guard let x = AppStore.date(fromKey: a), let y = AppStore.date(fromKey: b) else { return 0 }
        return CycleLogic.days(x, y)
    }

    /// Days from the nearest period start (negative = before it), or nil when no start is close enough to tell.
    static func offset(_ date: String, _ starts: [String], _ cycleLength: Int) -> Int? {
        var best: Int?
        for s in starts {
            let d = between(s, date)
            if d < -10 || d > cycleLength + 5 { continue }
            if best == nil || abs(d) < abs(best!) { best = d }
        }
        return best
    }

    static func phaseOf(_ date: String, _ starts: [String], _ cycleLength: Int) -> Phase {
        guard let o = offset(date, starts, cycleLength) else { return .other }
        if (-windowBefore...windowAfter).contains(o) { return .menstrual }
        if (-7...(-3)).contains(o) { return .premenstrual }
        if abs(o - (cycleLength - 14)) <= 2 || abs(o + 14) <= 2 { return .mid }
        return .other
    }

    static func summarize(_ logs: [Headache.Entry], starts: [Date], cycleLength: Int, today: String = AppStore.dayKey()) -> Summary {
        let cl = min(45, max(21, cycleLength))
        let sortedStarts = Array(Set(starts.map(key))).sorted()
        var byPhase: [Phase: Int] = Dictionary(uniqueKeysWithValues: Phase.allCases.map { ($0, 0) })
        var seen = Set<String>()
        let days = logs.sorted { $0.date < $1.date }.filter { seen.insert($0.date).inserted }
        for h in days { byPhase[phaseOf(h.date, sortedStarts, cl), default: 0] += 1 }
        let firstLog = days.map(\.date).min()
        let dates = Set(days.map(\.date))
        // A cycle counts once its whole window is in the past and she was already logging headaches by then.
        let checked = Array(sortedStarts.filter { s in
            guard let f = firstLog else { return false }
            return plus(s, -windowBefore) >= f && plus(s, windowAfter) < today
        }.suffix(3))
        let withAttack = checked.filter { s in (-windowBefore...windowAfter).contains { dates.contains(plus(s, $0)) } }.count
        let inWindow = days.filter { phaseOf($0.date, sortedStarts, cl) == .menstrual }
        let inDates = Set(inWindow.map(\.date))
        let outWindow = days.filter { !inDates.contains($0.date) }
        let span = firstLog.map { between($0, today) + 1 } ?? 0
        let windowDaysCovered = sortedStarts.reduce(0) { acc, s in
            acc + (-windowBefore...windowAfter).filter { let d = plus(s, $0); return firstLog != nil && d >= firstLog! && d <= today }.count
        }
        let otherDaysCovered = max(1, span - windowDaysCovered)
        var lift = 0.0
        if windowDaysCovered > 0 {
            let inRate = Double(inWindow.count) / Double(windowDaysCovered)
            let outRate = Double(outWindow.count) / Double(otherDaysCovered)
            lift = outRate == 0 ? (inRate > 0 ? 9.9 : 0) : ((inRate / outRate) * 10).rounded() / 10
        }
        let kind: Kind = checked.count < 2 ? .notEnoughData : withAttack >= 2 && outWindow.isEmpty ? .pure : withAttack >= 2 ? .related : .noLink
        func avg(_ l: [Int]) -> Double? { l.isEmpty ? nil : (Double(l.reduce(0, +)) / Double(l.count) * 10).rounded() / 10 }
        return Summary(headacheDays: days.count, byPhase: byPhase, cyclesChecked: checked.count, cyclesWithWindowAttack: withAttack, windowLift: lift,
                       avgPainWindow: avg(inWindow.map(\.pain)), avgPainOther: avg(outWindow.map(\.pain)),
                       avgMoodWindow: avg(inWindow.compactMap(\.mood)), avgMoodOther: avg(outWindow.compactMap(\.mood)), kind: kind)
    }

    /// Days until the next risk window opens (0 = today; negative = inside it now), or nil with no pattern.
    static func daysToWindow(_ s: Summary, starts: [Date], cycleLength: Int, predicted: Date?, today: String = AppStore.dayKey()) -> Int? {
        guard s.hasPattern else { return nil }
        let cl = min(45, max(21, cycleLength))
        let keys = starts.map(key)
        var next: String?
        if let p = predicted.map(key), p >= today { next = p }
        else if let last = keys.max() {
            var n = plus(last, cl)
            while n < today { n = plus(n, cl) }
            next = n
        }
        guard let next else { return nil }
        if let last = keys.filter({ $0 <= today }).max(), (0...windowAfter).contains(between(last, today)) { return -between(last, today) - 1 }
        return between(today, plus(next, -windowBefore))
    }

    static func headsUp(_ days: Int?, faith: Bool) -> String? {
        guard let days else { return nil }
        if (1...2).contains(days) {
            return "Your period window starts in \(days) day\(days == 1 ? "" : "s"). Migraines often come then for you. Keep water, sleep and meals steady, and have your usual treatment ready." + (faith ? " Be gentle with yourself; rest is holy too." : "")
        }
        if days == 0 { return "Your period window starts today: a higher-risk time for your migraines. Plan a lighter day if you can." }
        if (-(windowAfter + 1)...(-1)).contains(days) { return "You're in your period window. Migraines are more likely for the next few days." }
        return nil
    }

    static func patternText(_ s: Summary) -> String {
        switch s.kind {
        case .notEnoughData:
            return "Log headaches on the days they happen, and your period starts. After 2 full cycles HolySteps shows whether your migraines follow your cycle (\(s.cyclesChecked) of 2 so far)."
        case .pure:
            return "Your headaches came only in your period window, in \(s.cyclesWithWindowAttack) of the last \(s.cyclesChecked) cycles. This matches pure menstrual migraine. Worth showing your doctor: there are treatments timed to this window."
        case .related:
            let lift = s.windowLift >= 1.5 ? ", about \(s.windowLift >= 9.9 ? "many times" : "\(s.windowLift)×") as often as on other days" : ""
            return "Headaches came in your period window in \(s.cyclesWithWindowAttack) of the last \(s.cyclesChecked) cycles\(lift). This matches menstrually related migraine. You'll get a heads-up before the window."
        case .noLink:
            return "No clear link to your period so far: headaches in the window in \(s.cyclesWithWindowAttack) of \(s.cyclesChecked) cycles. Keep logging; patterns can take a few months."
        }
    }
}

private let migraineViolet = Color(hex: 0xA78BFA)

/// Android's HeadachesScreen (route cycle_headaches): "Headaches & your cycle" from the Cycle tab's More.
struct HeadachesCycleView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    T("🌸 CYCLE").font(.hs(12, .bold)).foregroundStyle(HS.cycle)
                    T("Headaches & your cycle").font(.hs(24)).foregroundStyle(HS.text)
                    T("Log headaches to see if they line up with your period.").font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.bottom, 14)
                    MenstrualMigraineCard()
                }
                .padding(.vertical, 20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Android's MenstrualMigraineCard.
struct MenstrualMigraineCard: View {
    @EnvironmentObject var store: AppStore
    @State private var editing: Headache.Entry?
    @State private var refresh = 0

    var body: some View {
        let logs = Headache.entries
        let s = MenstrualMigraine.summarize(logs, starts: store.periodStarts, cycleLength: store.cycleLength)
        let predicted = store.periodStarts.max().map { CycleLogic.predict(lastStart: $0, length: store.cycleLength, periodLength: store.periodLength).nextPeriod }
        let headsUp = MenstrualMigraine.headsUp(MenstrualMigraine.daysToWindow(s, starts: store.periodStarts, cycleLength: store.cycleLength, predicted: predicted),
                                                faith: ContentMode.isFaith)
        let today = AppStore.dayKey()
        let todayLog = logs.last { $0.date == today }
        let startKeys = store.periodStarts.map { AppStore.dayKey($0) }.sorted()
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                D("🧠").font(.system(size: 18))
                VStack(alignment: .leading, spacing: 1) {
                    T("Headaches & your cycle").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    D(tr(s.headacheDays == 1 ? "1 headache day logged" : "\(s.headacheDays) headache days logged")).font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
            if let headsUp {
                D("🔔 " + tr(headsUp)).font(.hs(13)).foregroundStyle(HS.text)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(migraineViolet.opacity(0.15))).padding(.top, 10)
            }
            T(MenstrualMigraine.patternText(s)).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 10)
            if s.headacheDays > 0 {
                VStack(spacing: 6) {
                    ForEach(MenstrualMigraine.Phase.allCases, id: \.self) { ph in
                        let n = s.byPhase[ph] ?? 0
                        HStack(spacing: 6) {
                            T(ph.label).font(.hs(11)).foregroundStyle(HS.textSecondary).frame(width: 150, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.08))
                                    RoundedRectangle(cornerRadius: 4).fill(ph == .menstrual ? migraineViolet : migraineViolet.opacity(0.45))
                                        .frame(width: g.size.width * CGFloat(n) / CGFloat(max(1, s.headacheDays)))
                                }
                            }
                            .frame(height: 8)
                            D("\(n)").font(.hs(11)).foregroundStyle(HS.textMuted).frame(width: 28, alignment: .leading)
                        }
                    }
                }
                .padding(.top, 10)
                if let pw = s.avgPainWindow, let po = s.avgPainOther {
                    D(tr("Average pain: \(pw)/10 in the period window vs \(po)/10 at other times.")
                      + ((s.avgMoodWindow != nil && s.avgMoodOther != nil) ? " " + tr("Mood \(s.avgMoodWindow!)/5 vs \(s.avgMoodOther!)/5.") : ""))
                        .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 6)
                }
            }
            if logs.contains(where: { $0.aura }) {
                T("You've logged migraine with aura. If you use birth control that contains estrogen, tell your doctor: aura can change which options are safe for you.")
                    .font(.hs(11)).foregroundStyle(HS.readable(0xF59E0B)).padding(.top, 8)
            }
            Button { editing = todayLog ?? Headache.Entry(date: today) } label: {
                D(todayLog.map { tr("Edit today's headache (\($0.pain)/10)") } ?? tr("+ Log a headache today")).font(.hs(13, .bold)).foregroundStyle(HS.text)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: 10).fill(migraineViolet.opacity(0.2)))
            }
            .buttonStyle(.plain).padding(.top, 12)
            ForEach(logs.filter { $0.date != today }.sorted { $0.date > $1.date }.prefix(4), id: \.date) { h in
                let ph = MenstrualMigraine.phaseOf(h.date, startKeys, store.cycleLength)
                Button { editing = h } label: {
                    HStack(spacing: 6) {
                        D(String(h.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")).font(.hs(12, .semibold)).foregroundStyle(HS.text).frame(width: 48, alignment: .leading)
                        D(tr("Pain \(h.pain)/10") + " · " + tr(ph.label) + (h.aura ? " · " + tr("aura") : "")).font(.hs(12)).foregroundStyle(HS.textSecondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(HS.overlay(0.04)))
                }
                .buttonStyle(.plain).padding(.top, 6)
            }
            T("Uses the medical definition: a headache from 2 days before to 3 days after your period starts, in at least 2 of 3 cycles. Log your period starts so this stays accurate. See a doctor for a sudden severe headache, or one with weakness, confusion or trouble speaking (call your local emergency number).")
                .font(.hs(10)).foregroundStyle(HS.textMuted).padding(.top, 8)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(migraineViolet.opacity(0.3), lineWidth: 1))
        .padding(.horizontal, 20)
        .id(refresh)
        .sheet(item: Binding(get: { editing.map { MigraineEditing(e: $0) } }, set: { editing = $0?.e })) { m in
            HeadacheQuickSheet(initial: m.e, exists: logs.contains { $0.date == m.e.date }) { Headache.save($0); refresh += 1 } onDelete: { d in Headache.entries = Headache.entries.filter { $0.date != d }; refresh += 1 }
        }
    }
}

private struct MigraineEditing: Identifiable { let e: Headache.Entry; var id: String { e.date } }

/// Android's HeadacheDialog: pain 1–10, mood, medicine and aura, in one small sheet.
struct HeadacheQuickSheet: View {
    @State var initial: Headache.Entry
    let exists: Bool
    let onSave: (Headache.Entry) -> Void
    let onDelete: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let title = initial.date == AppStore.dayKey() ? tr("Headache today") : tr("Headache on") + " " + String(initial.date.dropFirst(5)).replacingOccurrences(of: "-", with: "/")
        HSSheet(title: title) {
            VStack(alignment: .leading, spacing: 10) {
                D(tr("Pain: \(initial.pain) / 10")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                HStack(spacing: 2) {
                    ForEach(1...10, id: \.self) { v in
                        Button { initial.pain = v } label: {
                            D("\(v)").font(.hs(11)).foregroundStyle(HS.text).frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 6).fill(v <= initial.pain ? migraineViolet.opacity(0.2 + Double(v) * 0.06) : HS.overlay(0.05)))
                        }
                        .buttonStyle(.plain).accessibilityLabel(tr("Pain \(v) of 10"))
                    }
                }
                T("Mood").font(.hs(13)).foregroundStyle(HS.textSecondary)
                HStack(spacing: 4) {
                    ForEach(Array(["😞", "🙁", "😐", "🙂", "😄"].enumerated()), id: \.offset) { i, e in
                        Button { initial.mood = i + 1 } label: {
                            D(e).font(.system(size: 18)).frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8).fill((initial.mood ?? 3) == i + 1 ? migraineViolet.opacity(0.25) : HS.overlay(0.05)))
                        }
                        .buttonStyle(.plain).accessibilityLabel(tr("Mood \(i + 1) of 5"))
                    }
                }
                Toggle(isOn: $initial.tookMeds) { T("Took medicine for it").font(.hs(13)).foregroundStyle(HS.textSecondary) }.tint(migraineViolet)
                Toggle(isOn: Binding(get: { initial.aura }, set: { on in
                    initial.symptoms.removeAll { $0 == Headache.auraSymptom }
                    if on { initial.symptoms.append(Headache.auraSymptom); initial.migraine = true }
                })) { T("Had aura (vision changes, tingling before it)").font(.hs(13)).foregroundStyle(HS.textSecondary) }.tint(migraineViolet)
                if initial.pain >= 9 {
                    T("If this is the worst headache of your life or came on suddenly, call your local emergency number.").font(.hs(12)).foregroundStyle(HS.readable(0xF43F5E))
                }
                GoldButton(title: "Save") { var e = initial; if e.mood == nil { e.mood = 3 }; onSave(e); dismiss() }.padding(.top, 6)
                if exists {
                    Button { onDelete(initial.date); dismiss() } label: { T("Delete").font(.hs(13)).foregroundStyle(HS.readable(0xF43F5E)) }.buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
    }
}
