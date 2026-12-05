import Foundation

/// Home follows the day (Android's HomeOrder.kt): what fits this part of the day sits at the top, and as the day moves on
/// the cards move with it (no animation; Home just redraws in the new order when the hour changes). A new person's
/// first-week card always comes first, and the week and the help footer always end the page.
///
///  Morning   (5-10):  today's verse, today's four steps, right now, how are you, suggestions, rings, shortcuts
///  Afternoon (11-16): right now, today's steps, how are you, suggestions, shortcuts, rings, verse
///  Evening   (17-20): suggestions (wind-down, reflection), how are you, rings (how today went), steps, right now, shortcuts, verse
///  Night     (21-4, "show everything"): suggestions (sleep), how are you, rings, verse, steps, right now, shortcuts
enum HomeOrder {
    enum Section: CaseIterable, Hashable {
        case verse, steps, rightNow, feeling, suggestions, rings, shortcuts
    }

    enum Window { case morning, afternoon, evening, night }

    static func window(_ hour: Int) -> Window {
        switch hour {
        case 5...10: return .morning
        case 11...16: return .afternoon
        case 17...20: return .evening
        default: return .night
        }
    }

    static func forWindow(_ w: Window) -> [Section] {
        switch w {
        case .morning: return [.verse, .steps, .rightNow, .feeling, .suggestions, .rings, .shortcuts]
        case .afternoon: return [.rightNow, .steps, .feeling, .suggestions, .shortcuts, .rings, .verse]
        case .evening: return [.suggestions, .feeling, .rings, .steps, .rightNow, .shortcuts, .verse]
        case .night: return [.suggestions, .feeling, .rings, .verse, .steps, .rightNow, .shortcuts]
        }
    }

    static func forHour(_ hour: Int) -> [Section] { forWindow(window(hour)) }
}
