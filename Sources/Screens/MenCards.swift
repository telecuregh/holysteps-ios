import SwiftUI

// Cards on Android's Men tab (MensHealthScreen.kt): Readiness today and Quick log (BodyBasicsScreens.kt). About you,
// Headaches, Your body today and the word for today are the shared cards in CycleCards.swift and Core/ComfortWords.swift.

/// Android's ComfortWords.forFitness and forWellness (the men's tab), next to the shared ComfortWords.
extension ComfortWords {
    static var epochDay: Int { Int(floor(Date().timeIntervalSince1970 / 86_400)) }

    /// A night under 6 hours on the ring, watch or Apple Health.
    @MainActor private static var shortNight: Bool { (StepsModel.shared.sleepLastNight ?? WearableModel.shared.sleepMinutes ?? Int.max) < 6 * 60 }
    @MainActor private static var lowMood: Bool { (CheckInStore.shared.today?.mood ?? 5) <= 2 }

    /// For the Fitness tab: the Sabbath, a short night, or the kind of day the coach planned.
    @MainActor static func forFitness(zone: EnergyZone, sabbath: Bool) -> ComfortMoment {
        if sabbath { return .sabbath }
        if shortNight { return .shortSleep }
        switch zone {
        case .recover, .low: return .tired
        case .high: return .strongDay
        case .steady: return .steadyDay
        }
    }

    /// For the men's tab.
    @MainActor static func forMen(_ phase: MensPhase) -> ComfortMoment {
        if shortNight { return .shortSleep }
        if lowMood { return .lowMood }
        switch phase {
        case .peak: return .menPeak
        case .build: return .menBuild
        case .rest: return .menRest
        case .reset: return .menReset
        }
    }
}

/// Android's Readiness (BodyBasics.kt): one morning word from sleep, resting heart rate, yesterday's load,
/// last night's drinks and today's check-in, with the reasons and what to do.
enum Readiness {
    /// `score` only picks one of the four bands and is never shown, sent or stored: readiness is a word, never a number
    /// (patent guardrail P4, audit report 11 §3.1). No heart-rate effort score, no sleep-need or time-in-bed target, no cycle.
    struct Result { let score: Int; let label, advice: String; let reasons: [String] }

    @MainActor static func today(goal: Int) -> Result? {
        let wear = WearableModel.shared, steps = StepsModel.shared
        let c = CheckInStore.shared.today
        let yday = AppStore.dayKey(Date().addingTimeInterval(-86_400))
        var reasons: [String] = []
        var s = 70.0
        var known = 0
        if let m = steps.sleepLastNight ?? wear.sleepMinutes, (60...960).contains(m) {
            known += 1
            let h = Double(m) / 60
            s += h >= 7.5 ? 15 : h >= 6.5 ? 5 : h >= 5.5 ? -10 : -25
            reasons.append("You slept \(m / 60)h \(m % 60)m" + (h >= 7.5 ? ", a full night." : h >= 6.5 ? "." : ", less than you need."))
        } else if let rated = c?.sleep, !rated.isEmpty {
            known += 1
            switch rated {
            case "great": s += 10; reasons.append("You said you slept well.")
            case "poor": s -= 20; reasons.append("You said you slept poorly.")
            default: reasons.append("You said you slept okay.")
            }
        }
        if let r = wear.restingHR, let b = wear.restingHRUsual, b > 0 {
            known += 1
            let d = r - b
            if d >= 6 { s -= 20; reasons.append("Your resting heart rate is \(d) bpm above your normal, a sign your body is under strain.") }
            else if d >= 3 { s -= 10; reasons.append("Your resting heart rate is \(d) bpm above your normal.") }
            else if d <= -2 { s += 5; reasons.append("Your resting heart rate is below your normal: well recovered.") }
        }
        let stepsY = steps.stepsByDay[yday]
        let worked = CoachLog.shared.days[yday] != nil
        let liftSets = LiftStore.shared.lifts.filter { $0.date == yday }.reduce(0) { $0 + $1.sets.count }
        if stepsY != nil || worked || liftSets > 0 {
            known += 1
            let big = (stepsY != nil && goal > 0 && Double(stepsY!) >= Double(goal) * 1.5) || (worked && liftSets >= 12)
            let rest = stepsY != nil && goal > 0 && Double(stepsY!) < Double(goal) * 0.5 && !worked && liftSets == 0
            if big { s -= 10; reasons.append("Yesterday was a big day for your body.") }
            else if rest { s += 5; reasons.append("Yesterday was a rest day.") }
        }
        let drinks = BodyStore.shared.habits[yday]?.first ?? 0
        if drinks >= 2 { s -= 10; reasons.append("You had \(drinks) drinks last night, which lowers sleep quality.") }
        else if drinks == 1 { s -= 3 }
        if let e = c?.energy, (1...5).contains(e) {
            known += 1
            if e >= 4 { s += 5; reasons.append("You said your energy is good.") }
            else if e <= 2 { s -= 10; reasons.append("You said your energy is low.") }
        }
        guard known > 0 else { return nil }
        let score = min(100, max(0, Int(s.rounded())))
        let (label, advice): (String, String) =
            score >= 80 ? ("Ready to push", "A good day for your hardest workout or a longer walk.")
            : score >= 60 ? ("Steady", "A normal day: your usual workout is fine.")
            : score >= 40 ? ("Go easy", "Keep it light today: a walk or stretching, not a hard session, and an earlier night.")
            : ("Rest and recover", "Your body needs rest. Take a gentle walk at most, drink water, and protect your sleep tonight.")
        return Result(score: score, label: label, advice: advice, reasons: reasons)
    }
}

/// Android's ReadinessCard.
struct ReadinessCard: View {
    @ObservedObject private var checkIns = CheckInStore.shared
    @SealedStorage("stepGoal") private var goal = 8000
    @State private var open = false
    @State private var checkIn = false

    var body: some View {
        let r = Readiness.today(goal: goal)
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Readiness today").font(.hs(12, .bold)).foregroundStyle(HS.goldText)
                if let r {
                    // A word and advice only, never a number (patent guardrail P4: no numeric readiness or recovery score).
                    VStack(alignment: .leading, spacing: 2) {
                        if HS.mode == .dark {
                            ZStack(alignment:.bottom) {
                                Circle().trim(from:0.5,to:1)
                                    .stroke(LinearGradient(colors:[HS.gold,Color(hex:0x6FE5B1)],startPoint:.leading,endPoint:.trailing),style:StrokeStyle(lineWidth:12,dash:[4,3]))
                                    .frame(width:210,height:210).frame(height:105,alignment:.top).accessibilityHidden(true)
                                T(r.label).font(.system(size:23,weight:.medium,design:.serif))
                                    .multilineTextAlignment(.center).frame(maxWidth:160).foregroundStyle(HS.text)
                            }.frame(maxWidth:.infinity).padding(.vertical,12)
                        } else { T(r.label).font(.hs(22,.bold)).foregroundStyle(HS.text) }
                        T(r.advice).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    if !r.reasons.isEmpty {
                        Button { open.toggle() } label: { T(open ? "Hide why" : "Why ›").font(.hs(13, .semibold)).foregroundStyle(HS.faith) }
                            .buttonStyle(.plain).padding(.vertical, 6)
                        if open { ForEach(r.reasons, id: \.self) { D("• " + tr($0)).font(.hs(13)).foregroundStyle(HS.textSecondary) } }
                    }
                } else {
                    T("Check in, or connect a ring or watch, and each morning you'll see how ready your body is.").font(.hs(14)).foregroundStyle(HS.textSecondary)
                    GoldButton(title: "Check in") { checkIn = true }.padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $checkIn) { CheckInSheet() }
    }
}

/// Android's QuickLogCard: water, protein and tonight's habits in a few taps.
struct QuickLogCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var body_ = BodyStore.shared

    var body: some View {
        let f = body_.today, h = body_.habitsToday
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    T("Quick log").font(.hs(12, .bold)).foregroundStyle(HS.faith)
                    Spacer()
                    NavigationLink { BodyBasicsView(part: .food).environmentObject(store) } label: {
                        T("Meals ›").font(.hs(13, .semibold)).foregroundStyle(HS.faith).padding(8)
                    }
                    .buttonStyle(.plain)
                }
                stepper("Water", f[0], tr("of {0} glasses (8 oz)").replacingOccurrences(of: "{0}", with: "\(DrinkLimits.waterGoal(male: true, pregnant: false))")) { body_.add(water: $0) }
                stepper("Protein", f[1], f[1] == 1 ? "palm-size serving" : "palm-size servings") { body_.add(protein: $0) }
                stepper("Drinks (alcohol)", h[0], "today") { body_.setHabit(0, h[0] + $0) }
                if let w = DrinkLimits.warning(perDay: DrinkLimits.lastWeek(body_.habits), male: true) {
                    T(w).font(.hs(11)).foregroundStyle(Color(hex: 0xF59E0B)).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    chip("Late caffeine", h.count > 1 && h[1] == 1) { body_.setHabit(1, h[1] == 1 ? 0 : 1) }
                    chip("Late screens", h.count > 2 && h[2] == 1) { body_.setHabit(2, h[2] == 1 ? 0 : 1) }
                }
                .padding(.top, 2)
            }
        }
    }

    private func stepper(_ label: String, _ v: Int, _ unit: String, _ change: @escaping (Int) -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                T(label).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                D("\(v) " + tr(unit)).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer()
            Button { change(-1) } label: { Image(systemName: "minus").frame(width: 36, height: 36).background(Circle().fill(HS.overlay(0.06))) }
                .accessibilityLabel(D(tr("Less") + " " + tr(label)))
            Button { change(1) } label: { Image(systemName: "plus").frame(width: 36, height: 36).background(Circle().fill(HS.goldButton.opacity(0.25))) }
                .accessibilityLabel(D(tr("More") + " " + tr(label)))
        }
        .buttonStyle(.plain).foregroundStyle(HS.text)
    }

    private func chip(_ label: String, _ on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            D((on ? "✓ " : "") + tr(label)).font(.hs(12, .semibold)).foregroundStyle(on ? HS.text : HS.textSecondary)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(on ? HS.goldButton.opacity(0.22) : HS.cardFill))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(HS.goldEdge.opacity(on ? 1 : 0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
