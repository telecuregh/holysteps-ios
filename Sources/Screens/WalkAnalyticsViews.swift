import SwiftUI

// Training analytics on screen (Android's ui/screens/WalkAnalyticsViews.kt; WalkAnalytics.swift does the math): the
// walk summary's splits, elevation, heart-rate zones, Effort and PR badges, and the statistics screen's goals,
// training log, Fitness & Freshness, best efforts and Year in Steps. Free for everyone. Gold on navy, nothing
// animates. Steps and time come first; pace only when asked.

private func elevText(_ m: Double) -> String {
    usesKm ? "\(Int(m).formatted()) m" : "\(Int(m * 3.28084).formatted()) ft"
}

/// A word that means something else elsewhere in the app ("Time" is a clock time there): its own Spanish line here.
private func trIn(_ key: String, _ english: String) -> String {
    let t = tr(key)
    return t == key ? tr(english) : t
}

private func hoursMinutes(_ sec: Int) -> String {
    let m = max(0, sec / 60)
    return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
}

/// Every walk's best efforts, worked out off the main thread from the walks on this phone (routes included).
private func computeBests(_ walks: [WalkRecord], stepHistory: [String: Int]) async -> [BestEffort] {
    await Task.detached(priority: .utility) { () -> [BestEffort] in
        var routes: [String: [RoutePoint]] = [:]
        for w in walks { routes[w.id] = w.route }
        return WalkAnalytics.bestEfforts(walks, routes: { routes[$0] ?? [] }, stepHistory: stepHistory)
    }.value
}

private func bestValueText(_ b: BestEffort) -> String {
    switch b.key {
    case "LONGEST": return "\(milesText(Double(b.value))) \(distanceUnitShort)"
    case "STEPS_DAY": return tr("\(Int(b.value).formatted()) steps")
    default: return clock(Int(b.value))
    }
}

@MainActor private func trainingTile(_ value: String, _ label: String) -> some View {
    GlassCard(padding: 10) {
        VStack(spacing: 2) {
            D(value).font(.hs(16, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6)
            T(label).font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Walk summary

/// The training part of a walk's summary: moving and elapsed time, PR badges, Effort, splits, elevation, heart-rate
/// zones, and the line at the finish (a verse at Full or Light, encouragement with Fitness only).
struct WalkTrainingSection: View {
    let record: WalkRecord
    @ObservedObject private var store = WalkStore.shared
    @SealedStorage("walkShowPace") private var showPace = false
    @SealedStorage("checkupBirthYear") private var birthYear = 0
    @SealedStorage(FitnessFaith.key) private var faithRaw = FitnessFaith.full.rawValue
    @State private var hr: [(ms: Int64, bpm: Int)] = []
    @State private var held: [BestEffort] = []

    var body: some View {
        let maxHr = WalkAnalytics.maxHeartRate(birthYear: birthYear)
        let effort = WalkAnalytics.effort(record, hr: hr, restHr: WearableModel.shared.restingHR, maxHr: maxHr,
                                          female: UserDefaults.hs.string(forKey: "gender") == "female")
        let splits = WalkAnalytics.splits(record.route, splitM: DistanceUnit.current.meters)
        let elevation = WalkAnalytics.elevation(record.route)
        VStack(alignment: .leading, spacing: 14) {
            // Moving vs elapsed: elapsed includes pauses and stops; moving is the time actually on the move.
            HStack(spacing: 10) {
                trainingTile(clock(record.movingSec), "moving time")
                trainingTile(clock(record.elapsedSec), "elapsed time")
                trainingTile("\(effort.score)", "effort")
            }
            if !held.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(held) { b in
                            HStack(spacing: 6) {
                                Image(systemName: "trophy").font(.scaled(12)).foregroundStyle(HS.gold)
                                D("PR · " + tr(b.label)).font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(HS.goldButton.opacity(0.16)))
                            .overlay(Capsule().strokeBorder(HS.goldEdge, lineWidth: 1))
                        }
                    }
                }
            }
            effortCard(effort)
            if !splits.isEmpty { splitsCard(splits) }
            if elevation.hasData { elevationCard(elevation) }
            if hr.count >= 10 { zonesCard(maxHr) }
            // The finish: a verse at Full or Light, encouragement with Fitness only.
            FitnessFinishCard(level: FitnessFaith.effective(ContentMode.current, FitnessFaith.fromName(faithRaw)),
                              seed: FitnessWords.stableSeed(record.id))
        }
        .task(id: record.id) {
            let wear = WearableModel.shared
            if wear.on, record.end > record.start {
                hr = await wear.heartRateSamples(from: record.start, to: record.end)
            }
            let bests = await computeBests(store.walks, stepHistory: [:])
            held = WalkAnalytics.bestsHeld(by: record.id, bests)
        }
    }

    private func effortCard(_ effort: WalkEffort) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        T("Effort").font(.hs(16, .bold)).foregroundStyle(HS.text)
                        T(effort.fromHeart ? "From your heart rate during the walk." : "Estimated from your pace and time. Wear a ring or watch for heart-rate Effort.")
                            .font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        D("\(effort.score)").font(.hs(24, .heavy)).foregroundStyle(HS.gold)
                        T(effort.label).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    }
                }
                T("Effort adds up how hard and how long you moved. Your daily Effort feeds the Build & Recover trend on the statistics screen.")
                    .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func splitsCard(_ splits: [WalkSplit]) -> some View {
        let fastest = splits.filter { !$0.partial }.min { $0.seconds < $1.seconds }?.index
        let maxSec = max(1, splits.map(\.seconds).max() ?? 1)
        return GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Splits").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T(usesKm ? "Each kilometer of this walk." : "Each mile of this walk.").font(.hs(11)).foregroundStyle(HS.textMuted)
                HStack {
                    D(distanceUnitShort).frame(width: 44, alignment: .leading)
                    D(trIn("Duration: Time", "Time")).frame(maxWidth: .infinity, alignment: .leading)
                    if showPace { T("Pace").frame(maxWidth: .infinity, alignment: .leading) }
                    T("Elev").frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.hs(11)).foregroundStyle(HS.textSubtle)
                ForEach(splits, id: \.index) { s in
                    let best = s.index == fastest
                    HStack {
                        D(s.partial ? String(format: "%.2f", DistanceUnit.current.fromKm(s.meters / 1000)) : "\(s.index)")
                            .font(.hs(13)).foregroundStyle(HS.text).frame(width: 44, alignment: .leading)
                        HStack(spacing: 6) {
                            D(clock(s.seconds)).font(.hs(13, best ? .bold : .regular)).foregroundStyle(best ? HS.gold : HS.text)
                            RoundedRectangle(cornerRadius: 3).fill(best ? HS.goldButton : HS.overlay(0.25))
                                .frame(width: 40 * CGFloat(s.seconds) / CGFloat(maxSec), height: 6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if showPace {
                            D("\(paceText(s.kmh)) /\(distanceUnitShort)").font(.hs(12)).foregroundStyle(HS.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        D(s.gainM == 0 && s.lossM == 0 ? "—" : "+\(elevText(s.gainM)) / −\(elevText(s.lossM))")
                            .font(.hs(11)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func elevationCard(_ e: WalkElevation) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    T("Elevation").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    Spacer()
                    D("+\(elevText(e.gainM)) · −\(elevText(e.lossM))").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                }
                ElevationChart(profile: e.profile).frame(height: 110)
                    .accessibilityElement().accessibilityLabel(tr("Elevation profile"))
                T("From your phone's GPS altitude. Small wobbles under 3 m (10 ft) aren't counted as climbing.")
                    .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func zonesCard(_ maxHr: Int) -> some View {
        let zones = WalkAnalytics.hrZoneSeconds(hr, maxHr: maxHr)
        let total = max(1, zones.reduce(0, +))
        return GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Heart-rate zones").font(.hs(16, .bold)).foregroundStyle(HS.text)
                D(tr("Based on an estimated max of {0} bpm for your age. From your ring or watch; it stays on this phone.").replacingOccurrences(of: "{0}", with: "\(maxHr)"))
                    .font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
                ForEach(0..<5, id: \.self) { i in
                    HStack(spacing: 8) {
                        T(WalkAnalytics.hrZoneLabels[i]).font(.hs(12)).foregroundStyle(HS.text).frame(width: 120, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4).fill(HS.overlay(0.08))
                                RoundedRectangle(cornerRadius: 4).fill(i >= 3 ? HS.goldButton : Color(hex: 0x64A5E8))
                                    .frame(width: g.size.width * CGFloat(zones[i]) / CGFloat(total))
                            }
                        }
                        .frame(height: 8)
                        D(zones[i] < 30 ? "—" : hoursMinutes(zones[i])).font(.hs(11)).foregroundStyle(HS.textMuted).frame(width: 56, alignment: .trailing)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Altitude along the walk as a soft gold line with a faint fill. No axes.
struct ElevationChart: View {
    let profile: [(along: Double, alt: Double)]
    var body: some View {
        Canvas { ctx, size in
            guard profile.count >= 2, let lastX = profile.last?.along else { return }
            let maxX = max(lastX, 1)
            let lo = profile.map(\.alt).min() ?? 0, hi = profile.map(\.alt).max() ?? 0
            let span = max(hi - lo, 10)
            func pt(_ d: Double, _ a: Double) -> CGPoint {
                CGPoint(x: d / maxX * size.width, y: size.height - (a - lo) / span * size.height * 0.85 - size.height * 0.05)
            }
            var line = Path()
            for (i, p) in profile.enumerated() { if i == 0 { line.move(to: pt(p.along, p.alt)) } else { line.addLine(to: pt(p.along, p.alt)) } }
            var fill = line
            fill.addLine(to: CGPoint(x: pt(lastX, 0).x, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.fill(fill, with: .color(HS.goldButton.opacity(0.14)))
            ctx.stroke(line, with: .color(HS.goldButton), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Statistics screen

/// The statistics screen's training part: goals, training log, Fitness & Freshness, best efforts, Year in Steps and
/// the Show pace choice. Free for everyone.
struct WalkTrainingStats: View {
    @ObservedObject private var store = WalkStore.shared
    @ObservedObject private var steps = StepsModel.shared
    @SealedStorage("walkShowPace") private var showPace = false
    @SealedStorage(WalkGoals.key) private var goalsRaw = ""
    @SealedStorage("stepGoal") private var stepGoal = 8000
    @SealedStorage(FitnessFaith.key) private var faithRaw = FitnessFaith.full.rawValue
    @State private var history: [String: Int] = [:]
    @State private var bests: [BestEffort] = []
    @State private var period = GoalPeriod.week
    @State private var editing = false
    @State private var yearImage: Image?

    private var today: String { AppStore.dayKey() }

    var body: some View {
        let today = self.today
        var h = history
        h[today] = max(h[today] ?? 0, steps.today)
        return VStack(alignment: .leading, spacing: 14) {
            goalsCard(today, h)
            trainingLogCard(today)
            fitnessCard(today)
            if !bests.isEmpty { bestsCard }
            yearCard(today, h)
            Toggle(isOn: $showPace) {
                VStack(alignment: .leading, spacing: 2) {
                    T("Show pace").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    T("Off: walk stats lead with steps and time.").font(.hs(11)).foregroundStyle(HS.textMuted)
                }
            }
            .tint(HS.goldButton).padding(.horizontal, 4)
        }
        .task(id: store.walks.count) {
            // Daily steps since the earlier of January 1 and this Monday (goals and the year's recap use them).
            let cal = Calendar.current
            let now = Date()
            let jan1 = cal.date(from: DateComponents(year: cal.component(.year, from: now), month: 1, day: 1)) ?? now
            let start = min(jan1, cal.date(byAdding: .day, value: -8, to: now) ?? now)
            history = await steps.dailySteps(from: start)
            var all = history
            all[today] = max(all[today] ?? 0, steps.today)
            bests = await computeBests(store.walks, stepHistory: all)
        }
        .sheet(isPresented: $editing) {
            GoalEditSheet(period: period, goal: WalkGoals.parse(goalsRaw).of(period)) { g in
                goalsRaw = WalkGoals.parse(goalsRaw).with(period, g).serialize()
            }
        }
    }

    // MARK: Goals

    private func goalsCard(_ today: String, _ h: [String: Int]) -> some View {
        let goal = WalkGoals.parse(goalsRaw).of(period)
        let progress = WalkAnalytics.goalProgress(period, today: today, records: store.walks, stepHistory: h, todaySteps: steps.today)
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T("Goals").font(.hs(16, .bold)).foregroundStyle(HS.text)
                    Spacer()
                    Button { editing = true } label: { T(goal.isEmpty ? "Set" : "Edit").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                        .buttonStyle(.plain)
                }
                HStack(spacing: 6) {
                    ForEach(GoalPeriod.allCases) { p in
                        let sel = p == period
                        Button { period = p } label: {
                            T(p.label).font(.hs(12, .semibold)).foregroundStyle(sel ? HS.onGold : HS.textSecondary)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(Capsule().fill(sel ? AnyShapeStyle(HS.goldButton) : AnyShapeStyle(HS.cardFill)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sel ? .isSelected : [])
                    }
                }
                if goal.isEmpty {
                    T("Set a target for steps, time, walks or distance, and a ring fills as you go.").font(.hs(13)).foregroundStyle(HS.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(alignment: .top) {
                        ForEach(progress.fractions(goal), id: \.key) { r in
                            let parts = ringText(r.key, progress, goal)
                            GoalRing(fraction: r.fraction, value: parts.now, sub: tr("of {0}").replacingOccurrences(of: "{0}", with: parts.target), label: parts.label)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ringText(_ key: String, _ p: GoalProgress, _ g: GoalSet) -> (now: String, target: String, label: String) {
        switch key {
        case "steps": return (p.steps.formatted(), g.steps.formatted(), tr("Steps"))
        case "time": return ("\(p.minutes)", "\(g.minutes) min", trIn("Duration: Time", "Time"))
        case "walks": return ("\(p.walks)", "\(g.walks)", tr("Walks"))
        default:
            let unit = DistanceUnit.current
            return (String(format: "%.1f", unit.fromKm(p.distanceKm)), String(format: "%.0f", unit.fromKm(g.distanceKm)) + " " + unit.short, tr("Distance"))
        }
    }

    // MARK: Training log

    private func trainingLogCard(_ today: String) -> some View {
        let weeks = WalkAnalytics.trainingLog(store.walks, today: today, weeks: 8)
        let maxM = max(1, weeks.flatMap { $0 }.map(\.meters).max() ?? 1)
        var cal = Calendar(identifier: .gregorian)
        cal.locale = I18n.shared.locale
        let sym = cal.veryShortStandaloneWeekdaySymbols   // Sunday first
        let initials = Array(sym.dropFirst()) + [sym.first ?? "S"]
        return GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                T("Training log").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T("The last 8 weeks. Each dot is a day's walks, sized by distance.").font(.hs(11)).foregroundStyle(HS.textMuted)
                HStack(spacing: 0) {
                    ForEach(Array(initials.enumerated()), id: \.offset) { _, d in
                        D(d).font(.hs(10)).foregroundStyle(HS.textSubtle).frame(maxWidth: .infinity)
                    }
                    Spacer().frame(width: 56)
                }
                .padding(.top, 4)
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                    HStack(spacing: 0) {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, day in
                            ZStack {
                                if day.meters > 0 {
                                    let f = 0.3 + 0.7 * (Double(day.meters) / Double(maxM)).squareRoot()
                                    Circle().fill(HS.goldButton).frame(width: 24 * f, height: 24 * f)
                                } else if day.meters == 0 {
                                    Circle().fill(HS.overlay(0.10)).frame(width: 4, height: 4)
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 26)
                        }
                        let total = week.reduce(0) { $0 + max(0, $1.meters) }
                        D(total > 0 ? "\(String(format: "%.1f", DistanceUnit.current.fromKm(Double(total) / 1000))) \(distanceUnitShort)" : "—")
                            .font(.hs(11)).foregroundStyle(HS.textMuted).frame(width: 56, alignment: .trailing)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Fitness & Freshness

    private func fitnessCard(_ today: String) -> some View {
        let series = WalkAnalytics.fitnessFreshness(WalkAnalytics.dailyLoads(store.walks), days: WalkAnalytics.lastDays(today, 90))
        let now = series.last
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("Build & Recover").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T("The last 90 days, from each day's walking Effort.").font(.hs(11)).foregroundStyle(HS.textMuted)
                if let now {
                    HStack {
                        trend("Fitness", String(format: "%.0f", now.fitness), HS.gold)
                        trend("Fatigue", String(format: "%.0f", now.fatigue), Color(hex: 0x64A5E8))
                        trend("Form", String(format: "%+.0f", now.form), HS.text)
                    }
                }
                Canvas { ctx, size in
                    guard series.count >= 2 else { return }
                    let hi = max(series.map { max($0.fitness, $0.fatigue) }.max() ?? 1, 1)
                    func pt(_ i: Int, _ v: Double) -> CGPoint {
                        CGPoint(x: CGFloat(i) * size.width / CGFloat(series.count - 1), y: size.height - CGFloat(v / hi) * size.height * 0.9)
                    }
                    for (color, value) in [(HS.goldButton, { (d: FitnessDay) in d.fitness }), (Color(hex: 0x64A5E8), { (d: FitnessDay) in d.fatigue })] {
                        var p = Path()
                        for (i, d) in series.enumerated() { if i == 0 { p.move(to: pt(i, value(d))) } else { p.addLine(to: pt(i, value(d))) } }
                        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(height: 100)
                .accessibilityElement().accessibilityLabel(tr("Fitness and fatigue over 90 days"))
                T(WalkAnalytics.formSentence(now)).font(.hs(13)).foregroundStyle(HS.text).fixedSize(horizontal: false, vertical: true)
                T("Fitness is your average Effort over about six weeks: it rises slowly as you keep walking. Fatigue is the same over about one week, so it moves fast. Form is Fitness minus Fatigue: above zero you're fresh, below zero you're carrying recent work.")
                    .font(.hs(11)).foregroundStyle(HS.textSubtle).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func trend(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            D(value).font(.hs(20, .heavy)).foregroundStyle(color)
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Best efforts

    private var bestsCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 4) {
                T("Personal bests").font(.hs(16, .bold)).foregroundStyle(HS.text)
                T("Your personal records. A new one gets a PR badge on its walk.").font(.hs(11)).foregroundStyle(HS.textMuted)
                ForEach(bests) { b in
                    if let id = b.walkId, let r = store.walks.first(where: { $0.id == id }) {
                        NavigationLink { ZStack { HSBackground(); WalkSummaryView(record: r) } } label: { bestRow(b, chevron: true) }
                            .buttonStyle(.plain)
                    } else {
                        bestRow(b, chevron: false)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func bestRow(_ b: BestEffort, chevron: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "trophy").font(.scaled(14)).foregroundStyle(HS.gold)
            T(b.label).font(.hs(14)).foregroundStyle(HS.text)
            Spacer()
            D(bestValueText(b)).font(.hs(14, .semibold)).foregroundStyle(HS.gold)
            if chevron { D("›").font(.hs(14)).foregroundStyle(HS.textMuted) }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    // MARK: Year in Steps

    @ViewBuilder private func yearCard(_ today: String, _ h: [String: Int]) -> some View {
        let year = Int(today.prefix(4)) ?? Calendar.current.component(.year, from: Date())
        let recap = WalkAnalytics.yearRecap(year, records: store.walks, stepHistory: h, stepGoal: stepGoal)
        if recap.steps > 0 || recap.walks > 0 {
            let level = FitnessFaith.effective(ContentMode.current, FitnessFaith.fromName(faithRaw))
            let title = tr(level == .off ? "Year in Steps" : "Steps of Faith") + " \(year)"
            GlassCard(glow: HS.goldButton, warm: true) {
                VStack(alignment: .leading, spacing: 10) {
                    D(title).font(.hs(18, .heavy)).foregroundStyle(HS.text)
                    HStack(spacing: 10) {
                        trainingTile(Int(recap.steps).formatted(), "steps")
                        trainingTile(String(format: "%.0f", DistanceUnit.current.fromKm(recap.distanceKm)), distanceUnitShort)
                        trainingTile("\(recap.walks)", "walks")
                    }
                    recapLine("Time walking", hoursMinutes(Int(recap.activeSec)))
                    if let l = recap.longestWalk { recapLine("Longest walk", "\(milesText(Double(l.distanceM))) \(distanceUnitShort)") }
                    recapLine("Longest goal streak", tr("\(recap.longestStreak) days"))
                    recapLine("Days at your step goal", "\(recap.goalDays)")
                    if let m = recap.topMonth, (1...12).contains(m) {
                        recapLine("Top month", tr(WalkAnalytics.monthNames[m - 1]) + " · " + tr("\(Int(recap.topMonthSteps).formatted()) steps"))
                    }
                    if let yearImage {
                        ShareLink(item: yearImage, message: Text(yearMessage(recap) + "\n" + ShareLinks.text(.walk)),
                                  preview: SharePreview(title, image: yearImage)) {
                            Label(tr("Share my year"), systemImage: "square.and.arrow.up").font(.hs(14, .semibold)).foregroundStyle(HS.gold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                    T("The card shows totals only: never a map, a route or a place.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task(id: "\(title)|\(recap.steps)|\(recap.walks)|\(recap.longestStreak)") { await renderYear(recap, title: title, level: level) }
        }
    }

    private func recapLine(_ label: String, _ value: String) -> some View {
        HStack {
            T(label).font(.hs(13)).foregroundStyle(HS.textSecondary)
            Spacer()
            D(value).font(.hs(13, .semibold)).foregroundStyle(HS.text)
        }
    }

    private func yearMessage(_ r: YearRecap) -> String {
        tr("My {0} on HolySteps: {1} steps and {2} walks.")
            .replacingOccurrences(of: "{0}", with: "\(r.year)")
            .replacingOccurrences(of: "{1}", with: Int(r.steps).formatted())
            .replacingOccurrences(of: "{2}", with: "\(r.walks)")
    }

    /// The share card: totals only, drawn on the phone.
    @MainActor private func renderYear(_ r: YearRecap, title: String, level: FitnessFaith) {
        let gold = Color(hex: 0xDEBE82), ink = Color(hex: 0xF4ECDD)
        let card = VStack(spacing: 22) {
            Text(verbatim: title.uppercased()).font(.system(size: 30, weight: .bold)).tracking(6).foregroundStyle(gold)
            Text(verbatim: tr("\(Int(r.steps).formatted()) steps")).font(.system(size: 92, weight: .bold, design: .serif)).foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: "\(String(format: "%.0f", DistanceUnit.current.fromKm(r.distanceKm))) \(distanceUnitShort) · " + tr("\(r.walks) walks") + " · " + tr("\(r.longestStreak)-day streak"))
                .font(.system(size: 36)).foregroundStyle(ink.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.5)
            Text(verbatim: tr(FitnessWords.shareLine(level))).font(.system(size: 34, design: .serif)).italic().foregroundStyle(gold).padding(.top, 20)
            Text(verbatim: "holysteps.org/get").font(.system(size: 26, weight: .bold)).foregroundStyle(ink.opacity(0.7)).padding(.top, 30)
        }
        .padding(60)
        .frame(width: 1080, height: 1080)
        .background(LinearGradient(colors: [Color(hex: 0x0B1530), Color(hex: 0x1E2F5C)], startPoint: .top, endPoint: .bottom))
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        if let ui = renderer.uiImage { yearImage = Image(uiImage: ui) }
    }
}

/// A goal ring: the fraction done in gold, the number inside, the name and target under it.
struct GoalRing: View {
    let fraction: Double
    let value: String
    let sub: String
    let label: String
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(HS.overlay(0.10), lineWidth: 6)
                Circle().trim(from: 0, to: min(max(fraction, 0), 1))
                    .stroke(HS.goldButton, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                D(value).font(.hs(12, .bold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
            }
            .frame(width: 64, height: 64)
            D(label).font(.hs(12, .semibold)).foregroundStyle(HS.text)
            D(sub).font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Goals for a week, month or year: leave a box empty for no target.
struct GoalEditSheet: View {
    let period: GoalPeriod
    let goal: GoalSet
    let onSave: (GoalSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var steps = ""
    @State private var minutes = ""
    @State private var walks = ""
    @State private var dist = ""

    var body: some View {
        let unit = DistanceUnit.current
        NavigationStack {
            Form {
                Section {
                    field("Steps", $steps)
                    field("Minutes walking", $minutes)
                    field("Walks", $walks)
                    field(unit == .miles ? "Distance (mi)" : "Distance (km)", $dist)
                } footer: { T("Leave a box empty for no target.") }
            }
            .navigationTitle(D(tr(period.label) + ": " + tr("goals")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("Save")) {
                        let d = Double(dist).flatMap { $0 > 0 && $0.isFinite ? $0 : nil } ?? 0
                        func whole(_ s: String, _ cap: Int) -> Int { min(max(Int(Double(s) ?? 0), 0), cap) }
                        onSave(GoalSet(distanceKm: unit == .miles ? d * 1.609344 : d, minutes: whole(minutes, 100_000),
                                       walks: whole(walks, 10_000), steps: whole(steps, 50_000_000)))
                        dismiss()
                    }
                }
            }
            .onAppear {
                steps = goal.steps > 0 ? "\(goal.steps)" : ""
                minutes = goal.minutes > 0 ? "\(goal.minutes)" : ""
                walks = goal.walks > 0 ? "\(goal.walks)" : ""
                dist = goal.distanceKm > 0 ? String(format: "%.1f", unit.fromKm(goal.distanceKm)) : ""
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        TextField(tr(label), text: Binding(get: { text.wrappedValue }, set: { text.wrappedValue = String($0.filter { $0.isNumber || $0 == "." }.prefix(8)) }))
            .keyboardType(.decimalPad)
    }
}
