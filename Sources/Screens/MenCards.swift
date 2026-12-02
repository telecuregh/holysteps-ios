import SwiftUI

// Cards on Android's Men tab (MensHealthScreen.kt): About you (AboutYouScreen.kt), Headaches & migraines
// (HeadacheScreens.kt), Your body today (TogetherCards.kt), Readiness today and Quick log (BodyBasicsScreens.kt).

/// Android's AboutYouCard: the clearest thing HolySteps has learned, and one thing to try. Opens About you.
struct AboutYouCard: View {
    @EnvironmentObject var store: AppStore
    @State private var picture: (String, String?)?

    var body: some View {
        NavigationLink { AboutYouView().environmentObject(store) } label: {
            GlassCard {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        T("About you").font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        Spacer()
                        T("See all ›").font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    }
                    T(picture?.0 ?? "Putting your picture together…").font(.hs(15)).foregroundStyle(HS.text)
                        .multilineTextAlignment(.leading).padding(.top, 6)
                    if let tip = picture?.1 {
                        D(tr("Try this:") + " " + tr(tip)).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Open About you"))
        .task {
            let found = Learning.shared.settings.on ? WholeYou.findings(WholeYou.rows(store: store)) : []
            if let first = found.first {
                picture = ("The clearest pattern so far: " + first.title + ". " + first.detail, found.first { $0.lever }?.suggestion)
            } else {
                picture = ("Keep checking in, walking and praying. In a week or two HolySteps can show you what goes with your good days.", nil)
            }
        }
    }
}

/// Android's HeadacheEntryCard: how many headaches in the last 30 days; opens the headache diary.
struct HeadacheEntryCard: View {
    @State private var refresh = 0
    var body: some View {
        let entries = Headache.entries
        let monthStart = AppStore.dayKey(Date().addingTimeInterval(-29 * 86_400))
        let month = entries.filter { $0.date >= monthStart }.count
        let todayLogged = entries.contains { $0.date == AppStore.dayKey() }
        NavigationLink { HeadacheView() } label: {
            HStack(spacing: 10) {
                D("🧠").font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    T("Headaches & migraines").font(.hs(15, .bold)).foregroundStyle(HS.text)
                    T(todayLogged ? "Logged today · \(month) in the last 30 days"
                      : month > 0 ? "\(month) in the last 30 days · tap to log or see what sets them off"
                      : "Log one and HolySteps finds your triggers")
                        .font(.hs(12)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.leading)
                }
                Spacer()
                D("›").font(.hs(20)).foregroundStyle(HS.textMuted)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0x8B5CF6).opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityHint(tr("Open headaches"))
        .onAppear { refresh += 1 }
    }
}

/// Android's BodyTodayCard: last night's sleep, resting heart rate and HRV from the ring or watch, and what they mean today.
struct BodyTodayCard: View {
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var account = AccountStore.shared
    @State private var paywall = false

    var body: some View {
        if wear.on && (wear.sleepMinutes != nil || wear.restingHR != nil || wear.hrv != nil) {
            let unlocked = account.canUse(.wearableInsights)
            Button { if !unlocked { paywall = true } } label: {
                GlassCard(glow: HS.body) {
                    VStack(alignment: .leading, spacing: 4) {
                        T("⌚ Your body today").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        if !unlocked {
                            T("👑 Last night's sleep, your resting heart rate and what they mean for today come with the Fitness or Wellness plan.")
                                .font(.hs(12)).foregroundStyle(HS.textMuted).multilineTextAlignment(.leading)
                        } else {
                            T(easy ? "🌿 Your body may want an easier day" : better ? "💪 Your numbers look better than usual" : "🌤️ Your numbers look like your usual")
                                .font(.hs(13, .semibold)).foregroundStyle(easy ? HS.gold : HS.readable(0x3E6A4C, dark: 0x56B892))
                            D(parts.joined(separator: "  ·  ")).font(.hs(12)).foregroundStyle(HS.textMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $paywall) { PlansView(feature: .wearableInsights) }
        }
    }

    /// HealthLogic.readiness: short sleep, resting heart rate 5+ above usual, or HRV 15% under usual.
    private var easy: Bool {
        if let m = wear.sleepMinutes, m < 6 * 60 { return true }
        if let r = wear.restingHR, let u = wear.restingHRUsual, r >= u + 5 { return true }
        if let v = wear.hrv, let u = wear.hrvUsual, Double(v) < Double(u) * 0.85 { return true }
        return false
    }
    private var better: Bool {
        if let r = wear.restingHR, let u = wear.restingHRUsual, r <= u - 2 { return true }
        if let v = wear.hrv, let u = wear.hrvUsual, Double(v) > Double(u) * 1.1 { return true }
        return false
    }

    private var parts: [String] {
        var out: [String] = []
        if let m = wear.sleepMinutes { out.append("😴 \(m / 60)h \(m % 60)m " + tr("sleep")) }
        if let hr = wear.restingHR { out.append("❤️ \(hr) bpm " + tr("resting") + (wear.restingHRUsual.map { " (\(tr("usual")) \($0))" } ?? "")) }
        if let v = wear.hrv { out.append("〰️ HRV \(v)" + (wear.hrvUsual.map { " (\(tr("usual")) \($0))" } ?? "")) }
        return out
    }
}

/// Android's Readiness (BodyBasics.kt): one morning number from sleep, resting heart rate, yesterday's load,
/// last night's drinks and today's check-in, with the reasons and what to do.
enum Readiness {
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
    @AppStorage("stepGoal") private var goal = 8000
    @State private var open = false
    @State private var checkIn = false

    var body: some View {
        let r = Readiness.today(goal: goal)
        GlassCard {
            VStack(alignment: .leading, spacing: 6) {
                T("Readiness today").font(.hs(12, .bold)).foregroundStyle(HS.readable(0x3E6A4C, dark: 0x56B892))
                if let r {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            T(r.label).font(.hs(22, .bold)).foregroundStyle(HS.text)
                            T(r.advice).font(.hs(14)).foregroundStyle(HS.textSecondary)
                        }
                        Spacer(minLength: 12)
                        D("\(r.score)").font(.hs(34, .bold)).foregroundStyle(HS.readable(0x3E6A4C, dark: 0x56B892))
                    }
                    if !r.reasons.isEmpty {
                        Button { open.toggle() } label: { T(open ? "Hide why" : "Why ›").font(.hs(13, .semibold)).foregroundStyle(HS.faith) }
                            .buttonStyle(.plain).padding(.vertical, 6)
                        if open { ForEach(r.reasons, id: \.self) { D("• " + tr($0)).font(.hs(13)).foregroundStyle(HS.textSecondary) } }
                    }
                } else {
                    T("Check in, or connect a ring or watch, and you'll get a readiness number each morning.").font(.hs(14)).foregroundStyle(HS.textSecondary)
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
                stepper("Water", f[0], f[0] == 1 ? "glass (8 oz)" : "glasses (8 oz)") { body_.add(water: $0) }
                stepper("Protein", f[1], f[1] == 1 ? "palm-size serving" : "palm-size servings") { body_.add(protein: $0) }
                stepper("Drinks (alcohol)", h[0], "today") { body_.setHabit(0, h[0] + $0) }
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
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0xD9B49F).opacity(on ? 1 : 0.22), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
