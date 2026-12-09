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
}
