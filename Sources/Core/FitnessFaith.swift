import Foundation

/// How much faith shows up in the Fitness and Walk part of the app (Android's data/FitnessFaith.kt), separate from the
/// whole-app ContentMode. Someone in Faith mode keeps the Faith tab exactly as it is and picks how their walks and
/// workouts feel:
///
///  - full:  the way HolySteps has always been: prayer walks, scripture cues, faith challenges and verses.
///  - light: plain fitness while moving; a verse only at the finish of a walk or workout.
///  - off:   "Fitness only": neutral twins everywhere in Fitness (a kindness walk for the prayer walk, encouragement for
///           a verse). Nothing goes silent: every faith cue is swapped, not dropped.
///
/// Wellness mode already has no faith anywhere, so there the effective level is always off. Never paywalled. Stored
/// under "fitnessFaith" as "FULL", "LIGHT" or "OFF" (Android's names), and carried by the backup with the settings.
enum FitnessFaith: String, CaseIterable, Identifiable {
    case full = "FULL", light = "LIGHT", off = "OFF"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .full: return "Full"
        case .light: return "Light"
        case .off: return "Fitness only"
        }
    }

    var blurb: String {
        switch self {
        case .full: return "Prayer walks, scripture cues and faith challenges in your walks and workouts."
        case .light: return "Plain fitness while you move, with a verse at the finish."
        case .off: return "Walks and workouts with no faith content. Your Faith tab stays the same. Turn it back on anytime."
        }
    }

    /// The label on screen. "Full" and "Light" mean other things elsewhere in the app ("Light" is also the look), so
    /// the Spanish table has its own line for each level here.
    var shownLabel: String {
        switch self {
        case .full: return trKey("mode.full", en: "Full")
        case .light: return trKey("mode.light", en: "Light")
        case .off: return tr(label)
        }
    }

    static func fromName(_ name: String?) -> FitnessFaith { name.flatMap { FitnessFaith(rawValue: $0) } ?? .full }

    static let key = "fitnessFaith"

    /// What the person chose (Full unless they picked otherwise).
    static var setting: FitnessFaith {
        get { fromName(UserDefaults.hs.string(forKey: key)) }
        set { UserDefaults.hs.set(newValue.rawValue, forKey: key) }
    }

    /// The level that actually applies: Wellness mode means no faith in Fitness, whatever the setting says.
    static func effective(_ mode: ContentMode, _ setting: FitnessFaith) -> FitnessFaith { mode == .faith ? setting : .off }

    /// The effective level for this person now.
    static var current: FitnessFaith { effective(ContentMode.current, setting) }

    /// Android's fitnessFaithOn: faith wording may appear at the finish of a walk or workout, on the walk summary and
    /// on the walk share card's line (Full or Light). False means use the neutral twin.
    static func isOn(_ mode: ContentMode, _ setting: FitnessFaith) -> Bool { effective(mode, setting) != .off }
    /// Android's fitnessFaithFull: faith content during a walk or workout and on the Fitness tab's cards and tools.
    static func isFull(_ mode: ContentMode, _ setting: FitnessFaith) -> Bool { effective(mode, setting) == .full }

    static var faithOn: Bool { isOn(ContentMode.current, setting) }
    static var faithFull: Bool { isFull(ContentMode.current, setting) }
}

/// Neutral twins for the faith lines Fitness uses. A line is always replaced, never removed.
enum FitnessWords {
    /// The finish of a walk or a workout: a verse at Full or Light, encouragement when Off.
    struct Finish: Equatable {
        let text: String
        let reference: String
    }

    static let verses: [Finish] = [
        Finish(text: "They shall run, and not be weary; and they shall walk, and not faint.", reference: "Isaiah 40:31"),
        Finish(text: "I can do all things through Christ which strengtheneth me.", reference: "Philippians 4:13"),
        Finish(text: "This is the day which the LORD hath made; we will rejoice and be glad in it.", reference: "Psalm 118:24"),
        Finish(text: "Thy word is a lamp unto my feet, and a light unto my path.", reference: "Psalm 119:105"),
        Finish(text: "The LORD is my strength and my shield; my heart trusted in him, and I am helped.", reference: "Psalm 28:7"),
        Finish(text: "Let us run with patience the race that is set before us.", reference: "Hebrews 12:1"),
        Finish(text: "He giveth power to the faint; and to them that have no might he increaseth strength.", reference: "Isaiah 40:29"),
    ]

    static let encouragement: [Finish] = [
        Finish(text: "Every step today was a choice you made for yourself.", reference: ""),
        Finish(text: "Done is better than perfect. You showed up.", reference: ""),
        Finish(text: "Small, steady moves add up to big change.", reference: ""),
        Finish(text: "You moved your body and cleared your head. Well done.", reference: ""),
        Finish(text: "Consistency beats intensity. See you next time.", reference: ""),
        Finish(text: "Strong legs, steady breath, a clearer mind.", reference: ""),
        Finish(text: "One more walk in the books. Be proud of it.", reference: ""),
    ]

    /// The line shown at the end of a walk or workout. [seed] keeps it the same for the same walk.
    static func finish(_ level: FitnessFaith, seed: Int) -> Finish {
        let list = level == .off ? encouragement : verses
        return list[((seed % list.count) + list.count) % list.count]
    }

    /// The walk share card's closing line.
    static func shareLine(_ level: FitnessFaith) -> String {
        level == .off ? "One step at a time." : "Walking with God, one step at a time."
    }

    /// A line said during a walk or a workout: faith only at Full.
    static func live(_ level: FitnessFaith, faith: String, neutral: String) -> String { level == .full ? faith : neutral }

    /// A seed that stays the same for the same text on every launch (Java's String.hashCode, as Android uses for the
    /// walk id; Swift's own hashValue changes each launch).
    static func stableSeed(_ s: String) -> Int {
        var h: Int32 = 0
        for u in s.utf16 { h = h &* 31 &+ Int32(u) }
        return Int(h)
    }
}

// MARK: - The Fitness tab's own words at each level

/// Every faith line the Fitness tab, its tools, the coach and the walk use, with its neutral twin. Faith wording only
/// at Full (Fitness is "during a walk or workout"); Light and Fitness only get the twin. A line is swapped, never
/// dropped. FitnessFaithTests runs every neutral twin here through the faith-word list, so a faith word can't come back.
extension FitnessWords {
    /// The Fitness tab's header line.
    static func header(_ level: FitnessFaith) -> String {
        live(level, faith: "Every step strengthens body and spirit", neutral: "Every step counts")
    }

    /// The step ring on the person's rest day (the Sabbath they set in Profile): no step goal today.
    static func restDay(_ level: FitnessFaith) -> String {
        live(level, faith: "Sabbath rest: no step goal today", neutral: "Rest day: no step goal today")
    }

    /// Train › Walking music: the gospel library at Full, the person's own music otherwise.
    static func walkingMusic(_ level: FitnessFaith) -> String {
        live(level, faith: "Gospel songs to walk with", neutral: "Music to walk with")
    }

    /// Together › Habit Circles.
    static func habitCircles(_ level: FitnessFaith) -> String {
        live(level, faith: "Move and pray with friends", neutral: "Move and grow with friends")
    }

    /// Train › programs, before one is started.
    static func programsTitle(_ level: FitnessFaith) -> String { live(level, faith: "Faith + fitness programs", neutral: "Fitness programs") }
    static func programsLine(_ level: FitnessFaith) -> String {
        live(level, faith: "Short workouts with a passage and a prayer each day", neutral: "Short workouts that build week by week")
    }

    /// Start a Walk's quick switch, under "Scripture cues". The iPhone walk speaks only the coach's pace lines, so Full
    /// promises faith wording on the walk screens and a verse at the finish, nothing more.
    static func cuesSwitchLine(_ level: FitnessFaith) -> String {
        switch level {
        case .full: return "Faith words on your walk screens, and a verse at the finish."
        case .light: return "Off while you walk. A verse at the finish."
        case .off: return "Fitness only. Turn it back on anytime."
        }
    }

    /// Three built-in workouts close a breathing step with a line of faith (Resources/coach.json). Below Full each is
    /// said as its twin (Android DailyCoach.kt forMode).
    static let cueTwins: [(faith: String, neutral: String)] = [
        ("Thank God for this body.", "Thank your body for showing up today."),
        ("Be still, and know that He is God.", "Be still and let your breath slow down."),
        ("Breathe in: This is the day the Lord has made. Breathe out: I will rejoice.",
         "Breathe in slowly, breathe out slowly. Set one intention for today."),
    ]

    /// A workout step's cue (shown and spoken) at this level.
    static func cue(_ cue: String, _ level: FitnessFaith) -> String {
        guard level != .full else { return cue }
        var out = cue
        for t in cueTwins { out = out.replacingOccurrences(of: t.faith, with: t.neutral) }
        return out
    }

    /// Workouts whose own name is about prayer, and the name and summary they have below Full (Android: the brisk
    /// prayer walk is the Brisk Mindful Walk).
    static let routineTwins: [String: (title: String, summary: String)] = [
        "brisk_prayer_walk": ("Brisk Mindful Walk", "A brisk walk with gentle mindfulness prompts. Steps count toward your goal."),
    ]

    /// Weekly league tiers: plant names from Scripture at Full, plain tiers otherwise (Android SocialModels.kt).
    static let leagueFaithNames = [1: "Cedar of Lebanon", 2: "Olive Tree", 3: "Fig Tree", 4: "Lily of the Field", 5: "Mustard Seed", 6: "Good Soil"]
    static let leagueFaithEmoji = [1: "🌲", 2: "🫒", 3: "🍃", 4: "🌸", 5: "🌱", 6: "🌾"]
    static let leagueNames = [1: "Sapphire", 2: "Diamond", 3: "Gold", 4: "Silver", 5: "Bronze", 6: "Wood"]
    static let leagueEmoji = [1: "💎", 2: "💠", 3: "🥇", 4: "🥈", 5: "🥉", 6: "🪵"]
    static func leagueTier(_ tier: Int, faith: Bool) -> String {
        let t = min(max(tier, 1), 6)
        return (faith ? leagueFaithNames[t] : leagueNames[t]) ?? (faith ? "Mustard Seed" : "Bronze")
    }

    /// The season walk (Advent, Lent…) on Home: Faith mode only; promoted before it starts only at Full; once started,
    /// Light keeps the full card and Fitness only gets a plain distance card (Android SeasonHomeCard).
    enum SeasonCard: Equatable { case hidden, faith, neutral }
    static func seasonCard(mode: ContentMode, level: FitnessFaith, started: Bool) -> SeasonCard {
        guard mode == .faith else { return .hidden }
        if !started && level != .full { return .hidden }
        return level == .off ? .neutral : .faith
    }

    /// The Adaptive Coach's request: today's Scripture reference only at Full.
    static func coachScripture(_ level: FitnessFaith, reference: String) -> String {
        level == .full && !reference.isEmpty ? ", scripture \(reference)" : ""
    }

    /// The Adaptive Coach's rule for the AI below Full: plain words, no faith language.
    static func coachRule(_ level: FitnessFaith) -> String {
        level == .full ? ""
            : "- This person chose fitness without faith content: use plain, everyday words only. No God, prayer, Bible verses, church, blessings or other faith language."
    }

    /// Body & energy's closing line below Full, in place of a verse and a prayer (Android BodyEnergy.REFLECTIONS).
    static let bodyReflections = [
        "Your body isn't failing a test. It's telling you what today can hold. Listening is strength.",
        "Rest is part of the plan, not a break from it.",
        "Small and steady beats big and then wiped out.",
        "Notice one thing your body did for you today, even on a hard day.",
        "You can't control every symptom, but you can keep showing up gently.",
    ]

    /// Together › Challenges: the kinds offered (Scripture and prayer streaks only at Full).
    static let faithChallengeKinds: Set<String> = ["scripture", "prayer"]

    /// Habit circle templates that are about prayer, Scripture or the Sanctuary, offered only with faith on.
    static let faithCircleTemplates: Set<String> = ["friend_streak", "daily_prayer", "morning_prayer_move", "daily_word", "evening_peace"]
}
