import SwiftUI

// Android's Pacing (data/Pacing.kt), PacingViews.kt and StreakComeback (data/StreakComeback.kt), for the Fitness tab.

/// Day arithmetic on yyyy-MM-dd keys.
enum DayMath {
    static func date(_ ymd: String) -> Date? {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: ymd)
    }
    static func plus(_ ymd: String, _ days: Int) -> String {
        guard let d = date(ymd), let n = Calendar.current.date(byAdding: .day, value: days, to: d) else { return ymd }
        return AppStore.dayKey(n)
    }
    static func between(_ a: String, _ b: String) -> Int {
        guard let x = date(a), let y = date(b) else { return 0 }
        return Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: x), to: Calendar.current.startOfDay(for: y)).day ?? 0
    }
    /// "Nov 22" for a yyyy-MM-dd day.
    static func label(_ ymd: String) -> String {
        let p = ymd.split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]), (1...12).contains(m) else { return ymd }
        return ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][m - 1] + " \(d)"
    }
}

/// Pacing mode: a step goal for people with chronic pain, fatigue, ME/CFS, long COVID or fibromyalgia, learned from
/// their own safe days, lowered after a push or a painful morning, never above their normal goal. A rest day keeps the streak.
enum Pacing {
    struct Day: Equatable { let date: String; let pain: Int; let fatigue: Int; var rest = false }
    struct Plan { let target, baseline: Int; let learned: Bool; let safeDays: Int; let rest: Bool; let reasons: [String] }
    enum Status { case ok, near, over }

    static let minLearnDays = 5
    private static let starter = 3000
    private static let push = 1.3
    private static let lookback = 21

    static func isCrash(_ d: Day?) -> Bool { guard let d else { return false }; return d.pain >= 4 || d.fatigue >= 4 }
    static func restDays(_ days: [Day]) -> Set<String> { Set(days.filter { $0.rest || $0.pain >= 5 || $0.fatigue >= 5 }.map(\.date)) }
    private static func round100(_ v: Int) -> Int { Int((Double(v) / 100).rounded()) * 100 }

    static func baseline(_ history: [String: Int], _ days: [Day], today: String, goal stepGoal: Int) -> (Int, Bool, Int) {
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { $1 })
        let safe = (1...lookback).compactMap { back -> Int? in
            let date = DayMath.plus(today, -back)
            guard let steps = history[date], steps > 0, !isCrash(byDate[date]) else { return nil }
            let next = (1...2).map { DayMath.plus(date, $0) }.filter { $0 < today }
            if next.isEmpty || next.contains(where: { isCrash(byDate[$0]) }) || !next.contains(where: { (byDate[$0]?.fatigue ?? 0) > 0 }) { return nil }
            return steps
        }.sorted()
        let goal = max(1000, stepGoal)
        if safe.count < minLearnDays { return (min(goal, starter), false, safe.count) }
        let median = safe.count % 2 == 1 ? safe[safe.count / 2] : (safe[safe.count / 2 - 1] + safe[safe.count / 2]) / 2
        return (min(goal, max(500, round100(Int((Double(median) * 0.9).rounded())))), true, safe.count)
    }

    static func plan(_ history: [String: Int], _ days: [Day], today: String, goal: Int) -> Plan {
        let (base, learned, safeDays) = baseline(history, days, today: today, goal: goal)
        let t = days.last { $0.date == today }
        if t?.rest == true { return Plan(target: 0, baseline: base, learned: learned, safeDays: safeDays, rest: true, reasons: ["You planned a rest day. Your streak is safe."]) }
        if let t, t.pain >= 5 || t.fatigue >= 5 {
            return Plan(target: 0, baseline: base, learned: learned, safeDays: safeDays, rest: true,
                        reasons: ["A severe \(t.fatigue >= 5 ? "fatigue" : "pain") morning. Rest today; your streak is safe."])
        }
        var m = 1.0
        var reasons: [String] = []
        if let t, t.fatigue > 0 {
            let worst = max(t.pain, t.fatigue), what = t.fatigue >= t.pain ? "fatigue" : "pain"
            if worst == 4 { m *= 0.6; reasons.append("High \(what) this morning: 40% lower.") }
            else if worst == 3 { m *= 0.85; reasons.append("Moderate \(what): 15% lower.") }
        }
        let yesterday = history[DayMath.plus(today, -1)] ?? 0
        if base > 0 && Double(yesterday) > Double(base) * push {
            m *= 0.8; reasons.append("You did \(yesterday.formatted()) steps yesterday, well over your usual. Easing off today helps avoid a crash.")
        }
        let target = min(base, max(min(500, base), round100(Int((Double(base) * m).rounded()))))
        if !learned { reasons.append("A cautious starter goal. After \(minLearnDays) days of morning checks, HolySteps learns your own safe level (\(safeDays) so far).") }
        return Plan(target: target, baseline: base, learned: learned, safeDays: safeDays, rest: false, reasons: reasons)
    }

    static func status(_ steps: Int, _ target: Int) -> Status {
        if target <= 0 { return steps > 1500 ? .over : .ok }
        if Double(steps) > Double(target) * 1.1 { return .over }
        if Double(steps) >= Double(target) * 0.9 { return .near }
        return .ok
    }

    /// Boom and bust: how often a big day (over 130% of the usual) was followed by a crash within 2 days, vs other days.
    static func patternSummary(_ history: [String: Int], _ days: [Day], baseline: Int, today: String) -> String? {
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { $1 })
        var pd = 0, pc = 0, od = 0, oc = 0
        for (date, steps) in history where date < today && steps > 0 {
            let next = (1...2).map { byDate[DayMath.plus(date, $0)] }
            if next.allSatisfy({ ($0?.fatigue ?? 0) == 0 }) { continue }
            let crash = next.contains { isCrash($0) }
            if Double(steps) > Double(baseline) * push { pd += 1; if crash { pc += 1 } } else { od += 1; if crash { oc += 1 } }
        }
        guard pd >= 3, od >= 3 else { return nil }
        func pct(_ a: Int, _ b: Int) -> String { "\(Int((Double(a) * 100 / Double(b)).rounded()))%" }
        return "After your big days, a crash followed \(pct(pc, pd)) of the time, vs \(pct(oc, od)) after steadier days."
    }
}

/// Pacing mode on this phone: the switch, and each morning's pain, fatigue and rest-day choice.
@MainActor
final class PacingStore: ObservableObject {
    static let shared = PacingStore()
    @Published var on: Bool = UserDefaults.standard.bool(forKey: "pacingMode") { didSet { UserDefaults.standard.set(on, forKey: "pacingMode") } }
    @Published private(set) var days: [Pacing.Day] = []
    /// Steps per day for the last 30 days, for the learned safe level.
    @Published var history: [String: Int] = [:]

    private init() { days = Self.parse(UserDefaults.standard.string(forKey: "pacingDays")) }

    static func parse(_ raw: String?) -> [Pacing.Day] {
        (raw ?? "").split(separator: "|").compactMap { s -> Pacing.Day? in
            let p = s.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            guard p.count >= 3, p[0].count == 10, let pain = Int(p[1]), let fat = Int(p[2]) else { return nil }
            return Pacing.Day(date: p[0], pain: min(5, max(0, pain)), fatigue: min(5, max(0, fat)), rest: p.count > 3 && p[3] == "1")
        }.sorted { $0.date < $1.date }
    }

    private func save(_ list: [Pacing.Day]) {
        var seen = Set<String>()
        let clean = list.sorted { $0.date < $1.date }.filter { seen.insert($0.date).inserted }.suffix(400)
        days = Array(clean)
        UserDefaults.standard.set(days.map { "\($0.date)~\($0.pain)~\($0.fatigue)~\($0.rest ? 1 : 0)" }.joined(separator: "|"), forKey: "pacingDays")
    }

    var today: Pacing.Day? { days.last { $0.date == AppStore.dayKey() } }

    /// This morning's pain and fatigue (1 none … 5 severe). Keeps a planned rest day if one was set.
    func log(pain: Int, fatigue: Int) {
        let k = AppStore.dayKey()
        save(days.filter { $0.date != k } + [Pacing.Day(date: k, pain: min(5, max(1, pain)), fatigue: min(5, max(1, fatigue)), rest: today?.rest ?? false)])
    }

    func setRest(_ rest: Bool) {
        let k = AppStore.dayKey(), old = today
        save(days.filter { $0.date != k } + [Pacing.Day(date: k, pain: old?.pain ?? 0, fatigue: old?.fatigue ?? 0, rest: rest)])
    }

    func plan(goal: Int) -> Pacing.Plan {
        var h = history
        h[AppStore.dayKey()] = StepsModel.shared.today
        return Pacing.plan(h, days, today: AppStore.dayKey(), goal: goal)
    }

    var restDays: Set<String> { on ? Pacing.restDays(days) : [] }

    func refresh() async { history = await StepsModel.shared.stepsPerDay(days: 30) }
}

/// Comeback streaks: a broken streak of 14+ days can be won back by coming back within 7 missed days and hitting the goal
/// 3 days in a row within 10 days of coming back. One comeback every 60 days.
enum StreakComeback {
    static let minLost = 14, maxAwayDays = 7, daysToReturn = 3, windowDays = 10, cooldownDays = 60
    struct Pending { let lost, done: Int; let deadline: String; var left: Int { max(0, daysToReturn - done) } }
    struct Info { let streak: Int; let pending: Pending? }

    private static var lastUsed: String { UserDefaults.standard.string(forKey: "walkComebackUsed") ?? "" }
    private static func cooled(by day: String) -> Bool {
        let u = lastUsed
        return u.isEmpty || u >= day || DayMath.between(u, day) >= cooldownDays
    }
    private static func awayShortEnough(_ gap: Int) -> Bool { (2...(maxAwayDays + 1)).contains(gap) }

    /// The walking streak worked out from [history] (steps per day), with rest days (Sabbath, pacing rest) left out,
    /// and the comeback to show, if any.
    static func info(history: [String: Int], goal: Int, rest: Set<String>, today: String = AppStore.dayKey()) -> Info {
        func hit(_ d: String) -> Bool { (history[d] ?? 0) >= goal }
        /// The run of goal days ending on or before [end] (rest days skipped): its length, first day and the first miss before it.
        func run(endingAt end: String) -> (len: Int, first: String?, miss: String) {
            var d = end, n = 0, first: String?
            for _ in 0..<400 {
                if hit(d) { n += 1; first = d } else if !rest.contains(d) { break }
                d = DayMath.plus(d, -1)
            }
            return (n, first, d)
        }
        let doneToday = hit(today)
        let cur = run(endingAt: doneToday || rest.contains(today) ? today : DayMath.plus(today, -1))
        let displayed = cur.len
        // The last goal day before the current run (or before today when there is none).
        var e = cur.miss, steps = 0
        while !hit(e) && steps < maxAwayDays + 2 { e = DayMath.plus(e, -1); steps += 1 }
        guard hit(e) else { return Info(streak: displayed, pending: nil) }
        let lost = run(endingAt: e).len
        let back = cur.first ?? today
        let gap = DayMath.between(e, back)
        guard lost >= minLost, awayShortEnough(gap), cooled(by: back) else { return Info(streak: displayed, pending: nil) }
        if displayed == 0 {
            return Info(streak: 0, pending: Pending(lost: lost, done: 0, deadline: DayMath.plus(today, maxAwayDays + 1 - gap)))
        }
        let elapsed = DayMath.between(back, today)
        if displayed >= daysToReturn {
            // Won back within the window: the old streak returns with the comeback days on top.
            guard elapsed < windowDays + displayed else { return Info(streak: displayed, pending: nil) }
            if lastUsed < back { UserDefaults.standard.set(today, forKey: "walkComebackUsed") }
            return Info(streak: lost + displayed, pending: nil)
        }
        guard (0..<windowDays).contains(elapsed) else { return Info(streak: displayed, pending: nil) }
        let left = daysToReturn - displayed
        let finishesOn = DayMath.plus(today, doneToday ? left : left - 1)
        let deadline = DayMath.plus(back, windowDays - 1)
        guard DayMath.between(finishesOn, deadline) >= 0 else { return Info(streak: displayed, pending: nil) }
        return Info(streak: displayed, pending: Pending(lost: lost, done: displayed, deadline: deadline))
    }

    static func text(_ cb: Pending, today: String = AppStore.dayKey()) -> String {
        let by = DayMath.label(cb.deadline)
        if cb.done == 0 {
            return tr("Win back your \(cb.lost)-day streak: hit your goal \(daysToReturn) days in a row, starting \(cb.deadline == today ? "today" : "by \(by)")")
        }
        return tr("\(cb.left) more goal day\(cb.left == 1 ? "" : "s") in a row wins back your \(cb.lost)-day streak · by \(by)")
    }
}

private let paceOrange: UInt32 = 0xF97316, paceAmber: UInt32 = 0xF59E0B, paceRed: UInt32 = 0xF43F5E

/// Offered on the Fitness tab's Train while pacing mode is off.
struct PacingInviteCard: View {
    let onTurnOn: () -> Void
    var body: some View {
        Button(action: onTurnOn) {
            HStack(spacing: 12) {
                D("🔋").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    T("Pacing mode").font(.hs(14, .bold)).foregroundStyle(HS.text)
                    T("Living with chronic pain or fatigue? Get a step goal that learns your safe level and adjusts each morning. Rest days keep your streak.")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                T("Turn on").font(.hs(12, .bold)).foregroundStyle(HS.readable(paceOrange))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: paceOrange).opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Turn on pacing mode"))
    }
}

/// Today's pacing budget, the morning check, warnings and the boom-and-bust pattern.
struct PacingCard: View {
    @ObservedObject private var pacing = PacingStore.shared
    @ObservedObject private var steps = StepsModel.shared
    let goal: Int
    let target: Int

    var body: some View {
        let plan = pacing.plan(goal: goal)
        let status = Pacing.status(steps.today, target)
        let t = pacing.today
        let accent: UInt32 = status == .ok ? paceOrange : status == .near ? paceAmber : paceRed
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                D("🔋").font(.system(size: 18))
                T("Pacing").font(.hs(15, .bold)).foregroundStyle(HS.text)
                Spacer()
                Toggle("", isOn: Binding(get: { true }, set: { if !$0 { pacing.on = false } }))
                    .labelsHidden().tint(Color(hex: paceOrange)).accessibilityLabel(tr("Pacing mode"))
            }
            T(plan.rest || target == 0 ? "Rest day. No step goal, and your streak is safe."
              : "Today's budget: \(target.formatted()) steps · used \(steps.today.formatted())")
                .font(.hs(14, .bold)).foregroundStyle(HS.readable(accent))
            if !plan.rest && target > 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.08))
                        RoundedRectangle(cornerRadius: 4).fill(Color(hex: accent))
                            .frame(width: g.size.width * min(1, max(0, Double(steps.today) / Double(target))))
                    }
                }
                .frame(height: 8).padding(.top, 8)
            }
            switch status {
            case .near: warning("Nearly at today's budget. A good time to stop and rest, even if you feel fine.", paceAmber)
            case .over: warning(target == 0
                                ? "You're moving a lot on a rest day. Sit or lie down when you can; the crash often comes a day or two later."
                                : "Over today's budget. Stop when you can and rest. Pushing through now is what tends to cause a crash tomorrow.", paceRed)
            case .ok: EmptyView()
            }
            ForEach(plan.reasons, id: \.self) { r in
                D("• " + tr(r)).font(.hs(12)).foregroundStyle(HS.textSecondary).padding(.top, 4)
            }
            if plan.learned {
                T("Your usual safe level: \(plan.baseline.formatted()) steps (from \(plan.safeDays) days without a crash).")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 4)
            }
            T("This morning").font(.hs(11, .semibold)).foregroundStyle(HS.textMuted).padding(.top, 12)
            ratingRow("Pain", t?.pain ?? 0) { pacing.log(pain: $0, fatigue: (t?.fatigue ?? 0) > 0 ? t!.fatigue : 1) }
            ratingRow("Fatigue", t?.fatigue ?? 0) { pacing.log(pain: (t?.pain ?? 0) > 0 ? t!.pain : 1, fatigue: $0) }
            T("1 = none · 5 = severe. A 5 makes today a rest day.").font(.hs(10)).foregroundStyle(HS.textMuted).padding(.top, 2)
            let restSet = t?.rest == true
            Button { pacing.setRest(!restSet) } label: {
                T(restSet ? "✓ Rest day planned · tap to undo" : "🛋️ Make today a rest day")
                    .font(.hs(13, .semibold)).foregroundStyle(restSet ? HS.text : HS.textSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(restSet ? Color(hex: paceOrange).opacity(0.2) : HS.overlay(0.05)))
            }
            .buttonStyle(.plain).padding(.top, 10)
            if let p = Pacing.patternSummary(pacing.history, pacing.days, baseline: plan.baseline, today: AppStore.dayKey()) {
                D("📈 " + tr(p)).font(.hs(12)).foregroundStyle(HS.textSecondary).padding(.top, 10)
            }
            T("Stop before you feel tired, not after. If you have ME/CFS, avoid graded exercise unless your doctor supervises it.")
                .font(.hs(10)).foregroundStyle(HS.textMuted).padding(.top, 8)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: accent).opacity(0.35), lineWidth: 1))
    }

    private func warning(_ text: String, _ hex: UInt32) -> some View {
        D("⚠️ " + tr(text)).font(.hs(12, .semibold)).foregroundStyle(HS.readable(hex))
            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: hex).opacity(0.12))).padding(.top, 8)
    }

    private func ratingRow(_ label: String, _ value: Int, _ pick: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 4) {
            T(label).font(.hs(12)).foregroundStyle(HS.textSecondary).frame(width: 60, alignment: .leading)
            ForEach(1...5, id: \.self) { v in
                let sel = value == v
                Button { pick(v) } label: {
                    D("\(v)").font(.hs(13, sel ? .bold : .regular)).foregroundStyle(sel ? HS.text : HS.textSecondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(sel ? Color(hex: paceOrange).opacity(0.25) : HS.overlay(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(sel ? Color(hex: paceOrange) : HS.overlay(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain).accessibilityLabel(D("\(tr(label)) \(v) of 5"))
            }
        }
        .padding(.top, 6)
    }
}

/// Android's HeaderSearchButton: the round glass search button for tab headers, inline beside the header's text.
/// It opens the app-wide feature search. The visible circle is 38pt; the touch target is 48pt.
struct HeaderSearchButton: View {
    @State private var show = false
    var body: some View {
        Button { show = true } label: {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium))
                .foregroundStyle(HS.isLight ? Color(hex: 0x3A3135) : .white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(HS.isLight ? Color.white.opacity(0.82) : Color(hex: 0x140C18).opacity(0.55)))
                .overlay(Circle().strokeBorder(HS.isLight ? Color(hex: 0x3A3135).opacity(0.18) : Color.white.opacity(0.35), lineWidth: 1))
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Search"))
        .sheet(isPresented: $show) { AppSearchView() }
    }
}
