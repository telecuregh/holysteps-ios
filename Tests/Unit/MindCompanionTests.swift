import XCTest
import UIKit
@testable import HolySteps

/// Mind Companion (Android's MindCompanionScreen): the same topics and words for men and women, no AI and nothing
/// sent, adult-only, no hotline number, no emoji in its chrome, and Spanish for every line.
final class MindCompanionTests: XCTestCase {
    func testSameTopicsAsAndroid() {
        XCTAssertEqual(MindCompanion.stories(men: true).map(\.id), ["men_depression"])
        XCTAssertEqual(MindCompanion.stories(men: false).map(\.id), ["women_anxiety"])
        for s in MindCompanion.menStories + MindCompanion.womenStories {
            XCTAssertEqual(s.bubbles.count, 7, s.id)
            XCTAssertEqual(s.copingSkills.count, 5, s.id)
        }
        XCTAssertTrue(MindCompanion.verse.hasSuffix("Psalm 34:18"))
    }

    func testHiddenInTeenMode() {
        XCTAssertTrue(TeenProfile.hides(screen: "MindCompanionView", teen: true))
        XCTAssertFalse(TeenProfile.hides(screen: "MindCompanionView", teen: false))
    }

    func testNoEmojiNoNumberToCallAndSpanishForEveryLine() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_parity.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let hotline = NoHotlineTests.hotline
        for line in MindCompanion.allLines {
            XCTAssertEqual(Emoji.strip(line), line, "emoji in: \(line)")
            let spanish = try XCTUnwrap(es[line], "No Spanish for: \(line)")
            for t in [line, spanish] {
                XCTAssertNil(hotline.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)), t)
            }
        }
        for s in MindCompanion.menStories + MindCompanion.womenStories {
            for c in s.copingSkills { XCTAssertNotNil(UIImage(systemName: c.symbol), c.symbol) }
            XCTAssertNotNil(UIImage(systemName: s.symbol), s.symbol)
        }
    }
}
