import SwiftUI
import UserNotifications

/// Android's OnboardingScreen (the Faith flow): welcome, who are you, name, season, last period, cycle details,
/// cycle goal, faith walk, tradition, activity, goals, reminder and the plan that's ready.
enum Profile {
    static let faithStages: [(String, String, String, String)] = [
        ("NEW", "🌱", "New to faith", "I'm just starting to explore"),
        ("RETURNING", "🕊️", "Coming back", "I'm returning to God after time away"),
        ("GROWING", "🌿", "Growing", "I believe and want to go deeper"),
        ("ROOTED", "🌳", "Rooted", "Faith is central to my daily life"),
    ]
    static let traditions: [(String, String, String, String)] = [
        ("CATHOLIC", "📿", "Prayer beads and saints", "Daily prayer-bead prayers, stories of the saints and short repeated prayers."),
        ("PROTESTANT", "📖", "Scripture-first", "Scripture-first prayer with the ACTS model, Adoration, Confession, Thanksgiving, Supplication."),
        ("ORTHODOX", "🕯️", "Short prayer and saints", "A short repeated prayer, chants of praise and stories of the saints."),
        ("NON_DENOMINATIONAL", "🙏", "Simply Christian", "A simple, broadly Christian daily walk with God."),
    ]
    static let cycleGoals: [(String, String, String)] = [
        ("TRACK", "📅", "Track my period"), ("SYMPTOMS", "🌊", "Manage symptoms & mood"), ("CONCEIVE", "👶", "Trying to conceive"),
        ("PREGNANT", "🤰", "I'm pregnant"), ("POSTPARTUM", "🍼", "Just had a baby"), ("WELLNESS", "🌸", "Understand my body"),
    ]
    static let lifeStages: [(String, String, String, String, String)] = [
        ("CYCLING", "🌸", "I have periods", "Regular or irregular, your plan syncs to your cycle", "season_cycling"),
        ("PERIMENOPAUSE", "🌗", "My periods are changing", "Perimenopause, cycles shifting, maybe hot flashes or poorer sleep", "season_perimenopause"),
        ("POSTMENOPAUSE", "🌿", "My periods have stopped", "Menopause, 12 months or more without a period. No cycle tracking; a plan built for this season instead", "season_postmenopause"),
    ]
    static let regularity: [(String, String, String)] = [
        ("REGULAR", "📆", "Regular, about the same each month"), ("IRREGULAR", "🌀", "Irregular, it varies a lot"), ("UNSURE", "🤷‍♀️", "I'm not sure"),
    ]
    static let reminders: [(String, String, String, Int, Int)] = [
        ("MORNING", "🌅", "Morning · 7:00 AM", 7, 0), ("MIDDAY", "☀️", "Midday · 12:30 PM", 12, 30),
        ("EVENING", "🌙", "Evening · 8:00 PM", 20, 0), ("OFF", "🔕", "No reminders", -1, 0),
    ]
    static let freedomGoal = "🔓 Break free from a habit"
    /// Wellness mode's goals have no faith words (Android GoalsOptions).
    static func goals(male: Bool, faith: Bool = true) -> [String] {
        if !faith {
            return ["👣 Walk more every day", "💪 Get stronger and fitter", male ? "🧠 Build discipline and focus" : "🌸 Understand my body and wellness",
                    "😴 Sleep better", "🕊️ Feel calmer and less anxious", "🎯 Build habits that last", freedomGoal]
        }
        return male ? ["🙏 Deepen my prayer life", "📖 Read the Bible consistently", "💪 Build discipline in faith and fitness",
                "👨‍👩‍👧 Lead my family with faith", "🤝 Find accountability with other men", "⚔️ Become the man God called me to be", freedomGoal]
             : ["🙏 Deepen my prayer life", "📖 Read the Bible consistently", "🌸 Understand my body and wellness",
                "💪 Build daily faith habits", "🕊️ Find peace from anxiety", "✨ Walk in my God-given purpose", freedomGoal]
    }

    /// Android's Season: one picker for life stage and cycle goal (Profile › Life Stage).
    static let seasons: [(id: String, emoji: String, label: String, description: String, stage: String, goal: String?)] = [
        ("PERIODS", "🌸", "I have periods", "Regular or irregular — your plan follows your cycle", "CYCLING", "TRACK"),
        ("CONCEIVE", "👶", "Trying to get pregnant", "Fertile-window tracking and encouragement while you wait", "CYCLING", "CONCEIVE"),
        ("PREGNANT", "🤰", "Pregnant", "Week-by-week notes and pregnancy-safe movement; no period predictions", "CYCLING", "PREGNANT"),
        ("POSTPARTUM", "🍼", "Just had a baby", "Gentle recovery, rest and mood check-ins for the months after birth", "CYCLING", "POSTPARTUM"),
        ("PERIMENOPAUSE", "🌗", "My periods are changing", "Perimenopause — shifting cycles, hot flashes or poorer sleep", "PERIMENOPAUSE", nil),
        ("MENOPAUSE", "🌿", "My periods have stopped", "Menopause — no cycle tracking; a plan built for this season", "POSTMENOPAUSE", nil),
    ]
    static var season: String {
        switch lifeStage {
        case "POSTMENOPAUSE": return "MENOPAUSE"
        case "PERIMENOPAUSE": return "PERIMENOPAUSE"
        default:
            switch cycleGoal { case "CONCEIVE": return "CONCEIVE"; case "PREGNANT": return "PREGNANT"; case "POSTPARTUM": return "POSTPARTUM"; default: return "PERIODS" }
        }
    }
    static func setSeason(_ id: String) {
        guard let s = seasons.first(where: { $0.id == id }) else { return }
        UserDefaults.hs.set(s.stage, forKey: "lifeStage")
        UserDefaults.hs.set(s.goal ?? (id == "PERIMENOPAUSE" ? "SYMPTOMS" : "WELLNESS"), forKey: "cycleGoal")
        // A due date represents the current pregnancy, not historical data. Leaving pregnancy must also stop
        // pregnancy-only water and workout guidance elsewhere in the app.
        if id != "PREGNANT" { PregnancyMode.shared.end() }
    }

    static var onboarded: Bool { UserDefaults.hs.bool(forKey: "onboarded") }
    static var lifeStage: String { UserDefaults.hs.string(forKey: "lifeStage") ?? "CYCLING" }
    static var faithStage: String { UserDefaults.hs.string(forKey: "faithStage") ?? "GROWING" }
    static var tradition: String { UserDefaults.hs.string(forKey: "faithTradition") ?? "NON_DENOMINATIONAL" }
    static var cycleGoal: String { UserDefaults.hs.string(forKey: "cycleGoal") ?? "WELLNESS" }
    static var goals: [String] { UserDefaults.hs.stringArray(forKey: "goals") ?? [] }
    /// The daily verse/streak reminder chosen in onboarding (Profile.reminders' key); changeable later in Profile.
    static var reminderTime: String { UserDefaults.hs.string(forKey: "reminderTime") ?? "MORNING" }

    /// Plans.kt fittingPlans: their body plan, Faith (only in Faith mode: Wellness mode never suggests a faith plan), and
    /// Fitness when the goals or step goal point there; Fitness when nothing else fits.
    static func fittingPlans(male: Bool?, goals: [String], stepGoal: Int, faith: Bool = true, interests: [EngagementStore.Persona] = []) -> [Plan] {
        let chosen = interests.compactMap { interest -> Plan? in
            switch interest {
            case .fitness: return .fitness
            case .cycle: return male == false ? .cycle : nil
            case .mensHealth: return male == true ? .wellness : nil
            case .faith: return faith ? .faith : nil
            case .unset: return nil
            }
        }
        if !chosen.isEmpty { return chosen }
        let g = goals.joined(separator: " ").lowercased()
        func has(_ w: String...) -> Bool { w.contains { g.contains($0) } }
        var out: [Plan] = []
        if male == false { out.append(.cycle) } else if male == true { out.append(.wellness) }
        if faith { out.append(.faith) }
        if has("walk", "stronger", "fitter", "discipline", "fitness") || stepGoal >= 10_000 { out.append(.fitness) }
        if out.isEmpty { out.append(.fitness) }
        return out
    }

    /// The daily reminder chosen in setup: one local notification a day.
    static func scheduleDaily(_ key: String) async {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["daily"])
        guard let r = reminders.first(where: { $0.0 == key }), r.3 >= 0 else { return }
        guard await Notify.authorized() else { return }
        let content = UNMutableNotificationContent()
        // Wellness mode: the same reminder without faith words.
        let words = SetupCopy.dailyReminder(faith: ContentMode.isFaith)
        content.title = tr(words.title)
        content.body = tr(words.body)
        content.userInfo = ["route": "tab:1"]
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: r.3, minute: r.4), repeats: true)
        try? await c.add(UNNotificationRequest(identifier: "daily", content: content, trigger: trigger))
    }
}

/// Setup's words for Faith and for Wellness (Android OnboardingScreen's `faith` branches). Wellness mode's lines carry no
/// Bible, prayer, God or church wording, and no "brother" or "sister" (SetupCopyTests).
enum SetupCopy {
    static let modeQuestion = "How would you like HolySteps?"
    static let modeSubtitle = "Both have the same walking, fitness and wellness tools. You can switch any time in Profile."

    static func tagline(faith: Bool) -> String {
        faith ? "Walk in faith, track your wellness,\ngrow in God every day." : "Walk more, feel better,\nbuild habits that last."
    }
    static func features(faith: Bool) -> [String] {
        faith ? ["🎧  A new sermon every week, through the whole Bible", "🙏  Guided prayer, morning to night",
                 "📝  Prayer list, watch God answer", "📓  Faith Journal", "🌸  Cycle-synced faith & wellness"]
              : ["🧭  A daily coach for workouts and calm", "👣  Steps and walks, with your week, month and year",
                 "🌸  Cycle-synced fitness & wellness"]
    }
    static func genderSubtitle(faith: Bool) -> String {
        faith ? "We'll personalize your devotionals, wellness plans and prayer content just for you."
              : "We'll personalize your fitness, wellness plans and coaching just for you."
    }
    static func womanBlurb(faith: Bool) -> String {
        faith ? "Women's devotionals, cycle wellness, and faith for every phase of life."
              : "Cycle insights, fitness and wellness coaching for every phase of life."
    }
    static func manBlurb(faith: Bool) -> String {
        faith ? "Men's devotionals, purpose-driven wellness, and faith for the man God called you to be."
              : "Strength, focus and purpose-driven wellness coaching for men."
    }
    static func nameSubtitle(faith: Bool, male: Bool) -> String {
        faith ? "We'll use it to greet you each day, \(male ? "brother" : "sister")." : "We'll use it to greet you each day."
    }
    /// The name used when none is typed.
    static func defaultName(faith: Bool, male: Bool) -> String { faith ? (male ? "Brother" : "Sister") : "Friend" }
    static func fitnessPersonaBlurb(faith: Bool) -> String {
        faith ? "Walking goals, workouts, and faith on the move." : "Walking goals, workouts, and moving more every day."
    }
    static func reminderTitle(faith: Bool) -> String { faith ? "When should we\nnudge you to pray?" : "When should we\nremind you to move?" }
    static func reminderSubtitle(faith: Bool) -> String {
        faith ? "A gentle daily reminder with your verse and streak. People with a reminder are far more likely to build the habit."
              : "A gentle daily reminder with your steps and today's check-in. People with a reminder are far more likely to build the habit."
    }
    /// The daily reminder itself (Profile.scheduleDaily).
    static func dailyReminder(faith: Bool) -> (title: String, body: String) {
        faith ? ("Time with God", "Your verse and today's prayer are ready.") : ("Your moment for you", "Today's check-in and your plan are ready.")
    }
    static func coachRow(faith: Bool) -> String {
        faith ? "A workout, a word and a moment of calm, tuned to how you feel each day"
              : "A workout, a reflection and a moment of calm, tuned to how you feel each day"
    }
    static func startButton(faith: Bool) -> String { faith ? "Start My Journey 🙏" : "Start My Journey 🌿" }
    /// Teen Mode's line on the last setup page: where a teen's data is, and that nothing backs it up.
    static let teenDataLine = "In Teen Mode, what you log and write stays on this phone only and isn't backed up. If you reset or change phones, Teen Mode starts fresh."
}

struct OnboardingView: View {
    @EnvironmentObject var store: AppStore
    let onDone: (Bool) -> Void

    enum Step: CaseIterable { case welcome, persona, gender, name, lifeStage, periodStart, cycleDetails, cycleGoal, faith, tradition, activity, fitnessFaith, goals, reminder, motivation, heard, email, ready }

    @State private var step: Step = UserDefaults.hs.bool(forKey: "setupModeChosen") ? .persona : .welcome
    @State private var forward = true
    /// Faith or Wellness, asked on the first page (Android's first question). Faith is chosen until they pick Wellness.
    @State private var contentMode: ContentMode = ContentMode.current
    @State private var gender: String?
    /// Everything they came for, in the order they picked it. The first pick decides which tab opens first.
    @State private var personas: [EngagementStore.Persona] = []
    @State private var name = ""
    @State private var lifeStage: String?
    @State private var lastPeriod: Date?
    @State private var periodAnswered = false
    @State private var cycleLen = 28
    @State private var periodLen = 5
    @State private var regularity = "REGULAR"
    @State private var cycleGoal: String?
    @State private var faithStage: String?
    @State private var tradition: String?
    @State private var stepGoal = 8000
    /// Faith in Fitness (Android's onboarding "Faith in your workouts?"): Full unless they choose otherwise.
    @State private var fitnessFaith = FitnessFaith.full
    @State private var goals: [String] = []
    @State private var reminder = "MORNING"
    /// Daily motivation on the widget: off unless they turn it on, then one or more topics (MotivationSettings).
    @State private var motivationOn = false
    @State private var motivationTopics: [String] = []
    /// "How did you hear about HolySteps?": a key from AttributionLogic.heardFrom, or nil when skipped.
    @State private var heard: String?
    @State private var restoringBackup = false
    @State private var signingIn = false
    /// This phone already has an email (a restored backup, or signed in to an account that has one): no email step.
    @State private var emailKnown = Recovery.hasEmail
    /// Backup already on when onboarding started (fixed, so turning it on in the step doesn't move the steps).
    @State private var backupWasOn = Backup.code != nil

    private var canOfferAccount: Bool { !TeenProfile.isTeen && !Account.status.signedIn }
    private var isFemale: Bool { gender == "female" }
    private var faith: Bool { contentMode == .faith }
    private var cycleSetup: Bool {
        Self.includesCycle(female: isFemale, teen: TeenProfile.isTeen, interests: personas)
    }
    static func includesCycle(female: Bool, teen: Bool, interests: [EngagementStore.Persona]) -> Bool {
        female && (teen || interests.contains(.cycle))
    }
    private var postMenopause: Bool { cycleSetup && lifeStage == "POSTMENOPAUSE" }
    private var flow: [Step] {
        Self.flow(faith: faith, teen: TeenProfile.isTeen, female: cycleSetup, postMenopause: postMenopause, skipBackup: emailKnown || backupWasOn)
    }

    /// The steps for these answers (pure, tested).
    static func flow(faith: Bool, teen: Bool, female: Bool, postMenopause: Bool, skipBackup: Bool) -> [Step] {
        let cycleSteps: [Step] = [.periodStart, .cycleDetails, .cycleGoal]
        return Step.allCases.filter { (s: Step) -> Bool in
            // The email step is now the backup step (recovery email has ended); skipped when backup is already on.
            if s == .email && skipBackup { return false }
            if s == .motivation && !MotivationSettings.available { return false }
            // "How did you hear about HolySteps?" is not asked in Teen Mode (Teen Mode is unchanged).
            if s == .heard && teen { return false }
            // Wellness mode: no faith-walk, tradition or faith-in-workouts questions.
            if !faith && [.faith, .tradition, .fitnessFaith].contains(s) { return false }
            // Teen Mode: no life-stage or goal questions (always cycling; never "conceive" or "pregnant"), and no backup
            // step: Teen Mode has no backup (teen legal rule; owner kept it, Dec 11 2026).
            if teen && [.lifeStage, .cycleGoal, .email].contains(s) { return false }
            if !female { return !cycleSteps.contains(s) && s != .lifeStage }
            if postMenopause { return !cycleSteps.contains(s) }
            return true
        }
    }

    var body: some View {
        ZStack {
            HSBackground().appScreen("onboarding")
            VStack(spacing: 0) {
                if step != .welcome {
                    HStack(spacing: 10) {
                        Button { move(-1) } label: { Image(systemName: "chevron.left").font(.scaled(18)).foregroundStyle(HS.textMuted).frame(width: 40, height: 40) }
                            .accessibilityLabel(tr("Back"))
                        GeometryReader { g in
                            let i = Double(flow.firstIndex(of: step) ?? 0), n = Double(max(1, flow.count - 1))
                            ZStack(alignment: .leading) {
                                Capsule().fill(HS.overlay(0.1))
                                Capsule().fill(LinearGradient(colors: [HS.faith, HS.peach, HS.body], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: g.size.width * i / n)
                            }
                        }
                        .frame(height: 6)
                        // Changed their mind part way through setup: sign in to an account from any step (not in Teen Mode,
                        // which has no account).
                        if canOfferAccount {
                            Button { signingIn = true } label: { T("Sign in").font(.hs(13, .semibold)).foregroundStyle(HS.gold) }
                                .padding(.leading, 6)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 8)
                }
                content
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
            }
        }
        .sheet(isPresented: $signingIn, onDismiss: { emailKnown = Recovery.hasEmail; finishIfExistingAccount() }) { OnboardingSheet { AccountScreen(startWithSignIn: true) } }
        // Signed in to an account they already had (also when the app was closed before the sign-in sheet was).
        .onAppear { finishIfExistingAccount() }
    }

    /// An account that existed before: no new-person questions. Its restored backup already finished setup; without
    /// one, setup finishes with its defaults and the account's name, and Home opens (ExistingAccountSetup).
    private func finishIfExistingAccount() {
        guard !TeenProfile.isTeen,
              ExistingAccountSetup.skipsQuestions(legalAccepted: Legal.accepted, onboarded: Profile.onboarded,
                                                  signedIn: Account.status.signedIn, existingAccount: Account.signedInToExisting) else { return }
        ExistingAccountSetup.finish(store: store, typedName: name, gender: gender, personas: personas)
        onDone(false)
    }

    private func move(_ d: Int) {
        guard let i = flow.firstIndex(of: step), flow.indices.contains(i + d) else { return }
        forward = d > 0
        withAnimation(.easeInOut(duration: 0.3)) { step = flow[i + d] }
    }
    private func next() {
        if step == .persona && !TeenProfile.isTeen && !personas.contains(.faith) {
            contentMode = .wellness
            ContentMode.current = .wellness
        }
        if step == .welcome {
            ContentMode.current = contentMode
            UserDefaults.hs.set(true, forKey: "setupModeChosen")
        }
        move(1)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .persona:
            Scaffold(title: "What brings you\nhere?", subtitle: "Choose one area to see only that tab and Profile. Choose several for the full layout. Change this later in Profile.",
                     enabled: !personas.isEmpty, next: next) {
                // Only the real choices: "not answered" (.unset) is never a card (on Android it showed as an empty last one).
                // Wellness mode: no "Faith & prayer" card, and no faith words on the others.
                ForEach(EngagementStore.Persona.choices.filter { (p: EngagementStore.Persona) -> Bool in faith || p != .faith }, id: \.self) { p in
                    personaCard(p, p.card.emoji, p.card.title, p == .fitness ? SetupCopy.fitnessPersonaBlurb(faith: faith) : p.card.description)
                }
            }
        case .gender:
            Scaffold(title: "Who are you?", subtitle: SetupCopy.genderSubtitle(faith: faith), enabled: gender != nil, next: next) {
                genderCard("female", "🌸", "I'm a Woman", SetupCopy.womanBlurb(faith: faith), 0xEC4899)
                genderCard("male", "⚔️", "I'm a Man", SetupCopy.manBlurb(faith: faith), 0x3B82F6)
            }
        case .name:
            Scaffold(title: "What's your name?", subtitle: SetupCopy.nameSubtitle(faith: faith, male: gender == "male"),
                     button: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Skip" : "Continue", enabled: ContentFilter.isClean(name), next: next) {
                TextField(tr("Your first name"), text: $name)
                    .font(.hs(18)).multilineTextAlignment(.center)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.overlay(0.12), lineWidth: 1))
                    .onChange(of: name) { v in if v.count > 30 { name = String(v.prefix(30)) } }
                if !ContentFilter.isClean(name) {
                    T(ContentFilter.message).font(.hs(12)).foregroundStyle(HS.gold).multilineTextAlignment(.center)
                }
            }
        case .lifeStage:
            Scaffold(title: "Which season\nare you in?", subtitle: "Your plan changes with it, and you can update it anytime in Profile.",
                     enabled: lifeStage != nil, next: next) {
                ForEach(Profile.lifeStages, id: \.0) { s in
                    let sel = lifeStage == s.0
                    Button { lifeStage = s.0 } label: {
                        HStack(spacing: 0) {
                            Image(s.4).resizable().scaledToFill().frame(width: 84, height: 104).clipped().accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                D(s.1 + " " + tr(s.2)).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                                T(s.3).font(.hs(12)).foregroundStyle(HS.textMuted)
                            }
                            .padding(.horizontal, 14)
                            Spacer(minLength: 0)
                        }
                        .background(sel ? HS.goldButton.opacity(0.20) : HS.cardFill)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(sel ? 1 : 0.22), lineWidth: sel ? 1.5 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(sel ? .isSelected : [])
                }
            }
        case .periodStart: periodStart
        case .cycleDetails:
            Scaffold(title: "Tell us about\nyour cycle", subtitle: "Not sure? Keep the defaults, HolySteps learns your real cycle length each time you log a period.", next: next) {
                stepper("Cycle length", "From the first day of one period to the next", $cycleLen, 21...45)
                stepper("Period length", "How many days you usually bleed", $periodLen, 2...10)
                T("How regular is it?").font(.hs(15, .semibold)).foregroundStyle(HS.text).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                ForEach(Profile.regularity, id: \.0) { r in option(r.1, r.2, "", regularity == r.0) { regularity = r.0 } }
            }
        case .cycleGoal:
            choice("What matters most\nfor your cycle?", "We'll shape your insights and daily tips around this.",
                   Profile.cycleGoals.map { ($0.0, $0.1, $0.2, "") }, $cycleGoal)
        case .faith:
            choice("Where are you\nin your faith walk?", "No wrong answers, devotionals will meet you right here.",
                   Profile.faithStages, $faithStage)
        case .tradition:
            choice("Which tradition\nfeels like home?", "Your prayers and content will follow this. Change it anytime in Profile.",
                   Profile.traditions, $tradition)
        case .activity:
            let levels: [(String, String, String, Int)] = [("🪑", "Getting started", "5,000 steps a day", 5000), ("🚶", "Lightly active", "8,000 steps a day", 8000),
                                                         ("🏃", "Active", "10,000 steps a day", 10000), ("⚡", "Very active", "12,500 steps a day", 12500)]
            Scaffold(title: "How active are you\nright now?", subtitle: "This sets your daily step goal. You can change it anytime.", next: next) {
                ForEach(levels, id: \.3) { l in option(l.0, l.1, l.2, stepGoal == l.3) { stepGoal = l.3 } }
            }
        case .fitnessFaith:
            // Android OnboardingScreen: three choices, never locked, changeable anytime in Profile › Faith in Fitness.
            Scaffold(title: "Faith in your\nworkouts?", subtitle: "Optional. Your Faith tab stays the same either way, and you can change this anytime in Profile.", next: next) {
                ForEach(FitnessFaith.allCases) { f in
                    option(f == .full ? "✝️" : f == .light ? "📖" : "👟", f.shownLabel, f.blurb, fitnessFaith == f) { fitnessFaith = f }
                }
            }
        case .goals:
            Scaffold(title: "What are your goals?", subtitle: "Choose all that matter to you.", enabled: !goals.isEmpty, next: next) {
                ForEach(Profile.goals(male: gender == "male", faith: faith), id: \.self) { g in
                    let emoji = String(g.prefix { $0 != " " })
                    option(emoji, String(g.dropFirst(emoji.count + 1)), "", goals.contains(g)) {
                        if let i = goals.firstIndex(of: g) { goals.remove(at: i) } else { goals.append(g) }
                    }
                }
            }
        case .reminder:
            Scaffold(title: SetupCopy.reminderTitle(faith: faith), subtitle: SetupCopy.reminderSubtitle(faith: faith), next: next) {
                ForEach(Profile.reminders, id: \.0) { r in option(r.1, r.2, "", reminder == r.0) { reminder = r.0 } }
            }
        case .motivation:
            Scaffold(title: "Daily motivation on\nyour Home Screen",
                     subtitle: "The HolySteps widget can also show a short message of encouragement from topics you choose. It's off unless you turn it on, and you can change it anytime in Profile.",
                     enabled: MotivationChooser.valid(on: motivationOn, topics: motivationTopics), next: next) {
                MotivationChooser(on: $motivationOn, topics: $motivationTopics)
            }
        case .heard:
            // Optional; one tap saves it on this phone only (the same closed list as Android's). Nothing is sent.
            Scaffold(title: "How did you hear about HolySteps?",
                     subtitle: "Optional. Your answer stays on this iPhone; nothing is sent.", next: next) {
                ForEach(AttributionLogic.heardOptions(faith: faith), id: \.key) { o in
                    option("", o.label, "", heard == o.key) { heard = heard == o.key ? nil : o.key }
                }
            }
        case .email:
            // Encrypted backup and the recovery code (owner plan, Dec 9 2026); "Not now" reminds once after 7 days.
            BackupSetupStep(onDone: next)
        case .ready: ready
        }
    }

    // MARK: Steps

    private var welcome: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 8) {
                    Image("welcome_path").resizable().scaledToFill().frame(height: 190).frame(maxWidth: .infinity).clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true).padding(.top, 20)
                    D("HolySteps").font(.hs(34, .light)).foregroundStyle(HS.text).padding(.top, 6)
                    HarmonyMark().padding(.top, 4)
                    T(SetupCopy.tagline(faith: faith)).font(.hs(15)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center)
                        .padding(.bottom, 16)
                    ForEach(SetupCopy.features(faith: faith), id: \.self) { f in
                        T(f).font(.hs(14)).foregroundStyle(HS.text).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.22), lineWidth: 1))
                    }
                    // Android's first question: Faith or Wellness. Wellness leaves out every faith question and word in setup.
                    VStack(alignment: .leading, spacing: 4) {
                        T(SetupCopy.modeQuestion).font(.hs(18, .bold)).foregroundStyle(HS.text)
                        T(SetupCopy.modeSubtitle).font(.hs(13)).foregroundStyle(HS.textMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
                    ForEach(ContentMode.allCases) { (m: ContentMode) in
                        option(m.emoji, m.label, m.blurb, contentMode == m) { contentMode = m }
                    }
                    // Teen Mode has no backup and no account, so neither is offered here (as on Android).
                    if canOfferAccount {
                        // A new phone (or a reinstall): bring an encrypted backup back instead of starting over.
                        Button { restoringBackup = true } label: { T("New phone? Restore your backup").font(.hs(14)).foregroundStyle(HS.gold) }
                            .padding(.top, 12)
                        // Have a HolySteps account: sign in and bring everything back (optional; the app works fully without one).
                        Button { signingIn = true } label: { T("Have an account? Sign in").font(.hs(14)).foregroundStyle(HS.gold) }
                            .padding(.bottom, 8)
                    }
                }
                .padding(.horizontal, 28)
            }
            GoldButton(title: "Get Started", action: next).padding(.horizontal, 28).padding(.top, 8)
            T("Takes about 1 minute").font(.hs(12)).foregroundStyle(HS.textSubtle).padding(.top, 8).padding(.bottom, 20)
        }
        .sheet(isPresented: $restoringBackup, onDismiss: { emailKnown = Recovery.hasEmail }) { OnboardingSheet { OwnBackupView() } }
    }

    private var periodStart: some View {
        let cal = Calendar.current
        let days = (0..<45).compactMap { cal.date(byAdding: .day, value: -$0, to: cal.startOfDay(for: Date())) }
        return Scaffold(title: "When did your last\nperiod start?",
                        subtitle: "Pick the first day of your most recent period. This powers your phase, predictions, and daily tips.",
                        enabled: periodAnswered, next: next) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                        let sel = lastPeriod.map { cal.isDate($0, inSameDayAs: d) } ?? false
                        Button { lastPeriod = d; periodAnswered = true } label: {
                            VStack(spacing: 2) {
                                D(i == 0 ? tr("Today") : d.formatted(.dateTime.weekday(.abbreviated).locale(I18n.shared.locale))).font(.hs(11))
                                    .foregroundStyle(sel ? HS.readable(0xEC4899) : HS.textMuted)
                                D("\(cal.component(.day, from: d))").font(.hs(20, .bold)).foregroundStyle(HS.text)
                                D(d.formatted(.dateTime.month(.abbreviated).locale(I18n.shared.locale))).font(.hs(11)).foregroundStyle(HS.textMuted)
                            }
                            .frame(width: 62).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 14).fill(sel ? HS.goldButton.opacity(0.24) : HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(sel ? 1 : 0.22), lineWidth: sel ? 1.5 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            T("← swipe for earlier dates").font(.hs(11)).foregroundStyle(HS.textSubtle)
            option("🤔", "I don't remember", "You can log it later from the Cycle tab", periodAnswered && lastPeriod == nil) { lastPeriod = nil; periodAnswered = true }
                .padding(.top, 12)
            // Teen Mode (Ready): the first-period guide and "Log my first period" wait in My Cycle; no predictions yet.
            if TeenProfile.isTeen {
                option("🌱", "I haven't had my first period yet", "My Cycle has a guide for what to expect", TeenStore.shared.noFirstPeriodYet) {
                    lastPeriod = nil; periodAnswered = true; TeenStore.shared.setNoFirstPeriod(true)
                }
            }
            if let lp = lastPeriod {
                let ago = cal.dateComponents([.day], from: lp, to: cal.startOfDay(for: Date())).day ?? 0
                D(ago == 0 ? tr("Started today, we'll take gentle care of you 🌹")
                  : tr(ago == 1 ? "That's 1 day ago, you're on cycle day 2" : "That's \(ago) days ago, you're on cycle day \(ago + 1)"))
                    .font(.hs(13, .semibold)).foregroundStyle(HS.readable(0xEC4899)).multilineTextAlignment(.center).padding(.top, 10)
            }
        }
    }

    private var ready: some View {
        let first = name.trimmingCharacters(in: .whitespaces)
        let reminderText = reminder == "OFF" ? tr("off") : tr((Profile.reminders.first { $0.0 == reminder }?.2 ?? "").components(separatedBy: " ·").first ?? "").lowercased()
        let stage = Profile.faithStages.first { $0.0 == (faithStage ?? "GROWING") }!
        let trad = Profile.traditions.first { $0.0 == (tradition ?? "NON_DENOMINATIONAL") }!
        return Scaffold(title: first.isEmpty ? "Your plan is ready ✨" : "\(first), your plan\nis ready ✨",
                        subtitle: "Here's how HolySteps will walk with you every day.", button: SetupCopy.startButton(faith: faith), next: finish) {
            Image("welcome_shoes").resizable().scaledToFill().frame(height: 150).frame(maxWidth: .infinity).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true).padding(.bottom, 6)
            if motivationOn { planRow("💬", "Daily motivation", "On your Home Screen widget, from the topics you picked") }
            if faith {
                planRow("🙏", "Daily prayer", tr("4 guided moments · reminder") + " " + reminderText)
                planRow("📖", "Devotional plan", gender == "male" ? "30 days of strength for men" : "30 days of strength for women")
            } else {
                planRow("💭", "Daily reflection", "A fresh thought and one small thing to try, every day")
                // "Morning · 7:00 AM", or "No reminders".
                planRow("🔔", "Daily reminder", Profile.reminders.first { (r: (String, String, String, Int, Int)) -> Bool in r.0 == reminder }?.2 ?? "")
            }
            planRow("👣", "Step goal", tr("\(stepGoal.formatted()) steps a day"))
            if faith {
                planRow(stage.1, "Your faith walk", stage.2)
                planRow(trad.1, "Your tradition", trad.2)
            }
            if postMenopause {
                planRow("🌿", "Vitality plan", "Strength, balance and heart days built for this season, no cycle tracking")
            } else if cycleSetup {
                if let lp = lastPeriod {
                    let day = CycleLogic.cycleDay(lastStart: lp, length: cycleLen)
                    let phase = CyclePhase.forDay(day, periodLength: periodLen, cycleLength: cycleLen)
                    planRow(phase.emoji, tr("You're in your \(phase.label) phase"), tr("Cycle day \(day) · next period in about \(max(1, cycleLen - day + 1)) days"))
                } else {
                    planRow("🌸", "Cycle tracking", "Log your period anytime to unlock predictions")
                }
                if lifeStage == "PERIMENOPAUSE" { planRow("🌗", "Perimenopause support", "Track hot flashes, sleep and changing cycles alongside your plan") }
            }
            planRow("🧭", "Daily coach", SetupCopy.coachRow(faith: faith))
            if TeenProfile.isTeen {
                // Teen Mode: no plans or prices here (TEEN-CONTRACT), and where a teen's data lives, said plainly.
                GlassCard {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield").font(.scaled(16)).foregroundStyle(HS.gold).accessibilityHidden(true)
                        T(SetupCopy.teenDataLine).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 6)
            } else {
                let fits = Profile.fittingPlans(male: gender.map { $0 == "male" }, goals: goals, stepGoal: stepGoal, faith: faith, interests: personas)
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        T("👑 Plans made for you").font(.hs(14, .bold)).foregroundStyle(HS.text)
                        T("From your answers. Everything above is yours free; these add more.").font(.hs(12)).foregroundStyle(HS.textMuted)
                        ForEach(fits) { p in
                            HStack {
                                D(p.emoji).frame(width: 30)
                                VStack(alignment: .leading, spacing: 1) {
                                    D(tr(p == .cycle && lifeStage != nil && lifeStage != "CYCLING" ? "For women" : p.name)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                                    T(p.tagline).font(.hs(12)).foregroundStyle(HS.textMuted)
                                }
                                Spacer()
                                if let y = StorePrices.shared.shown("\(p.rawValue)_yearly") { D(y.text + tr("/yr")).font(.hs(12, .semibold)).foregroundStyle(HS.gold) }
                            }
                        }
                        if fits.count >= 2, let c = StorePrices.shared.shown("complete_yearly") {
                            let apart = fits.compactMap { StorePrices.shared.shown("\($0.rawValue)_yearly")?.value }.reduce(0, +)
                            D(StorePrices.completeNote(completeText: c.text, complete: c.value, apart: apart, count: fits.count))
                                .font(.hs(12, .semibold)).foregroundStyle(HS.gold)
                        }
                        // No free-week offer here (it starts by itself when it can): just where the plans are.
                        T("Nothing is charged now. You can see them anytime in Profile.").font(.hs(11)).foregroundStyle(HS.textSubtle)
                    }
                }
                .padding(.top, 6)
            }
        }
    }

    private func finish() {
        let ud = UserDefaults.hs
        let first = name.trimmingCharacters(in: .whitespaces)
        // Faith or Wellness first: everything set up below (the daily reminder's words, the tabs) follows it.
        ContentMode.current = contentMode
        store.name = first.isEmpty ? SetupCopy.defaultName(faith: faith, male: gender == "male") : first
        store.gender = gender ?? ""
        if cycleSetup {
            store.cycleLength = cycleLen
            store.periodLength = periodLen
        }
        if !postMenopause, let lp = lastPeriod, cycleSetup { store.eraseCycleData(); store.setLegacyStart(lp) }
        ud.set(stepGoal, forKey: "stepGoal")
        // Wellness mode has no faith in workouts whatever this says (FitnessFaith.effective); the Faith answer is kept.
        if faith { FitnessFaith.setting = fitnessFaith }
        if cycleSetup {
            ud.set(TeenProfile.isTeen ? "CYCLING" : (lifeStage ?? "CYCLING"), forKey: "lifeStage")
            ud.set(TeenProfile.isTeen ? "TRACK" : (cycleGoal ?? "WELLNESS"), forKey: "cycleGoal")
            ud.set(regularity, forKey: "cycleRegularity")
        }
        ud.set(faithStage ?? "GROWING", forKey: "faithStage")
        ud.set(tradition ?? "NON_DENOMINATIONAL", forKey: "faithTradition")
        ud.set(goals, forKey: "goals")
        ud.set(reminder, forKey: "reminderTime")
        MotivationSettings.save(on: motivationOn, topics: motivationTopics.filter { id in MotivationSettings.offered.contains { $0.id == id } })
        EngagementStore.setPersonas(faith ? personas : personas.filter { (p: EngagementStore.Persona) -> Bool in p != .faith })
        ud.set(!TeenProfile.isTeen && personas.count == 1 ? EngagementStore.openingTabIndex : 0, forKey: "focusedTab")
        TabRouter.shared.tab = EngagementStore.openingTabIndex
        InstallCampaign.setHeard(heard)
        ud.set(true, forKey: "onboarded")
        // Setup finished: counted once for the campaign on file, if there is one (UsageCounts decides whether it may).
        InstallCampaign.setupDone(faith: faith)
        let r = reminder
        Task { await Profile.scheduleDaily(r) }
        // Signed in during setup: these answers go into the account's backup now (as on Android), so signing in on
        // another phone brings them straight back and skips setup there. Nothing happens without backup on.
        if !TeenProfile.isTeen && Account.status.signedIn { Task { await Backup.backUpNow() } }
        onDone(true)
    }

    // MARK: Pieces

    private func personaCard(_ p: EngagementStore.Persona, _ emoji: String, _ title: String, _ desc: String) -> some View {
        option(emoji, title, desc, personas.contains(p)) {
            if p == .cycle { personas.removeAll { $0 == .mensHealth } }
            if p == .mensHealth { personas.removeAll { $0 == .cycle } }
            if let i = personas.firstIndex(of: p) { personas.remove(at: i) } else { personas.append(p) }
            // A women's or men's pick implies who they are: pre-select it on the next step (they can still change it),
            // but only when it's one or the other.
            let women = personas.contains(.cycle), men = personas.contains(.mensHealth)
            if women && !men { gender = "female" } else if men && !women { gender = "male" }
        }
    }

    private func genderCard(_ key: String, _ emoji: String, _ title: String, _ desc: String, _ hex: UInt32) -> some View {
        let sel = gender == key
        return Button { gender = key } label: {
            GlassCard {
                HStack(spacing: 16) {
                    D(emoji).font(.scaled(28)).frame(width: 60, height: 60)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: hex).opacity(0.18)))
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(sel ? HS.gold : Color(hex: hex).opacity(0.35), lineWidth: 1))
                    VStack(alignment: .leading, spacing: 4) {
                        T(title).font(.hs(17, .bold)).foregroundStyle(HS.text)
                        T(desc).font(.hs(13)).foregroundStyle(HS.textMuted)
                    }
                    Spacer(minLength: 0)
                    if sel { Image(systemName: "checkmark").font(.scaled(18, weight: .bold)).foregroundStyle(HS.gold) }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(sel ? HS.gold : .clear, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    private func option(_ emoji: String, _ title: String, _ desc: String, _ sel: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                D(emoji).font(.scaled(24))
                VStack(alignment: .leading, spacing: 2) {
                    T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    if !desc.isEmpty { T(desc).font(.hs(12)).foregroundStyle(HS.textMuted) }
                }
                Spacer(minLength: 0)
                if sel { Image(systemName: "checkmark").font(.scaled(16, weight: .bold)).foregroundStyle(HS.gold) }
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 16).fill(sel ? HS.goldButton.opacity(0.22) : HS.cardFill))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(sel ? 1 : 0.22), lineWidth: sel ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(sel ? .isSelected : [])
    }

    private func choice(_ title: String, _ sub: String, _ options: [(String, String, String, String)], _ sel: Binding<String?>) -> some View {
        Scaffold(title: title, subtitle: sub, enabled: sel.wrappedValue != nil, next: next) {
            ForEach(options, id: \.0) { o in option(o.1, o.2, o.3, sel.wrappedValue == o.0) { sel.wrappedValue = o.0 } }
        }
    }

    private func stepper(_ title: String, _ desc: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                T(title).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                T(desc).font(.hs(11)).foregroundStyle(HS.textMuted)
            }
            Spacer()
            round("minus", value.wrappedValue > range.lowerBound) { value.wrappedValue -= 1 }
            VStack(spacing: 0) {
                D("\(value.wrappedValue)").font(.hs(22, .bold)).foregroundStyle(HS.readable(0xEC4899))
                T("days").font(.hs(10)).foregroundStyle(HS.textMuted)
            }
            .frame(width: 58)
            round("plus", value.wrappedValue < range.upperBound) { value.wrappedValue += 1 }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(HS.gold.opacity(0.24), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { d in
            if d == .increment, value.wrappedValue < range.upperBound { value.wrappedValue += 1 }
            if d == .decrement, value.wrappedValue > range.lowerBound { value.wrappedValue -= 1 }
        }
    }

    private func round(_ symbol: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.scaled(15, weight: .bold)).foregroundStyle(enabled ? HS.text : HS.textSubtle)
                .frame(width: 36, height: 36).background(Circle().fill(enabled ? HS.goldButton.opacity(0.24) : HS.overlay(0.04)))
        }
        .buttonStyle(.plain).disabled(!enabled)
    }

    private func planRow(_ emoji: String, _ title: String, _ desc: String) -> some View {
        HStack(spacing: 14) {
            D(emoji).font(.scaled(22))
            VStack(alignment: .leading, spacing: 1) {
                D(tr(title)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                D(tr(desc)).font(.hs(12)).foregroundStyle(HS.textMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(HS.cardFill))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(HS.gold.opacity(0.22), lineWidth: 1))
    }
}

/// Android's StepScaffold: title, subtitle, the step's content scrolling, and the button pinned at the bottom.
private struct Scaffold<Content: View>: View {
    let title: String
    let subtitle: String
    var button = "Continue"
    var enabled = true
    let next: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 10) {
                    T(title).font(.hs(26, .bold)).foregroundStyle(HS.text).multilineTextAlignment(.center).padding(.top, 24)
                    T(subtitle).font(.hs(15)).foregroundStyle(HS.textMuted).multilineTextAlignment(.center).padding(.bottom, 18)
                    content()
                }
                .padding(.horizontal, 28).padding(.bottom, 16)
            }
            GoldButton(title: button, action: next).disabled(!enabled).opacity(enabled ? 1 : 0.45)
                .padding(.horizontal, 28).padding(.bottom, 24)
        }
    }
}

/// Backup or Account opened from the welcome page, with a way back.
private struct OnboardingSheet<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder let content: () -> Content
    var body: some View {
        NavigationStack {
            content()
                .safeAreaInset(edge: .top) {
                    HStack {
                        Spacer()
                        Button(tr("Close")) { dismiss() }.buttonStyle(.bordered).padding(.horizontal, 20).padding(.top, 8)
                    }
                }
        }
    }
}
