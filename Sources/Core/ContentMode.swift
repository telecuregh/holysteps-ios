import Foundation

/// Android's ContentMode: Faith mode includes the faith resources; Wellness mode leaves out the Bible, prayer and
/// Christian content and uses non-religious wording instead. Stored under "contentMode" ("FAITH" or "WELLNESS"),
/// the same key and values Android uses, so a restored or synced profile keeps the choice. Faith is the default.
enum ContentMode: String, CaseIterable, Identifiable {
    case faith = "FAITH", wellness = "WELLNESS"
    var id: String { rawValue }

    var label: String { self == .faith ? "Faith" : "Wellness" }
    var emoji: String { self == .faith ? "✝️" : "🌿" }
    var blurb: String {
        self == .faith ? "Everything in HolySteps, including Bible journeys, prayer, Christian music and faith coaching."
                       : "Fitness, walking, sleep and mind tools. No Bible, prayer or Christian content anywhere."
    }

    static let key = "contentMode"
    static var current: ContentMode {
        get { ContentMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .faith }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
    /// Android's `state.user.contentMode.isFaith`.
    static var isFaith: Bool { current == .faith }
}
