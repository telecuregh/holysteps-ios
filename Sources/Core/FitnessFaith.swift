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
        let t = tr("Faith level: " + label)
        return t.hasPrefix("Faith level: ") ? tr(label) : t
    }

    static func fromName(_ name: String?) -> FitnessFaith { name.flatMap { FitnessFaith(rawValue: $0) } ?? .full }

    static let key = "fitnessFaith"

    /// What the person chose (Full unless they picked otherwise).
    static var setting: FitnessFaith {
        get { fromName(UserDefaults.standard.string(forKey: key)) }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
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
