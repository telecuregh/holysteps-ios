import SwiftUI

// Android's CoachScreen (CoachScreens.kt, the "coach" route): Today's plan behind the Fitness tab's coach card.

enum CoachToday {
    /// Minutes of a workout finished today, or nil.
    @MainActor static func doneMinutes() -> Int? {
        guard let s = CoachLog.shared.sessions[AppStore.dayKey()]?.last else { return CoachLog.shared.workedOutToday ? 0 : nil }
        return Int(s.split(separator: ":").last ?? "") ?? 0
    }

    static func kindEmoji(_ kind: String) -> String {
        ["HIIT": "🔥", "STRENGTH": "💪", "CARDIO": "🏃", "CORE": "🎯", "YOGA": "🧘", "MOBILITY": "🤸", "BALANCE": "⚖️", "WALK": "🚶", "RESTORE": "🌙"][kind] ?? "🏃"
    }

    static func zoneEmoji(_ z: EnergyZone) -> String { switch z { case .recover: "🛌"; case .low: "🌙"; case .steady: "🌤️"; case .high: "⚡" } }

    /// Android's rhythmLabel: the rhythm's name alone, saying when the check-in eased or lifted the day.
    @MainActor static func rhythmLabel(store: AppStore, zone: EnergyZone) -> String {
        let (base, reason) = Rhythm(store: store).zone
        var label = reason
        for sep in [":", " —", ", "] { if let r = label.range(of: sep) { label = String(label[..<r.lowerBound]) } }
        if zone.rawValue < base.rawValue { return label + ", eased for how you feel today" }
        if zone.rawValue > base.rawValue { return label + ", lifted for how you feel today" }
        return label
    }

    private static let wordKey = "coachWordDate"
    static var wordDoneToday: Bool { UserDefaults.standard.string(forKey: wordKey) == AppStore.dayKey() }
    /// Takes back today's Amen/Done.
    static func unmarkWord() { if wordDoneToday { UserDefaults.standard.removeObject(forKey: wordKey) } }

    static func markWord() {
        guard !wordDoneToday else { return }
        UserDefaults.standard.set(AppStore.dayKey(), forKey: wordKey)
        Points.award(5)
    }

    /// Android's pickJourney, from the Sanctuary sessions on this phone: the time of day, a workout done, a worried
    /// check-in and the day's energy.
    @MainActor static func journeyId(_ zone: EnergyZone) -> String {
        let h = Calendar.current.component(.hour, from: Date())
        let c = CheckInStore.shared.today
        let anxious = c.map { $0.peace <= 2 || $0.mood <= 2 } ?? false
        let seed = Int(Date().timeIntervalSince1970 / 86_400)
        if h >= 21 || h < 4 { return seed % 2 == 0 ? "sleep_peace" : "psalm23_sleep" }
        if CoachLog.shared.workedOutToday { return "gratitude_practice" }
        if h < 11 { return anxious ? "anxiety_anchor" : zone == .high || zone == .steady ? "morning_awakening" : "new_day_new_mercy" }
        if h < 17 { return anxious ? "anxiety_anchor" : "midday_reset" }
        return zone.rawValue <= EnergyZone.low.rawValue ? "evening_surrender" : "prayer_of_examen"
    }

    /// Below Full, a plain guided session in place of a prayer journey (Faith in Fitness): the cool-down after a
    /// workout, "Thank Your Body" in the evening, "Keep Going" the rest of the day (sanctuary.json's Wellness sessions).
    @MainActor static func neutralJourneyId() -> String {
        if CoachLog.shared.workedOutToday { return "w_cooldown" }
        let h = Calendar.current.component(.hour, from: Date())
        return h >= 17 || h < 4 ? "w_post_workout_thanks" : "w_post_workout_keep_going"
    }

    @MainActor static func journey(_ zone: EnergyZone, faith: Bool = FitnessFaith.faithFull) -> (title: String, sub: String, session: AudioPrayerSession?) {
        let s = faith ? (audioPrayerSessions.first { $0.id == journeyId(zone) } ?? audioPrayerSessions.first)
                      : audioPrayerSessions.first { $0.id == neutralJourneyId() }
        return (s?.title ?? (faith ? "Audio Sanctuary" : "Guided audio"), s.map { "\($0.durationLabel) · \(tr($0.category))" } ?? "", s)
    }
}

/// Android's ZoneChip: the energy zone's emoji and name on a small pill.
struct ZoneChip: View {
    let zone: EnergyZone
    var body: some View {
        HStack(spacing: 4) {
            D(CoachToday.zoneEmoji(zone)).font(.scaled(12))
            T(zone.label).font(.hs(11, .bold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(HS.isLight ? Color(hex: 0x8A6330).opacity(0.92) : Color.white.opacity(0.14)))
    }
}

/// The coach card's picture: the trainer (Coach Kojo for men, Coach Amara for everyone else) doing today's first
/// move, over deep bronze and navy, with a scrim so the words on it stay readable.
struct CoachHero: View {
    let routine: GuidedRoutine?
    let zone: EnergyZone
    var body: some View {
        let first = routine?.steps.first { !$0.rest && $0.seconds >= 30 && !$0.name.lowercased().contains("march") } ?? routine?.steps.first
        ZStack(alignment: .trailing) {
            // Deep bronze into the navy page: gold is the one accent, whatever the zone.
            LinearGradient(colors: [Color(hex: 0x5A4726), Color(hex: 0x11151F)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let key = first?.trainerKey {
                TrainerThumb(key: key).frame(width: 170).clipped()
                    .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .leading, endPoint: .trailing))
            } else if let r = routine {
                Image(systemName: r.symbol).font(.scaled(64, weight: .light)).foregroundStyle(.white.opacity(0.35)).padding(.trailing, 28)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// Android's CoachScreen: Today's plan, why, the workout (with a gentler or stronger swap), every workout, today's
/// word, a listen, what to eat and a note from the coach.
struct CoachTodayView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var checkIns = CheckInStore.shared
    @ObservedObject private var log = CoachLog.shared
    @ObservedObject private var media = TrainerMedia.shared
    @ObservedObject private var coach = AdaptiveCoachModel.shared
    @State private var choiceId: String?
    @State private var playing: GuidedRoutine?
    @State private var showCheckIn = false
    @State private var walk = false
    @State private var library = false
    @State private var listen: AudioPrayerSession?
    @State private var amen = CoachToday.wordDoneToday

    var body: some View {
        let plan = Coach.plan(store: store)
        let faith = FitnessFaith.faithFull   // the coach plan lives in Fitness: Faith in Fitness decides its word
        let options = [plan.routine, plan.gentler, plan.stronger].compactMap { $0 }
        let routine = options.first { $0.id == choiceId } ?? plan.routine
        let zoneColor = Color(hex: plan.zone.colorHex)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    CoachHero(routine: routine, zone: plan.zone).frame(height: 250)
                    VStack(alignment: .leading, spacing: 6) {
                        ZoneChip(zone: plan.zone)
                        T("Today's plan").font(.hs(26, .bold)).foregroundStyle(.white)
                        D(tr(CoachToday.rhythmLabel(store: store, zone: plan.zone))).font(.hs(13)).foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: 280, alignment: .leading).padding(20)
                }
                .clipped()
                VStack(alignment: .leading, spacing: 12) {
                    T(faith ? plan.zone.headline : headlineWellness(plan.zone)).font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.top, 14)
                    card {
                        T("Why this plan").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        ForEach(plan.reasons, id: \.self) { r in
                            HStack(alignment: .top, spacing: 8) {
                                D("•").font(.hs(14, .bold)).foregroundStyle(HS.readable(plan.zone.colorHex))
                                T(r).font(.hs(13)).foregroundStyle(HS.textSecondary)
                            }
                        }
                        if plan.needsCheckIn { GoldButton(title: "Check in to personalize") { showCheckIn = true }.padding(.top, 4) }
                    }
                    label("🏃 Move")
                    if let r = routine { moveCard(r, plan: plan, zoneColor: zoneColor) }
                    label("📚 All workouts")
                    Button { library = true } label: {
                        card {
                            HStack {
                                T("Every workout, filtered by where you are").font(.hs(13)).foregroundStyle(HS.textSecondary)
                                Spacer()
                                D("›").font(.hs(18)).foregroundStyle(HS.peach)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    if let d = plan.devotional {
                        label(faith ? "📖 Today's word" : "💭 Today's reflection")
                        card {
                            T(d.theme).font(.hs(13, .bold)).foregroundStyle(HS.faith)
                            D("“" + tr(d.verse) + "”").font(.hs(16)).foregroundStyle(HS.text).padding(.top, 4)
                            if faith { D("— \(d.reference) (WEB)").font(.hs(12)).foregroundStyle(HS.textMuted) }
                            T(d.reflection).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 6)
                            D(faith ? "🙏 " + tr(d.prayer) : "🌱 " + tr("Try this:") + " " + tr(d.prayer)).font(.hs(13)).foregroundStyle(HS.text)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(HS.goldButton.opacity(0.12))).padding(.top, 6)
                            if amen {
                                HStack {
                                    T(faith ? "✅ Amen — received today" : "✅ Done for today").font(.hs(13, .bold)).foregroundStyle(HS.goldText)
                                    Spacer()
                                    Button { CoachToday.unmarkWord(); amen = false } label: { T("Undo").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                                        .buttonStyle(.plain)
                                }
                                .padding(.top, 6)
                            } else {
                                Button { CoachToday.markWord(); amen = true } label: {
                                    T(faith ? "Amen" : "Done · +5 pts").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                        .padding(.horizontal, 16).padding(.vertical, 9)
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.25), lineWidth: 1))
                                }
                                .buttonStyle(.plain).padding(.top, 6)
                            }
                        }
                    }
                    let j = CoachToday.journey(plan.zone)
                    if let s = j.session {
                        label("🎧 Listen")
                        Button { listen = s } label: {
                            ZStack(alignment: .bottomLeading) {
                                LinearGradient(colors: [Color(hex: 0x11151F), Color(hex: 0x5A4726)], startPoint: .bottomLeading, endPoint: .topTrailing)
                                VStack(alignment: .leading, spacing: 2) {
                                    T(j.title).font(.hs(16, .bold)).foregroundStyle(.white)
                                    D(j.sub).font(.hs(12)).foregroundStyle(.white.opacity(0.85)).lineLimit(2)
                                }
                                .padding(14)
                                GoldPlayBadge(size: 44)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 14)
                            }
                            .frame(height: 120).clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain).accessibilityLabel(D(tr("Play") + " " + tr(j.title)))
                    }
                    label("🥗 Nourish")
                    card { T(plan.nourish).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                    label("💬 From your coach")
                    card {
                        if coach.loading && coach.note.isEmpty {
                            HStack(spacing: 10) { ProgressView(); T("Writing today's note…").font(.hs(13)).foregroundStyle(HS.textMuted) }
                        } else if !coach.note.isEmpty {
                            T(coach.note).font(.hs(14)).foregroundStyle(HS.text)
                        } else {
                            T("Your coach note appears here once you're online.").font(.hs(13)).foregroundStyle(HS.textMuted)
                        }
                    }
                    T("This plan is general wellness guidance, not medical advice. Stop if anything hurts, and talk to your doctor about what's right for your body.")
                        .font(.hs(11)).foregroundStyle(HS.textMuted).padding(.bottom, 36)
                }
                .padding(.horizontal, 20)
            }
        }
        .background(HSBackground())
        .ignoresSafeArea(edges: .top)
        .hsBackButton()
        .sheet(isPresented: $showCheckIn) { CheckInSheet() }
        .fullScreenCover(item: $playing) { RoutinePlayerView(routine: $0) }
        .fullScreenCover(item: $listen) { s in
            ZStack {
                HSBackground()
                AudioPlayerView(session: s, isCompleted: false, onComplete: { ActivityLog.shared.add(.prayerAudio) }, onClose: { listen = nil })
            }
        }
        .navigationDestination(isPresented: $walk) { WalkSetupView() }
        .navigationDestination(isPresented: $library) { WorkoutLibraryView() }
        .task { await media.refresh(); await coach.refresh(store: store) }
    }

    private func headlineWellness(_ z: EnergyZone) -> String {
        switch z {
        case .low: "Go gentle today — restorative movement and calming breath."
        case .high: "High-energy day — go bold with your body and your goals."
        default: z.headline
        }
    }

    @ViewBuilder private func moveCard(_ r: GuidedRoutine, plan: Coach.Plan, zoneColor: Color) -> some View {
        let done = log.days[AppStore.dayKey()] == r.kind
        let first = r.steps.first { !$0.rest && $0.seconds >= 30 && !$0.name.lowercased().contains("march") } ?? r.steps.first
        VStack(alignment: .leading, spacing: 0) {
            if let key = first?.trainerKey {
                TrainerThumb(key: key).frame(height: 170).frame(maxWidth: .infinity).clipped()
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        T(r.title).font(.hs(18, .bold)).foregroundStyle(HS.text)
                        D("\(CoachToday.kindEmoji(r.kind)) \(tr(r.kindLabel)) · \(r.minutes) min · \(tr(venueLabel(r.venue)))").font(.hs(12)).foregroundStyle(HS.textMuted)
                    }
                    Spacer()
                    if done { T("✅ Done").font(.hs(13, .bold)).foregroundStyle(HS.goldText) }
                }
                if let clip = media.clip(r.id) { TrainerCard(clip: clip).padding(.top, 4) }
                T(r.summary).font(.hs(13)).foregroundStyle(HS.textSecondary)
                T("Equipment: \(r.equipment)").font(.hs(11)).foregroundStyle(HS.textMuted)
                if !r.caution.isEmpty {
                    D("⚠️ " + tr(r.caution)).font(.hs(12)).foregroundStyle(HS.gold)
                }
                Button {
                    if r.externalRoute != nil { walk = true } else { playing = r }
                } label: {
                    T(done ? "Do it again" : r.externalRoute != nil ? "Start walk" : "Start guided workout").font(.hs(15, .bold)).foregroundStyle(HS.onGold)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                }
                .buttonStyle(.plain).padding(.top, 6)
                let swaps = swapOptions(plan, current: r)
                if !swaps.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(swaps.enumerated()), id: \.offset) { _, pair in
                            let o = pair.1
                            Button { choiceId = o.id == plan.routine?.id ? nil : o.id } label: {
                                VStack(spacing: 1) {
                                    T(pair.0).font(.hs(12, .semibold)).foregroundStyle(HS.text)
                                    D("\(tr(o.title)) · \(o.minutes)m").font(.hs(10)).foregroundStyle(HS.textMuted).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity).padding(.vertical, 8).padding(.horizontal, 6)
                                .background(RoundedRectangle(cornerRadius: 12).fill(HS.overlay(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.1), lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(14)
        }
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func swapOptions(_ plan: Coach.Plan, current r: GuidedRoutine) -> [(String, GuidedRoutine)] {
        var out: [(String, GuidedRoutine)] = []
        if let g = plan.gentler { out.append(("🌙 Gentler", g)) }
        if let s = plan.stronger { out.append(("⚡ Stronger", s)) }
        if choiceId != nil, let p = plan.routine { out.append(("↺ Coach's pick", p)) }
        return out.filter { $0.1.id != r.id }
    }

    private func venueLabel(_ v: String) -> String {
        switch v { case "INDOOR": "🏠 Indoors"; case "OUTDOOR": "🌳 Outdoors"; default: "🏠 Anywhere" }
    }

    private func label(_ s: String) -> some View {
        T(s).font(.hs(15, .bold)).foregroundStyle(HS.text).padding(.top, 4)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.overlay(0.07), lineWidth: 1))
    }
}
