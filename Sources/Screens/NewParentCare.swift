import SwiftUI

// Android's NewParentCare.kt and NewParentCareScreens.kt: day-to-day help for new moms, dads and partners between the
// two-weekly self-checks: a one-tap daily mood, how mood follows the baby's nights, a help list, a night-shift plan,
// five-minute one-handed sessions, a private safety plan, the baby's checkups (when US pediatricians screen moms), and a
// summary to show the doctor. Kept on this phone only and never a diagnosis.

private let npRose = Color(hex: 0xE11D48)

final class NewParentCare: ObservableObject {
    static let shared = NewParentCare()
    struct Helper: Codable, Equatable { var name: String; var tasks: [String] }

    @Published private(set) var moods: [String: Int] { didSet { SecureStore.set(moods, forKey: "npMoods") } }
    @Published private(set) var helpers: [Helper] { didSet { SecureStore.set(helpers, forKey: "npHelpers") } }
    @Published private(set) var plan: [String: String] { didSet { SecureStore.set(plan, forKey: "npPlan") } }

    private init() {
        moods = SecureStore.get([String: Int].self, forKey: "npMoods") ?? [:]
        helpers = SecureStore.get([Helper].self, forKey: "npHelpers") ?? []
        plan = SecureStore.get([String: String].self, forKey: "npPlan") ?? [:]
    }

    func clear() { moods = [:]; helpers = []; plan = [:] }

    /// The safety plan is for everyone (it opens from the AI chats, the journal, check-ins and community posts). Only
    /// people in the new-parent season see the baby and midwife wording: Cycle goal "Just had a baby", any postpartum
    /// check-in, or a new-parent daily mood. Same keys either way, so a saved plan stays put. Same rule as Android.
    static var inNewParentSeason: Bool {
        UserDefaults.standard.string(forKey: "cycleGoal") == "POSTPARTUM"
            || UserDefaults.standard.data(forKey: "ppChecks") != nil
            || !shared.moods.isEmpty
    }

    func setMood(_ mood: Int) {
        // Keep about four months: enough for a trend, not a permanent record.
        let cut = BodyEnergy.plus(AppStore.dayKey(), -120)
        var m = moods.filter { $0.key >= cut }
        m[AppStore.dayKey()] = min(5, max(1, mood))
        moods = m
    }
    func setPlan(_ key: String, _ text: String) { plan[key] = String(text.prefix(800)) }
    func addHelper(_ name: String) {
        let n = String(name.trimmingCharacters(in: .whitespaces).prefix(40))
        guard !n.isEmpty, !helpers.contains(where: { $0.name.lowercased() == n.lowercased() }) else { return }
        helpers.append(Helper(name: n, tasks: []))
    }
    func removeHelper(_ name: String) { helpers.removeAll { $0.name == name } }
    func toggleTask(_ name: String, _ task: String) {
        helpers = helpers.map { h in
            guard h.name == name else { return h }
            var x = h
            if let i = x.tasks.firstIndex(of: task) { x.tasks.remove(at: i) } else { x.tasks.append(task) }
            return x
        }
    }

    // MARK: Pure logic

    static let moodWords = ["", "Really struggling", "Low", "Okay", "Good", "Great"]

    /// Times the baby woke the house in the night that ended on [date]: feeds and sleep-ends logged between 10 pm the
    /// evening before and 6 am that morning. Nil when nothing at all was logged that night.
    static func nightWakes(_ entries: [BabyLog.Entry], _ date: String) -> Int? {
        guard let day = AppStore.date(fromKey: date), let end = Calendar.current.date(bySettingHour: 6, minute: 0, second: 0, of: day) else { return nil }
        let start = end.addingTimeInterval(-8 * 3600)
        let range = start..<end
        let feeds = entries.filter { ($0.kind == .br || $0.kind == .bo) && range.contains($0.start) }.map(\.start)
        let wakes = entries.compactMap { e -> Date? in e.kind == .sl ? e.end.flatMap { range.contains($0) ? $0 : nil } : nil }
        let any = entries.contains { range.contains($0.start) || ($0.end.map { range.contains($0) } ?? false) }
        guard any else { return nil }
        // A feed straight after waking is the same wake-up: count moments at least 30 minutes apart.
        var n = 0
        var last: Date?
        for t in (feeds + wakes).sorted() where last == nil || t.timeIntervalSince(last!) >= 30 * 60 { n += 1; last = t }
        return n
    }

    /// "Your mood is lower after rough nights": her own days, compared. Nil until there's enough to say.
    static func nightsInsight(_ moods: [String: Int], _ wakes: [String: Int]) -> String? {
        let rough = moods.filter { (wakes[$0.key] ?? -1) >= 4 }.map(\.value)
        let easier = moods.filter { (wakes[$0.key] ?? 99) <= 2 }.map(\.value)
        guard rough.count >= 3, easier.count >= 3 else { return nil }
        func avg(_ x: [Int]) -> Double { Double(x.reduce(0, +)) / Double(x.count) }
        let diff = avg(easier) - avg(rough)
        if diff >= 0.7 { return "Your mood is clearly lower after nights with 4 or more wake-ups. That's exhaustion, not failure: protecting one long stretch of sleep is likely to help you most." }
        if diff <= -0.5 { return "Rough nights don't seem to be what brings your mood down. If you're struggling, it's worth talking to someone about what is." }
        return nil
    }

    static func lowStreak(_ moods: [String: Int], _ today: String = AppStore.dayKey()) -> Int {
        (0..<14).filter { (moods[BodyEnergy.plus(today, -$0)] ?? 5) <= 2 }.count
    }

    struct Shift { let who, from, to, job: String }

    /// Splits the night so each parent gets one protected stretch of about half the night.
    static func nightShifts(bed: Int, wake: Int, breastfeeding: Bool) -> [Shift] {
        let total = ((wake - bed) + 1440) % 1440
        guard total >= 240 else { return [] }
        let mid = (bed + total / 2) % 1440
        let me = tr("You"), partner = tr("Your partner")
        if breastfeeding {
            return [Shift(who: partner, from: clock(bed), to: clock(mid), job: "Settles the baby and changes diapers; brings the baby to you only to feed (or gives a pumped bottle). You sleep."),
                    Shift(who: me, from: clock(mid), to: clock(wake), job: "Feeds and settles. Your partner sleeps, with earplugs if needed.")]
        }
        return [Shift(who: me, from: clock(bed), to: clock(mid), job: "Every feed and diaper. Your partner sleeps in another room if possible."),
                Shift(who: partner, from: clock(mid), to: clock(wake), job: "Every feed and diaper. You sleep, with the door closed.")]
    }
    static func clock(_ m: Int) -> String {
        let h = (m / 60) % 24, mm = m % 60
        return String(format: "%d:%02d %@", h % 12 == 0 ? 12 : h % 12, mm, h < 12 ? "am" : "pm")
    }

    /// The baby's well-child visits in the first six months, when US pediatricians screen mothers for depression (AAP).
    static func nextCheckup(_ birth: String) -> (String, Int)? {
        guard AppStore.date(fromKey: birth) != nil else { return nil }
        let age = BabyLog.ageDays(birth)
        guard age >= 0 else { return nil }
        let visits = [("1-month", 30), ("2-month", 61), ("4-month", 122), ("6-month", 183)]
        return visits.first { $0.1 >= age - 7 }.map { ($0.0, $0.1 - age) }
    }

    /// A plain summary of the self-checks and daily moods, for her to show her doctor if she chooses.
    static func doctorSummary(_ checks: [Postpartum.Check], _ moods: [String: Int], _ today: String = AppStore.dayKey()) -> String {
        var s = "HolySteps — how I've been feeling (self-reported, for my doctor)\n\n"
        if !checks.isEmpty {
            s += "Mood self-checks (PHQ-9 depression, GAD-2 anxiety):\n"
            for c in checks.sorted(by: { $0.date < $1.date }).suffix(8) {
                s += "• \(c.date): PHQ-9 \(c.depression)/27, GAD-2 \(c.anxiety)/6" + (c.selfHarm ? " — answered above 'not at all' on the self-harm question" : "") + "\n"
            }
            s += "\n"
        }
        let recent = (0..<28).compactMap { moods[BodyEnergy.plus(today, -$0)] }
        if !recent.isEmpty {
            s += "Daily mood, last 4 weeks (\(recent.count) days logged): \(recent.filter { $0 <= 2 }.count) days low or very low, \(recent.filter { $0 >= 4 }.count) days good or great.\n"
        }
        if checks.isEmpty && recent.isEmpty { s += "Nothing logged yet.\n" }
        return s
    }

    // MARK: Content

    static let tasks = ["Bring a meal", "Do a load of laundry", "Hold the baby so I can sleep", "Do a grocery run", "Clean up", "Drive to an appointment", "Sit with me", "Check in by text"]

    static func askMessage(_ name: String, _ task: String) -> String {
        "Hi \(name), I could really use a hand right now. Would you be able to \(task.prefix(1).lowercased() + task.dropFirst()) this week? It would mean a lot."
    }
    /// The button under a helper: "Ask Sam to bring a meal ›".
    static func askLabel(_ name: String, _ task: String) -> String {
        let t = tr(task)
        // One line to translate, so Spanish can put the words in its own order.
        return tr("Ask {0} to {1} ›").replacingOccurrences(of: "{1}", with: t.prefix(1).lowercased() + String(t.dropFirst()))
            .replacingOccurrences(of: "{0}", with: name)
    }
    static func partnerMessage(_ role: Postpartum.Role) -> String {
        role == .MOM ? "I'm having a really hard time and I don't want to keep it to myself. Can we talk tonight, just us?"
                     : "I'm struggling more than I've let on since the baby came. Can we talk tonight?"
    }

    /// How depression often looks in new dads and partners — rarely just "sad".
    static let dadSigns = [
        "Snapping at people, short temper, or anger that feels out of proportion",
        "Working late, staying in the car, or finding reasons not to be home",
        "Drinking more, gaming or scrolling for hours to switch off",
        "Feeling numb, cut off, or like the baby isn't really yours to bond with",
        "Aches, headaches or stomach trouble with no clear cause",
        "Taking risks you wouldn't normally take",
    ]
    static let dadNote = "About 1 in 10 new dads get depressed, and it's most likely 3 to 6 months after the birth, or when mom is struggling too. It's treatable, and getting help makes you a better dad, not a weaker one."

    struct Session: Identifiable { let id, title, blurb: String; let steps: [String] }
    /// Five-minute sessions written to be read one-handed during a feed: one short step per screen.
    static let sessions: [Session] = [
        Session(id: "calm", title: "Calm in five", blurb: "Slow your body down, even with a baby in your arms.", steps: [
            "Let your shoulders drop. You don't have to fix anything in the next five minutes.",
            "Breathe in through your nose for a count of four.",
            "Breathe out slowly through your mouth for a count of six. A long breath out tells your body it's safe.",
            "Do that five more times. Count them on the baby's fingers if that helps.",
            "Notice the weight of the baby against you, and the warmth.",
            "Name one thing you can see, one you can hear, and one you can feel.",
            "You got through the last five minutes. That's enough for right now.",
        ]),
        Session(id: "bad_parent", title: "\"Am I a bad parent?\"", blurb: "For the guilt that shows up at 3 am.", steps: [
            "The fact that you're worried about being a good parent is a sign that you care. Bad parents don't ask this question.",
            "Notice the thought word for word. Maybe: \"I'm failing at this.\"",
            "Now add four words in front of it: \"I'm having the thought that I'm failing at this.\" It's a thought, not a fact.",
            "Ask: what would I say to a friend who was this tired and doing this much?",
            "Say that to yourself, out loud or in your head.",
            "Babies need a parent who is good enough, not perfect. Feeding, holding and showing up is good enough.",
        ]),
        Session(id: "scary_thoughts", title: "Scary thoughts", blurb: "Frightening thoughts about the baby getting hurt are very common.", steps: [
            "Many new parents get sudden, horrible thoughts: dropping the baby, the baby drowning, even hurting them. Most never say it out loud.",
            "These are called intrusive thoughts. They're common, and they scare you precisely because they're the opposite of what you want.",
            "Having the thought doesn't mean you'll act on it. People with these thoughts are usually extra careful.",
            "Don't argue with it or push it away hard. Notice it — \"there's that scary thought again\" — and let it pass, like a car going by.",
            "If they come often, upset you a lot, or you start avoiding the baby because of them, tell your doctor. It's very treatable.",
            "If you ever feel you might act on a thought, or you're seeing or hearing things others don't, call your local emergency number now, or reach out to a crisis line where you live.",
        ]),
        Session(id: "ground", title: "Right here, right now", blurb: "When everything feels like too much.", steps: [
            "Put both feet flat on the floor.",
            "Name five things you can see.",
            "Four things you can feel: the chair, your clothes, the baby's skin.",
            "Three things you can hear.",
            "Two things you can smell.",
            "One slow breath in, and a longer one out.",
            "This moment is hard, and it will pass. You don't have to get through the whole week right now, just this hour.",
        ]),
    ]

    /// The safety plan's sections, in the order crisis services use (Stanley-Brown).
    static let safetySections: [(String, String)] = [
        ("signs", "My warning signs (thoughts, feelings, situations that come before a crisis)"),
        ("coping", "Things I can do on my own to feel a little better"),
        ("places", "People and places that take my mind off things"),
        ("people", "People I can ask for help (names and numbers)"),
        ("pros", "My doctor, midwife or therapist"),
        ("safe", "How I'll make home safer (for example, someone else holds medicines)"),
        ("reason", "My reasons to keep going"),
    ]

    /// The plan's sections; outside the new-parent season "pros" reads "My doctor, therapist or counselor".
    static func safetySections(newParent: Bool) -> [(String, String)] {
        newParent ? safetySections : safetySections.map { ($0.0, $0.0 == "pros" ? "My doctor, therapist or counselor" : $0.1) }
    }
}

// MARK: - Screens and cards

private struct NpButtonLabel: View {
    let label: String
    var filled = false
    var body: some View {
        T(label).font(.hs(14, .semibold)).foregroundStyle(filled ? .white : HS.text).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 46).padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: 12).fill(filled ? npRose : npRose.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(npRose.opacity(filled ? 0 : 0.4), lineWidth: 1))
    }
}

/// Android's DailyMoodCard: "Today, in one tap", the last 14 days, and a nudge after low days.
struct DailyMoodCard: View {
    let role: Postpartum.Role
    let onFullCheck: () -> Void
    @ObservedObject private var care = NewParentCare.shared
    @ObservedObject private var baby = BabyStore.shared

    var body: some View {
        let today = AppStore.dayKey()
        let mine = care.moods[today]
        let entries = baby.data.entries
        let wakes: [String: Int] = Dictionary(uniqueKeysWithValues: (0..<60).compactMap { i -> (String, Int)? in
            let d = BodyEnergy.plus(today, -i)
            return NewParentCare.nightWakes(entries, d).map { (d, $0) }
        })
        let insight = NewParentCare.nightsInsight(care.moods, wakes)
        let low = NewParentCare.lowStreak(care.moods)
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("Today, in one tap").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xE11D48))
                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { v in
                        let on = mine == v
                        Button { care.setMood(v) } label: {
                            VStack(spacing: 2) {
                                D(["", "😞", "🙁", "😐", "🙂", "😊"][v]).font(.scaled(22))
                                T(NewParentCare.moodWords[v]).font(.hs(10)).foregroundStyle(HS.textSecondary).multilineTextAlignment(.center).lineLimit(2)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(on ? npRose.opacity(0.18) : HS.cardFill))
                            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? npRose : HS.overlay(0.08), lineWidth: 1))
                        }
                        .buttonStyle(.plain).accessibilityLabel(tr(NewParentCare.moodWords[v])).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 8)
                let days = (0..<14).reversed().map { BodyEnergy.plus(today, -$0) }
                if days.contains(where: { care.moods[$0] != nil }) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(days, id: \.self) { d in
                            let v = care.moods[d]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(v == nil ? HS.overlay(0.10) : (v! <= 2 ? npRose.opacity(0.75) : HS.body.opacity(0.6)))
                                .frame(height: v == nil ? 3 : 40 * CGFloat(v!) / 5)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 40).padding(.top, 12)
                    T("Last 14 days").font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 4)
                }
                if (mine ?? 5) <= 2 || low >= 5 {
                    T(low >= 5 ? "You've had \(low) low days in the last two weeks. That's more than tiredness. Please take the full check, and tell someone you trust."
                      : "I'm sorry today is hard. You don't have to carry it alone.")
                        .font(.hs(14)).foregroundStyle(HS.text).padding(.top, 12)
                    HStack(spacing: 8) {
                        ShareLink(item: tr(NewParentCare.partnerMessage(role))) { NpButtonLabel(label: "Tell my partner") }.buttonStyle(.plain)
                        Button(action: onFullCheck) { NpButtonLabel(label: "Take the full check") }.buttonStyle(.plain)
                    }
                    .padding(.top, 8)
                } else if role != .SUPPORTER {
                    ShareLink(item: tr(NewParentCare.partnerMessage(role))) {
                        T("Can't say it out loud? Tell my partner ›").font(.hs(13, .semibold)).foregroundStyle(HS.readable(0xE11D48)).padding(.vertical, 8)
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                }
                if let insight { T(insight).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.top, 8) }
                if insight == nil && !baby.data.babies.isEmpty && (1...5).contains(care.moods.count) {
                    T("Keep tapping each day. With the baby's nights logged too, you'll see how sleep is affecting you.").font(.hs(12)).foregroundStyle(HS.textMuted).padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Android's CheckupCard: the baby's next well-child visit, when the doctor should ask about mom, and a summary to share.
struct NewParentCheckupCard: View {
    let role: Postpartum.Role
    @ObservedObject private var care = NewParentCare.shared
    @ObservedObject private var baby = BabyStore.shared

    var body: some View {
        let b = baby.data.babies.first { $0.id == baby.data.current } ?? baby.data.babies.first
        let next = b.flatMap { NewParentCare.nextCheckup($0.birth) }
        let name = (b?.name.isEmpty ?? true) ? tr("Baby") : b!.name
        let who = role == .MOM ? tr("you're") : tr("mom is")
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("At the doctor").font(.hs(12, .bold)).foregroundStyle(HS.readable(0xE11D48))
                D(next == nil ? tr("Pediatricians are supposed to ask moms how they're doing at the baby's 1, 2, 4 and 6-month visits. Use those visits: you can talk about yourself too.")
                  : next!.1 > 0 ? tr("\(name)'s \(next!.0) checkup is in about \(next!.1) day\(next!.1 == 1 ? "" : "s"). The doctor should ask how \(who) doing. Be honest: it's what the question is for.")
                  : tr("\(name)'s \(next!.0) checkup is around now. The doctor should ask how \(who) doing. Be honest: it's what the question is for."))
                    .font(.hs(14)).foregroundStyle(HS.text).padding(.top, 6)
                if role != .SUPPORTER {
                    ShareLink(item: NewParentCare.doctorSummary(Postpartum.checks.filter { $0.role == role }, care.moods)) {
                        NpButtonLabel(label: "Share my check-ins with my doctor")
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                    T("Opens your phone's share options, so you choose where it goes. Nothing is sent otherwise.").font(.hs(11)).foregroundStyle(HS.textMuted).padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Android's DadSignsCard: how depression often looks in new dads, with a nudge from the week's drinks.
struct DadSignsCard: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject private var body_ = BodyStore.shared
    var body: some View {
        let drinks = (0...6).reduce(0) { acc, i in acc + (body_.habits[BodyEnergy.plus(AppStore.dayKey(), -i)]?.first ?? 0) }
        GlassCard {
            VStack(alignment: .leading, spacing: 0) {
                T("In dads it often looks like this").font(.hs(15, .semibold)).foregroundStyle(HS.text).padding(.bottom, 6)
                ForEach(NewParentCare.dadSigns, id: \.self) { D("• " + tr($0)).font(.hs(14)).foregroundStyle(HS.textSecondary).padding(.vertical, 2) }
                T(NewParentCare.dadNote).font(.hs(13)).foregroundStyle(HS.text).padding(.top, 8)
                if drinks >= 10 {
                    T("You've logged \(drinks) drinks this week. Drinking more is one of the most common ways depression shows up in dads.")
                        .font(.hs(13)).foregroundStyle(HS.readable(0xE11D48)).padding(.top, 8)
                }
                NavigationLink { BodyBasicsView(part: .habits).environmentObject(store) } label: {
                    T("Track drinks and late nights in Habits ›").font(.hs(13, .semibold)).foregroundStyle(HS.faith).padding(.vertical, 10)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A page in the new-parents area: kicker, title, intro, then the content.
private struct NpPage<Content: View>: View {
    let kicker, title, intro: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        ZStack {
            HSBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    T(kicker).font(.hs(12, .bold)).foregroundStyle(HS.readable(0xE11D48))
                    T(title).font(.hs(24)).foregroundStyle(HS.text).accessibilityAddTraits(.isHeader)
                    T(intro).font(.hs(13)).foregroundStyle(HS.textSecondary).padding(.bottom, 4)
                    content()
                }
                .padding(20).padding(.bottom, 40)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Android's HelpListScreen.
struct HelpListView: View {
    @ObservedObject private var care = NewParentCare.shared
    @State private var name = ""
    var body: some View {
        NpPage(kicker: "🤝 NEW PARENTS", title: "Your help list", intro: "People have offered to help. This makes it easy to say yes: pick a job, and send a ready-made ask from your own phone.") {
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    T("Who has offered to help?").font(.hs(14, .semibold)).foregroundStyle(HS.text)
                    HStack(spacing: 8) {
                        TextField(tr("Name"), text: $name).textFieldStyle(.roundedBorder)
                        Button { care.addHelper(name); name = "" } label: { NpButtonLabel(label: "Add", filled: true).frame(width: 80) }.buttonStyle(.plain)
                    }
                }
            }
            if care.helpers.isEmpty {
                T("Think of family, friends, neighbors, people from church or work. Most people want to help but don't know how.").font(.hs(13)).foregroundStyle(HS.textMuted).padding(.horizontal, 4)
            }
            ForEach(care.helpers, id: \.name) { h in
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            D(h.name).font(.hs(16, .semibold)).foregroundStyle(HS.text)
                            Spacer()
                            Button { care.removeHelper(h.name) } label: { T("Remove").font(.hs(13)).foregroundStyle(HS.textMuted).padding(8) }.buttonStyle(.plain)
                        }
                        T("Good at:").font(.hs(12)).foregroundStyle(HS.textMuted)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                            ForEach(NewParentCare.tasks, id: \.self) { t in
                                let on = h.tasks.contains(t)
                                Button { care.toggleTask(h.name, t) } label: {
                                    T(t).font(.hs(12)).foregroundStyle(on ? HS.text : HS.textSecondary).multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 6)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(on ? npRose.opacity(0.16) : HS.cardFill))
                                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(on ? npRose.opacity(0.5) : HS.overlay(0.08), lineWidth: 1))
                                }
                                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        ForEach(h.tasks, id: \.self) { t in
                            ShareLink(item: tr(NewParentCare.askMessage(h.name, t))) {
                                D(NewParentCare.askLabel(h.name, t))
                                    .font(.hs(14, .semibold)).foregroundStyle(HS.readable(0xE11D48)).padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Android's NightShiftScreen.
struct NightShiftView: View {
    @State private var bed = 22 * 60
    @State private var wake = 6 * 60
    @State private var breast = true
    var body: some View {
        let shifts = NewParentCare.nightShifts(bed: bed, wake: wake, breastfeeding: breast)
        NpPage(kicker: "🌙 NEW PARENTS", title: "Night shifts", intro: "Two exhausted parents do worse than one rested one. Split the night so each of you gets one long, protected stretch of sleep.") {
            GlassCard {
                VStack(spacing: 8) {
                    row("Night starts", $bed)
                    row("Night ends", $wake)
                    HStack(spacing: 8) {
                        Button { breast = true } label: { NpButtonLabel(label: "Breastfeeding", filled: breast) }.buttonStyle(.plain)
                        Button { breast = false } label: { NpButtonLabel(label: "Bottle", filled: !breast) }.buttonStyle(.plain)
                    }
                }
            }
            SectionHeader(title: "Your plan").padding(.horizontal, -20)
            if shifts.isEmpty { T("Make the night at least four hours long.").font(.hs(14)).foregroundStyle(HS.textMuted) }
            ForEach(shifts, id: \.from) { s in
                GlassCard {
                    VStack(alignment: .leading, spacing: 2) {
                        D("\(s.from) – \(s.to): \(s.who) " + tr("on duty")).font(.hs(15, .semibold)).foregroundStyle(HS.text)
                        T(s.job).font(.hs(14)).foregroundStyle(HS.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if !shifts.isEmpty {
                ShareLink(item: tr("Our night plan:") + "\n" + shifts.map { "\($0.from)–\($0.to): \($0.who) — \(tr($0.job))" }.joined(separator: "\n")) {
                    NpButtonLabel(label: "Send the plan to my partner", filled: true)
                }
                .buttonStyle(.plain)
                T("Tip: whoever is off duty sleeps somewhere they can't hear the baby, with earplugs or a fan on. Swap the order every few nights if that's fairer.")
                    .font(.hs(12)).foregroundStyle(HS.textMuted)
            }
        }
    }
    private func row(_ label: String, _ v: Binding<Int>) -> some View {
        HStack {
            T(label).font(.hs(15)).foregroundStyle(HS.text)
            Spacer()
            Button { v.wrappedValue = (v.wrappedValue - 30 + 1440) % 1440 } label: { NpButtonLabel(label: "−").frame(width: 50) }.buttonStyle(.plain)
                .accessibilityLabel(tr("Earlier"))
            D(NewParentCare.clock(v.wrappedValue)).font(.hs(15, .semibold)).foregroundStyle(HS.text).frame(width: 92)
            Button { v.wrappedValue = (v.wrappedValue + 30) % 1440 } label: { NpButtonLabel(label: "+").frame(width: 50) }.buttonStyle(.plain)
                .accessibilityLabel(tr("Later"))
        }
    }
}

/// Android's NpSessionsScreen and NpSessionScreen: one-handed, big text, tap anywhere for the next step.
struct NpSessionsView: View {
    var body: some View {
        NpPage(kicker: "🫶 NEW PARENTS", title: "Five minutes for you", intro: "Short sessions you can do one-handed, even mid-feed: big text, tap anywhere for the next step.") {
            ForEach(NewParentCare.sessions) { s in
                NavigationLink { NpSessionView(session: s) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        T(s.title).font(.hs(17, .semibold)).foregroundStyle(HS.text)
                        T(s.blurb).font(.hs(13)).foregroundStyle(HS.textSecondary)
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 16).fill(HS.cardFill))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct NpSessionView: View {
    let session: NewParentCare.Session
    @State private var step = 0
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let last = step >= session.steps.count - 1
        ZStack {
            HSBackground()
            VStack(alignment: .leading, spacing: 0) {
                T(session.title).font(.hs(14, .bold)).foregroundStyle(HS.readable(0xE11D48)).padding(.top, 12)
                Spacer()
                T(session.steps[step]).font(.hs(26, .medium)).foregroundStyle(HS.text)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(session.steps.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2).fill(i <= step ? npRose : HS.overlay(0.12)).frame(height: 4)
                    }
                }
                T(last ? "Tap to finish" : "Tap anywhere for the next step").font(.hs(13)).foregroundStyle(HS.textMuted)
                    .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 28)
            }
            .padding(.horizontal, 28)
        }
        .contentShape(Rectangle())
        .onTapGesture { if last { dismiss() } else { step += 1 } }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(tr(last ? "Finish" : "Next step"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Android's SafetyPlanScreen (Stanley-Brown sections), kept only on this phone.
/// `general` true is the same plan opened from a crisis card outside the new-parent pages (Faith Chat, the journal),
/// so its first line doesn't speak about a baby.
struct NpSafetyPlanView: View {
    var general = false
    @ObservedObject private var care = NewParentCare.shared
    private var planText: String {
        var parts: [String] = []
        for (k, t) in NewParentCare.safetySections(newParent: !general) {
            let v = care.plan[k] ?? ""
            parts.append(tr(t) + ":\n" + (v.isEmpty ? "—" : v))
        }
        return tr("My safety plan") + "\n\n" + parts.joined(separator: "\n\n") + "\n\n" + tr("Crisis help: call your local emergency number, or reach out to a crisis line where you live.")
    }
    var body: some View {
        NpPage(kicker: "🛟 YOUR SAFETY PLAN", title: "For the hardest moments", intro: "Fill this in on a calmer day, so it's ready if a hard moment comes. Kept only on this phone, never uploaded or backed up.") {
            GlassCard {
                VStack(alignment: .leading, spacing: 10) {
                    T(general ? "If you might act on thoughts of suicide or of hurting yourself, call your local emergency number now, or reach out to a crisis line where you live."
                      : "If you might act on thoughts of suicide or of hurting yourself or your baby, call your local emergency number now, or reach out to a crisis line where you live.").font(.hs(15, .semibold)).foregroundStyle(HS.text)
                    Link(destination: CrisisWords.directory) {
                        T(CrisisWords.findHelpline).font(.hs(13, .semibold)).foregroundStyle(HS.gold).frame(minHeight: 44)
                    }
                }
            }
            ForEach(Array(NewParentCare.safetySections(newParent: !general).enumerated()), id: \.offset) { i, sec in
                GlassCard {
                    VStack(alignment: .leading, spacing: 6) {
                        D("\(i + 1). " + tr(sec.1)).font(.hs(14, .semibold)).foregroundStyle(HS.text)
                        TextField("", text: Binding(get: { care.plan[sec.0] ?? "" }, set: { care.setPlan(sec.0, $0) }), axis: .vertical)
                            .lineLimit(2...8).textFieldStyle(.roundedBorder)
                    }
                }
            }
            T("Tip: take a screenshot of this, or share it with someone you trust, so it's there when you need it most.").font(.hs(12)).foregroundStyle(HS.textMuted)
            ShareLink(item: planText) {
                NpButtonLabel(label: "Share my plan with someone I trust")
            }
            .buttonStyle(.plain)
        }
    }
}
