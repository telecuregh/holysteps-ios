import SwiftUI
import HealthKit

/// Plain-language provenance used wherever HolySteps shows health data.
enum HealthTruth {
    static func stepReceipt(health: Int, manual: Int, sources: [String]) -> (title: String, detail: String) {
        let measured = max(0, health)
        let entered = max(0, manual)
        let names = sources.joined(separator: ", ")
        let sourceText = names.isEmpty ? "Apple Health" : names
        let total = measured + entered
        let title = total > 0 ? "\(total.formatted()) steps used today" : "No measured steps yet"
        var detail = measured > 0
            ? "\(sourceText) supplied \(measured.formatted()) measured steps through Apple Health. Apple Health provides one combined total when your iPhone, ring, and watch overlap."
            : "Apple Health has not supplied a measured step count today."
        if entered > 0 { detail += " You also entered \(entered.formatted()) steps in HolySteps; those are shown separately and added once." }
        return (title, detail)
    }

    static func sleepReceipt(minutes: Int?, sources: [String]) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        let names = sources.joined(separator: ", ")
        let sourceText = names.isEmpty ? "Apple Health" : names
        return "Sleep: \(minutes / 60)h \(minutes % 60)m from \(sourceText). HolySteps merges overlapping sleep spans, so the same time is counted once."
    }
}

/// Rings & watches (Android's HealthConnectScreens.kt, through Apple Health instead of Health Connect). Oura, Apple
/// Watch, Garmin, Samsung, Ultrahuman, Fitbit and others write to Apple Health; HolySteps reads from there, only with
/// permission, and never writes. Steps: Apple Health already counts a ring's and the phone's steps once, so walking
/// with only the ring on still counts and nothing is doubled.
@MainActor
final class WearableModel: ObservableObject {
    static let shared = WearableModel()
    private let health = HKHealthStore()
    private static let onKey = "wearableOn", syncKey = "wearableSync"

    @Published var on = UserDefaults.hs.bool(forKey: onKey) { didSet { UserDefaults.hs.set(on, forKey: Self.onKey) } }
    @Published private(set) var lastSync = UserDefaults.hs.object(forKey: syncKey) as? Date
    @Published private(set) var sources: [String] = []
    @Published private(set) var restingHR: Int?
    @Published private(set) var restingHRUsual: Int?
    @Published private(set) var hrv: Int?
    @Published private(set) var hrvUsual: Int?
    @Published private(set) var sleepMinutes: Int?
    /// Latest blood oxygen in the last two days, percent (Android's SpO2 tile on Rings & watches).
    @Published private(set) var spo2: Double?
    /// Average heart rate so far today.
    @Published private(set) var avgHRToday: Int?
    @Published private(set) var workouts: [Workout] = []
    @Published private(set) var loading = false

    struct Workout: Identifiable { let id: UUID; let name: String; let start: Date; let minutes: Int; let source: String }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }
    var hasData: Bool { restingHR != nil || hrv != nil || sleepMinutes != nil || spo2 != nil || avgHRToday != nil || !workouts.isEmpty }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.heartRate),
         HKQuantityType(.stepCount), HKCategoryType(.sleepAnalysis), HKObjectType.workoutType(), HKQuantityType(.oxygenSaturation)]
    }

    /// Blood oxygen was added to Rings & watches after some people connected: ask for just the new kind once, from
    /// this screen (in context, like Android's per-kind request), so their next Update can show it. iOS only shows
    /// its sheet for kinds not asked about before.
    private static let askedKey = "wearableAskedSpo2"
    func askNewKindsIfNeeded() async {
        guard on, available, !UserDefaults.hs.bool(forKey: Self.askedKey) else { return }
        guard await AppleHealthIntro.shared.confirm() else { return }
        try? await health.requestAuthorization(toShare: [], read: [HKQuantityType(.oxygenSaturation)])
        UserDefaults.hs.set(true, forKey: Self.askedKey)
        await refresh()
    }

    func connect() async {
        guard available else { return }
        guard await AppleHealthIntro.shared.confirm() else { return }
        do { try await health.requestAuthorization(toShare: [], read: readTypes) } catch { return }
        UserDefaults.hs.set(true, forKey: Self.askedKey)
        on = true
        await refresh()
        await StepsModel.shared.refresh()
    }

    /// Forgets what was read; the Health permission itself is changed in Settings › Health.
    func disconnect() {
        on = false
        sources = []; restingHR = nil; restingHRUsual = nil; hrv = nil; hrvUsual = nil; sleepMinutes = nil; spo2 = nil; avgHRToday = nil; workouts = []
        lastSync = nil; UserDefaults.hs.removeObject(forKey: Self.syncKey)
    }

    func refresh() async {
        guard on, available, !loading else { return }
        loading = true; defer { loading = false }
        let now = Date(), cal = Calendar.current
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let dayAgo = now.addingTimeInterval(-36 * 3600)
        async let rhrNow = latest(.restingHeartRate, unit: .count().unitDivided(by: .minute()), since: dayAgo)
        async let rhrWeek = average(.restingHeartRate, unit: .count().unitDivided(by: .minute()), from: weekAgo, to: dayAgo)
        async let hrvNow = latest(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), since: dayAgo)
        async let hrvWeek = average(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: weekAgo, to: dayAgo)
        async let ox = latest(.oxygenSaturation, unit: .percent(), since: now.addingTimeInterval(-2 * 86400))
        async let hrToday = average(.heartRate, unit: .count().unitDivided(by: .minute()), from: cal.startOfDay(for: now), to: now)
        async let w = recentWorkouts(since: weekAgo)
        async let src = wearableSources(since: weekAgo)
        restingHR = await rhrNow.map { Int($0.rounded()) }
        restingHRUsual = await rhrWeek.map { Int($0.rounded()) }
        hrv = await hrvNow.map { Int($0.rounded()) }
        hrvUsual = await hrvWeek.map { Int($0.rounded()) }
        spo2 = await ox.map { $0 * 100 }
        avgHRToday = await hrToday.map { Int($0.rounded()) }
        workouts = await w
        sources = await src
        await StepsModel.shared.refresh()
        sleepMinutes = StepsModel.shared.sleepLastNight
        lastSync = Date(); UserDefaults.hs.set(lastSync, forKey: Self.syncKey)
    }

    /// Android's walk advice from the ring's numbers: better / usual / off.
    var advice: String? {
        guard let r = restingHR, let ru = restingHRUsual else { return nil }
        var score = 0
        if r <= ru - 2 { score += 1 } else if r >= ru + 4 { score -= 1 }
        if let h = hrv, let hu = hrvUsual, hu > 0 {
            if Double(h) >= Double(hu) * 1.08 { score += 1 } else if Double(h) <= Double(hu) * 0.85 { score -= 1 }
        }
        if let s = sleepMinutes, s < 330 { score -= 1 }
        switch score {
        case 1...: return "Your heart numbers look better than usual. A normal or slightly longer walk is a good fit."
        case ..<0: return "Your heart numbers are off from your usual. An easy walk or extra rest is a good fit today."
        default: return "Your sleep and heart numbers look like your usual. A normal walk is a good fit."
        }
    }

    // MARK: Queries

    /// Every heart-rate sample between [from] and [to] as (epoch ms, bpm), oldest first, for a walk's heart-rate zones
    /// and Effort (WalkAnalyticsViews.swift). Empty when not connected or nothing was recorded. Read on demand; nothing
    /// is stored and nothing leaves the phone.
    func heartRateSamples(from: Date, to: Date) async -> [(ms: Int64, bpm: Int)] {
        guard on, available, to > from else { return [] }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let samples: [(ms: Int64, bpm: Int)] = await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: HKQuantityType(.heartRate), predicate: HKQuery.predicateForSamples(withStart: from, end: to),
                                  limit: 5000, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)]) { _, s, _ in
                let out = (s as? [HKQuantitySample] ?? []).map { (ms: Int64($0.startDate.timeIntervalSince1970 * 1000), bpm: Int($0.quantity.doubleValue(for: unit).rounded())) }
                cont.resume(returning: out)
            }
            health.execute(q)
        }
        let lo = Int64(from.timeIntervalSince1970 * 1000), hi = Int64(to.timeIntervalSince1970 * 1000)
        return samples.filter { $0.ms >= lo && $0.ms <= hi && (30...230).contains($0.bpm) }
    }

    private func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit, since: Date) async -> Double? {
        await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: since, end: Date()),
                                  limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, s, _ in
                cont.resume(returning: (s?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit))
            }
            health.execute(q)
        }
    }

    /// One average per local calendar date. Never store readings or carry one into another day.
    func restingWeek() async -> [String:Int] {
        guard on, available else { return [:] }
        let now = Date(), calendar = Calendar.current
        let midnight = calendar.startOfDay(for:now)
        guard let from = calendar.date(byAdding:.day,value:-6,to:midnight) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart:from,end:now,options:.strictStartDate)
        let readings: [(Date,Double)] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType:HKQuantityType(.restingHeartRate),predicate:predicate,limit:HKObjectQueryNoLimit,sortDescriptors:nil) { _, samples, _ in
                let unit = HKUnit.count().unitDivided(by:.minute())
                let pairs = (samples as? [HKQuantitySample] ?? []).map { ($0.startDate,$0.quantity.doubleValue(for:unit)) }
                continuation.resume(returning:pairs)
            }
            health.execute(query)
        }
        let groups = Dictionary(grouping: readings.filter { $0.1.isFinite && $0.1 > 0 }, by: { AppStore.dayKey($0.0) })
        return groups.mapValues { values in Int((values.reduce(0.0) { $0 + $1.1 } / Double(values.count)).rounded()) }
    }

    private func average(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> Double? {
        await withCheckedContinuation { cont in
            let q = HKStatisticsQuery(quantityType: HKQuantityType(id), quantitySamplePredicate: HKQuery.predicateForSamples(withStart: from, end: to),
                                      options: .discreteAverage) { _, r, _ in
                cont.resume(returning: r?.averageQuantity()?.doubleValue(for: unit))
            }
            health.execute(q)
        }
    }

    private func recentWorkouts(since: Date) async -> [Workout] {
        await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: .workoutType(), predicate: HKQuery.predicateForSamples(withStart: since, end: Date()),
                                  limit: 5, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, s, _ in
                let out = (s as? [HKWorkout] ?? []).map {
                    Workout(id: $0.uuid, name: Self.name($0.workoutActivityType), start: $0.startDate,
                            minutes: Int(($0.duration / 60).rounded()), source: $0.sourceRevision.source.name)
                }
                cont.resume(returning: out)
            }
            health.execute(q)
        }
    }

    /// The ring and watch apps writing heart or sleep data (the phone itself isn't listed).
    private func wearableSources(since: Date) async -> [String] {
        var names = Set<String>()
        for t in [HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate)] as [HKSampleType] + [HKCategoryType(.sleepAnalysis)] {
            let n: Set<String> = await withCheckedContinuation { cont in
                let q = HKSourceQuery(sampleType: t, samplePredicate: HKQuery.predicateForSamples(withStart: since, end: Date())) { _, s, _ in
                    cont.resume(returning: Set((s ?? []).filter { $0.bundleIdentifier != Bundle.main.bundleIdentifier }.map(\.name)))
                }
                health.execute(q)
            }
            names.formUnion(n)
        }
        return names.sorted()
    }

    private static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .walking: "Walk"; case .running: "Run"; case .cycling: "Ride"; case .hiking: "Hike"; case .swimming: "Swim"
        case .yoga: "Yoga"; case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength"
        case .highIntensityIntervalTraining: "HIIT"; case .pilates: "Pilates"; case .dance: "Dance"; case .elliptical: "Elliptical"
        case .rowing: "Rowing"; case .coreTraining: "Core"; case .flexibility: "Stretching"
        default: "Workout"
        }
    }
}

/// Profile › Rings & watches.
struct RingsWatchesView: View {
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var steps = StepsModel.shared
    @Environment(\.openURL) private var openURL
    @State private var confirmOff = false

    var body: some View { FirstUseConsentGate(area: .wearables) {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    T("Rings & watches").font(.hs(26)).foregroundStyle(HS.text)
                    ItalicAccent(text: "Your wearable, in HolySteps", size: 16)
                    if !wear.available {
                        GlassCard { T("Apple Health isn't available on this device.").font(.hs(14)).foregroundStyle(HS.textMuted) }
                    } else if !wear.on {
                        GlassCard {
                            VStack(alignment: .leading, spacing: 10) {
                                T("Connect your ring or watch").font(.hs(17, .semibold)).foregroundStyle(HS.text)
                                T("Oura, Apple Watch, Garmin, Samsung Galaxy Ring, Ultrahuman, Fitbit and others share their data with Apple Health on your iPhone. HolySteps reads it from there, with your permission.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                                T("First, in your ring or watch app, turn on sharing with Apple Health. Then allow HolySteps to read it.")
                                    .font(.hs(13)).foregroundStyle(HS.textSecondary)
                                GoldButton(title: "Connect with Apple Health") { Task { await wear.connect() } }
                                T("Rings & watches only reads. It never writes to Apple Health or changes your data there.").font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                        }
                    } else {
                        connected
                    }
                }
                .padding(20)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await wear.refresh(); await wear.askNewKindsIfNeeded() }
        .alert(tr("Disconnect your ring and watch?"), isPresented: $confirmOff) {
            Button(tr("Disconnect"), role: .destructive) { wear.disconnect() }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            T("HolySteps will stop reading from Apple Health and forget the last numbers it read. Steps already counted stay counted. To remove the permission too, go to Settings › Health › Data Access & Devices › HolySteps.")
        }
    } }

    private var connected: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(HS.ink(0x56B892))
                        T("Connected to Apple Health").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    }
                    if wear.sources.isEmpty {
                        T("No data yet. Check sharing with Apple Health is on in your ring or watch app.").font(.hs(13)).foregroundStyle(HS.textMuted)
                    } else {
                        D(tr("Data from") + " " + wear.sources.joined(separator: ", ")).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                    T("Steps from your ring or watch and your iPhone are counted once, never twice.").font(.hs(12)).foregroundStyle(HS.textMuted)
                    if let s = wear.lastSync {
                        D(tr("Updated") + " " + s.formatted(.relative(presentation: .named).locale(I18n.shared.locale))).font(.hs(11)).foregroundStyle(HS.textMuted)
                    }
                    HStack(spacing: 10) {
                        GoldButton(title: wear.loading ? "Updating…" : "Update now") { Task { await wear.refresh() } }
                        Button(tr("Disconnect")) { confirmOff = true }.font(.hs(14, .semibold)).foregroundStyle(HS.textMuted)
                    }
                }
            }
            healthDataReceipt
            WearableSummaryCard()
            if !wear.workouts.isEmpty {
                SectionHeader(title: "Recent workouts").padding(.horizontal, -20)
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        AppleHealthBadge()
                        ForEach(wear.workouts) { w in
                            HStack {
                                D(tr(w.name)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                Spacer()
                                D(tr("\(w.minutes) min") + " · " + w.start.formatted(.dateTime.weekday(.abbreviated).hour().minute().locale(I18n.shared.locale)))
                                    .font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                        }
                    }
                }
            }
            Button { openURL(URL(string: "x-apple-health://")!) } label: {
                T("Open Apple Health").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
            }
            NavigationLink { AppleHealthView() } label: {
                T("What HolySteps reads and writes in Apple Health").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
            }
            .buttonStyle(.plain)
        }
    }

    private var healthDataReceipt: some View {
        let receipt = HealthTruth.stepReceipt(health: steps.healthStepsToday,
                                              manual: steps.manual[AppStore.dayKey()] ?? 0,
                                              sources: steps.stepSources)
        return GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                T("How today's data was chosen").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T("MEASURED").font(.hs(10, .semibold)).tracking(1.1).foregroundStyle(HS.gold)
                D(receipt.title).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                D(receipt.detail).font(.hs(12)).foregroundStyle(HS.textSecondary)
                if let sleep = HealthTruth.sleepReceipt(minutes: steps.sleepLastNight, sources: steps.sleepSources) {
                    D(sleep).font(.hs(12)).foregroundStyle(HS.textSecondary)
                }
                T("Measured = read from a device · Reported by you = something you entered · Estimated = a suggestion, never a measurement.")
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
    }
}

/// "From your ring & watch": last night's sleep, resting heart rate and HRV against the usual, and the walk advice.
/// Shown on Fitness when connected; an invitation to connect otherwise.
struct WearableSummaryCard: View {
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var paywall = false
    var compact = false

    var body: some View {
        if wear.on && wear.hasData && !account.canUse(.wearableInsights) {
            Button { paywall = true } label: {
                GlassCard(padding: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "lock.fill").foregroundStyle(HS.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            T("From your ring & watch").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T(Feature.wearableInsights.lockMessage).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $paywall) { PlansView(feature: .wearableInsights) }
        } else if wear.on && wear.hasData {
            GlassCard {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        T("From your ring & watch").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        AppleHealthBadge()
                    }
                    // Android's tiles, two to a row: sleep, resting heart rate, HRV, blood oxygen, average heart rate today.
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], alignment: .leading, spacing: 10) {
                        if let s = wear.sleepMinutes { metric("\(s / 60)h \(s % 60)m", "Sleep", nil) }
                        if let r = wear.restingHR { metric("\(r)", "Resting heart rate", wear.restingHRUsual.map { tr("usual \($0)") }) }
                        if let h = wear.hrv { metric("\(h) ms", "HRV", wear.hrvUsual.map { tr("usual \($0)") }) }
                        if let o = wear.spo2 { metric(String(format: "%.0f%%", o), "Blood oxygen", nil) }
                        if let a = wear.avgHRToday { metric("\(a) bpm", "Average heart rate today", nil) }
                    }
                    if let a = wear.advice { T(a).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }
            }
        } else if !wear.on && compact && wear.available {
            NavigationLink { RingsWatchesView() } label: {
                GlassCard(padding: 14) {
                    HStack(spacing: 12) {
                        Image(systemName: "applewatch").font(.scaled(20)).foregroundStyle(HS.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            T("Connect your ring or watch").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                            T("Oura, Apple Watch, Garmin and more, through Apple Health.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                        Spacer()
                        D("›").font(.hs(22)).foregroundStyle(HS.gold)
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func metric(_ value: String, _ label: String, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            D(value).font(.hs(18, .semibold)).foregroundStyle(HS.text).lineLimit(1).minimumScaleFactor(0.7)
            T(label).font(.hs(11)).foregroundStyle(HS.textMuted).lineLimit(1).minimumScaleFactor(0.8)
            if let sub { D(sub).font(.hs(10)).foregroundStyle(HS.textMuted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.06)))
    }
}
