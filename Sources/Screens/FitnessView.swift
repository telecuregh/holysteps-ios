import SwiftUI
import HealthKit

@MainActor
final class StepsModel: ObservableObject {
    static let shared = StepsModel()
    @Published var today: Int = 0
    @Published var week: [(day: String, steps: Int)] = []
    @Published var available = HKHealthStore.isHealthDataAvailable()
    @Published var asked = UserDefaults.hs.bool(forKey: "healthAsked") { didSet { UserDefaults.hs.set(asked, forKey: "healthAsked") } }
    /// Apple Health's reconciled total before walks entered by hand in HolySteps are added.
    @Published private(set) var healthStepsToday: Int = 0
    @Published private(set) var stepSources: [String] = []
    @Published private(set) var sleepSources: [String] = []
    /// Walks logged by hand (Android's "Log a Walk": 100 steps a minute), per day.
    @Published private(set) var manual: [String: Int] = UserDefaults.hs.dictionary(forKey: "manualSteps") as? [String: Int] ?? [:]

    func logWalk(minutes: Int) {
        let k = AppStore.dayKey()
        let added = min(120, max(0, minutes)) * 100
        manual[k, default: 0] += added
        UserDefaults.hs.set(manual, forKey: "manualSteps")
        UserDefaults.hs.set([k, String(added)], forKey: "manualLastWalk")
        ActivityLog.shared.add(.walk)
        today += added
        stepsByDay[k] = today
        if !week.isEmpty { week[week.count - 1].steps = today }
        objectWillChange.send()
        StepMilestones.seen(steps: today)
    }

    /// A treadmill walk's estimated steps (distance over the person's step length), added to today like a walk logged by hand.
    func logTreadmill(steps n: Int) {
        let k = AppStore.dayKey()
        let added = min(60_000, max(0, n))
        guard added > 0 else { return }
        manual[k, default: 0] += added
        UserDefaults.hs.set(manual, forKey: "manualSteps")
        today += added
        stepsByDay[k] = today
        if !week.isEmpty { week[week.count - 1].steps = today }
        objectWillChange.send()
        StepMilestones.seen(steps: today)
    }

    /// The steps of the last walk added by hand today, while it can still be taken back.
    var lastManualWalk: Int? {
        guard let a = UserDefaults.hs.stringArray(forKey: "manualLastWalk"), a.count == 2, a[0] == AppStore.dayKey(),
              let n = Int(a[1]), n > 0 else { return nil }
        return n
    }

    /// Takes back the last walk added by hand today.
    func undoLastWalk() {
        guard let n = lastManualWalk else { return }
        let k = AppStore.dayKey()
        manual[k] = max(0, (manual[k] ?? 0) - n)
        UserDefaults.hs.set(manual, forKey: "manualSteps")
        UserDefaults.hs.removeObject(forKey: "manualLastWalk")
        today = max(0, today - n)
        stepsByDay[k] = today
        if !week.isEmpty { week[week.count - 1].steps = today }
        objectWillChange.send()
    }
    private let health = HKHealthStore()
    private let stepType = HKQuantityType(.stepCount)
    private let sleepType = HKCategoryType(.sleepAnalysis)
    /// Steps per day and minutes asleep per night (keyed by the morning you woke), for the last 7 days.
    @Published var stepsByDay: [String: Int] = [:]
    @Published var sleepByDay: [String: Int] = [:]
    var sleepLastNight: Int? { sleepByDay[AppStore.dayKey()].flatMap { $0 >= 60 ? $0 : nil } }

    func request() async {
        guard available else { return }
        guard await AppleHealthIntro.shared.confirm() else { return }
        do {
            try await health.requestAuthorization(toShare: [], read: [stepType, sleepType])
            asked = true
            await refresh()
        } catch { asked = true }
    }

    func refresh() async {
        guard available else {
            let k = AppStore.dayKey(); healthStepsToday = 0; stepSources = []; sleepSources = []
            today = manual[k] ?? 0; stepsByDay[k] = today; StepMilestones.seen(steps: today); return
        }
        let cal = Calendar.current
        var rows: [(String, Int)] = []
        let f = DateFormatter(); f.locale = I18n.shared.locale; f.dateFormat = "EEE"
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let d = cal.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let start = cal.startOfDay(for: d)
            let end = offset == 0 ? Date() : (cal.date(byAdding: .day, value: 1, to: start) ?? Date())
            rows.append((f.string(from: d), await steps(from: start, to: end)))
        }
        // Keep Apple Health's total separate so the UI can explain exactly what was measured and what was entered.
        healthStepsToday = rows.last?.1 ?? 0
        let todayStart = cal.startOfDay(for: Date())
        stepSources = await sourceNames(for: stepType, from: todayStart, to: Date())
        sleepSources = await sourceNames(for: sleepType, from: todayStart.addingTimeInterval(-6 * 3600), to: Date())
        // Add any walks logged by hand.
        for i in rows.indices {
            if let d = cal.date(byAdding: .day, value: -(rows.count - 1 - i), to: Date()) { rows[i].1 += manual[AppStore.dayKey(d)] ?? 0 }
        }
        week = rows.map { (day: $0.0, steps: $0.1) }
        today = rows.last?.1 ?? 0
        var byDay: [String: Int] = [:], sleep: [String: Int] = [:]
        for offset in 0...6 {
            guard let d = cal.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let key = AppStore.dayKey(d)
            byDay[key] = rows.count > 6 - offset ? rows[6 - offset].1 : 0
            // The night before that morning: 6 PM to noon.
            let morning = cal.startOfDay(for: d)
            let from = morning.addingTimeInterval(-6 * 3600), to = morning.addingTimeInterval(12 * 3600)
            let m = await asleepMinutes(from: from, to: min(to, Date()))
            if m > 0 { sleep[key] = m }
        }
        stepsByDay = byDay
        sleepByDay = sleep
        StepMilestones.seen(steps: today, week: week.map(\.steps))
    }

    private func asleepMinutes(from: Date, to: Date) async -> Int {
        guard to > from else { return 0 }
        return await withCheckedContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: from, end: to)
            let q = HKSampleQuery(sampleType: sleepType, predicate: p, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                let asleep: Set<Int> = [HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue, HKCategoryValueSleepAnalysis.asleepCore.rawValue,
                                        HKCategoryValueSleepAnalysis.asleepDeep.rawValue, HKCategoryValueSleepAnalysis.asleepREM.rawValue]
                // Merge overlapping samples (a watch and the phone can both record the same night).
                let spans = (samples as? [HKCategorySample] ?? []).filter { asleep.contains($0.value) }
                    .map { (max($0.startDate, from), min($0.endDate, to)) }.sorted { $0.0 < $1.0 }
                var total: TimeInterval = 0
                var cur: (Date, Date)?
                for s in spans {
                    if let c = cur, s.0 <= c.1 { cur = (c.0, max(c.1, s.1)) }
                    else { if let c = cur { total += c.1.timeIntervalSince(c.0) }; cur = s }
                }
                if let c = cur { total += c.1.timeIntervalSince(c.0) }
                cont.resume(returning: Int(total / 60))
            }
            health.execute(q)
        }
    }

    /// Minutes asleep per night (keyed by the morning you woke) for the last [days] days, for insights that need more
    /// than a week (Morning light, Trends).
    func sleepNights(days: Int) async -> [String: Int] {
        guard available else { return [:] }
        let cal = Calendar.current
        var out: [String: Int] = [:]
        for offset in 0..<days {
            guard let d = cal.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let morning = cal.startOfDay(for: d)
            let m = await asleepMinutes(from: morning.addingTimeInterval(-6 * 3600), to: min(morning.addingTimeInterval(12 * 3600), Date()))
            if m > 0 { out[AppStore.dayKey(d)] = m }
        }
        return out
    }

    /// Steps per day for the last [days] days (Apple Health plus walks logged by hand).
    func stepsPerDay(days: Int) async -> [String: Int] {
        let cal = Calendar.current
        var out: [String: Int] = [:]
        for offset in 0..<days {
            guard let d = cal.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let start = cal.startOfDay(for: d)
            let end = offset == 0 ? Date() : (cal.date(byAdding: .day, value: 1, to: start) ?? Date())
            let key = AppStore.dayKey(d)
            out[key] = (available ? await steps(from: start, to: end) : 0) + (manual[key] ?? 0)
        }
        return out
    }

    /// Steps per day from [start] to now with one Apple Health query (plus walks logged by hand), by yyyy-MM-dd, for
    /// walk goals and the Year in Steps recap (WalkAnalyticsViews.swift).
    func dailySteps(from start: Date) async -> [String: Int] {
        let from = Calendar.current.startOfDay(for: start)
        let now = Date()
        var out: [String: Int] = [:]
        if available {
            let type = stepType
            out = await withCheckedContinuation { cont in
                let q = HKStatisticsCollectionQuery(quantityType: type, quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: now),
                                                    options: .cumulativeSum, anchorDate: from, intervalComponents: DateComponents(day: 1))
                q.initialResultsHandler = { _, results, _ in
                    let f = DateFormatter()
                    f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
                    var m: [String: Int] = [:]
                    results?.enumerateStatistics(from: from, to: now) { s, _ in
                        if let v = s.sumQuantity()?.doubleValue(for: .count()), v > 0 { m[f.string(from: s.startDate)] = Int(v) }
                    }
                    cont.resume(returning: m)
                }
                health.execute(q)
            }
        }
        let firstKey = AppStore.dayKey(from)
        for (k, v) in manual where k >= firstKey { out[k, default: 0] += v }
        return out
    }

    /// Every step since [date] (Apple Health plus walks logged by hand): Bible Journeys measure the road with these.
    func stepsSince(_ date: Date) async -> Int {
        let hk = available ? await steps(from: date, to: Date()) : 0
        let startKey = AppStore.dayKey(date)
        return hk + manual.filter { $0.key >= startKey }.values.reduce(0, +)
    }

    private func steps(from: Date, to: Date) async -> Int {
        await withCheckedContinuation { cont in
            let p = HKQuery.predicateForSamples(withStart: from, end: to)
            let q = HKStatisticsQuery(quantityType: stepType, quantitySamplePredicate: p, options: .cumulativeSum) { _, r, _ in
                cont.resume(returning: Int(r?.sumQuantity()?.doubleValue(for: .count()) ?? 0))
            }
            health.execute(q)
        }
    }

    private func sourceNames(for type: HKSampleType, from: Date, to: Date) async -> [String] {
        await withCheckedContinuation { (cont: CheckedContinuation<[String], Never>) in
            let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
            let q = HKSourceQuery(sampleType: type, samplePredicate: predicate) { _, sources, _ in
                let names = Set((sources ?? []).filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }.map(\.name))
                cont.resume(returning: names.sorted())
            }
            health.execute(q)
        }
    }
}

/// Android's WalkScreen (the Fitness tab): the photo, "Move with Purpose", and Today, Train, Progress and Together,
/// with the same sections, in the same order, as Android.
struct FitnessView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var checkIns = CheckInStore.shared
    @ObservedObject private var model = StepsModel.shared
    @ObservedObject private var router = TabRouter.shared
    @SealedStorage("stepGoal") private var goal = 8000
    @SealedStorage("distanceUnit") private var unit = "mi"
    @SealedStorage("sabbathDay") private var sabbathDay = 0
    /// Faith in Fitness (Full, Light, Fitness only): faith tools and wording here only at Full; otherwise the neutral twins.
    @SealedStorage(FitnessFaith.key) private var fitnessFaith = FitnessFaith.full.rawValue
    private var fitLevel: FitnessFaith { FitnessFaith.effective(ContentMode.current, FitnessFaith.fromName(fitnessFaith)) }
    private var fitFaith: Bool { fitLevel == .full }
    @State private var tab = 0
    @State private var showManual = false
    @State private var training = false
    @State private var showGoal = false
    @State private var music = false
    @State private var walkSetup = false
    @ObservedObject private var pacing = PacingStore.shared
    @ObservedObject private var walks = WalkStore.shared
    /// Steps per day for the last 120 days, for the streak and its comeback.
    @State private var history: [String: Int] = [:]

    private var sabbathToday: Bool { sabbathDay != 0 && Calendar.current.component(.weekday, from: Date()) == sabbathDay }

    /// Days that keep the streak without a goal: the Sabbath and pacing rest days.
    private var restDays: Set<String> {
        var out = pacing.restDays
        if sabbathDay != 0 {
            for back in 0..<120 {
                if let d = Calendar.current.date(byAdding: .day, value: -back, to: Date()), Calendar.current.component(.weekday, from: d) == sabbathDay { out.insert(AppStore.dayKey(d)) }
            }
        }
        return out
    }

    private var streakInfo: StreakComeback.Info {
        var h = history
        for (k, v) in model.stepsByDay { h[k] = max(h[k] ?? 0, v) }
        h[AppStore.dayKey()] = model.today
        return StreakComeback.info(history: h, goal: goal, rest: restDays)
    }
    private var streak: Int { streakInfo.streak }

    var body: some View {
        NavigationStack {
            ZStack {
                HSBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if HS.mode == .dark && !TeenProfile.isTeen {
                            SignatureBanner(name: TrainerClips.art(store.gender)) {
                                VStack(alignment:.leading,spacing:12) {
                                    HStack {
                                        T("Fitness").font(.system(size:36,weight:.semibold,design:.serif))
                                        Spacer()
                                        HeaderSearchButton()
                                    }
                                    T(FitnessWords.header(fitLevel)).font(.accent(19)).padding(.trailing,90)
                                    if streak > 0 { T("\(streak)-day goal streak").font(.hs(13,.semibold)) }
                                    SignatureAction(label:"My training",symbol:"dumbbell") { training = true }
                                }.foregroundStyle(.white)
                            }
                        } else {
                            ScreenPhoto(name: "prem_" + TrainerClips.art(store.gender) + ".jpg")
                            header
                        }
                        // The same four sections as Android's Fitness tab (WalkScreen.kt).
                        SubTabs(tabs: ["Today", "Train", "Progress", "Together"], selected: $tab)
                        if !TeenProfile.isTeen && tab < 2 {
                            if tab == 1 { OutdoorForecastView() }
                            if HS.mode != .dark {
                                GoldButton(title: "My training") { training = true }.padding(.horizontal, 20).padding(.top, 10)
                            }
                        }
                        Spacer().frame(height: 16)
                        if tab == 0 && HS.mode == .dark && !TeenProfile.isTeen {
                            SignatureTrainingWeek().padding(.horizontal, 20).padding(.bottom, 14)
                        }
                        switch tab {
                        case 0: today
                        case 1: train
                        case 2: progress
                        default: together
                        }
                        Spacer().frame(height: 100)
                    }
                }
                .ignoresSafeArea(edges: .top)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $training) { TrainingStudioView().environmentObject(store) }
            .sheet(isPresented: $showManual) { ManualWalkSheet(lastAdded: model.lastManualWalk, onUndo: { model.undoLastWalk() }) { model.logWalk(minutes: $0) } }
            .sheet(isPresented: $showGoal) { StepGoalSheet() }
            .navigationDestination(isPresented: $music) { MusicView(tab: fitFaith ? 0 : 2, only: true) }
            .navigationDestination(isPresented: $walkSetup) { WalkSetupView() }
            .task {
                await model.refresh(); await WearableModel.shared.refresh()
                let h = await model.stepsPerDay(days: 120)
                history = h; pacing.history = h
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    IconBadge(symbol: "figure.run", size: 30)
                    T("Fitness").font(.hs(13, .semibold)).tracking(0.6).foregroundStyle(HS.peach)
                }
                Spacer()
                HStack(spacing: 4) {
                    // No "0-day goal streak": the streak shows once there is one.
                    if streak > 0 { T("\(streak)-day goal streak").font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                    // Same search button as Home: opens the app-wide feature search.
                    HeaderSearchButton()
                }
            }
            Spacer().frame(height: 10)
            T("Move with Purpose").font(.hs(26)).foregroundStyle(HS.text)
            ItalicAccent(text: FitnessWords.header(fitLevel), size: 17)
        }
        .padding(.top, 44).padding(.horizontal, 20).padding(.bottom, 14)
    }

    // MARK: Today

    /// Android's todayStepTarget: the goal scaled to today's energy (high 115 %, steady 100 %, gentle 80 %, rest 60 %),
    /// none on the Sabbath, and in pacing mode the lower of that and the learned safe level (none on a rest day).
    private var dayTarget: Int {
        if sabbathToday { return 0 }
        let coach = max(1, Int((Double(goal) * Coach.plan(store: store).stepMultiplier * max(0.0001, BodyEnergy.todayAdjust.multiplier)).rounded()))
        guard pacing.on else { return coach }
        let p = pacing.plan(goal: goal)
        return p.rest ? 0 : min(coach, p.target)
    }

    @ViewBuilder private var today: some View {
        let target = dayTarget
        let sabbath = sabbathToday
        let pacingRest = pacing.on && !sabbath && target == 0
        let ringGoal = target > 0 ? target : goal
        let progress = min(1, Double(model.today) / Double(max(1, ringGoal)))
        let km = Double(model.today) * WalkBody.current.strideM / 1000
        let kcal = Int((km * WalkBody.current.kg * 0.78).rounded())
        GlassCard {
            VStack(spacing: 0) {
                if let cb = streakInfo.pending {
                    T(StreakComeback.text(cb)).font(.hs(12)).foregroundStyle(HS.gold)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.bottom, 10)
                }
                ZStack {
                    Circle().stroke(HS.ringTrack, lineWidth: 6.3)
                    Circle().trim(from: 0, to: max(0.001, progress))
                        .stroke(HS.goldRing, style: StrokeStyle(lineWidth: 6.3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 2) {
                        D(model.today.formatted()).font(.hs(40)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.5)
                        T("steps today").font(.hs(12)).foregroundStyle(HS.textMuted)
                        if model.available && model.asked { AppleHealthBadge().padding(.top, 2) }
                    }
                }
                .frame(width: 168, height: 168)
                T(sabbath ? FitnessWords.restDay(fitLevel)
                  : pacingRest ? "Pacing rest day: no step goal today"
                  : pacing.on ? "Pacing budget today: \(target.formatted()) steps (full goal \(goal.formatted()))"
                  : (target < goal ? "Goal today: \(target.formatted()) steps (a gentler day; usually \(goal.formatted()))" : "Goal: \(goal.formatted()) steps"))
                    .font(.hs(13)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.top, 12)
                T(pacingRest ? "Rest is the plan today. Your streak is safe."
                  : pacing.on && Double(model.today) > Double(ringGoal) * 1.1 ? "Over today's budget. Time to rest."
                  : progress >= 1 ? (pacing.on ? "Budget reached. Rest now to protect tomorrow. +20 pts" : "Goal reached! +20 pts earned")
                  : sabbath ? "Walk only if it refreshes you. Your streak is resting too."
                  : (progress >= 0.75 ? "So close — \((ringGoal - model.today).formatted()) more steps to your goal"
                     : "\((ringGoal - model.today).formatted()) steps to your goal · +20 pts when you hit it"))
                    .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    .multilineTextAlignment(.center).padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20)
        if model.today > 0 {
            HStack(spacing: 12) {
                if !TeenProfile.isTeen { statCard("flame", "\(kcal)", "kcal") }
                statCard("mappin", String(format: "%.2f", unit == "km" ? km : km / 1.609344), unit == "km" ? "km" : "mi")
                statCard("timer", minutesText(model.today), "walking")
            }
            .padding(.horizontal, 20).padding(.top, 14)
            T("Calories are the total your body used while walking, including what it burns at rest.")
                .font(.hs(11)).foregroundStyle(HS.textSubtle).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 8)
        } else {
            // No steps yet today: a welcoming next step instead of 0 kcal, 0.00 mi and 0 min.
            NavigationLink { WalkSetupView() } label: {
                GlassCard(padding: 14) {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "shoeprints.fill", size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            T("Your first walk starts here").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T("Start a walk below, or log one you took without your phone.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 14)
        }
        if !WalkBody.current.isSet {
            Button { walkSetup = true } label: {
                T("Calories and distance are for an average adult. Add your weight and height under Start a Walk to get your own.")
                    .font(.hs(11)).foregroundStyle(HS.textSubtle).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 8).accessibilityHint(tr("Start a walk"))
        }
        WearableSummaryCard(compact: true).padding(.horizontal, 20).padding(.top, 12)
        if model.available && !model.asked {
            Button { Task { await model.request() } } label: {
                GlassCard {
                    HStack(spacing: 12) {
                        IconBadge(symbol: "figure.walk", size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            T("Count your steps").font(.hs(13, .semibold)).foregroundStyle(HS.text)
                            T("Allow HolySteps to read your steps from Apple Health. Until then, use \"Log a Walk\" under Train.")
                                .font(.hs(12)).foregroundStyle(HS.textSecondary)
                        }
                    }
                }
            }
            .buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 12)
        }
        WalkDetectedBanner { walkSetup = true }
        NavigationLink { WalkSetupView() } label: {
            GlassCard {
                HStack(spacing: 12) {
                    IconBadge(symbol: "figure.walk", size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        T("Start a Walk").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                        T("Live map, pace coaching, warm-up and cool-down. Outdoor or indoor. Earn up to +40 pts.")
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer(minLength: 10)
                    GoldPlayBadge(size: 38)
                }
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 14)
        // Treadmill: its own row so it is seen without hunting (Bluetooth, Wi-Fi, from its app, or typed in). Not in Teen Mode.
        if !TeenProfile.isTeen { TreadmillEntryRow().padding(.horizontal, 20).padding(.top, 12) }
        if pacing.on {
            PacingCard(goal: goal, target: target).padding(.horizontal, 20).padding(.top, 14)
        }
        DailyCoachCard().padding(.horizontal, 20).padding(.top, 14)
        // Step milestones with what studies found (StepMilestones); Teen Mode's own ladder has no figures.
        StepMilestoneLadderCard().padding(.horizontal, 20).padding(.top, 14)
        WeeklyActivityCard().padding(.horizontal, 20).padding(.top, 14)
        // Insights from Apple Health on this phone, each only with enough days to say something true.
        StepsWeekInsightCard().padding(.horizontal, 20).padding(.top, 14)
        SleepInsightCard().padding(.horizontal, 20).padding(.top, 14)
        SectionHeader(title: "For the walk").padding(.top, 10)
        // Faith in Fitness decides the verse here (Full only), not the whole-app mode.
        ComfortCard(word: ComfortWords.word(ComfortWords.forFitness(zone: Coach.plan(store: store).zone, sabbath: sabbath), daySeed: ComfortWords.epochDay),
                    faith: fitFaith)
            .padding(.horizontal, 20).padding(.bottom, 12)
        // Worship music only at Full; otherwise the same card opens the person's own music.
        Button { music = true } label: {
            GlassCard {
                HStack(spacing: 12) {
                    IconBadge(symbol: "headphones", size: 36)
                    VStack(alignment: .leading, spacing: 2) {
                        T(fitFaith ? "Worship for your walk" : "Music for your walk").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T(FitnessWords.walkingMusic(fitLevel)).font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    GoldPlayBadge(size: 32)
                }
            }
        }
        .buttonStyle(.plain).padding(.horizontal, 20)
    }

    private func minutesText(_ steps: Int) -> String {
        let m = max(0, steps / 100)
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
    }

    /// A small stat tile: the icon in gold, the number in the text color (gold is the one accent; numbers are never colored).
    /// One number of the week, big, with its label under it (no box of its own).
    private func weekStat(_ value: String, _ unit: String) -> some View {
        VStack(spacing: 2) {
            D(value).font(.hs(20, .semibold).monospacedDigit()).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.7)
            T(unit).font(.hs(11)).foregroundStyle(HS.textMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func statCard(_ symbol: String, _ value: String, _ unit: String) -> some View {
        GlassCard(padding: 12) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.scaled(17)).foregroundStyle(HS.gold)
                D(value).font(.hs(17, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.7)
                T(unit).font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: Train

    private var train: some View {
        VStack(spacing: 0) {
            ProgramsEntryCard().padding(.horizontal, 20).padding(.bottom, 12)
            ToolSection(title: "Train", items: [
                // Same list, in the same order, as Android's Fitness → Train.
                ToolItem(symbol: "map", color: HS.faith, title: fitFaith ? "Prayer Walk Map" : "Kindness Walk Map",
                         sub: fitFaith ? "Pray for each place you pass" : "A kind thought for each place you pass",
                         destination: AnyView(PrayerWalkMapView(faith: fitFaith)), locked: AccountStore.shared.canUse(.prayerWalkMap) ? nil : Feature.prayerWalkMap.lockLabel, lockedFeature: .prayerWalkMap),
                ToolItem(symbol: "camera", color: HS.peach, title: "Form Coach", sub: "Squats, push-ups, lunges and more, checked on-device",
                         destination: AnyView(FormCoachPickerView()), locked: AccountStore.shared.canUse(.formCoach) ? nil : Feature.formCoach.lockLabel, lockedFeature: .formCoach),
                ToolItem(symbol: "figure.strengthtraining.traditional", color: HS.body, title: "Workouts", sub: "\(WorkoutLibraryView.routines(gender: store.gender).count) guided sessions with a coach's voice",
                         destination: AnyView(WorkoutLibraryView())),
                ToolItem(symbol: "dumbbell", color: HS.body, title: "Strength log", sub: "Sets, reps, weight and your bests", destination: AnyView(StrengthLogView())),
                ToolItem(symbol: "plus", color: HS.mind, title: "Log a Walk", sub: "Walked without your phone? Add it", action: { showManual = true }),
                ToolItem(symbol: "brain.head.profile", color: HS.faith, title: "Adaptive Coach", sub: "Sleep and stress shape today's plan", destination: AnyView(AdaptiveCoachView())),
                ToolItem(symbol: "bolt", color: HS.peach, title: "Body energy", sub: "How ready your body is today",
                         destination: AnyView(Gated(feature: .bodyEnergy, legacyKey: "body") { BodyEnergyView() })),
                ToolItem(symbol: "target", color: HS.body, title: "Step goal", sub: "\(goal.formatted()) steps a day", action: { showGoal = true }),
                ToolItem(symbol: "music.note", color: HS.peach, title: "Walking music", sub: FitnessWords.walkingMusic(fitLevel), destination: AnyView(MusicView(tab: fitFaith ? 0 : 2, only: true))),
            ])
            if !pacing.on {
                PacingInviteCard { pacing.on = true }.padding(.horizontal, 20).padding(.top, 12)
            } else {
                Button { tab = 0 } label: {
                    GlassCard {
                        T("Pacing is on. Your budget, morning check and off switch are on Today ›").font(.hs(13, .semibold))
                            .foregroundStyle(HS.gold).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 12)
            }
        }
    }

    // MARK: Together

    /// Android's Fitness → Together: leagues, habit circles (with their live rooms) and commitments.
    private var together: some View {
        ToolSection(title: "Together", items: [
            ToolItem(symbol: "trophy", color: HS.peach, title: "Leagues", sub: "Weekly step cohort, promotion and relegation", destination: AnyView(LeaguesView())),
            ToolItem(symbol: "person.3", color: HS.body, title: "Habit Circles", sub: FitnessWords.habitCircles(fitLevel),
                     destination: AnyView(ScrollView { VStack(alignment: .leading, spacing: 12) { LiveRoomsView(faith: fitFaith); CirclesView(faith: fitFaith) }.padding(.top, 12) }
                        .background(HSBackground()).navigationTitle(tr("Habit Circles")))),
            ToolItem(symbol: "flag", color: HS.cycle, title: "Commitments", sub: "Commit to a streak, earn points", destination: AnyView(CommitmentsView())),
        ])
    }

    // MARK: Progress

    @ViewBuilder private var progress: some View {
        let week = model.week
        let total = week.map(\.steps).reduce(0, +)
        let goalDays = week.filter { $0.steps >= goal }.count
        WalkDateStrip(history: history)
        ToolSection(title: "Your data", items: [
            ToolItem(symbol: "chart.bar", color: HS.body, title: "Statistics", sub: "\(walks.weekActiveMinutes) of 150 active min this week",
                     destination: AnyView(WalkStatsView())),
            ToolItem(symbol: "applewatch", color: HS.peach, title: "Wearables", sub: "Apple Health, heart rate and sleep", destination: AnyView(RingsWatchesView())),
            ToolItem(symbol: "gearshape", color: HS.mind, title: "Auto tracking", sub: "How walks are noticed on their own", destination: AnyView(WalkTrackingView())),
        ])
        .padding(.top, 14)
        SectionHeader(title: "This Week").padding(.top, 10)
        if model.available && model.asked {
            AppleHealthBadge(text: "Steps from Apple Health and walks you logged").frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 6)
        }
        // The week in one card: the total big, goal days and the daily average beside it split by hairlines, then the
        // days as bars (today gold, the rest muted navy, the goal dashed). With too few days, just the numbers.
        let days: [InsightPoint] = StepsWeekData.days()
        if total > 0 {
            GlassCard {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 0) {
                        weekStat(total.formatted(), "steps")
                        Rectangle().fill(HS.overlay(0.10)).frame(width: 0.5, height: 36)
                        weekStat("\(goalDays)/7", "goal days")
                        Rectangle().fill(HS.overlay(0.10)).frame(width: 0.5, height: 36)
                        weekStat((week.isEmpty ? 0 : total / 7).formatted(), "daily avg")
                    }
                    if StepsWeekData.enough(days) {
                        StepsWeekBars(days: days, goal: goal)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        InsightBubble(text: insight(goalDays)).padding(.top, 18)
    }

    private func insight(_ goalDays: Int) -> String {
        let pct = model.today * 100 / max(1, goal)
        if pct >= 100 { return "You've crushed your goal today!" }
        if goalDays >= 5 { return "\(goalDays) goal days this week — that's real discipline. Keep showing up." }
        if pct >= 50 { return "Halfway there! A 15-minute walk after a meal is an easy way to finish." }
        return "Start with just 10 minutes. Short walks add up fast."
    }
}

/// Android's ManualWalkDialog: minutes walked, counted as 100 steps a minute.
struct ManualWalkSheet: View {
    /// The steps of the last walk added by hand today, which can be taken back here.
    var lastAdded: Int? = nil
    var onUndo: () -> Void = {}
    let onLog: (Int) -> Void
    @State private var minutes = 20
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        HSSheet(title: "Log a walk") {
            VStack(spacing: 14) {
                T("\(minutes) min").font(.hs(30, .semibold)).foregroundStyle(HS.gold)
                T("≈ \((minutes * 100).formatted()) steps").font(.hs(13)).foregroundStyle(HS.textMuted)
                T(FitnessFaith.faithFull ? "Added to your own day, goal and streak. Steps you add by hand don't count in leagues, group missions or church totals."
                  : "Added to your own day, goal and streak. Steps you add by hand don't count in leagues or group missions.")
                    .font(.hs(12)).foregroundStyle(HS.textSubtle).multilineTextAlignment(.center)
                Slider(value: Binding(get: { Double(minutes) }, set: { minutes = Int($0) }), in: 5...120, step: 1).tint(HS.goldButton)
                    .accessibilityLabel(Text(tr("Walk duration")))
                    .accessibilityValue(T("\(minutes) minutes"))
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: minutes = min(120, minutes + 1)
                        case .decrement: minutes = max(5, minutes - 1)
                        @unknown default: break
                        }
                    }
                GoldButton(title: "Add walk") { onLog(minutes); dismiss() }
                Button { dismiss() } label: { T("Cancel").font(.hs(14)).foregroundStyle(HS.textMuted) }
                if let n = lastAdded {
                    Button { onUndo(); dismiss() } label: {
                        D(tr("Remove the last walk you added (\(n.formatted()) steps)")).font(.hs(13)).foregroundStyle(HS.gold)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
        }
        .presentationDetents([.medium])
    }
}


/// This week's activity against the US Physical Activity Guidelines (and ACOG in pregnancy): about 150 minutes of
/// moderate activity and muscle strengthening on 2 days; at 65+, balance on 3 days too. Workouts and walks finished in
/// HolySteps count (Vitality.week).
struct WeeklyActivityCard: View {
    @ObservedObject private var log = CoachLog.shared
    @ObservedObject private var walks = WalkStore.shared

    var body: some View {
        let w = Vitality.week()
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                T("This week").font(.hs(16, .semibold)).foregroundStyle(HS.text)
                bar("heart", tr("Active minutes"), w.minutes, WorkoutSafety.weeklyMinutes)
                bar("dumbbell", tr("Strength days"), w.strengthDays, WorkoutSafety.strengthDays)
                if WorkoutSafety.olderAdult { bar("figure.stand", tr("Balance"), w.balance, WorkoutSafety.balanceDays) }
                T(WorkoutSafety.pregnancyWeek != nil
                  ? "In pregnancy, about 150 minutes a week of moderate movement, unless your doctor or midwife advises otherwise."
                  : "Adults: about 150 minutes of moderate activity a week, and strength work on 2 days.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One target: a gold SF Symbol, the label, the count and a gold bar.
    private func bar(_ symbol: String, _ label: String, _ value: Int, _ target: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.scaled(12)).foregroundStyle(HS.gold).frame(width: 16).accessibilityHidden(true)
                D(label).font(.hs(13)).foregroundStyle(HS.textSecondary)
                Spacer()
                D("\(value) / \(target)").font(.hs(13, .semibold)).foregroundStyle(value >= target ? HS.gold : HS.text)
            }
            ProgressView(value: min(1, Double(value) / Double(max(1, target)))).tint(HS.goldButton)
        }
        .accessibilityElement(children: .combine)
    }
}
