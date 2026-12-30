import Foundation
import SwiftUI

// ═══════════════════════════════════════════════════════════════════════════════
// Teen Mode, Phase 1 ("solo"): /home/claude/audit/teen-13plus.md §4A and §5, teen-legal-package.md §0.
// One switch drives everything: the age band on this phone. 13–17 is Teen Mode; under 13 is blocked; 18+ is the adult
// app as it was. Only the band is kept (and the day it was checked), never a birth date. In Phase 1 a teen has no
// registered account: anonymous sign-in only, no email, username, profile or discoverability.
// ═══════════════════════════════════════════════════════════════════════════════

/// The age group this phone's person is in (TEEN-CONTRACT.md §1.1). The phone keeps "13-17" or "18+" and the day the
/// gate was passed, nothing more; the server gets "teen" or "adult" (`serverValue`). `under13` is never stored or sent:
/// no account is made for it.
enum AgeBand: String, Codable, CaseIterable, Comparable {
    case under13 = "under13", teen = "13-17", adult = "18+"

    var isTeen: Bool { self == .teen }
    var serverValue: String? { self == .teen ? "teen" : self == .adult ? "adult" : nil }
    private var rank: Int { AgeBand.allCases.firstIndex(of: self) ?? 0 }
    static func < (a: AgeBand, b: AgeBand) -> Bool { a.rank < b.rank }

    /// The band for an age in whole years.
    static func of(age: Int) -> AgeBand { age < 13 ? .under13 : age < 18 ? .teen : .adult }
}

/// The neutral age gate (FTC standard; legal drafts §1): month and year of birth with an empty picker, no hint before
/// the answer. Apple's Declared Age Range answer comes first when the phone has one, and a typed date can never move
/// it up (California AB 1043: the platform signal is the primary indicator). Under 13: no account, no data, and no
/// retry on this phone for 24 hours.
enum AgeGate {
    static let bandKey = "ageBand"
    static let checkedKey = "ageGateDay"
    static let sourceKey = "ageBandSource"
    static let blockedUntilKey = "ageGateBlockedUntil"
    static let retryHours: Double = 24

    enum Source: String { case store, typed, earlier, raised }

    // MARK: Pure (tested)

    /// Age in whole years from a birth year and, when given, a month (1–12). With only a year, or in the birth month
    /// itself, the birthday is taken as not yet passed: the younger answer is always the safer one.
    static func age(birthYear: Int, birthMonth: Int?, now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Int {
        let c = calendar.dateComponents([.year, .month], from: now)
        let year = c.year ?? 0, month = c.month ?? 1
        var age = year - birthYear
        if let m = birthMonth, (1...12).contains(m) {
            if month <= m { age -= 1 }
        } else {
            age -= 1
        }
        return max(0, age)
    }

    static func band(birthYear: Int, birthMonth: Int?, now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> AgeBand {
        AgeBand.of(age: age(birthYear: birthYear, birthMonth: birthMonth, now: now, calendar: calendar))
    }

    /// Apple's Declared Age Range answer for the gates 13 and 18: no lower bound means under 13; an upper bound under 18
    /// means a minor, whatever the lower bound says.
    static func band(lowerBound: Int?, upperBound: Int?) -> AgeBand {
        guard let lower = lowerBound, lower >= 13 else { return .under13 }
        if let upper = upperBound, upper < 18 { return .teen }
        return lower >= 18 ? .adult : .teen
    }

    /// The store's answer wins: a typed date can make the band younger (more protective), never older.
    static func combine(signal: AgeBand?, typed: AgeBand?) -> AgeBand? {
        switch (signal, typed) {
        case let (s?, t?): return min(s, t)
        case let (s?, nil): return s
        case let (nil, t?): return t
        default: return nil
        }
    }

    /// Whether the gate is still closed after an under-13 answer.
    static func isBlocked(blockedUntil: Double, now: Date = Date()) -> Bool { blockedUntil > now.timeIntervalSince1970 }

    // MARK: On this phone

    private static var d: UserDefaults { .hs }

    /// The saved band; nil until the gate has been answered (new installs, and people who used the app before it).
    static var band: AgeBand? {
        guard let raw = d.string(forKey: bandKey), let b = AgeBand(rawValue: raw), b != .under13 else { return nil }
        return b
    }
    static var blocked: Bool { isBlocked(blockedUntil: d.double(forKey: blockedUntilKey)) }
    /// New installs only: an existing install without a band keeps the adult app until it answers (FirstRun, grace).
    static var needsCheck: Bool { FirstRunPlan.needsBlockingAgeGate(bandPresent: band != nil, graceActive: FirstRun.ageGraceActive) }

    /// Records the answer. Under 13 keeps nothing but the 24-hour "check failed" flag on this phone.
    @discardableResult
    static func record(_ b: AgeBand, source: Source, now: Date = Date()) -> AgeBand {
        if b == .under13 {
            d.removeObject(forKey: bandKey)
            d.set(now.addingTimeInterval(retryHours * 3600).timeIntervalSince1970, forKey: blockedUntilKey)
            return b
        }
        let was = band
        // A store signal or an earlier teen answer can't be moved up by typing: only the server's raise (at 18) does that.
        if let was, was.isTeen, b == .adult, source != .raised { return was }
        d.set(b.rawValue, forKey: bandKey)
        d.set(AppActive.day(now), forKey: checkedKey)
        d.set(source.rawValue, forKey: sourceKey)
        d.removeObject(forKey: blockedUntilKey)
        if b.isTeen { TeenProfile.enteredTeenMode(from: was) }
        d.removeObject(forKey: TeenServer.sentKey)   // tell the server (TEEN-CONTRACT §2.1) at the next chance
        return b
    }

    /// Someone who already told the app they're 18 or older (the AI age question, before this gate existed) isn't
    /// asked again: that answer becomes "adult". Everyone else answers the gate once.
    static func adoptEarlierAnswer() {
        guard needsCheck, !blocked, AIAge.confirmed else { return }
        record(.adult, source: .earlier)
    }

    /// Erase everything: the band goes too, so the gate asks again.
    static func clear() {
        for k in [bandKey, checkedKey, sourceKey, TeenServer.sentKey] { d.removeObject(forKey: k) }
    }
}

/// What Teen Mode hides and what it adds (teen-13plus.md §4A). Every hidden screen is unreachable four ways: it isn't in
/// a tab, search doesn't list it, a link or a reminder can't open it, and the screen itself refuses to draw (TeenGuard).
enum TeenProfile {
    static var isTeen: Bool { AgeGate.band?.isTeen == true }

    /// Phase 2 (a verified parent linked to the teen) stays off until a lawyer signs off. Nothing reads it as true.
    static let parentCompanionEnabled = false

    /// Every screen (SwiftUI view type) Teen Mode hides, with why. TeenGuard(screen:) at the top of each one checks
    /// this list, and TeenProfileTests checks every name here has that guard in the sources.
    static let hiddenScreens: [String: String] = [
        // Community, contact and live (no contact with unknown people; no account holder on a social service)
        "PrayerWallView": "community", "LeaguesView": "community", "DuelsView": "community", "CommitmentsView": "community",
        "CycleCirclesView": "community", "CirclesView": "community", "CircleDetailView": "community", "LiveRoomsView": "community",
        "LiveRoomScreen": "community", "FamilyRelayView": "community", "ReadingTogetherView": "community", "ChurchTab": "community",
        "ChurchHomeView": "community", "FaithGroupsView": "community", "CommunityView": "community", "JoinInviteView": "community",
        // Location sharing and SOS to contacts (until Phase 2)
        "SafetyCircleView": "location",
        // Partner, couple and referral links
        "PartnerCoachingView": "partner", "SupportHerCycleView": "partner", "SharePartnerCycleCard": "partner",
        "AccountabilityPartnerView": "partner", "FriendStreakCard": "partner", "ReferralCard": "money", "ReferralView": "money",
        // AI
        "FaithCoachView": "ai", "AdaptiveCoachView": "ai",
        // Adult life stages and adult health
        "VitalityView": "adult", "PostpartumView": "adult", "NewParentsEntryCard": "adult", "PregnancyToolsView": "adult",
        "PregnancyCard": "adult", "PregnancySettings": "adult", "BabyView": "adult", "BabyMilestonesView": "adult",
        "KidsProfilesView": "adult", "CycleMoodTestsView": "adult", "FertilitySignsCard": "adult", "BirthControlCard": "adult",
        "TemperatureView": "adult", "MoodCheckView": "adult", "ScreenerView": "adult", "CalmCheckView": "adult",
        "BloodPressureView": "adult", "BodyBasicsView": "adult", "CheckupsView": "adult", "FastingView": "adult",
        "WomensCycleView": "adult", "MensWellnessView": "adult",
        // Mind Companion: Grace speaking to an adult man or woman (Android routes it nowhere a teen can reach).
        "MindCompanionView": "adult",
        // Accounts and linking (Phase 1 teens have no registered account; their cycle never leaves the phone)
        "AccountScreen": "account", "LinkFromURLView": "account", "LinkComputerView": "account", "BackupView": "account",
    ]

    /// The views in that list that are cards inside other screens: they simply aren't drawn.
    static let hiddenCards: Set<String> = ["SharePartnerCycleCard", "FriendStreakCard", "ReferralCard", "NewParentsEntryCard",
                                           "PregnancyCard", "FertilitySignsCard", "BirthControlCard"]

    static func hides(screen: String, teen: Bool = isTeen) -> Bool { teen && hiddenScreens[screen] != nil }

    /// Search titles (AppFeature) Teen Mode hides. Reminders ("feature:<title>") and links open screens through the
    /// same list, so these can't be opened that way either.
    static let hiddenFeatures: Set<String> = [
        "Blood pressure", "Faith Chat", "Adaptive Coach", "Accountability partner", "Mood check-in", "Kids profiles", "Groups",
        "Reading together", "Weekly league", "Scripture duels", "Safety circle", "Partner coaching", "Prayer Wall", "Habit Circles",
        "Family Faith Relay", "My church", "Live rooms", "Calm Check", "Temperature & fever", "Baby tracker", "Challenges", "Fasting",
        "Body basics", "Checkups & self-checks", "Cycle Circles", "Mood and tests", "Pregnancy tools", "New parents",
        "Men's wellness", "Support your partner's cycle", "Vitality", "Cycle", "Men", "Wellness", "Backup & restore",
    ]

    /// Search words that point at adult topics: a teen's search for them finds nothing.
    static let adultWords = ["pregnan", "fertil", "ovulat", "menopaus", "postpartum", "baby", "newborn", "conceive", "ttc",
                             "contracept", "birth control", "libido", "sex", "husband", "wife", "spouse", "marriage", "divorce",
                             "dating", "alcohol", "drink", "weight loss", "calorie", "kcal", "prostate", "mammogram"]

    /// Tiles on the tabs (ToolSection) that point at a hidden screen: in Teen Mode they're left out of the list, not
    /// redirected (same as Android's Teen Mode lists). Matched by the tile's English title.
    static let hiddenTools: Set<String> = hiddenFeatures.union([
        "Faith Leagues", "Scripture Duels", "Read together", "Kids Profiles", "Leagues", "Commitments", "Partner Coaching",
        "Know your numbers", "Checkups", "Preconception checkups", "New-parent support", "Help list", "Safety plan",
        "Body energy", "Food & water",
        // Profile rows: no account, sign-in or backup in Phase 1 (legal package §0), and no people features.
        "Invite a friend", "Account", "Backup & restore", "Link a computer", "Family Relay", "Blocked people",
    ])
    static func showsTool(_ title: String, teen: Bool = isTeen) -> Bool { !teen || !hiddenTools.contains(title) }

    static func filter(_ list: [AppFeature]) -> [AppFeature] {
        list.filter { !hiddenFeatures.contains($0.title) }
    }

    static func allows(feature title: String, teen: Bool = isTeen) -> Bool { !teen || !hiddenFeatures.contains(title) }

    /// Whether a link, Siri shortcut or tapped reminder may open this in Teen Mode.
    static func allows(_ route: QuickRoute, teen: Bool = isTeen) -> Bool {
        guard teen else { return true }
        switch route {
        case .faithCoach, .invite, .link: return false
        case .feature(let t): return allows(feature: AppFeature.renamed(t), teen: true)
        case .sermon(let id): return SermonLibrary.sermon(id).map { allowsSermon(title: $0.title + " " + $0.subtitle, text: $0.script) } ?? false
        case .prayerWalk, .breathPrayer, .sanctuary, .routine, .youthCode: return true
        // Reaches the screen so a teen sees the Teen Mode message there (TeenGuard "DuelsView"); the screen shows no
        // challenge, no nickname list and no share (owner decision: no teen challenges in this version).
        case .duelChallenge: return true
        // A teen sees "My groups" there; the link's token is ignored (TREE-CONTRACT D6: no prompt, no write).
        case .faithFamily: return true
        // Teen Mode has no study cards (no death, dementia, disease or depression figures).
        case .stepMilestone: return false
        }
    }

    /// Adult sermons and topics (marriage, divorce, singleness and waiting, sexuality) stay out of Teen Mode
    /// (§4A "Dating-adjacent content" and "Adult sermons"): by title, and by the subject the text is about.
    static let adultSermonWords = ["marriage", "married", "divorce", "single", "singleness", "dating", "spouse", "husband", "wife",
                                   "adultery", "infidel", "lust", "sexual", "pregnan", "miscarriage", "menopause", "widow",
                                   "matrimonio", "divorcio", "soltería", "soltero", "soltera", "embarazo", "infidelidad"]
    static func allowsSermon(title: String, text: String = "") -> Bool {
        let t = title.lowercased()
        if adultSermonWords.contains(where: { t.contains($0) }) { return false }
        // The text itself: a sermon that keeps coming back to marriage or sex is adult, whatever its title.
        let body = text.lowercased()
        let hits = adultSermonWords.reduce(0) { $0 + body.components(separatedBy: $1).count - 1 }
        return hits < 3
    }

    // MARK: Turning into Teen Mode

    /// Moving into Teen Mode (a new teen, or an adult answer replaced by a younger one): adult settings that could show
    /// adult content are reset, and sexual-activity logs are deleted (§4A: "Delete any value if an adult account is
    /// downgraded to teen"). Nothing is uploaded; it all happens on this phone.
    static func enteredTeenMode(from: AgeBand?) {
        let d = UserDefaults.hs
        d.set("CYCLING", forKey: "lifeStage")
        if let g = d.string(forKey: "cycleGoal"), !["TRACK", "SYMPTOMS", "WELLNESS"].contains(g) { d.set("TRACK", forKey: "cycleGoal") }
        d.removeObject(forKey: "signsSex")
        // No AI for under-18s, whatever was answered before.
        AIAge.clear()
        Task { @MainActor in TeenStore.shared.reload() }
    }
}

/// Quiet hours for teens: no notifications from 10 pm to 6 am (NY SAFE for Kids, CA AB 1709), and none of the
/// engagement kind at any hour (streak-loss, nudges, "come back" and plan reminders). Only reminders a teen set
/// themselves are kept, and only outside quiet hours. The teen's own wake-up alarm is an alarm, not a notification.
enum TeenQuiet {
    static let startHour = 22
    static let endHour = 6
    /// Identifier prefixes (NotificationBudget.order) that are engagement, not something the teen asked for.
    static let engagementPrefixes = ["dayNudge", "rhythm.", "weeklyRecap", "plan", "trial", "streak", "review", "comeback",
                                     "firstWeek", "duel", "league", "relay", "circle", "partner", "safety", "baby-feed", "pp-",
                                     "bc.", "fast.", "bp.", "checkup."]
    static let alwaysKept = ["wake"]

    static func isQuiet(hour: Int, minute: Int = 0) -> Bool { hour >= startHour || hour < endHour }
    static func isQuiet(_ date: Date, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return isQuiet(hour: c.hour ?? 12, minute: c.minute ?? 0)
    }

    /// Whether a pending notification may stay for a teen.
    static func keeps(id: String, fireDate: Date?, calendar: Calendar = .current) -> Bool {
        if alwaysKept.contains(where: { id.hasPrefix($0) }) { return true }
        if engagementPrefixes.contains(where: { id.hasPrefix($0) }) { return false }
        guard let fireDate else { return true }
        return !isQuiet(fireDate, calendar: calendar)
    }

    /// Whether to show one that arrives while the app is open (a push from the server, or a local one).
    static func presents(id: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        keeps(id: id, fireDate: now, calendar: calendar)
    }
}

/// Teen Mode's own on-phone state: the gentle streak, "Done for today", the youth-group code's plan, the Phone Fast and
/// first-period status. Nothing here leaves the phone; it's left out of HolySteps' cloud backup with the cycle.
@MainActor
final class TeenStore: ObservableObject {
    static let shared = TeenStore()
    private let d = UserDefaults.hs

    @Published var doneDays: Set<String> = []
    @Published var streakHidden = false
    @Published var noFirstPeriodYet = false
    @Published var youthPlan: YouthPlan?
    @Published var fastKind: String?
    @Published var fastDays: Set<String> = []
    @Published var walkPrayDays: Set<String> = []
    @Published var graceDay = 1

    struct YouthPlan: Codable, Equatable {
        let code: String
        let plan: String
        let start: String
        let welcome: String?
        let label: String?
    }

    private init() { reload() }

    func reload() {
        doneDays = Set(d.stringArray(forKey: "teen.doneDays") ?? [])
        // Hidden by default (decision 8, LEGAL-ANSWERS 3.5): shown only after "Show my monthly count".
        streakHidden = !d.bool(forKey: "teen.monthCountShown")
        noFirstPeriodYet = d.bool(forKey: "teen.noFirstPeriod")
        youthPlan = d.data(forKey: "teen.youthPlan").flatMap { try? JSONDecoder().decode(YouthPlan.self, from: $0) }
        fastKind = d.string(forKey: "teen.fastKind")
        fastDays = Set(d.stringArray(forKey: "teen.fastDays") ?? [])
        walkPrayDays = Set(d.stringArray(forKey: "teen.walkPrayDays") ?? [])
        graceDay = max(1, d.integer(forKey: "teen.graceDay"))
    }

    var doneToday: Bool { doneDays.contains(AppStore.dayKey()) }

    /// "Done for today": counts the day, then the app stops suggesting more.
    func markDone(_ date: Date = Date()) {
        doneDays.insert(AppStore.dayKey(date))
        d.set(Array(doneDays.suffix(800)), forKey: "teen.doneDays")
    }
    func setStreakHidden(_ on: Bool) { streakHidden = on; d.set(!on, forKey: "teen.monthCountShown") }
    func setNoFirstPeriod(_ on: Bool) { noFirstPeriodYet = on; d.set(on, forKey: "teen.noFirstPeriod") }
    func setYouthPlan(_ p: YouthPlan?) {
        youthPlan = p
        if let p, let data = try? JSONEncoder().encode(p) { d.set(data, forKey: "teen.youthPlan") } else { d.removeObject(forKey: "teen.youthPlan") }
    }
    func startFast(_ kind: String?) { fastKind = kind; d.set(kind, forKey: "teen.fastKind"); if kind == nil { fastDays = []; d.removeObject(forKey: "teen.fastDays") } }
    func keptFast(_ date: Date = Date()) { fastDays.insert(AppStore.dayKey(date)); d.set(Array(fastDays), forKey: "teen.fastDays"); markDone(date) }
    func walkedAndPrayed(_ date: Date = Date()) { walkPrayDays.insert(AppStore.dayKey(date)); d.set(Array(walkPrayDays), forKey: "teen.walkPrayDays"); markDone(date) }
    func finishedGrace(day: Int) { graceDay = max(graceDay, day + 1); d.set(graceDay, forKey: "teen.graceDay"); markDone() }

    /// Teen Mode has no streak (decision 8): "Days you showed up this month", with no reset and nothing "in a row".
    var streak: Int { MonthDays.count(days: doneDays) }
}

/// The days a teen showed up in the current calendar month (pure, tested). It never resets on a missed day.
enum MonthDays {
    static func count(days: Set<String>, today: Date = Date(), calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: today)
        let prefix = String(format: "%04d-%02d-", c.year ?? 0, c.month ?? 0)
        return days.filter { $0.hasPrefix(prefix) }.count
    }
    static func text(_ n: Int, spanish: Bool) -> String {
        spanish ? "Días que te presentaste este mes: \(n)" : "Days you showed up this month: \(n)"
    }
    static func share(_ n: Int, spanish: Bool) -> String {
        spanish ? "Pasé tiempo con Dios \(n) días este mes. holysteps.org/get" : "I spent time with God \(n) days this month. holysteps.org/get"
    }
}

/// The gentle streak (feature F6): days you showed up, where a missed day is covered by grace on its own: no purchase,
/// no repair, no "you lost it". Two days missed in a row or more start a new count quietly. Pure (tested).
enum GentleStreak {
    static func count(days: Set<String>, today: Date = Date(), calendar: Calendar = .current) -> Int {
        var n = 0, missed = 0
        var day = today
        if !days.contains(AppStore.dayKey(day)) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        for _ in 0..<800 {
            if days.contains(AppStore.dayKey(day)) { n += 1; missed = 0 }
            else { missed += 1; if missed > 1 { break } }
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return n
    }
}
