import SwiftUI

/// One deterministic, on-device interpretation of today's body, mind and faith/peace signals.
/// It never diagnoses, invents a feeling, or treats correlation as cause.
enum DailyTruth {
    enum Tone: Equatable { case needsContext, heavy, recovery, lowEnergy, momentum, steady }
    enum Action: Hashable { case checkIn, calm, walk, pray, morningLight, journal }

    struct Input {
        var steps = 0
        var stepGoal = 8_000
        var hasTrustedSteps = false
        var sleepMinutes: Int?
        var sleepRating = ""
        var mood: Int?
        var energy: Int?
        var peace: Int?
        var faith = true
        var practiceDone = false
        var workedOut = false
        var morningLight = false
        var calmRmssd: Int?
        var heartAvailable = false
        var heartOffUsual = false
        var heartBetterUsual = false
    }

    struct Result {
        let tone: Tone
        let headline, body, mind, spirit: String
        let actionTitle, actionDetail: String
        let action: Action
        let evidenceCount: Int
        let confidence: String
    }

    static func build(_ i: Input) -> Result {
        let hasCheckIn = i.mood != nil && i.energy != nil && i.peace != nil
        let shortSleep = i.sleepMinutes.map { $0 > 0 && $0 < 360 } == true || i.sleepRating == "poor"
        let heavy = hasCheckIn && (i.mood! <= 2 || i.peace! <= 2)
        let lowEnergy = i.energy.map { $0 <= 2 } == true
        let momentum = i.energy.map { $0 >= 4 } == true && (i.steps >= i.stepGoal / 2 || i.workedOut)

        let tone: Tone = heavy ? .heavy : ((shortSleep || i.heartOffUsual) ? .recovery :
            (lowEnergy ? .lowEnergy : (momentum ? .momentum : (!hasCheckIn ? .needsContext : .steady))))
        let headline: String = switch tone {
        case .heavy: "Your day looks heavy. Be gentle with yourself."
        case .recovery: "Your body is asking for a gentler day."
        case .lowEnergy: "Your energy is low. Small steps count today."
        case .momentum: "You have useful momentum today."
        case .needsContext: "HolySteps knows part of your day, not how it feels yet."
        case .steady: "Your day looks steady."
        }

        var body: [String] = []
        if let sleep = i.sleepMinutes, sleep > 0 {
            body.append(shortSleep
                ? "Last night was short: \(minutes(sleep)) of sleep. A gentler pace makes sense today."
                : "You slept \(minutes(sleep)) last night. That is useful context for today's pace.")
        } else {
            switch i.sleepRating {
            case "great": body.append("You reported sleeping well last night.")
            case "okay": body.append("You reported that last night's sleep was okay.")
            case "poor": body.append("You reported poor sleep last night.")
            default: body.append("No sleep information is available yet, so HolySteps will not guess how rested you are.")
            }
        }
        if i.hasTrustedSteps {
            body.append("You have moved \(i.steps.formatted()) steps today. HolySteps uses one trusted total, not phone and wearable totals added together.")
        } else {
            body.append("No trusted step count has arrived yet today.")
        }
        if i.heartOffUsual { body.append("Your connected heart signals are off your usual, which supports taking today easier.") }
        else if i.heartBetterUsual { body.append("Your connected heart signals look better than your usual today.") }
        else if i.heartAvailable { body.append("Your connected heart signals look close to your usual today.") }

        var mind: [String] = []
        if hasCheckIn {
            mind.append("You described your mood as \(word(i.mood!)), energy as \(word(i.energy!)), and peace as \(word(i.peace!)).")
        } else {
            mind.append("You have not checked in yet, so HolySteps will not guess how you feel.")
        }
        if let calm = i.calmRmssd { mind.append(calmWords(calm)) }

        var spirit = [i.faith
            ? (i.practiceDone ? "You recorded prayer or Scripture today." : "You have not recorded prayer or Scripture yet today.")
            : (i.practiceDone ? "You recorded a calming practice today." : "You have not recorded a calming practice yet today.")]
        if i.morningLight { spirit.append("You also recorded morning daylight today.") }

        let action: Action
        let actionTitle, actionDetail: String
        if heavy {
            action = .calm; actionTitle = "Choose calm before pressure"
            actionDetail = i.faith ? "Take five slow breaths, then say one honest sentence to God." : "Take five slow breaths and name what feels heaviest."
        } else if shortSleep || i.heartOffUsual || lowEnergy {
            action = .walk; actionTitle = "Make today gentler"
            actionDetail = "Choose an easy 10-minute walk or extra rest, and aim for an earlier night."
        } else if momentum {
            action = .walk; actionTitle = "Use the momentum gently"
            actionDetail = "Take a 15-minute outdoor walk before your energy drops."
        } else if !hasCheckIn {
            action = .checkIn; actionTitle = "Check in for 30 seconds"
            actionDetail = "Tell HolySteps your mood, energy and peace so today's truth can be personal."
        } else if i.faith && !i.practiceDone {
            action = .pray; actionTitle = "Start with a short prayer"; actionDetail = "One honest minute is enough."
        } else if !i.morningLight {
            action = .morningLight; actionTitle = "Step into daylight"
            actionDetail = "Take a short, easy walk outside and let daylight be today's reset."
        } else if i.steps < i.stepGoal * 2 / 5 {
            action = .walk; actionTitle = "Take a 10-minute outdoor walk"
            actionDetail = "Easy movement is the simplest useful next step today."
        } else {
            action = .journal; actionTitle = "Keep the day steady"
            actionDetail = "Pause for one minute, notice what helped, and write it down."
        }

        let evidence = [i.hasTrustedSteps, (i.sleepMinutes ?? 0) > 0 || !i.sleepRating.isEmpty,
                        hasCheckIn, i.heartAvailable || i.calmRmssd != nil].filter { $0 }.count
        let confidence = switch evidence {
        case 0: "Starting point"
        case 1: "Limited picture"
        case 2: "Useful picture"
        default: "Strong picture"
        }
        return Result(tone: tone, headline: headline, body: body.joined(separator: " "), mind: mind.joined(separator: " "),
                      spirit: spirit.joined(separator: " "), actionTitle: actionTitle, actionDetail: actionDetail,
                      action: action, evidenceCount: evidence, confidence: confidence)
    }

    static func minutes(_ value: Int) -> String {
        if value < 60 { return "\(value) min" }
        if value % 60 == 0 { return "\(value / 60)h" }
        return "\(value / 60)h \(value % 60)m"
    }

    private static func word(_ value: Int) -> String {
        switch value { case 1: "very low"; case 2: "low"; case 3: "okay"; case 4: "good"; default: "great" }
    }

    private static func calmWords(_ rmssd: Int) -> String {
        if rmssd >= 50 { return "Your optional Calm Check suggests your body looks settled and rested." }
        if rmssd >= 25 { return "Your optional Calm Check suggests your body looks fairly calm." }
        if rmssd > 0 { return "Your optional Calm Check suggests your body looks a little stirred up." }
        return "Your optional Calm Check received a clear pulse signal."
    }
}

@MainActor
private struct DailyTruthPicture {
    let truth: DailyTruth.Result
    let stepTitle, stepDetail: String

    static func make(store: AppStore) -> Self {
        let steps = StepsModel.shared
        let wear = WearableModel.shared
        let manual = steps.manual[AppStore.dayKey()] ?? 0
        let receipt = HealthTruth.stepReceipt(health: steps.healthStepsToday, manual: manual, sources: steps.stepSources)
        let check = LivingHome.todayCheckIn
        let calm = CalmLog.all.last { Calendar.current.isDateInToday($0.at) }
        let rhrOff = wear.restingHR != nil && wear.restingHRUsual != nil && wear.restingHR! - wear.restingHRUsual! >= 5
        let hrvOff = wear.hrv != nil && wear.hrvUsual != nil && wear.hrvUsual! > 0 && Double(wear.hrvUsual! - wear.hrv!) / Double(wear.hrvUsual!) >= 0.15
        let rhrBetter = wear.restingHR != nil && wear.restingHRUsual != nil && wear.restingHR! <= wear.restingHRUsual! - 5
        let hrvBetter = wear.hrv != nil && wear.hrvUsual != nil && wear.hrvUsual! > 0 && Double(wear.hrv! - wear.hrvUsual!) / Double(wear.hrvUsual!) >= 0.15
        let result = DailyTruth.build(.init(
            steps: steps.today,
            stepGoal: UserDefaults.hs.integer(forKey: "stepGoal").nonzero ?? 8_000,
            hasTrustedSteps: steps.today > 0,
            sleepMinutes: steps.sleepLastNight ?? wear.sleepMinutes,
            sleepRating: check?.sleep ?? "",
            mood: check?.mood,
            energy: check?.energy,
            peace: check?.peace,
            faith: ContentMode.isFaith,
            practiceDone: store.prayerDays.contains(AppStore.dayKey()) || store.readDays.contains(AppStore.dayKey()),
            workedOut: CoachLog.shared.workedOutToday,
            morningLight: MorningLight.days.contains(AppStore.dayKey()),
            calmRmssd: calm?.rmssd,
            heartAvailable: wear.restingHR != nil || wear.hrv != nil,
            heartOffUsual: rhrOff || hrvOff,
            heartBetterUsual: !rhrOff && !hrvOff && (rhrBetter || hrvBetter)
        ))
        return .init(truth: result, stepTitle: receipt.title, stepDetail: receipt.detail)
    }
}

private extension Int {
    var nonzero: Int? { self > 0 ? self : nil }
}

/// Home's concise promise: no score, one honest sentence and one useful next step.
struct DailyTruthHomeCard: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var checks = CheckInStore.shared
    @ObservedObject private var consentBox = SealedKeyBox.box(Consents.storeKey)
    let onOpen: () -> Void
    let onAction: (DailyTruth.Action) -> Void

    var body: some View {
        let truth = DailyTruthPicture.make(store: store).truth
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: onOpen) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 5) {
                            T("YOUR DAILY TRUTH").font(.hs(10, .bold)).tracking(1.1).foregroundStyle(HS.gold)
                            D(tr(truth.headline)).font(.hs(17, .semibold)).foregroundStyle(HS.text).multilineTextAlignment(.leading)
                        }
                        Spacer()
                        D("›").font(.scaled(24)).foregroundStyle(HS.gold)
                    }
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 3) {
                    T("ONE USEFUL NEXT STEP").font(.hs(10, .bold)).tracking(1).foregroundStyle(HS.gold)
                    D(tr(truth.actionTitle)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    D(tr(truth.actionDetail)).font(.hs(12)).foregroundStyle(HS.textSecondary)
                    Button { onAction(truth.action) } label: {
                        D(tr(Self.actionButton(truth.action))).font(.hs(13, .semibold)).foregroundStyle(HS.onGold)
                            .padding(.horizontal, 14).padding(.vertical, 8).background(GoldSatin(shape: RoundedRectangle(cornerRadius: 12)))
                    }
                    .buttonStyle(.plain).padding(.top, 5)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(HS.gold.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.24)))
                D(tr("{0} · built from {1} of 4 available signal areas · see why")
                    .replacingOccurrences(of: "{0}", with: tr(truth.confidence))
                    .replacingOccurrences(of: "{1}", with: "\(truth.evidenceCount)"))
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    static func actionButton(_ action: DailyTruth.Action) -> String {
        switch action {
        case .checkIn: "Check in now"
        case .calm: "Open Calm Check"
        case .walk: "Open walking"
        case .pray: "Open prayer"
        case .morningLight: "Open Morning Light"
        case .journal: "Open journal"
        }
    }
}

struct DailyTruthView: View {
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var steps = StepsModel.shared
    @ObservedObject private var wear = WearableModel.shared
    @ObservedObject private var checks = CheckInStore.shared
    @ObservedObject private var consentBox = SealedKeyBox.box(Consents.storeKey)
    var onAction: ((DailyTruth.Action) -> Void)? = nil
    @State private var localTarget: DailyTruth.Action?
    @State private var showCheckIn = false

    var body: some View {
        let picture = DailyTruthPicture.make(store: store)
        let truth = picture.truth
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                GlassCard(warm: true) {
                    VStack(alignment: .leading, spacing: 6) {
                        T("YOUR DAILY TRUTH").font(.hs(11, .bold)).tracking(1.3).foregroundStyle(HS.gold)
                        D(tr(truth.headline)).font(.hs(24, .semibold)).foregroundStyle(HS.text)
                        D(tr("Built from {0} of 4 available signal areas. Missing information is left unknown, never guessed.")
                            .replacingOccurrences(of: "{0}", with: "\(truth.evidenceCount)"))
                            .font(.hs(12)).foregroundStyle(HS.textMuted)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }

                section("WHAT YOUR DAY IS SAYING")
                area("BODY", truth.body)
                area("MIND", truth.mind)
                area(ContentMode.isFaith ? "FAITH" : "PEACE", truth.spirit)

                section("ONE USEFUL NEXT STEP")
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        D(tr(truth.actionTitle)).font(.hs(18, .semibold)).foregroundStyle(HS.text)
                        D(tr(truth.actionDetail)).font(.hs(14)).foregroundStyle(HS.textSecondary)
                        Button { perform(truth.action) } label: {
                            D(tr(DailyTruthHomeCard.actionButton(truth.action))).font(.hs(14, .semibold)).foregroundStyle(HS.onGold)
                                .padding(.horizontal, 18).padding(.vertical, 10).background(GoldSatin(shape: RoundedRectangle(cornerRadius: 14)))
                        }.buttonStyle(.plain).padding(.top, 6)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }

                section("HOW TODAY'S STEPS WERE CHOSEN")
                GlassCard {
                    VStack(alignment: .leading, spacing: 5) {
                        T("MEASURED").font(.hs(10, .bold)).tracking(1.1).foregroundStyle(HS.gold)
                        D(tr(picture.stepTitle)).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        D(tr(picture.stepDetail)).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }

                section("WHAT THE LABELS MEAN")
                GlassCard {
                    VStack(alignment: .leading, spacing: 4) {
                        label("MEASURED", "Read from your iPhone, ring or watch.")
                        label("REPORTED BY YOU", "A check-in, prayer, practice or log you chose to save.")
                        label("INTERPRETATION", "A cautious suggestion from today's available signals, never a medical measurement or diagnosis.")
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }

                GlassCard {
                    VStack(alignment: .leading, spacing: 5) {
                        T("PRIVATE BY DESIGN").font(.hs(10, .bold)).tracking(1.1).foregroundStyle(HS.gold)
                        T("Daily Truth is worked out on this iPhone. The Calm Check is optional; it uses fingertip color to estimate a pulse, keeps no photo, and is context—not a diagnosis.")
                            .font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(20)
        }
        .background(HSBackground())
        .navigationTitle(tr("Your Daily Truth"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showCheckIn) { FirstUseConsentGate(area: .mind) { CheckInSheet() } }
        .hsDestination(item: $localTarget) { actionDestination($0) }
    }

    private func perform(_ action: DailyTruth.Action) {
        if let onAction { onAction(action) }
        else if action == .checkIn { showCheckIn = true }
        else { localTarget = action }
    }

    @ViewBuilder private func actionDestination(_ action: DailyTruth.Action) -> some View {
        switch action {
        case .checkIn: EmptyView()
        case .calm: CalmCheckView()
        case .walk: WalkSetupView()
        case .pray: PrayerListView()
        case .morningLight: MorningLightView()
        case .journal: PrayerJournalView(section: 1)
        }
    }

    private func section(_ title: String) -> some View {
        D(tr(title)).font(.hs(11, .bold)).tracking(1.3).foregroundStyle(HS.gold).padding(.top, 6).accessibilityAddTraits(.isHeader)
    }

    private func area(_ title: String, _ text: String) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 5) {
                D(tr(title)).font(.hs(10, .bold)).tracking(1.1).foregroundStyle(HS.gold)
                D(tr(text)).font(.hs(14)).foregroundStyle(HS.text)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func label(_ title: String, _ detail: String) -> some View {
        D(tr(title)).font(.hs(10, .bold)).tracking(1).foregroundStyle(HS.gold)
        D(tr(detail)).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.bottom, 8)
    }
}
