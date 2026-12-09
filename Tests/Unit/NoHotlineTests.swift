import XCTest
@testable import HolySteps

/// HolySteps is used worldwide, so nothing it ships names a crisis hotline or gives a hotline number: it tells people to
/// call their local emergency number or reach out to a crisis line where they live. This reads every bundled script and
/// text table (sermons, stories, talks, sanctuary, sleep, plans, and the Spanish tables es.json.gz and ios_es.json) and
/// the sessions written in the Swift sources, so a re-import from Android or a new script can't bring 988 back.
final class NoHotlineTests: XCTestCase {
    /// "988" on its own (not part of a longer number, a year like 1988, or a map coordinate like 35.0988), the
    /// spoken "nine eight eight", toll-free numbers (1-800-…) and the SAMHSA name (a cited samhsa.gov link is fine);
    /// a call/dial link (tel:); an emergency or crisis number after "call", "dial", "text" or "llama al" (911, 999, 112,
    /// 000, 988); the UK and Australian crisis-line numbers (116 123, 13 11 14); and any phone number written out
    /// (555-123-4567, (555) 123 4567). Also numbers said out loud for the narrator ("two one one", "nine one one",
    /// "nueve uno uno"), and the community lines 211 and 311 after "call", "dial", "llamar al" or "or the" ("o el 211").
    static let hotline = try! NSRegularExpression(
        pattern: #"(?<![\d.,])988(?!\d)|nine[\s-]+eight[\s-]+eight|\b1-8[0-9]{2}-[0-9]{3}|\bsamhsa\b(?!\.gov)"#
            + #"|\btel:"#
            + #"|\b(?:call|dial|text|ring|phone|llama|llamar|marca|marcar)\s+(?:the\s+|al\s+|el\s+)?(?:911|999|112|000|988|211|311)(?!\d)"#
            + #"|(?<![\d.,])116[\s-]?123(?!\d)|(?<![\d.,])13[\s-]?11[\s-]?14(?!\d)"#
            + #"|(?<![\d.,])\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}(?!\d)"#
            + #"|\b(?:two|three|nine)[\s-]+one[\s-]+one\b|\b(?:dos|tres|nueve)[\s-]+uno[\s-]+uno\b|\bnueve[\s-]+ocho[\s-]+ocho\b"#
            + #"|\b(?:o|or)\s+(?:al\s+|el\s+|the\s+)?(?:211|311|911|988)(?!\d)"#,
        options: [.caseInsensitive])

    /// Any digit at all: the crisis words themselves carry no number of any kind.
    private static let digit = try! NSRegularExpression(pattern: #"[0-9]"#)

    private func hits(_ text: String) -> [String] {
        let ns = text as NSString
        return Self.hotline.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let from = max(0, m.range.location - 50), to = min(ns.length, m.range.location + m.range.length + 50)
            return ns.substring(with: NSRange(location: from, length: to - from))
        }
    }

    /// The crisis help itself (every crisis card, the new-parent help, the faith coach's fixed crisis reply), in English
    /// and in Spanish: fixed words, no hotline, no number, no call link. Only the international directory is linked.
    @MainActor func testCrisisWordsGiveNoNumber() throws {
        let english = [CrisisWords.guidance, CrisisLine.guidance, CrisisWords.callLocal, CrisisWords.findHelpline,
                       CrisisWords.findHelplineNote, FaithCoach.crisisReply] + Postpartum.help
        XCTAssertEqual(CrisisWords.guidance,
                       "If you might act on these thoughts, call your local emergency number now, or reach out to a crisis line where you live.")
        XCTAssertEqual(CrisisLine.guidance, CrisisWords.guidance)
        XCTAssertTrue(Postpartum.help.contains(CrisisWords.guidance))
        XCTAssertTrue(FaithCoach.crisisReply.contains(CrisisWords.guidance))
        XCTAssertEqual(CrisisWords.directory.absoluteString, "https://findahelpline.com")

        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es.json"))
        let spanish = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        var all = english
        for key in [CrisisWords.guidance, CrisisWords.findHelpline, FaithCoach.crisisReply] {
            let es = try XCTUnwrap(spanish[key], "No Spanish for: \(key)")
            all.append(es)
        }
        for text in all {
            let range = NSRange(location: 0, length: (text as NSString).length)
            XCTAssertNil(Self.digit.firstMatch(in: text, range: range), "Crisis words give a number: \(text)")
            XCTAssertTrue(hits(text).isEmpty, "Crisis words give a hotline: \(text)")
        }
    }

    /// The guard itself catches numbers said in words (the narrator reads "two one one" aloud) and the community
    /// lines, in English and Spanish, without flagging Bible references, coordinates or ids.
    func testGuardCatchesSpelledOutAndCommunityNumbers() {
        for bad in ["You can call two one one in most parts of the United States.", "A church, a food bank, or two one one.",
                    "Call nine one one now.", "Puedes llamar al 211 para ayuda local.", "Una iglesia, un banco de alimentos o el 211.",
                    "llama al nueve uno uno", "dial 311", "Text 988"] {
            XCTAssertFalse(hits(bad).isEmpty, "not caught: \(bad)")
        }
        for fine in ["Psalm 119:105", "35.0211, -80.211", "id 2112", "Call your local emergency number.", "Llama a tu número local de emergencias.",
                     "Many communities have a free local help line."] {
            XCTAssertTrue(hits(fine).isEmpty, "flagged: \(fine)")
        }
    }

    func testNoHotlineInBundledScriptsOrSpanish() throws {
        let json = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? []
        let gz = (Bundle.main.urls(forResourcesWithExtension: "gz", subdirectory: nil) ?? []).filter { $0.lastPathComponent.hasSuffix(".json.gz") }
        let names = Set((json + gz).map(\.lastPathComponent))
        for required in ["sermons.json.gz", "sleep.json.gz", "es.json.gz", "ios_es.json", "mind_stories.json", "mind_talks.json",
                         "sanctuary.json", "freedom_plans.json", "postpartum.json"] {
            XCTAssertTrue(names.contains(required), "\(required) isn't in the app bundle")
        }
        for name in names.sorted() {
            let data = try XCTUnwrap(Bundle.main.resourceData(name), name)
            let text = try XCTUnwrap(String(data: data, encoding: .utf8), name)
            for hit in hits(text) { XCTFail("\(name) gives a hotline: …\(hit)…") }
        }

        // The sessions written in the Swift sources, read by Grace.
        var sessions: [(id: String, text: String)] = []
        for m in mensMindSessions { sessions.append((m.id, [m.title, m.blurb, m.script].joined(separator: "\n"))) }
        for w in womenMindSessions { sessions.append((w.id, [w.title, w.blurb, w.script].joined(separator: "\n"))) }
        XCTAssertFalse(sessions.isEmpty)
        for (id, text) in sessions {
            for hit in hits(text) { XCTFail("session \(id) gives a hotline: …\(hit)…") }
        }
    }
}
