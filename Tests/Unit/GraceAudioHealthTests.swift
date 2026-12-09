import XCTest
@testable import HolySteps

/// Grace's Bible-study audio went silent (Dec 9): the studies were rewritten after Grace recorded them, so most lines
/// had no recording and the player moved on in silence. The reader now checks coverage before it starts.
final class GraceAudioHealthTests: XCTestCase {
    func testUnrecordedListsLinesThePackLacks() {
        let items = GraceSessionReader.items("Today's Bible study is about prayer, and why it matters to you.\n\nA new line written after the recording, long enough to stand alone.")
        let recorded: Set<String> = [Narration.key("Today's Bible study is about prayer, and why it matters to you.")]
        let missing = GraceSessionReader.unrecorded(items) { recorded.contains(Narration.key($0)) }
        XCTAssertEqual(missing, ["A new line written after the recording, long enough to stand alone."])
        XCTAssertEqual(GraceSessionReader.spokenLines(items), 2)
        XCTAssertGreaterThan(Double(missing.count), Double(GraceSessionReader.spokenLines(items)) * GraceSessionReader.maxUnrecordedShare)
    }

    func testEveryBibleStudyCutsIntoLines() {
        XCTAssertGreaterThanOrEqual(BibleStudies.english.count, 60)
        for s in BibleStudies.english {
            let says = GraceSessionReader.items(s.script).compactMap { if case .say(let t) = $0 { return t } else { return nil } }
            XCTAssertFalse(says.isEmpty, s.id)
            // The owner's Dec 9 format: 15 minutes, opening "Today's Bible study", the same closing line every time.
            XCTAssertEqual(s.minutes, 15, s.id)
            XCTAssertTrue(says.first?.hasPrefix("Today's Bible study") ?? false, s.id)
            XCTAssertEqual(says.last, "This is the end of today's Bible study.", s.id)
        }
    }

    /// The recorder (regenerate_bible_studies.py) and the app must cut and key every line the same way, or Grace's clips
    /// are never found. These keys were computed by the recorder from the Dec 9 rewrite.
    func testAppKeysMatchTheRecorder() {
        let golden: [(String, String, String)] = [
            ("study_baptism", "Today's Bible study is on baptism. Jesus commanded it, and Christians all over the world practice it.", "8b11f54546a9cb91"),
            ("study_baptism", "This is the end of today's Bible study.", "0cb6f7f1b1b72ce2"),
            ("study_who_is_god", "Your phone battery dies by dinner \u{2014} and if you're anything like me, it dies right when you need the map.", "435b6794cd697f34"),
            ("study_who_is_jesus", "Real wounds. A real body. A man who had died \u{2014} and was standing right in front of him, alive!", "55e8c7f14d818b36"),
            ("study_gods_love", "God said it through Jeremiah. \"The LORD hath appeared of old unto me, saying, Yea, I have loved thee with an everlasting love: therefore with lovingkindness have I drawn thee.\"", "e58a77b0323aacad"),
            ("study_gods_love", "\"The LORD thy God in the midst of thee is mighty; he will save, he will rejoice over thee with joy; he will rest in his love, he will joy over thee with singing.\"", "ad51ae413b9e2830"),
        ]
        let goldenEs: [(String, String, String)] = [
            ("study_baptism", "El estudio b\u{00ED}blico de hoy es sobre el bautismo.", "2f94437be8200f44"),
            ("study_baptism", "Este es el final del estudio b\u{00ED}blico de hoy.", "cfbec6489f563c3b"),
            ("study_baptism", "Mas Juan lo resist\u{00ED}a mucho, diciendo: Yo he menester ser bautizado de ti, \u{00BF}y t\u{00FA} vienes a m\u{00ED}?", "3f53645239219e0a"),
            ("study_baptism", "A la gente se le parte el coraz\u{00F3}n. Y preguntan, \u{00BF}qu\u{00E9} haremos?", "73e80ea058bc3dc9"),
        ]
        for (list, lines) in [(BibleStudies.english, golden), (BibleStudies.spanish, goldenEs)] {
            for (id, text, key) in lines {
                guard let study = list.first(where: { $0.id == id }) else { XCTFail("no \(id)"); continue }
                let says = GraceSessionReader.items(study.script).compactMap { if case .say(let t) = $0 { return t } else { return nil } }
                XCTAssertTrue(says.contains(text), "\(id): the app does not cut \"\(text)\" as one line")
                XCTAssertEqual(Narration.key(text), key, text)
            }
        }
    }

    /// The studies carry an "expression" field for the recorder only: the app ignores it, so it never changes a line.
    func testExpressionFieldIsIgnored() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("bible_studies.json"))
        var o = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let arr = try XCTUnwrap(o["studies"] as? [[String: Any]])
        XCTAssertTrue(arr.contains { $0["expression"] != nil })
        o["studies"] = arr.map { s -> [String: Any] in var c = s; c.removeValue(forKey: "expression"); return c }
        let stripped = BibleStudies.parse(try JSONSerialization.data(withJSONObject: o), narrator: "af_heart")
        let parsed = BibleStudies.parse(data, narrator: "af_heart")
        XCTAssertEqual(parsed.count, 61)
        XCTAssertEqual(parsed.map(\.script), stripped.map(\.script))
        XCTAssertEqual(parsed.map(\.title), stripped.map(\.title))
        XCTAssertEqual(parsed.map(\.minutes), stripped.map(\.minutes))
    }
}
