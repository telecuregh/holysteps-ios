import Foundation
import SwiftUI

/// Older call sites name what was used ("listen_sermon", a screen title, a tab). Local-only (owner, Dec 15): they all
/// feed the anonymous daily usage counts kept on this phone (UsageCounts), which send one batch a day with no id of any
/// kind. Problem codes are counted as "problem_<kind>" with no detail. Nothing here sends anything by itself.
final class FeatureUse: @unchecked Sendable {
    static let shared = FeatureUse()
    /// The console flag older servers send; it no longer turns anything on or off (the person's own switch does).
    static let flag = "usage_analytics"

    private init() {}

    var flagOn: Bool { UsageCounts.shared.enabled }
    var shareChoice: Bool? { false }

    func setFlag(_ on: Bool) {}
    func setShare(_ on: Bool) {}

    /// One use of a feature: a screen by its name ("Bible Quiz" counts as bible_quiz), a tab, or a kind of listening.
    func use(_ name: String) {
        UsageCounts.shared.count(Self.key(name))
        UsageEvents.use(UsageLogic.feature(forUse: name))   // v2: "use.<feature>" for the kinds of listening and duel steps
    }

    /// A problem the app ran into: counted by kind only (no detail, which could name content).
    func problem(_ kind: String, _ detail: String = "") {
        UsageCounts.shared.count("problem_" + Self.key(kind))
        UsageEvents.problem(kind: kind)   // v2: "err.<feature>", no detail
        ErrorCodes.record(kind)
    }

    func appForeground() {}
    func appBackground() {}
    func flush() {}

    /// "Bible Quiz" → bible_quiz: lowercase letters, digits and underscores.
    static func key(_ s: String) -> String {
        var out = ""
        for ch in s.lowercased() {
            if ch.isASCII && (ch.isLetter || ch.isNumber) { out.append(ch) }
            else if !out.hasSuffix("_") { out.append("_") }
        }
        return String(out.trimmingCharacters(in: CharacterSet(charactersIn: "_")).prefix(40))
    }
}

/// "Someone wants to duel" used to be a push to other phones through HolySteps' server with the account's sign-in.
/// Local-only has no push and no account (decision 5): the duel matchmaker (Relay) pairs people while the app is open,
/// so there is nothing to announce. Kept so callers compile.
enum DuelAnnounce {
    static func searching() {}
}
