import XCTest
@testable import HolySteps

/// HolySteps is used worldwide, so nothing it ships names a crisis hotline or gives a hotline number: it tells people to
/// call their local emergency number or reach out to a crisis line where they live. This reads every bundled script and
/// text table (sermons, stories, talks, sanctuary, sleep, plans, and the Spanish tables es.json.gz and ios_es.json) and
/// the sessions written in the Swift sources, so a re-import from Android or a new script can't bring 988 back.
final class NoHotlineTests: XCTestCase {
    /// "988" on its own (not part of a longer number, a year like 1988, or a map coordinate like 35.0988), the
    /// spoken "nine eight eight", toll-free numbers (1-800-…) and the SAMHSA name (a cited samhsa.gov link is fine).
    private static let hotline = try! NSRegularExpression(
        pattern: #"(?<![\d.,])988(?!\d)|nine[\s-]+eight[\s-]+eight|\b1-8[0-9]{2}-[0-9]{3}|\bsamhsa\b(?!\.gov)"#, options: [.caseInsensitive])

    private func hits(_ text: String) -> [String] {
        let ns = text as NSString
        return Self.hotline.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let from = max(0, m.range.location - 50), to = min(ns.length, m.range.location + m.range.length + 50)
            return ns.substring(with: NSRange(location: from, length: to - from))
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
