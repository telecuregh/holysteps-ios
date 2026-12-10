import Foundation

/// What is free forever, in one sentence, in the same words as holysteps.org ("A lot is free for good", es.html "Gratis
/// para siempre") and Android's FreeForever. Each item was checked against the iPhone's own gating (Feature, canUse):
/// none is behind a plan here (FreeForeverTests). Wellness mode leaves out the faith items.
///
/// Worship songs and hymns aren't in the list only because the website's list is shared with Android, which locks them;
/// on iPhone the built-in songs, hymns and your own music aren't locked, so no plan claims them (Plan.features).
enum FreeForever {
    /// Mid-sentence form.
    static func items(faith: Bool) -> [String] {
        var out = ["steps and walks with stats by week, month and year", "map sharing that hides your home"]
        if faith {
            out += ["the Faith in Fitness setting", "the whole Bible to read and listen to with highlights and notes",
                    "a recorded sermon every week", "the daily verse and the daily devotional's Scripture and prayer",
                    "reading the prayer wall", "Scripture Duels"]
        }
        out += ["period tracking", "baby safety guidance", "Freedom support", "the safety circle with SOS", "your data export"]
        return out
    }

    /// "Free forever: steps and walks …; and your data export." Each mode's sentence has its Spanish in the table.
    static func sentence(faith: Bool) -> String {
        let i = items(faith: faith)
        return "Free forever: " + i.dropLast().joined(separator: "; ") + "; and " + (i.last ?? "") + "."
    }
}
