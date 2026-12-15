import Foundation
import SwiftUI
import UIKit
import UserNotifications
import LocalAuthentication

// ═══════════════════════════════════════════════════════════════════════════════
// Freedom: private help to break free from a habit or addiction (Android's data/Freedom.kt and FreedomStore.kt).
//
// The person tells Freedom what they're fighting once, at setup, so everything inside can help with that
// struggle: the guided urge session, Scripture, practical steps and the right helpline. It never leaves Freedom:
// nothing on Home, in the Faith tab, in notifications, in the AI coach or on any server names it. The data lives
// only on this phone, sealed with SecureStore's device-only key. The one exception is what the person switches on
// themselves: a few numbers shared with an accountability partner (AccountabilityPartner.swift).
// ═══════════════════════════════════════════════════════════════════════════════

/// What someone wants freedom from. `short` reads naturally in "free from …".
enum FreedomKind: String, Codable, CaseIterable, Identifiable {
    case PORN, GAMBLING, ALCOHOL, DRUGS, SMOKING, GAMING, SCROLLING, OTHER, PRIVATE
    var id: String { rawValue }
    /// Not offered in Teen Mode (teen-13plus.md §4A "Freedom"): they map to Something else.
    static let teenHidden: Set<FreedomKind> = [.GAMBLING, .ALCOHOL, .DRUGS]
    var label: String {
        switch self {
        case .PORN: "Pornography"; case .GAMBLING: "Gambling or betting"; case .ALCOHOL: "Alcohol"
        case .DRUGS: "Drugs or pills"; case .SMOKING: "Smoking or vaping"; case .GAMING: "Gaming"
        case .SCROLLING: "Social media or scrolling"; case .OTHER: "Something else"; case .PRIVATE: "I'd rather not say"
        }
    }
    var short: String {
        switch self {
        case .PORN: "pornography"; case .GAMBLING: "gambling"; case .ALCOHOL: "alcohol"; case .DRUGS: "drugs"
        case .SMOKING: "smoking"; case .GAMING: "gaming"; case .SCROLLING: "scrolling"; case .OTHER: "it"; case .PRIVATE: "what holds you"
        }
    }
    var family: UrgeFamily {
        switch self {
        case .PORN: .EYES; case .GAMBLING: .MONEY; case .ALCOHOL, .DRUGS, .SMOKING: .SUBSTANCE
        case .GAMING, .SCROLLING: .SCREEN; case .OTHER, .PRIVATE: .GENERAL
        }
    }
    /// The 30-day plan suggested for it (Android's planIdFor).
    var planId: String {
        switch self {
        case .PORN: "pure_in_heart"; case .GAMBLING: "content"; case .ALCOHOL, .DRUGS: "sober_mind"; default: "free_indeed"
        }
    }
}

/// The guided urge sessions. All of them share one voice pack ("freedom"), so the download never reveals which one is needed.
enum UrgeFamily: String {
    case EYES, MONEY, SUBSTANCE, SCREEN, GENERAL
    var specific: String {
        switch self {
        case .EYES: "Put some distance between you and the screen right now. Turn the phone face down, or step into a room where other people are. You don't have to look. You can make a covenant with your eyes, and God will help you keep it."
        case .MONEY: "The win you're imagining isn't real. What's real is your family, your bills and your peace. Close the app, and step away from your money for tonight. Chasing what you lost only loses more."
        case .SUBSTANCE: "Put some distance between you and the bottle, the pack, or whatever is calling you. Get up and change rooms. Drink a glass of cold water, slowly. Your body is asking for relief, and there are better ways to give it."
        case .SCREEN: "Put the controller or the phone down, and stand up. Look out a window, or step outside for a minute. Your time is a gift from God, and you get to choose what this hour is for."
        case .GENERAL: "Put some distance between you and whatever is pulling at you. Get up, change rooms, and drink a glass of water. Small movements break the loop."
        }
    }
}

struct FreedomRun: Codable, Equatable { var startMs: Int64; var endMs: Int64 }

struct FreedomStruggle: Codable, Equatable, Identifiable {
    var id: String
    var kind: FreedomKind
    /// For OTHER: what it is, in the person's words.
    var customName = ""
    /// Optional private name only they understand ("Goliath", "the habit").
    var nickname = ""
    var why = ""
    var createdMs: Int64
    /// Start of the current clean run.
    var streakStartMs: Int64
    /// Finished clean runs, oldest first.
    var pastRuns: [FreedomRun] = []
    /// Milestones (in days) already celebrated, so a slip never takes them back and backdating can't farm them.
    var milestonesAwarded: Set<Int> = []
    /// The one change they chose after a slip.
    var focusTip = ""
    /// Current day in the 30-day plan (1-based, 0 = not started).
    var planDay = 0
    /// The day key of the last plan day read (one read a day).
    var planLastRead = ""

    init(id: String, kind: FreedomKind, customName: String = "", nickname: String = "", why: String = "", createdMs: Int64, streakStartMs: Int64) {
        self.id = id; self.kind = kind; self.customName = customName; self.nickname = nickname; self.why = why
        self.createdMs = createdMs; self.streakStartMs = streakStartMs
    }

    enum CodingKeys: String, CodingKey { case id, kind, customName, nickname, why, createdMs, streakStartMs, pastRuns, milestonesAwarded, focusTip, planDay, planLastRead }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decode(FreedomKind.self, forKey: .kind)
        customName = try c.decodeIfPresent(String.self, forKey: .customName) ?? ""
        nickname = try c.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        why = try c.decodeIfPresent(String.self, forKey: .why) ?? ""
        createdMs = try c.decodeIfPresent(Int64.self, forKey: .createdMs) ?? 0
        streakStartMs = try c.decodeIfPresent(Int64.self, forKey: .streakStartMs) ?? 0
        pastRuns = try c.decodeIfPresent([FreedomRun].self, forKey: .pastRuns) ?? []
        milestonesAwarded = try c.decodeIfPresent(Set<Int>.self, forKey: .milestonesAwarded) ?? []
        focusTip = try c.decodeIfPresent(String.self, forKey: .focusTip) ?? ""
        planDay = try c.decodeIfPresent(Int.self, forKey: .planDay) ?? 0
        planLastRead = try c.decodeIfPresent(String.self, forKey: .planLastRead) ?? ""
    }

    // ── Streak math ──
    func cleanMs(_ now: Int64) -> Int64 { max(0, now - streakStartMs) }
    func currentDays(_ now: Int64) -> Int { Int(cleanMs(now) / Freedom.dayMs) }
    func totalCleanDays(_ now: Int64) -> Int {
        Int((pastRuns.reduce(Int64(0)) { $0 + max(0, $1.endMs - $1.startMs) } + cleanMs(now)) / Freedom.dayMs)
    }
    func bestDays(_ now: Int64) -> Int {
        max(pastRuns.map { Int(max(0, $0.endMs - $0.startMs) / Freedom.dayMs) }.max() ?? 0, currentDays(now))
    }
    /// A slip ends the current run and starts a new one at `at`. Totals and best are kept.
    func slipped(_ at: Int64) -> FreedomStruggle {
        var s = self
        let end = max(at, streakStartMs)
        s.pastRuns = Array((pastRuns + [FreedomRun(startMs: streakStartMs, endMs: end)]).suffix(Freedom.maxRuns))
        s.streakStartMs = end
        return s
    }
    /// What Freedom calls the struggle on its own screens.
    var displayName: String {
        let n = nickname.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty { return n }
        let c = customName.trimmingCharacters(in: .whitespaces)
        if kind == .OTHER && !c.isEmpty { return c }
        return kind.short
    }
    /// Milestones this run reached since Freedom was set up that haven't been celebrated yet.
    func dueMilestones(_ now: Int64) -> [Int] {
        let days = currentDays(now)
        return Freedom.milestones.filter { d in d <= days && !milestonesAwarded.contains(d) && streakStartMs + Int64(d) * Freedom.dayMs > createdMs }
    }
}

enum DayStatus: String, Codable, CaseIterable {
    case FREE, HELD, SLIPPED
    var label: String { switch self { case .FREE: "Stayed free"; case .HELD: "Held strong"; case .SLIPPED: "Slipped" } }
}

struct FreedomCheckIn: Codable, Equatable { var date: String; var struggleId: String; var status: DayStatus }

enum UrgeTrigger: String, Codable, CaseIterable {
    case TIRED, LONELY, STRESSED, ANGRY, BORED, DOWN, ANXIOUS, CELEBRATING, OTHER
    var label: String {
        switch self {
        case .TIRED: "Tired"; case .LONELY: "Lonely"; case .STRESSED: "Stressed"; case .ANGRY: "Angry"; case .BORED: "Bored"
        case .DOWN: "Down"; case .ANXIOUS: "Anxious"; case .CELEBRATING: "Celebrating"; case .OTHER: "Something else"
        }
    }
}

enum UrgeOutcome: String, Codable { case RODE_IT_OUT, REACHED_OUT, SLIPPED }

struct UrgeLog: Codable, Equatable {
    var atMs: Int64
    var struggleId: String
    /// 1…5, 0 = not rated.
    var intensity: Int
    var triggers: Set<UrgeTrigger>
    var outcome: UrgeOutcome
}

struct TrustedPerson: Codable, Equatable { var name: String; var phone: String }

struct FreedomState: Codable, Equatable {
    var struggles: [FreedomStruggle] = []
    var activeId = ""
    var checkIns: [FreedomCheckIn] = []
    var urges: [UrgeLog] = []
    var trusted: TrustedPerson?
    var lockEnabled = false
    var showOnHome = false
    /// Evening check-in reminder hour (local time), or -1 for off.
    var reminderHour = 21
    /// The onboarding invitation to start Freedom was closed.
    var inviteDismissed = false
    /// Site and app blocking (FreedomShield.swift). Stays on this phone like everything else here.
    var block = BlockSettings()

    init() {}

    var isSetUp: Bool { !struggles.isEmpty }
    var active: FreedomStruggle? { struggles.first { $0.id == activeId } ?? struggles.first }

    enum CodingKeys: String, CodingKey { case struggles, activeId, checkIns, urges, trusted, lockEnabled, showOnHome, reminderHour, inviteDismissed, block }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        struggles = (try? c.decodeIfPresent([FreedomStruggle].self, forKey: .struggles)) ?? []
        activeId = try c.decodeIfPresent(String.self, forKey: .activeId) ?? ""
        checkIns = (try? c.decodeIfPresent([FreedomCheckIn].self, forKey: .checkIns)) ?? []
        urges = (try? c.decodeIfPresent([UrgeLog].self, forKey: .urges)) ?? []
        trusted = try? c.decodeIfPresent(TrustedPerson.self, forKey: .trusted)
        lockEnabled = try c.decodeIfPresent(Bool.self, forKey: .lockEnabled) ?? false
        showOnHome = try c.decodeIfPresent(Bool.self, forKey: .showOnHome) ?? false
        let h = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? 21
        reminderHour = (0...23).contains(h) ? h : -1
        inviteDismissed = try c.decodeIfPresent(Bool.self, forKey: .inviteDismissed) ?? false
        block = (try? c.decodeIfPresent(BlockSettings.self, forKey: .block)) ?? BlockSettings()
    }

    // ── Check-ins and urges ──
    func checkIn(for struggleId: String, on date: String) -> FreedomCheckIn? { checkIns.first { $0.struggleId == struggleId && $0.date == date } }

    func withCheckIn(_ c: FreedomCheckIn) -> FreedomState {
        var s = self
        s.checkIns = Array((checkIns.filter { !($0.struggleId == c.struggleId && $0.date == c.date) } + [c]).sorted { $0.date < $1.date }.suffix(Freedom.maxCheckIns))
        return s
    }
    func withUrge(_ u: UrgeLog) -> FreedomState {
        var s = self
        s.urges = Array((urges + [u]).sorted { $0.atMs < $1.atMs }.suffix(Freedom.maxUrges))
        return s
    }
    func withStruggle(_ st: FreedomStruggle) -> FreedomState {
        var s = self
        s.struggles = struggles.map { $0.id == st.id ? st : $0 }
        return s
    }
    /// The newest check-in date for a struggle (what a partner may be shown).
    func lastCheckIn(_ struggleId: String) -> String? { checkIns.filter { $0.struggleId == struggleId }.map(\.date).max() }
}

struct FreedomVerse: Equatable { let text: String; let reference: String }

struct FreedomHelpline: Equatable {
    let name: String
    let detail: String
    var call: String? = nil
    var text: String? = nil
    var web: String? = nil
}

struct FreedomProfile {
    let verses: [FreedomVerse]
    let tips: [String]
    let helplines: [FreedomHelpline]
    /// Safety information that must be seen (withdrawal risks).
    var safetyNote: String? = nil
}

struct FreedomInsights { let urgeCount: Int; let rodeOut: Int; let hardestTime: String?; let hardestDay: String?; let topTriggers: [UrgeTrigger] }

enum Freedom {
    static let dayMs: Int64 = 86_400_000
    static let maxStruggles = 3
    static let maxRuns = 1000
    static let maxCheckIns = 1100
    static let maxUrges = 1500
    static let checkInPoints = 5
    static let planPoints = 5
    /// The text a person can send their trusted person: it says nothing about the struggle.
    static let trustedText = "I'm struggling right now. Can you call me or pray for me?"

    static var nowMs: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // ── Milestones ──
    static let milestones: [Int] = [1, 3, 7, 14, 30, 60, 90, 180, 365] + (2...30).map { $0 * 365 }

    static func milestoneLabel(_ days: Int) -> String {
        switch days {
        case 1: return "1 day"
        case 7: return "1 week"
        case 14: return "2 weeks"
        case 180: return "6 months"
        case 365: return "1 year"
        default: return days > 365 && days % 365 == 0 ? "\(days / 365) years" : "\(days) days"
        }
    }
    static func milestonePoints(_ days: Int) -> Int {
        switch days {
        case 1: 10; case 3: 15; case 7: 25; case 14: 35; case 30: 50; case 60: 75; case 90: 100; case 180: 150; case 365: 250
        default: days > 365 ? 250 : 0
        }
    }
    static func nextMilestone(_ days: Int) -> Int? { milestones.first { $0 > days } }

    /// "5 hours" on the first day, then "12 days".
    static func counter(_ cleanMs: Int64) -> (String, String) {
        let days = cleanMs / dayMs
        if days >= 1 { return ("\(days)", days == 1 ? "day free" : "days free") }
        let hours = cleanMs / 3_600_000
        if hours >= 1 { return ("\(hours)", hours == 1 ? "hour free" : "hours free") }
        let m = max(0, cleanMs / 60_000)
        return ("\(m)", m == 1 ? "minute free" : "minutes free")
    }

    // ── What the urge log shows ──
    static let timeWindows: [(String, Set<Int>)] = [
        ("Mornings (5 a.m.–noon)", Set(5...11)), ("Afternoons (noon–5 p.m.)", Set(12...16)),
        ("Evenings (5–9 p.m.)", Set(17...20)), ("Late at night (9 p.m.–5 a.m.)", Set(Array(21...23) + Array(0...4))),
    ]
    static let weekdays = ["Sundays", "Mondays", "Tuesdays", "Wednesdays", "Thursdays", "Fridays", "Saturdays"]

    static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    /// Only patterns with enough behind them (Android's freedomInsights).
    static func insights(_ urges: [UrgeLog], _ struggleId: String, calendar: Calendar = .current) -> FreedomInsights? {
        let mine = urges.filter { $0.struggleId == struggleId }
        guard mine.count >= 3 else { return nil }
        let hours = mine.map { calendar.component(.hour, from: date($0.atMs)) }
        let days = mine.map { calendar.component(.weekday, from: date($0.atMs)) - 1 }
        let window = timeWindows.map { ($0.0, hours.filter($0.1.contains).count) }.max { $0.1 < $1.1 }
        let hardestTime = window.flatMap { $0.1 >= 2 && $0.1 * 10 >= mine.count * 5 ? $0.0 : nil }
        var dayCounts: [Int: Int] = [:]; days.forEach { dayCounts[$0, default: 0] += 1 }
        let day = dayCounts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }
        let hardestDay = day.flatMap { $0.value >= 3 && $0.value * 10 >= mine.count * 3 ? weekdays[$0.key] : nil }
        var trig: [UrgeTrigger: Int] = [:]; mine.forEach { $0.triggers.forEach { trig[$0, default: 0] += 1 } }
        let top = trig.filter { $0.value >= 2 }.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key.rawValue < $1.key.rawValue) }.prefix(2).map(\.key)
        return FreedomInsights(urgeCount: mine.count, rodeOut: mine.filter { $0.outcome != .SLIPPED }.count,
                               hardestTime: hardestTime, hardestDay: hardestDay, topTriggers: Array(top))
    }

    // ── Scripture (World English Bible, public domain), practical steps and help ──
    static let vEscape = FreedomVerse(text: "No temptation has taken you except what is common to man. God is faithful, who will not allow you to be tempted above what you are able, but will with the temptation also make the way of escape, that you may be able to endure it.", reference: "1 Corinthians 10:13")
    private static let vCovenant = FreedomVerse(text: "I made a covenant with my eyes; how then should I look lustfully at a young woman?", reference: "Job 31:1")
    private static let vCleanHeart = FreedomVerse(text: "Create in me a clean heart, O God. Renew a right spirit within me.", reference: "Psalm 51:10")
    private static let vPure = FreedomVerse(text: "Blessed are the pure in heart, for they shall see God.", reference: "Matthew 5:8")
    private static let vTurnEyes = FreedomVerse(text: "Turn my eyes away from looking at worthless things. Revive me in your ways.", reference: "Psalm 119:37")
    private static let vContent = FreedomVerse(text: "Be free from the love of money, content with such things as you have, for he has said, “I will in no way leave you, neither will I in any way forsake you.”", reference: "Hebrews 13:5")
    private static let vGain = FreedomVerse(text: "But godliness with contentment is great gain.", reference: "1 Timothy 6:6")
    private static let vSilver = FreedomVerse(text: "He who loves silver shall not be satisfied with silver; nor he who loves abundance, with increase. This also is vanity.", reference: "Ecclesiastes 5:10")
    private static let vSpirit = FreedomVerse(text: "Don’t be drunken with wine, in which is dissipation, but be filled with the Spirit.", reference: "Ephesians 5:18")
    private static let vSober = FreedomVerse(text: "Be sober and self-controlled. Be watchful. Your adversary, the devil, walks around like a roaring lion, seeking whom he may devour.", reference: "1 Peter 5:8")
    private static let vMocker = FreedomVerse(text: "Wine is a mocker, and beer is a brawler. Whoever is led astray by them is not wise.", reference: "Proverbs 20:1")
    private static let vTemple = FreedomVerse(text: "Or don’t you know that your body is a temple of the Holy Spirit which is in you, which you have from God? You are not your own.", reference: "1 Corinthians 6:19")
    private static let vStrength = FreedomVerse(text: "I can do all things through Christ, who strengthens me.", reference: "Philippians 4:13")
    private static let vRedeem = FreedomVerse(text: "Therefore watch carefully how you walk, not as unwise, but as wise, redeeming the time, because the days are evil.", reference: "Ephesians 5:15–16")
    private static let vCountDays = FreedomVerse(text: "So teach us to count our days, that we may gain a heart of wisdom.", reference: "Psalm 90:12")
    private static let vNotMastered = FreedomVerse(text: "“All things are lawful for me,” but not all things are expedient. “All things are lawful for me,” but I will not be brought under the power of anything.", reference: "1 Corinthians 6:12")
    private static let vRenew = FreedomVerse(text: "Don’t be conformed to this world, but be transformed by the renewing of your mind.", reference: "Romans 12:2")
    private static let vStandFirm = FreedomVerse(text: "Stand firm therefore in the liberty by which Christ has made us free, and don’t be entangled again with a yoke of bondage.", reference: "Galatians 5:1")
    static let vFreeIndeed = FreedomVerse(text: "If therefore the Son makes you free, you will be free indeed.", reference: "John 8:36")
    static let vRefuge = FreedomVerse(text: "God is our refuge and strength, a very present help in trouble.", reference: "Psalm 46:1")

    /// Grace after a slip.
    static let slipVerses = [
        FreedomVerse(text: "There is therefore now no condemnation to those who are in Christ Jesus.", reference: "Romans 8:1"),
        FreedomVerse(text: "If we confess our sins, he is faithful and righteous to forgive us the sins, and to cleanse us from all unrighteousness.", reference: "1 John 1:9"),
        FreedomVerse(text: "For a righteous man falls seven times, and rises up again.", reference: "Proverbs 24:16"),
        FreedomVerse(text: "It is because of the LORD’s loving kindnesses that we are not consumed, because his mercies don’t fail. They are new every morning. Great is your faithfulness.", reference: "Lamentations 3:22–23"),
    ]

    static let slipPrayer = "Lord, I fell again, and I won't pretend I didn't. Thank you that your mercy is bigger than my failure. Forgive me, wash me clean, and give me strength for tomorrow. I'm not giving up, because you haven't given up on me. Amen."

    // HolySteps is used worldwide, so no hotline names or numbers: where to turn, in words, wherever you live.
    static let helpCrisis = FreedomHelpline(name: "Crisis help", detail: CrisisLine.guidance)
    static let helpTreatment = FreedomHelpline(name: "Treatment help where you live", detail: "Your doctor can help you find treatment for alcohol or drug use, and many places have a free, confidential helpline.")
    static let helpGambling = FreedomHelpline(name: "Gambling help where you live", detail: "Many places have a free, confidential gambling helpline, and your doctor can point you to support near you.")
    static let helpQuitline = FreedomHelpline(name: "Quit help where you live", detail: "Many places have a free quitline that coaches you to stop smoking or vaping. Your doctor or pharmacist can help too.")
    // No program's brand name (trademark): a plain description, and HolySteps' own page lists groups.
    static let helpCelebrateRecovery = FreedomHelpline(name: "Find a Christ-centered recovery group near you", detail: "Recovery groups that meet in person near you or online, with people walking the same road.", web: "https://holysteps.org/recovery")

    static func profile(_ kind: FreedomKind) -> FreedomProfile {
        switch kind {
        case .PORN:
            return FreedomProfile(verses: [vCovenant, vEscape, vCleanHeart, vPure, vTurnEyes], tips: [
                "Charge your phone outside the bedroom at night.",
                "Turn on SafeSearch in your browser and Google, and use your phone's content filters.",
                "Know your danger times — late at night, alone, tired — and plan something else for them.",
                "When an urge hits, change rooms. Moving breaks the loop.",
                "Tell one person you trust. Secrecy feeds this; honesty starves it.",
            ], helplines: [helpCelebrateRecovery, helpCrisis])
        case .GAMBLING:
            return FreedomProfile(verses: [vContent, vGain, vSilver, vEscape], tips: [
                "Delete betting apps and block gambling sites on your phone.",
                "Sign up for self-exclusion with your state and with any betting apps you've used.",
                "Ask your bank whether it can block gambling transactions.",
                "Let someone you trust help with your money for a season.",
                "Chasing losses never wins them back. The only way to stop losing is to stop.",
            ], helplines: [helpGambling, helpCelebrateRecovery, helpCrisis])
        case .ALCOHOL:
            return FreedomProfile(verses: [vSpirit, vSober, vMocker, vEscape], tips: [
                "Clear the alcohol out of your home.",
                "Plan what you'll drink instead — sparkling water, tea, something you enjoy.",
                "Have your answer ready when someone offers: “No thanks, I'm good.”",
                "Stay away from the places and people you usually drink with, for now.",
                "Evenings are often hardest. Plan a walk, a call or an early night.",
            ], helplines: [helpTreatment, helpCelebrateRecovery, helpCrisis],
               safetyNote: "If you drink heavily every day, talk to a doctor before you stop. Quitting suddenly can cause dangerous withdrawal, including seizures.")
        case .DRUGS:
            return FreedomProfile(verses: [vTemple, vSober, vEscape, vRefuge], tips: [
                "Get rid of what you use and anything you use it with.",
                "Delete the numbers of people you get it from.",
                "Plan for your hardest hours — who you'll call and where you'll go.",
                "Ask a doctor about treatment. Medicines and counseling can make this much easier.",
            ], helplines: [helpTreatment, helpCelebrateRecovery, helpCrisis],
               safetyNote: "If you've been using every day, talk to a doctor before you stop — withdrawal from some drugs and pills can be dangerous. After a break your tolerance drops, so the amount you used to take can cause an overdose. If opioids are involved, keep naloxone (Narcan) nearby; it's sold without a prescription. If someone may be overdosing, call your local emergency number.")
        case .SMOKING:
            return FreedomProfile(verses: [vTemple, vStrength, vEscape], tips: [
                "Cravings usually pass within a few minutes. Ride them out with slow breaths or a glass of water.",
                "Get rid of cigarettes, vapes, lighters and ashtrays.",
                "Change the routines you smoke with, like coffee breaks or the drive home.",
                "Quit coaching and medicines like patches or gum can make it easier — ask your doctor, or a quitline where you live.",
            ], helplines: [helpQuitline, helpCelebrateRecovery, helpCrisis])
        case .GAMING:
            return FreedomProfile(verses: [vRedeem, vCountDays, vNotMastered], tips: [
                "Set a daily limit with your phone's or console's screen-time settings.",
                "Move the console or gaming PC out of your bedroom.",
                "Uninstall the one game that pulls you hardest.",
                "Fill those hours on purpose: exercise, friends, something you make with your hands.",
            ], helplines: [helpCelebrateRecovery, helpCrisis])
        case .SCROLLING:
            return FreedomProfile(verses: [vTurnEyes, vRedeem, vRenew], tips: [
                "Turn on app limits for the apps that pull you in.",
                "Move them off your home screen, or delete them for a while.",
                "Keep the first and last hour of your day phone-free.",
                "Switch your screen to grayscale — it makes scrolling less tempting.",
            ], helplines: [helpCelebrateRecovery, helpCrisis])
        case .OTHER, .PRIVATE:
            return FreedomProfile(verses: [vEscape, vStandFirm, vFreeIndeed, vRefuge], tips: [
                "Notice what usually comes right before the urge — a time, a place, a feeling.",
                "Make it harder to reach: remove easy access wherever you can.",
                "Tell one person you trust.",
                "Have a plan for your hardest hour.",
            ], helplines: [helpCelebrateRecovery, helpTreatment, helpCrisis])
        }
    }

    static func verseOfTheDay(_ kind: FreedomKind, day: Int = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1) -> FreedomVerse {
        let v = profile(kind).verses
        return v[((day % v.count) + v.count) % v.count]
    }

    // ── The guided urge session (spoken in Grace's voice from the "freedom" pack when it's there) ──
    enum UrgeStep: Equatable { case say(String), pause(Double), breathe(Int) }

    static func urgeScript(_ family: UrgeFamily) -> [UrgeStep] {
        [
            .say("You reached for help instead of giving in. That already took courage. I'm right here with you."), .pause(2),
            .say("Here is something true about every urge. Like a wave, it rises, it peaks, and then it passes. You don't have to fight it forever. You only have to outlast this one."), .pause(2),
            .say("Let's slow your body down first. Breathe in through your nose, and let the breath out slowly, longer than it came in."), .breathe(4),
            .say("Good. Now notice the urge, without obeying it. Where do you feel it? Your chest, your stomach, your hands? Just notice it, like a wave you're watching from the shore."), .pause(6),
            .say(family.specific), .pause(4),
            .say("Ask yourself what is underneath this. Are you tired? Lonely? Stressed? Angry? Bored? An urge is often a cry for something real. God cares about that need, and he can meet it."), .pause(6),
            .say("Hear this promise. \"No temptation has taken you except what is common to man. God is faithful, who will not allow you to be tempted above what you are able, but will with the temptation also make the way of escape, that you may be able to endure it.\""), .pause(4),
            .say("Pray with me. Lord, I don't want to do this. Give me strength for the next hour. Be closer to me than this craving. Thank you that you never leave me. Amen."), .pause(4),
            .say("Notice how the wave has already changed. It's lower than when you started, and you're still standing."),
            .say("Now choose your next step. Call someone you trust. Go for a short walk. Or stay here and breathe a little longer. Whatever you choose, you are not alone."),
        ]
    }

    /// Rough length of a session, for the button ("Ride it out with me · 5 min").
    static func urgeMinutes(_ family: UrgeFamily) -> Int {
        let secs = urgeScript(family).reduce(0.0) { t, s in
            switch s { case .say(let x): t + Double(x.split(separator: " ").count) / 2.4 + 1; case .pause(let p): t + p; case .breathe(let n): t + Double(n) * 10 }
        }
        return max(1, Int((secs / 60).rounded()))
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// The 30-day plans (Android's FreedomPlans.kt, generated from the World English Bible), shipped as freedom_plans.json.
// ═══════════════════════════════════════════════════════════════════════════════

struct FreedomPlanDay: Codable, Equatable { let title, reference, verse, reflection, prayer, step: String }
struct FreedomPlan: Codable, Equatable { let id, title, subtitle: String; let days: [FreedomPlanDay] }

enum FreedomPlans {
    static let all: [String: FreedomPlan] = {
        guard let url = Bundle.main.url(forResource: "freedom_plans", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([FreedomPlan].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: list.filter { $0.days.count == 30 }.map { ($0.id, $0) })
    }()
    static func plan(for kind: FreedomKind) -> FreedomPlan? { all[kind.planId] }
}

// ═══════════════════════════════════════════════════════════════════════════════
// The store: one sealed value on this phone (Android's FreedomStore).
// ═══════════════════════════════════════════════════════════════════════════════

@MainActor
final class FreedomStore: ObservableObject {
    static let shared = FreedomStore()
    static let storageKey = "freedom.vault"

    @Published private(set) var state: FreedomState
    /// True if the phone couldn't seal the data, so changes aren't being saved.
    @Published private(set) var saveFailed = false
    /// Set by the home-screen "Need help now" action: Freedom opens straight to the urge session.
    @Published var openUrge = false

    /// Loaded while the phone was locked (the daily background check: the fg sealed class is closed then), so `state`
    /// is empty, not the saved one. Nothing is saved, synced or scheduled from it until the real state is read.
    private(set) var loadedLocked = false

    private init() {
        // Asked before reading: a class that opens between the read and the check must still count as read locked.
        let readable = SealedDefaults.fgReadable
        if let s = SecureStore.get(FreedomState.self, forKey: Self.storageKey) {
            state = s
        } else if !readable {
            // Never run the one-time legacy move (it removes the old keys) from a read that couldn't see anything.
            state = FreedomState()
            loadedLocked = true
        } else {
            state = Self.migrateLegacy()
        }
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in FreedomStore.shared.foreground() }
        }
        _ = NotificationCenter.default.addObserver(forName: .sealedDefaultsDidOpen, object: nil, queue: .main) { _ in
            Task { @MainActor in FreedomStore.shared.reloadIfLoadedLocked() }
        }
    }

    /// Reads the saved state once the fg class opens, before anything changes it.
    func reloadIfLoadedLocked() {
        guard loadedLocked, SealedDefaults.fgReadable else { return }
        loadedLocked = false
        if let s = SecureStore.get(FreedomState.self, forKey: Self.storageKey) { state = s } else { state = Self.migrateLegacy() }
    }

    /// The state to schedule reminders from, or nil while it couldn't be read (a locked background run).
    var readableState: FreedomState? { reloadIfLoadedLocked(); return loadedLocked ? nil : state }

    /// The first iOS Freedom kept only a day count, a check-in day and a note. Carry them into one struggle so nobody's
    /// count starts over, then remove the old plain keys (they were part of cloud backups; Freedom no longer is).
    private static func migrateLegacy() -> FreedomState {
        var s = FreedomState()
        let d = UserDefaults.hs
        let streak = SecureStore.get(Int.self, forKey: "freedom.streak") ?? d.integer(forKey: "freedom.streak")
        let note = SecureStore.get(String.self, forKey: "freedom.note") ?? d.string(forKey: "freedom.note") ?? ""
        let start = SecureStore.get(String.self, forKey: "freedom.startDay") ?? d.string(forKey: "freedom.startDay")
        let lastDay = d.string(forKey: "freedom.checkInDay")
        if streak > 0 || !note.isEmpty || lastDay != nil {
            let now = Freedom.nowMs
            let startMs = start.flatMap { AppStore.date(fromKey: $0) }.map { Int64($0.timeIntervalSince1970 * 1000) } ?? (now - Int64(max(0, streak)) * Freedom.dayMs)
            let st = FreedomStruggle(id: Self.newId(), kind: .PRIVATE, why: String(note.prefix(200)), createdMs: now, streakStartMs: min(startMs, now))
            s.struggles = [st]; s.activeId = st.id
            if let lastDay { s.checkIns = [FreedomCheckIn(date: lastDay, struggleId: st.id, status: .FREE)] }
            SecureStore.set(s, forKey: storageKey)
        }
        for k in ["freedom.streak", "freedom.note", "freedom.startDay", "freedom.checkInDay"] { d.removeObject(forKey: k) }
        return s
    }

    static func newId() -> String { String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12)) }

    /// Applies `change` and seals the result.
    func update(_ change: (inout FreedomState) -> Void) {
        reloadIfLoadedLocked()
        guard !loadedLocked else { return }
        let before = state
        var after = state
        change(&after)
        guard after != before else { return }
        state = after
        persist()
        sync(before, after)
    }

    /// Like update, but `change` also returns a result decided against the latest saved state in the same step, so a
    /// reward is handed out exactly once even on a quick double tap.
    @discardableResult
    func updateReturning<T>(_ change: (inout FreedomState) -> T) -> T {
        reloadIfLoadedLocked()
        let before = state
        var after = state
        let r = change(&after)
        if after != before, !loadedLocked { state = after; persist(); sync(before, after) }
        return r
    }

    private func persist() {
        SecureStore.set(state, forKey: Self.storageKey)
        // SecureStore writes nothing when it can't seal; reading back tells us whether it went through.
        saveFailed = SecureStore.get(FreedomState.self, forKey: Self.storageKey) != state
    }

    /// Deletes every trace of Freedom from the phone. The caller ends any partnership first.
    func erase() {
        reloadIfLoadedLocked()
        let before = state
        if FreedomShield.available { FreedomShield.shared.stopForErase() }
        state = FreedomState()
        UserDefaults.hs.removeObject(forKey: Self.storageKey)
        saveFailed = false
        FreedomLock.shared.relock()
        sync(before, state)
    }

    // ── What lives outside the app: the icon's quick action, the evening reminder, the partner's numbers ──

    private func sync(_ before: FreedomState?, _ after: FreedomState) {
        if before?.isSetUp != after.isSetUp { FreedomQuickAction.set(after.isSetUp) }
        if before == nil || before?.isSetUp != after.isSetUp || before?.reminderHour != after.reminderHour || before?.checkIns != after.checkIns {
            FreedomReminder.schedule(after)
        }
        // A slip on the shared struggle tells the partner (when they asked to be told); anything else shared just republishes.
        if let link = PartnerModel.shared.link, let b = before, b != after {
            if Self.slipRecorded(b, after, link.sharedStruggleId) { PartnerModel.shared.slipped() }
            else if PartnerModel.shareContent(after, link) != PartnerModel.shareContent(b, link) { Task { await PartnerModel.shared.publish() } }
        }
    }

    /// True when a slip was recorded for `struggleId` between two states (Android's slipRecorded).
    nonisolated static func slipRecorded(_ before: FreedomState?, _ after: FreedomState, _ struggleId: String) -> Bool {
        guard let before, !struggleId.isEmpty,
              let was = before.struggles.first(where: { $0.id == struggleId })?.pastRuns.count,
              let now = after.struggles.first(where: { $0.id == struggleId })?.pastRuns.count else { return false }
        return now > was
    }

    /// Each time HolySteps comes to the front: the quick action, reminders for the coming days, and the shield's health.
    func foreground() {
        guard let state = readableState else { return }
        FreedomQuickAction.set(state.isSetUp)
        FreedomReminder.schedule(state)
        if FreedomShield.available { FreedomShield.shared.checkHealth() }
        Task { await PartnerModel.shared.pollForNotification() }
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// The optional lock: Face ID, Touch ID or the passcode (the phone's own lock; HolySteps never stores a PIN).
// Once unlocked it stays open while the person moves between Freedom screens, and locks again a minute after
// they leave Freedom or the app (Android's FreedomLock).
// ═══════════════════════════════════════════════════════════════════════════════

@MainActor
final class FreedomLock: ObservableObject {
    static let shared = FreedomLock()
    private static let grace: TimeInterval = 60
    @Published private(set) var unlocked = false
    private var leftAt: Date?
    private var visible = 0

    static var deviceSecure: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func isLocked(_ s: FreedomState) -> Bool {
        guard s.lockEnabled, Self.deviceSecure else { return false }
        if !unlocked { return true }
        if visible == 0, let t = leftAt, Date().timeIntervalSince(t) > Self.grace { return true }
        return false
    }
    func markUnlocked() { unlocked = true; leftAt = nil }
    func relock() { unlocked = false; leftAt = nil }
    func enter() { visible += 1 }
    func leave() { visible = max(0, visible - 1); if visible == 0 { leftAt = Date() } }
    func backgrounded() { leftAt = Date() }
    func foregrounded() { if let t = leftAt, Date().timeIntervalSince(t) > Self.grace { unlocked = false } }

    func authenticate(_ done: @escaping (Bool, String) -> Void) {
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { done(true, ""); return }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: tr("Unlock Freedom")) { ok, e in
            DispatchQueue.main.async {
                let cancelled = (e as? LAError)?.code == .userCancel || (e as? LAError)?.code == .appCancel || (e as? LAError)?.code == .systemCancel
                done(ok, ok || cancelled ? "" : (e?.localizedDescription ?? ""))
            }
        }
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// The evening check-in reminder (Android's FreedomReminder). Its words never say what it's about. Local, one-off
// notifications for the next week, skipping any evening already checked in, so a done day stays quiet.
// ═══════════════════════════════════════════════════════════════════════════════

enum FreedomReminder {
    static let prefix = "freedom.checkin."

    @MainActor static func schedule(_ s: FreedomState) {
        let center = UNUserNotificationCenter.current()
        let ids = (0..<8).map { prefix + "\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard s.isSetUp, (0...23).contains(s.reminderHour) else { return }
        let cal = Calendar.current
        let now = Date()
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            for offset in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: offset, to: now),
                      let fire = cal.date(bySettingHour: s.reminderHour, minute: 0, second: 0, of: day), fire > now else { continue }
                let key = AppStore.dayKey(day)
                // Only when some struggle still has no check-in that day (for today; future days are open by definition).
                if s.struggles.allSatisfy({ s.checkIn(for: $0.id, on: key) != nil }) { continue }
                let n = UNMutableNotificationContent()
                n.title = tr("Your evening check-in")
                n.body = tr("How did today go? It takes ten seconds.")
                n.sound = .default
                n.userInfo = ["route": "feature:Freedom"]
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
                try? await center.add(UNNotificationRequest(identifier: prefix + "\(offset)", content: n,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }

    /// Asked when the person turns the reminder on.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }
}

// ═══════════════════════════════════════════════════════════════════════════════
// Long-press the HolySteps icon → "Need help now", once Freedom is set up (Android's FreedomShortcut).
// ═══════════════════════════════════════════════════════════════════════════════

enum FreedomQuickAction {
    static let type = "com.holysteps.app.freedom-help"

    @MainActor static func set(_ on: Bool) {
        var items = (UIApplication.shared.shortcutItems ?? []).filter { $0.type != type }
        if on {
            items.append(UIApplicationShortcutItem(type: type, localizedTitle: tr("Need help now"), localizedSubtitle: nil,
                                                   icon: UIApplicationShortcutIcon(systemImageName: "hand.raised"), userInfo: nil))
        }
        UIApplication.shared.shortcutItems = items
    }

    /// Opens Freedom's urge session straight away (even when Freedom is locked: it stays neutral until unlocked).
    @MainActor static func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard item.type == type else { return false }
        FreedomStore.shared.openUrge = true
        TabRouter.shared.quick = .feature("Freedom")
        return true
    }
}

/// Receives the quick action, at launch and while running. SwiftUI keeps managing the window; this only adds the
/// scene delegate callback that a home-screen quick action needs.
final class FreedomAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            Task { @MainActor in
                // Give the first screen a moment to appear before presenting over it.
                try? await Task.sleep(nanoseconds: 600_000_000)
                _ = FreedomQuickAction.handle(item)
            }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = FreedomSceneDelegate.self
        return config
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        Task { @MainActor in
            FreedomStore.shared.foreground()
            await SafetyPushRegistry.resume()
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in await SafetyPushRegistry.didRegister(deviceToken: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Task { @MainActor in SafetyPushRegistry.didFail(error) }
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        guard userInfo["type"] as? String == "safety" else { completionHandler(.noData); return }
        Task { @MainActor in
            await SafetyModel.shared.refresh()
            completionHandler(.newData)
        }
    }
}

final class FreedomSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in completionHandler(FreedomQuickAction.handle(shortcutItem)) }
    }
}
