import SwiftUI
import CoreMotion

// Android's WalkHub.kt (the date strip and Auto tracking), WalkStatsScreen (WalkSummaryScreens.kt), WalkInsights.kt
// and WalkBody (WalkCoach.kt), for Fitness › Progress and Start a Walk.

/// Weight and height for calories and step length. Stored on this phone only.
struct WalkBody {
    var weightKg: Int
    var heightCm: Int
    static var current: WalkBody {
        WalkBody(weightKg: UserDefaults.standard.integer(forKey: "walkWeightKg"), heightCm: UserDefaults.standard.integer(forKey: "walkHeightCm"))
    }
    static func save(kg: Int, cm: Int) {
        UserDefaults.standard.set(kg, forKey: "walkWeightKg"); UserDefaults.standard.set(cm, forKey: "walkHeightCm")
    }
    /// Kilograms used for calorie estimates.
    var kg: Double { (30...250).contains(weightKg) ? Double(weightKg) : 70 }
    /// Step length from height: 41.4% of height, or an average adult's 0.70 m.
    var strideM: Double { (100...230).contains(heightCm) ? Double(heightCm) * 0.00414 : 0.70 }
    var isSet: Bool { (30...250).contains(weightKg) }
}

/// Start a Walk's "Make calories and distance more accurate": optional weight and height (pounds, feet and inches for miles).
struct WalkBodyCard: View {
    @State private var open = false
    @State private var weight = ""
    @State private var height = ""
    @State private var inches = ""
    @State private var body_ = WalkBody.current

    var body: some View {
        let imperial = !usesKm
        let hasHeight = (100...230).contains(body_.heightCm)
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Button { open.toggle(); if open { fill(imperial) } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            T("Make calories and distance more accurate").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            D(summary(imperial, hasHeight)).font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        D(open ? "▴" : "▾").font(.hs(16)).foregroundStyle(HS.textMuted)
                    }
                }
                .buttonStyle(.plain)
                if open {
                    HStack(spacing: 10) {
                        field(imperial ? "Weight (lb)" : "Weight (kg)", $weight, 3)
                        if imperial {
                            field("Height (ft)", $height, 1)
                            field("Inches", $inches, 2)
                        } else {
                            field("Height (cm)", $height, 3)
                        }
                    }
                    Button {
                        let w = Int(weight) ?? 0, h = Int(height) ?? 0
                        let kg = imperial ? Int((Double(w) / 2.20462).rounded()) : w
                        let cm = imperial ? Int(((Double(h) * 12 + Double(Int(inches) ?? 0)) * 2.54).rounded()) : h
                        WalkBody.save(kg: kg, cm: cm); body_ = WalkBody.current; open = false
                    } label: { T("Save").font(.hs(14, .semibold)).foregroundStyle(HS.gold) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(_ imperial: Bool, _ hasHeight: Bool) -> String {
        if !body_.isSet { return tr("Optional: weight and height. Stored on this phone only.") }
        if imperial {
            let lb = Int((Double(body_.weightKg) * 2.20462).rounded())
            let (ft, inch) = ftIn(body_.heightCm)
            return tr("Using \(lb) lb") + (hasHeight ? ", \(ft) ft \(inch) in" : "")
        }
        return tr("Using \(body_.weightKg) kg") + (hasHeight ? ", \(body_.heightCm) cm" : "")
    }
    private func ftIn(_ cm: Int) -> (Int, Int) { let inch = Int((Double(cm) / 2.54).rounded()); return (inch / 12, inch % 12) }
    private func fill(_ imperial: Bool) {
        guard body_.isSet else { return }
        weight = imperial ? "\(Int((Double(body_.weightKg) * 2.20462).rounded()))" : "\(body_.weightKg)"
        if (100...230).contains(body_.heightCm) {
            if imperial { let (f, i) = ftIn(body_.heightCm); height = "\(f)"; inches = "\(i)" } else { height = "\(body_.heightCm)" }
        }
    }
    private func field(_ label: String, _ text: Binding<String>, _ max: Int) -> some View {
        TextField(tr(label), text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.filter(\.isNumber).prefix(max)) }))
            .keyboardType(.numberPad).font(.hs(14)).foregroundStyle(HS.text)
            .padding(10).background(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.overlay(0.15), lineWidth: 1))
    }
}

// MARK: What the phone noticed (Core Motion: works with the app closed, never uses location)

enum NoticedKind: String, CaseIterable {
    case walking, running, cycling, driving
    var emoji: String { ["walking": "🚶", "running": "🏃", "cycling": "🚴", "driving": "🚗"][rawValue]! }
    var label: String { ["walking": "Walking", "running": "Running", "cycling": "Cycling", "driving": "Driving"][rawValue]! }
}

struct NoticedEpisode: Identifiable { let kind: NoticedKind; let start: Date; let end: Date; var id: Date { start }; var seconds: Int { Int(end.timeIntervalSince(start)) } }

@MainActor
final class MotionNoticed: ObservableObject {
    static let shared = MotionNoticed()
    private let manager = CMMotionActivityManager()
    var on: Bool {
        get { UserDefaults.standard.object(forKey: "autoNotice") as? Bool ?? true }
        set { objectWillChange.send(); UserDefaults.standard.set(newValue, forKey: "autoNotice") }
    }
    var available: Bool { CMMotionActivityManager.isActivityAvailable() }
    var authorized: Bool { CMMotionActivityManager.authorizationStatus() == .authorized }
    var denied: Bool { [.denied, .restricted].contains(CMMotionActivityManager.authorizationStatus()) }

    /// Episodes of two minutes or more between [from] and [to] (the phone keeps the last 7 days).
    func episodes(from: Date, to: Date) async -> [NoticedEpisode] {
        guard on, available else { return [] }
        let acts: [CMMotionActivity] = await withCheckedContinuation { cont in
            manager.queryActivityStarting(from: from, to: to, to: .main) { a, _ in cont.resume(returning: a ?? []) }
        }
        var out: [NoticedEpisode] = []
        var cur: (NoticedKind, Date)?
        func kind(_ a: CMMotionActivity) -> NoticedKind? {
            guard a.confidence != .low else { return nil }
            if a.running { return .running }
            if a.cycling { return .cycling }
            if a.automotive { return .driving }
            if a.walking { return .walking }
            return nil
        }
        for a in acts {
            let k = kind(a)
            if let c = cur, c.0 != k {
                if a.startDate.timeIntervalSince(c.1) >= 120 { out.append(NoticedEpisode(kind: c.0, start: c.1, end: a.startDate)) }
                cur = nil
            }
            if cur == nil, let k { cur = (k, a.startDate) }
        }
        if let c = cur, to.timeIntervalSince(c.1) >= 120 { out.append(NoticedEpisode(kind: c.0, start: c.1, end: to)) }
        return out
    }
}

private func minutesLabel(_ s: Int) -> String {
    let m = max(0, s / 60)
    return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
}

/// One recorded walk, as Android's WalkRow.
struct WalkRowView: View {
    let walk: WalkRecord
    var body: some View {
        NavigationLink { ZStack { HSBackground(); WalkSummaryView(record: walk) } } label: {
            HStack(spacing: 12) {
                D(walk.outdoor ? "🌳" : "🏠").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    D(walk.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute().locale(I18n.shared.locale)))
                        .font(.hs(13, .semibold)).foregroundStyle(HS.text)
                    D("\(tr(WalkPlan.byId(walk.planId).title)) · \(minutesLabel(walk.activeSec))").font(.hs(11)).foregroundStyle(HS.textMuted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    D("\(milesText(Double(walk.distanceM))) \(distanceUnitShort)").font(.hs(13, .bold)).foregroundStyle(HS.body)
                    D("\(paceText(walk.avgKmh)) /\(distanceUnitShort)").font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Fitness › Progress: the last 14 days as small rings, and the chosen day's steps, walks and what the phone noticed.
struct WalkDateStrip: View {
    let history: [String: Int]
    @ObservedObject private var walks = WalkStore.shared
    @ObservedObject private var steps = StepsModel.shared
    @AppStorage("stepGoal") private var goal = 8000
    @State private var selected = AppStore.dayKey()
    @State private var episodes: [NoticedEpisode] = []

    private var days: [String] { (0..<14).reversed().map { AppStore.dayKey(Calendar.current.date(byAdding: .day, value: -$0, to: Date()) ?? Date()) } }
    private func stepsOn(_ d: String) -> Int { d == AppStore.dayKey() ? steps.today : (history[d] ?? steps.stepsByDay[d] ?? 0) }

    var body: some View {
        let today = AppStore.dayKey()
        let g = max(1, goal)
        VStack(alignment: .leading, spacing: 8) {
            D((DayMath.date(selected) ?? Date()).formatted(.dateTime.month(.wide).year().locale(I18n.shared.locale)))
                .font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.horizontal, 20)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(days, id: \.self) { d in
                            let p = min(1, Double(stepsOn(d)) / Double(g))
                            let sel = d == selected
                            let hasWalk = walks.walks.contains { AppStore.dayKey($0.start) == d }
                            Button { selected = d } label: {
                                VStack(spacing: 4) {
                                    D((DayMath.date(d) ?? Date()).formatted(.dateTime.weekday(.abbreviated).locale(I18n.shared.locale)))
                                        .font(.hs(10, .semibold)).foregroundStyle(sel ? HS.gold : HS.textMuted)
                                    ZStack {
                                        Circle().stroke(HS.body.opacity(0.18), lineWidth: 3)
                                        if p > 0 {
                                            Circle().trim(from: 0, to: p).stroke(p >= 1 ? HS.body : HS.peach, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                                        }
                                        D(String(Int(d.suffix(2)) ?? 0)).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                                    }
                                    .frame(width: 31, height: 31)
                                    Circle().fill(hasWalk ? HS.mind : .clear).frame(width: 5, height: 5)
                                }
                                .frame(width: 48).padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 14).fill(sel ? HS.goldButton.opacity(0.22) : .clear))
                            }
                            .buttonStyle(.plain).id(d)
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .onAppear { proxy.scrollTo(today, anchor: .trailing) }
            }
            let s = stepsOn(selected)
            let dayWalks = walks.walks.filter { AppStore.dayKey($0.start) == selected }.sorted { $0.start < $1.start }
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        D(selected == today ? tr("Today") : (DayMath.date(selected) ?? Date()).formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(I18n.shared.locale)))
                            .font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        Spacer()
                        D("\(s.formatted()) \(tr("steps"))").font(.hs(15, .semibold)).foregroundStyle(HS.body)
                    }
                    T(s >= g ? "Goal reached ✓" : "\(s * 100 / g)% of your \(g.formatted()) goal").font(.hs(12)).foregroundStyle(HS.textMuted)
                    if !dayWalks.isEmpty {
                        T("Walks").font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        ForEach(dayWalks) { WalkRowView(walk: $0) }
                    }
                    if !episodes.isEmpty {
                        T("What your phone noticed").font(.hs(12, .semibold)).foregroundStyle(HS.textSecondary).padding(.top, 4)
                        ForEach(episodes) { e in
                            HStack {
                                D("\(e.kind.emoji) \(tr(e.kind.label))").font(.hs(13)).foregroundStyle(HS.text)
                                Spacer()
                                D("\(e.start.formatted(date: .omitted, time: .shortened)) · \(minutesLabel(e.seconds))").font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
                    if dayWalks.isEmpty && episodes.isEmpty && selected != today {
                        T("Nothing was recorded on this day apart from your steps.").font(.hs(12)).foregroundStyle(HS.textSubtle)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
        }
        .padding(.top, 4)
        .task(id: selected) {
            guard let start = DayMath.date(selected) else { return }
            let end = min(Date(), Calendar.current.date(byAdding: .day, value: 1, to: start) ?? Date())
            episodes = await MotionNoticed.shared.episodes(from: start, to: end)
        }
    }
}

// MARK: Auto tracking

/// Fitness › Progress › Auto tracking: how walks, runs and drives are noticed on their own.
struct WalkTrackingView: View {
    @ObservedObject private var noticed = MotionNoticed.shared
    @AppStorage("autoOfferWalk") private var offerWalk = true
    @State private var last: NoticedEpisode?
    @State private var tick = 0

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                IconBadge(symbol: "sensor", size: 36, tint: 0x64A5E8)
                                VStack(alignment: .leading, spacing: 2) {
                                    T("Always listening").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                    T(!noticed.available ? "This iPhone can't notice activity on its own."
                                      : !noticed.on ? "Off. Turn it on to have walks, runs and drives noticed for you."
                                      : noticed.denied ? "Allow Motion & Fitness so the phone can notice when you move."
                                      : "Your phone notices walking, running, cycling and driving, even with the app closed.")
                                        .font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                            if noticed.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                                Link(destination: url) { T("Allow Motion & Fitness").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                            }
                            if let last {
                                D(tr("Last noticed: \(last.kind.emoji) \(tr(last.kind.label))") + " (\(max(0, Int(Date().timeIntervalSince(last.end) / 60))) \(tr("min ago")))")
                                    .font(.hs(12)).foregroundStyle(HS.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle(isOn: Binding(get: { noticed.on }, set: { noticed.on = $0; tick += 1 })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    T("Notice walking, running and driving").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T("Works on your phone. Never uses your location.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                            .tint(HS.goldButton)
                            Toggle(isOn: $offerWalk) {
                                VStack(alignment: .leading, spacing: 2) {
                                    T("Offer a map walk").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T("When you open HolySteps while you're walking, it offers to track the walk with the map.").font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                            }
                            .tint(HS.goldButton).disabled(!noticed.on)
                        }
                    }
                    T("What the phone noticed shows under each day in Progress, and in Statistics. It stays on this phone.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                .padding(20)
            }
        }
        .navigationTitle(D(tr("Auto tracking")))
        .task(id: tick) {
            let eps = await noticed.episodes(from: Date().addingTimeInterval(-7 * 86_400), to: Date())
            last = eps.last
        }
    }
}

/// When the person opens Fitness while walking and "Offer a map walk" is on: offers to track it with the map.
struct WalkDetectedBanner: View {
    let onTrack: () -> Void
    @AppStorage("autoOfferWalk") private var offerWalk = true
    @AppStorage("autoNotice") private var noticeOn = true
    @State private var walking = false
    @State private var dismissed = false
    private let manager = CMMotionActivityManager()

    var body: some View {
        Group {
            if walking && !dismissed && !WalkRecorder.shared.started {
                GlassCard {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            T("🚶 Walk detected").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            T("Track with map?").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        Button { dismissed = true; onTrack() } label: { T("Track").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                        Button { dismissed = true } label: { Image(systemName: "xmark").foregroundStyle(HS.textMuted) }
                            .accessibilityLabel(tr("Close"))
                    }
                }
                .padding(.horizontal, 20).padding(.top, 12)
            }
        }
        .task {
            guard offerWalk, noticeOn, CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized else { return }
            let acts: [CMMotionActivity] = await withCheckedContinuation { cont in
                manager.queryActivityStarting(from: Date().addingTimeInterval(-180), to: Date(), to: .main) { a, _ in cont.resume(returning: a ?? []) }
            }
            if let a = acts.last, (a.walking || a.running), a.confidence != .low, Date().timeIntervalSince(a.startDate) >= 60 { walking = true }
        }
    }
}

// MARK: Statistics

private struct WalkInsight: Hashable { let emoji, title, body: String }

/// Android's walkInsights: what the walks and steps say, up to five.
private func walkInsights(_ walks: [WalkRecord], _ history: [String: Int], goal: Int) -> [WalkInsight] {
    var out: [WalkInsight] = []
    let today = AppStore.dayKey()
    let week = Set((0..<7).map { DayMath.plus(today, -$0) })
    let prevWeek = Set((7..<14).map { DayMath.plus(today, -$0) })
    let recent = walks.filter { week.contains(AppStore.dayKey($0.start)) }
    if !recent.isEmpty {
        let m = recent.reduce(0) { $0 + $1.activeMinutes }
        out.append(m >= 150
                   ? WalkInsight(emoji: "🏆", title: "Weekly target reached", body: "\(m) active minutes in the last 7 days: you've passed the 150 minutes health guidelines recommend.")
                   : WalkInsight(emoji: "⏱️", title: "\(m) of 150 active minutes", body: "Moderate-pace or faster walking in the last 7 days (power-pace and running minutes count double). \(150 - m) more minutes reaches the weekly target."))
    }
    func speed(_ rs: [WalkRecord]) -> Double? {
        let real = rs.filter { $0.activeSec >= 600 && $0.outdoor && !$0.route.isEmpty && $0.avgKmh > 0 }
        guard real.count >= 2 else { return nil }
        return real.reduce(0) { $0 + $1.avgKmh * Double($1.activeSec) } / Double(real.reduce(0) { $0 + $1.activeSec })
    }
    if let a = speed(recent), let b = speed(walks.filter { prevWeek.contains(AppStore.dayKey($0.start)) }), b > 0 {
        let pct = Int(((a - b) / b * 100).rounded())
        let f = { (k: Double) in String(format: "%.1f", usesKm ? k : k / 1.609344) }
        if pct >= 3 { out.append(WalkInsight(emoji: "📈", title: "You're getting faster", body: "Your walking pace is up \(pct)% on last week (\(f(a)) \(distanceUnitShort)/h against \(f(b)))." )) }
        else if pct <= -5 { out.append(WalkInsight(emoji: "🌿", title: "A gentler week", body: "Your pace is down \(-pct)% on last week. Easy weeks are part of a healthy rhythm; add one brisk walk when you feel ready.")) }
    }
    let month = Set((0..<30).map { DayMath.plus(today, -$0) })
    let monthWalks = walks.filter { month.contains(AppStore.dayKey($0.start)) }
    if monthWalks.count >= 5 {
        func slot(_ h: Int) -> String { (5...10).contains(h) ? "morning" : (11...15).contains(h) ? "midday" : (16...20).contains(h) ? "evening" : "night" }
        let counts = Dictionary(grouping: monthWalks) { slot(Calendar.current.component(.hour, from: $0.start)) }.mapValues(\.count)
        if let top = counts.max(by: { $0.value < $1.value }), top.value * 100 / monthWalks.count >= 45 {
            out.append(WalkInsight(emoji: "🕒", title: "You walk most in the \(top.key)", body: "\(top.value) of your last \(monthWalks.count) walks were in the \(top.key). Keeping a regular time is the easiest way to keep the habit."))
        }
    }
    let goalDays = week.filter { (history[$0] ?? 0) >= goal && goal > 0 }.count
    if week.filter({ (history[$0] ?? 0) > 0 }).count >= 4 {
        out.append(WalkInsight(emoji: "🎯", title: "Step goal on \(goalDays) of the last 7 days",
                               body: goalDays >= 5 ? "That's a strong, steady week." : "A short evening walk on the days you fall short is usually enough to close the gap."))
    }
    let days28 = (0..<28).map { DayMath.plus(today, -$0) }.filter { (history[$0] ?? 0) > 0 }
    if days28.count >= 21 {
        let name = { (d: String) in (DayMath.date(d) ?? Date()).formatted(.dateTime.weekday(.wide).locale(Locale(identifier: "en_US"))) }
        let byDow = Dictionary(grouping: days28, by: name).mapValues { v in v.reduce(0) { $0 + (history[$1] ?? 0) } / v.count }
        if let best = byDow.max(by: { $0.value < $1.value }), let worst = byDow.min(by: { $0.value < $1.value }), Double(best.value) > Double(worst.value) * 1.3 {
            out.append(WalkInsight(emoji: "📅", title: "\(best.key)s are your best days", body: "You average \(best.value.formatted()) steps on \(best.key)s and \(worst.value.formatted()) on \(worst.key)s. Try moving one walk to \(worst.key)."))
        }
    }
    return Array(out.prefix(5))
}

/// Android's WalkStatsScreen: Activity statistics for a week, month or year.
struct WalkStatsView: View {
    @ObservedObject private var walks = WalkStore.shared
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var account = AccountStore.shared
    @AppStorage("stepGoal") private var goal = 8000
    @State private var period = 7
    @State private var history: [String: Int] = [:]
    @State private var noticed: [NoticedKind: Int] = [:]
    @State private var confirmWipe = false
    @State private var paywall = false

    var body: some View {
        let canPlus = account.canUse(.walkPlus)
        let today = AppStore.dayKey()
        let dates = (0..<period).reversed().map { DayMath.plus(today, -$0) }
        let dateSet = Set(dates)
        var h = history; h[today] = steps.today
        let total = dates.reduce(0) { $0 + (h[$1] ?? 0) }
        let goalDays = dates.filter { (h[$0] ?? 0) >= goal }.count
        let inPeriod = walks.walks.filter { dateSet.contains(AppStore.dayKey($0.start)) }
        let km = Double(inPeriod.reduce(0) { $0 + $1.distanceM }) / 1000
        let insights = walkInsights(walks.walks, h, goal: goal)
        return ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T("Activity statistics").font(.hs(22, .bold)).foregroundStyle(HS.text)
                    HStack(spacing: 8) {
                        ForEach([7, 30, 365], id: \.self) { p in
                            let sel = p == period, locked = p != 7 && !canPlus
                            Button { if locked { paywall = true } else { period = p } } label: {
                                D(tr(p == 7 ? "Week" : p == 30 ? "Month" : "Year") + (locked ? " 🔒" : "")).font(.hs(13, .semibold)).foregroundStyle(sel ? HS.onGold : HS.textSecondary)
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                                    .background(Capsule().fill(sel ? HS.goldFill : AnyShapeStyle(HS.cardFill)))
                                    .overlay(Capsule().strokeBorder(HS.goldEdge.opacity(sel ? 1 : 0.22), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            T("Steps").font(.hs(16, .bold)).foregroundStyle(HS.text)
                            T("\(total.formatted()) total · \((total / max(1, dates.count)).formatted()) a day · goal reached on \(goalDays) of \(dates.count) days")
                                .font(.hs(12)).foregroundStyle(HS.textMuted)
                            if period == 365 {
                                let months = Dictionary(grouping: dates) { String($0.prefix(7)) }.sorted { $0.key < $1.key }.suffix(12)
                                bars(months.map { m in Double(m.value.reduce(0) { $0 + (h[$1] ?? 0) }) / Double(max(1, m.value.count)) },
                                     labels: months.map { String($0.key.suffix(2)) })
                                T("Average steps a day, by month").font(.hs(10)).foregroundStyle(HS.textSubtle)
                            } else {
                                bars(dates.map { Double(h[$0] ?? 0) },
                                     labels: period <= 7 ? dates.map { String((DayMath.date($0) ?? Date()).formatted(.dateTime.weekday(.narrow).locale(I18n.shared.locale))) } : dates.map { _ in "" })
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 10) {
                        tile("recorded walks", "\(inPeriod.count)", "")
                        tile("distance", String(format: km < 1 ? "%.2f" : "%.1f", usesKm ? km : km / 1.609344), distanceUnitShort)
                        tile("calories", inPeriod.reduce(0) { $0 + $1.kcal }.formatted(), "kcal")
                    }
                    GlassCard {
                        let wk = walks.walks.filter { Date().timeIntervalSince($0.start) < 7 * 86_400 }.reduce(0) { $0 + $1.activeMinutes }
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                T("Active minutes this week").font(.hs(15, .bold)).foregroundStyle(HS.text)
                                Spacer()
                                D("\(wk) / 150").font(.hs(15, .heavy)).foregroundStyle(HS.body)
                            }
                            ProgressView(value: min(1, Double(wk) / 150)).tint(HS.body)
                            D(tr("Minutes at a moderate pace or faster (power pace and running count double), from the walks recorded in the last 7 days.")
                              + (period != 7 ? " " + tr("In this period: \(inPeriod.reduce(0) { $0 + $1.activeMinutes }) min.") : ""))
                                .font(.hs(11)).foregroundStyle(HS.textMuted)
                        }
                    }
                    T("Insights").font(.hs(16, .bold)).foregroundStyle(HS.text).padding(.top, 4)
                    if insights.isEmpty {
                        T("Insights appear after a few recorded walks. HolySteps records them for you when you start walking.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    } else {
                        ForEach(Array(insights.enumerated()), id: \.offset) { i, ins in
                            if i < 2 || canPlus {
                                GlassCard {
                                    VStack(alignment: .leading, spacing: 4) {
                                        D("\(ins.emoji) \(tr(ins.title))").font(.hs(14, .bold)).foregroundStyle(HS.text)
                                        T(ins.body).font(.hs(12)).foregroundStyle(HS.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        if insights.count > 2 && !canPlus {
                            Button { paywall = true } label: {
                                D("👑 " + tr("\(insights.count - 2) more insight\(insights.count - 2 == 1 ? "" : "s") with") + " " + Feature.walkPlus.lockLabel.replacingOccurrences(of: "🔒 ", with: ""))
                                    .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !noticed.isEmpty {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 6) {
                                T("What your phone noticed").font(.hs(16, .bold)).foregroundStyle(HS.text)
                                T("Time spent moving, from your phone (last \(min(period, 7)) days).").font(.hs(11)).foregroundStyle(HS.textMuted)
                                ForEach(NoticedKind.allCases, id: \.self) { k in
                                    if let s = noticed[k], s >= 60 {
                                        HStack {
                                            D("\(k.emoji) \(tr(k.label))").font(.hs(14)).foregroundStyle(HS.text)
                                            Spacer()
                                            D(minutesLabel(s)).font(.hs(13)).foregroundStyle(HS.textMuted)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    bests
                    T("Recent walks").font(.hs(16, .bold)).foregroundStyle(HS.text).padding(.top, 4)
                    if walks.walks.isEmpty {
                        T("No recorded walks yet. Tap Start a walk, or just start walking: HolySteps can record it for you.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    }
                    ForEach(walks.walks.sorted { $0.start > $1.start }.prefix(12)) { WalkRowView(walk: $0) }
                    if !walks.walks.isEmpty {
                        Button { confirmWipe = true } label: { T("Delete all walks and activity history").font(.hs(13)).foregroundStyle(Color(hex: 0xF87171)) }
                            .buttonStyle(.plain).padding(.top, 8)
                        T("Walks, routes and the activity log live only on this phone.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                }
                .padding(16).padding(.bottom, 100)
            }
        }
        .navigationTitle(D(tr("Activity statistics")))
        .navigationBarTitleDisplayMode(.inline)
        .alert(D(tr("Delete all walks?")), isPresented: $confirmWipe) {
            Button(tr("Delete everything"), role: .destructive) { walks.erase() }
            Button(tr("Keep"), role: .cancel) {}
        } message: { T("Every recorded walk, its map route, and the list of what the phone noticed are removed from this phone. Your daily step totals stay.") }
        .sheet(isPresented: $paywall) { PlansView(feature: .walkPlus) }
        .task(id: period) {
            history = await steps.stepsPerDay(days: period)
            let eps = await MotionNoticed.shared.episodes(from: Date().addingTimeInterval(-Double(min(period, 7)) * 86_400), to: Date())
            noticed = Dictionary(grouping: eps, by: \.kind).mapValues { $0.reduce(0) { $0 + $1.seconds } }
        }
    }

    @ViewBuilder private var bests: some View {
        let longest = walks.walks.max { $0.distanceM < $1.distanceM }
        let fastest = walks.walks.filter { $0.activeSec >= 600 && $0.avgKmh > 0 }.max { $0.avgKmh < $1.avgKmh }
        let most = walks.walks.max { $0.steps < $1.steps }
        if longest != nil || fastest != nil {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    T("Personal bests").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    if let l = longest { best("📏 Longest walk", "\(milesText(Double(l.distanceM))) \(distanceUnitShort) · \(minutesLabel(l.activeSec))", l) }
                    if let f = fastest { best("⚡ Fastest walk (10+ min)", "\(paceText(f.avgKmh)) /\(distanceUnitShort)", f) }
                    if let m = most { best("👟 Most steps", m.steps.formatted(), m) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func best(_ title: String, _ value: String, _ r: WalkRecord) -> some View {
        NavigationLink { ZStack { HSBackground(); WalkSummaryView(record: r) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    T(title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    D(r.start.formatted(.dateTime.month(.abbreviated).day().locale(I18n.shared.locale))).font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                Spacer()
                D(value).font(.hs(14, .bold)).foregroundStyle(HS.body)
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }

    private func tile(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 2) {
            D(value + (unit.isEmpty ? "" : " " + tr(unit))).font(.hs(16, .bold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6)
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
    }

    private func bars(_ values: [Double], labels: [String]) -> some View {
        let maxV = max(values.max() ?? 0, Double(goal), 1)
        return HStack(alignment: .bottom, spacing: values.count > 31 ? 0.5 : 3) {
            ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                VStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: values.count > 31 ? 1 : 4)
                        .fill(v >= Double(goal) ? HS.body : HS.body.opacity(0.45))
                        .frame(height: max(2, v / maxV * 90))
                    if i < labels.count && !labels[i].isEmpty { D(labels[i]).font(.hs(9)).foregroundStyle(HS.textMuted) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 112, alignment: .bottom)
    }
}
