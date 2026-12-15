import SwiftUI

/// Outcome-first paths through features HolySteps already has. They do not duplicate content or bypass access
/// rules: each step opens the real feature and the person explicitly marks the step complete.
struct OutcomeJourney: Identifiable, Hashable {
    struct Step: Identifiable, Hashable {
        let id, title, detail: String
        let target: Target
    }
    enum Target: String, Hashable {
        case morningLight, breathPace, sleep, devotional, prayerList, prayerWalk, bible
        case freedom, accountability, circles, cycleSetup, cycleLog, severity, trends
        case mensHealth, strengthLog, programs, bodyEnergy, postpartum, helpers, nightShift, baby
    }
    let id, emoji, title, outcome: String
    let days: Int
    let steps: [Step]
}

enum OutcomeJourneys {
    static let doneKey = "outcomeJourneyDoneV1"
    static let startedKey = "outcomeJourneyStartedV1"

    static let all: [OutcomeJourney] = [
        .init(id: "sleep_tonight", emoji: "🌙", title: "Better Sleep Tonight", outcome: "Build a calmer evening and make tonight easier.", days: 1, steps: [
            .init(id: "light", title: "Set your body clock", detail: "Use Morning Light to strengthen tonight's sleep signal.", target: .morningLight),
            .init(id: "breathe", title: "Slow your breathing", detail: "Measure your pace, then follow a slower rhythm.", target: .breathPace),
            .init(id: "bedtime", title: "Choose your bedtime tools", detail: "Open sleep sounds, stories and a bedtime reminder.", target: .sleep),
        ]),
        .init(id: "walk_with_god", emoji: "🙏", title: "Stronger Walk With God", outcome: "Turn Scripture, prayer and walking into a daily rhythm.", days: 7, steps: [
            .init(id: "devotional", title: "Begin with today's devotional", detail: "Read, reflect and pray with one focused passage.", target: .devotional),
            .init(id: "prayers", title: "Name what you are praying for", detail: "Keep people and needs in your private Prayer List.", target: .prayerList),
            .init(id: "walk", title: "Take a Prayer Walk", detail: "Move your body while guided prayer prompts keep you present.", target: .prayerWalk),
            .init(id: "bible", title: "Continue in Scripture", detail: "Read or listen to the chapter that meets you today.", target: .bible),
        ]),
        .init(id: "break_habit", emoji: "🛡️", title: "Break a Habit", outcome: "Prepare for urges, add support and recover without hiding.", days: 7, steps: [
            .init(id: "plan", title: "Build your private Freedom plan", detail: "Choose the habit, your reasons and the next right step.", target: .freedom),
            .init(id: "support", title: "Add a trusted person", detail: "Set up accountability before a difficult moment arrives.", target: .accountability),
            .init(id: "circle", title: "Add healthy accountability", detail: "Use a Habit Circle to keep showing up with support.", target: .circles),
        ]),
        .init(id: "understand_cycle", emoji: "🌸", title: "Understand My Cycle", outcome: "See dates, symptoms and patterns together without guesswork.", days: 30, steps: [
            .init(id: "overview", title: "Set up your cycle", detail: "Bring recent period history so predictions start with real dates.", target: .cycleSetup),
            .init(id: "log", title: "Log mood and tests", detail: "Capture a small daily signal instead of relying on memory.", target: .cycleLog),
            .init(id: "severity", title: "Track symptom severity", detail: "Rate pain and mood consistently for a clearer pattern.", target: .severity),
            .init(id: "trends", title: "Review the pattern", detail: "See how cycle, mood, sleep and energy move together.", target: .trends),
        ]),
        .init(id: "mens_strength", emoji: "💪", title: "Men's Strength and Wellness", outcome: "Combine training, recovery and age-aware checkups.", days: 28, steps: [
            .init(id: "health", title: "Check your men's wellness view", detail: "See age-aware checkups, energy and practical wellness guidance.", target: .mensHealth),
            .init(id: "strength", title: "Record your starting strength", detail: "Log sets and reps so improvement becomes visible.", target: .strengthLog),
            .init(id: "program", title: "Choose a workout program", detail: "Follow a structured plan that can adapt to readiness.", target: .programs),
            .init(id: "body", title: "Notice recovery signals", detail: "Track energy, pain and rest days before the next session.", target: .bodyEnergy),
        ]),
        .init(id: "new_parent", emoji: "🍼", title: "New Parent Support", outcome: "Share the load, protect rest and notice when help is needed.", days: 14, steps: [
            .init(id: "checkin", title: "Start with a parent check-in", detail: "Use postpartum support tools for how you are doing.", target: .postpartum),
            .init(id: "help", title: "Make the invisible work visible", detail: "Create a practical helper list for meals, chores and rest.", target: .helpers),
            .init(id: "nights", title: "Plan the night shift", detail: "Agree who is on duty so each adult gets protected sleep.", target: .nightShift),
            .init(id: "baby", title: "Track the baby's day", detail: "Keep feeds, sleep, diapers and growth in one private place.", target: .baby),
        ]),
        .init(id: "walk_pray_recover", emoji: "👣", title: "Walk, Pray and Recover", outcome: "Use one gentle loop for movement, prayer and recovery.", days: 7, steps: [
            .init(id: "readiness", title: "Check how your body feels", detail: "Let energy and pain guide how hard today should be.", target: .bodyEnergy),
            .init(id: "walk", title: "Take a Prayer Walk", detail: "Walk with guided prayer prompts and no pace pressure.", target: .prayerWalk),
            .init(id: "breathe", title: "Settle after the walk", detail: "Slow your breathing before you return to the day.", target: .breathPace),
            .init(id: "sleep", title: "Protect tonight's recovery", detail: "Choose a sound, story or reminder that supports rest.", target: .sleep),
        ]),
    ]

    static func values(_ raw: String) -> Set<String> { Set(raw.split(separator: ",").map(String.init)) }
    static func raw(_ values: Set<String>) -> String { values.sorted().joined(separator: ",") }
    static func key(_ journey: OutcomeJourney, _ step: OutcomeJourney.Step) -> String { "\(journey.id):\(step.id)" }
}

struct OutcomeJourneyView: View {
    let journey: OutcomeJourney
    @SealedStorage(OutcomeJourneys.doneKey) private var doneRaw = ""
    @SealedStorage(OutcomeJourneys.startedKey) private var startedRaw = ""

    private var done: Set<String> { OutcomeJourneys.values(doneRaw) }
    private var count: Int { journey.steps.filter { done.contains(OutcomeJourneys.key(journey, $0)) }.count }

    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    D(journey.emoji).font(.scaled(36))
                    T(journey.title).font(.hs(26, .bold)).foregroundStyle(HS.text)
                    T(journey.outcome).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    D(tr("{0} of {1} steps · {2}-day path").replacingOccurrences(of: "{0}", with: "\(count)")
                        .replacingOccurrences(of: "{1}", with: "\(journey.steps.count)")
                        .replacingOccurrences(of: "{2}", with: "\(journey.days)"))
                        .font(.hs(13, .semibold)).foregroundStyle(HS.gold)
                    ProgressView(value: Double(count), total: Double(journey.steps.count)).tint(HS.gold)

                    ForEach(Array(journey.steps.enumerated()), id: \.element.id) { index, step in
                        stepCard(index: index, step: step)
                    }
                    if count == journey.steps.count {
                        T("Journey complete. Keep using the tools that helped most.")
                            .font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16).fill(HS.body.opacity(0.12)))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.body.opacity(0.5)))
                    }
                    T("Journey progress is saved on this iPhone. Each tool keeps its own records and plan access.")
                        .font(.hs(11)).foregroundStyle(HS.textSubtle).padding(.vertical, 8)
                    Spacer().frame(height: 80)
                }
                .padding(20)
            }
        }
        .navigationTitle(D(tr("Journey")))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { markStarted() }
    }

    private func stepCard(index: Int, step: OutcomeJourney.Step) -> some View {
        let key = OutcomeJourneys.key(journey, step)
        let complete = done.contains(key)
        return GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    D(complete ? "✓" : "\(index + 1)").font(.hs(12, .bold)).foregroundStyle(complete ? Color.white : HS.text)
                        .frame(width: 30, height: 30).background(Circle().fill(complete ? HS.body : HS.overlay(0.08)))
                    VStack(alignment: .leading, spacing: 3) {
                        T(step.title).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                        T(step.detail).font(.hs(13)).foregroundStyle(HS.textMuted)
                    }
                }
                HStack(spacing: 10) {
                    NavigationLink { destination(step.target) } label: {
                        T(complete ? "Open again" : "Open feature").font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                            .frame(maxWidth: .infinity, minHeight: 44).background(GoldSatin(shape: RoundedRectangle(cornerRadius: 12)))
                    }
                    .simultaneousGesture(TapGesture().onEnded { markStarted() })
                    Button { toggle(key) } label: {
                        T(complete ? "Undo" : "Mark done").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(HS.overlay(0.18)))
                    }
                }
            }
        }
    }

    @ViewBuilder private func destination(_ target: OutcomeJourney.Target) -> some View {
        switch target {
        case .morningLight: MorningLightView()
        case .breathPace: BreathPaceView()
        case .sleep: SleepView()
        case .devotional: DevotionalView()
        case .prayerList: PrayerListView()
        case .prayerWalk: PrayerWalkView()
        case .bible: BibleReaderView()
        case .freedom: FreedomView()
        case .accountability: AccountabilityPartnerView()
        case .circles: CirclesView()
        case .cycleSetup: CycleLockGate { BringDataView() }
        case .cycleLog: CycleLockGate { CycleMoodTestsView() }
        case .severity: CycleLockGate { SeverityView() }
        case .trends: TrendsView()
        case .mensHealth: MensWellnessView()
        case .strengthLog: StrengthLogView()
        case .programs: ProgramsView()
        case .bodyEnergy: Gated(feature: .bodyEnergy, legacyKey: "body") { BodyEnergyView() }
        case .postpartum: PostpartumView()
        case .helpers: HelpListView()
        case .nightShift: NightShiftView()
        case .baby: Gated(feature: .babyTracker, legacyKey: "baby") { BabyView() }
        }
    }

    private func markStarted() {
        var values = OutcomeJourneys.values(startedRaw)
        values.insert(journey.id)
        startedRaw = OutcomeJourneys.raw(values)
    }

    private func toggle(_ key: String) {
        markStarted()
        var values = done
        if values.contains(key) { values.remove(key) } else { values.insert(key) }
        doneRaw = OutcomeJourneys.raw(values)
    }
}
