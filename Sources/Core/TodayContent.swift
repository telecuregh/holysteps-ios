import Foundation

/// The Today card's words (TODAY-SPEC.md): the Care tips by id, the thirty Wellness-mode thoughts and the lines that
/// name a plan. Short, general wellness lines in plain US English: never medical advice, never a phone number, and no
/// faith wording in any tip or thought (Wellness mode shows them; TodayPlanTests checks every line). No disease names, no
/// outcome claims, no computed bedtime. The Spanish is in Resources/ios_es_more.json. The teen cycle tips are their own
/// list and point to a trusted adult.
enum TodayContent {
    static let general: [String] = [
        "Drink a glass of water before your next meal.",
        "Step outside for a few minutes of daylight.",
        "Stand up and stretch your shoulders and neck for one minute.",
        "Take five slow breaths, in through your nose and out through your mouth.",
        "Add one fruit or vegetable to a meal today.",
        "Put your phone down for ten minutes and rest your eyes.",
        "Send a kind message to someone you care about.",
        "Tidy one small spot: a desk, a bag or a shelf.",
        "Write down one thing that went well today.",
        "Eat one meal today without a screen.",
        "Pick a bedtime for tonight and set out what you need for tomorrow.",
        "Take the stairs or the longer way once today.",
        "Sit quietly for two minutes and let your shoulders drop.",
        "Step away from your work for a short break and look out a window.",
    ]

    static let sleep: [String] = [
        "A short night. Keep today light and plan an earlier bedtime.",
        "After a short night, get some daylight this morning and keep the afternoon calm.",
        "Tonight, dim the lights and put screens away a little earlier.",
    ]

    static let cycle: [String: [String]] = [
        "menstrual": [
            "Go gently today. Rest counts.",
            "Keep water close, and something warm if it feels good.",
            "A slow walk or light stretching is plenty today.",
        ],
        "follicular": [
            "A good day to plan the week ahead.",
            "Try something new today: a route, a recipe or a stretch.",
            "Prepare a simple, balanced meal you enjoy.",
        ],
        "ovulation": [
            "Make time for a friend or a good conversation today.",
            "Keep water close through the day.",
            "Take a few minutes outside in the fresh air.",
        ],
        "luteal": [
            "Slow the pace a little and leave room in your day.",
            "Have a snack ready and keep water close.",
            "Start winding down a little earlier tonight.",
        ],
    ]

    static let teenCycle: [String: [String]] = [
        "menstrual": [
            "Go easy today. Rest is okay.",
            "Keep water with you, and something warm if it feels good.",
            "If something worries you, talk with a parent or another adult you trust.",
        ],
        "follicular": [
            "Do something active you enjoy today.",
            "Eat breakfast before your day starts.",
            "Have a question about your body? Ask a parent or another adult you trust.",
        ],
        "ovulation": [
            "Spend time with a friend or your family today.",
            "Drink water through the day.",
            "If you have questions, a parent or another adult you trust can help.",
        ],
        "luteal": [
            "Be kind to yourself today.",
            "Put your phone away a little earlier tonight.",
            "Talk with a parent or another adult you trust if the day feels heavy.",
        ],
    ]

    static let thoughts: [String] = [
        "Small steps still move you forward.",
        "You don't have to do everything today. Just the next thing.",
        "Rest is part of the work.",
        "Progress is quiet most days.",
        "Begin where you are.",
        "A short walk can change the shape of a day.",
        "Be as patient with yourself as you are with others.",
        "One good choice makes the next one easier.",
        "You have handled hard days before.",
        "Slow is still moving.",
        "Notice one good thing before noon.",
        "Done is better than perfect.",
        "Your pace is your own.",
        "A kind word costs little and goes far.",
        "Start small and keep it going.",
        "Today is a fresh page.",
        "Breathe first. Then decide.",
        "Showing up is half of it.",
        "Look after the basics and the rest gets easier.",
        "It's okay to ask for help.",
        "What you repeat is what you become.",
        "Make room for quiet today.",
        "A little effort, repeated, adds up.",
        "Let today be enough.",
        "Step outside. The day looks different from there.",
        "Keep the promise you made to yourself.",
        "Courage often looks like starting.",
        "You can begin again at any hour.",
        "Thank someone today.",
        "Finish one small thing and enjoy it.",
    ]

    /// The line under the steps once a free week has ended, by the spec's line id. Each opens the Plans screen.
    static let upsell: [String: String] = [
        "walk-adapts": "With the Fitness plan, your suggested walk follows your week.",
        "word-audio": "With the Faith plan, the Listen button is here every day.",
        "care-matches": "With the Cycle plan, you get phase-matched care.",
        "all-three": "Complete opens all of it: a suggested walk from your week, listening every day and phase-matched care.",
    ]

    /// Always shown under the Care step.
    static let careNote = "General wellness tips, not medical advice. Check with a doctor about health concerns."

    /// Words the card never uses (patent and legal check, Dec 18). TodayPlanTests checks every line against them.
    static let neverWords = ["recovery", "readiness", "strain", "body" + " battery", "cycle syncing", "rings", "fertil", "contracept", "ovulat"]

    /// The tip for an id ("general-2", "sleep-1", "cycle-luteal-0", "teen-cycle-menstrual-2"); nil for an id that isn't one.
    static func tip(_ id: String) -> String? {
        let parts = id.split(separator: "-").map(String.init)
        guard let last = parts.last, let n = Int(last), n >= 0 else { return nil }
        func at(_ list: [String]?) -> String? { list.flatMap { n < $0.count ? $0[n] : nil } }
        switch parts.count {
        case 2 where parts[0] == "general": return at(general)
        case 2 where parts[0] == "sleep": return at(sleep)
        case 3 where parts[0] == "cycle": return at(cycle[parts[1]])
        case 4 where parts[0] == "teen" && parts[1] == "cycle": return at(teenCycle[parts[2]])
        default: return nil
        }
    }

    /// The thought for "thought-<n>".
    static func thought(_ refId: String) -> String? {
        guard refId.hasPrefix("thought-"), let n = Int(refId.dropFirst("thought-".count)), thoughts.indices.contains(n) else { return nil }
        return thoughts[n]
    }

    /// Every tip and thought (for the tests).
    static var allLines: [String] {
        general + sleep + cycle.values.flatMap { $0 } + teenCycle.values.flatMap { $0 } + thoughts
    }
}
