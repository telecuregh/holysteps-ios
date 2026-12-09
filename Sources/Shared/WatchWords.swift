import Foundation

/// What the Apple Watch app calls things at each Faith in Fitness level. The iPhone sends the level that applies
/// ("FULL", "LIGHT" or "OFF"; always "OFF" in Wellness mode) in the watch's application context (WatchLink). Faith
/// wording, the verse and the breath prayer only at Full; until the watch has heard from the iPhone it stays neutral.
/// Shared by the iPhone app (and its tests) and the watch app.
enum WatchWords {
    static func isFull(_ level: String?) -> Bool { level == "FULL" }

    /// The walk's name in the watch's list.
    static func walkTitle(_ level: String?, spanish: Bool) -> String {
        isFull(level) ? (spanish ? "Caminata de oración" : "Prayer walk") : (spanish ? "Caminata" : "Walk")
    }

    /// The name the walk is saved under in Apple Health (the workout's brand name).
    static func healthName(_ level: String?) -> String { isFull(level) ? "HolySteps prayer walk" : "HolySteps walk" }

    /// The line under "Start walking".
    static func walkHint(_ level: String?, spanish: Bool) -> String {
        if isFull(level) {
            return spanish ? "Ora mientras caminas: por alguien que amas, por tu iglesia, por tu ciudad."
                           : "Pray as you walk: for someone you love, for your church, for your city."
        }
        return spanish ? "Camina a tu ritmo. El tiempo, los pasos y el ritmo cardíaco se guardan en Salud."
                       : "Walk at your own pace. Time, steps and heart rate are saved to Apple Health."
    }

    /// Without the Fitness plan.
    static func needsPlan(_ level: String?, spanish: Bool) -> String {
        if isFull(level) {
            return spanish ? "Las caminatas de oración y la oración de respiración vienen con el plan Fitness. Abre HolySteps en tu iPhone."
                           : "Prayer walks and breath prayer come with the Fitness plan. Open HolySteps on your iPhone."
        }
        return spanish ? "Las caminatas vienen con el plan Fitness. Abre HolySteps en tu iPhone."
                       : "Walks come with the Fitness plan. Open HolySteps on your iPhone."
    }

    /// Today's verse and the breath prayer are listed only at Full.
    static func showsFaithTools(_ level: String?) -> Bool { isFull(level) }
}
