import XCTest
@testable import HolySteps

/// The PHQ-9 mood check-in (Checkups.swift): the standard wording, and item 9 (thoughts of being better off dead or of
/// self-harm) never reads as "few symptoms".
@MainActor
final class MoodCheckTests: XCTestCase {
    func testItemsUseThePHQ9Wording() {
        XCTAssertEqual(MoodCheckView.items.count, 9)
        XCTAssertEqual(MoodCheckView.items[6], "Trouble concentrating on things, such as reading the newspaper or watching television")
        XCTAssertEqual(MoodCheckView.items[7],
                       "Moving or speaking so slowly that other people could have noticed. Or the opposite — being so fidgety or restless that you have been moving around a lot more than usual")
        XCTAssertTrue(MoodCheckView.items[8].hasPrefix("Thoughts that you would be better off dead"))
    }

    func testItemNineAboveNotAtAllShowsCrisisAdviceNotFewSymptoms() {
        let few = "Few symptoms right now. Keep doing what's working."
        // A low total with nothing on item 9: the usual words.
        XCTAssertEqual(MoodCheckView.resultWords(2, item9: 0), few)
        // Any answer above "Not at all" on item 9, even with a low total, is the crisis advice.
        for item9 in 1...3 {
            for total in [item9, 4, 7, 12, 22] {
                let words = MoodCheckView.resultWords(total, item9: item9)
                XCTAssertNotEqual(words, few, "item 9 = \(item9), total = \(total)")
                XCTAssertEqual(words, MoodCheckView.selfHarmAdvice)
            }
        }
        // The crisis advice and the crisis box's words name no hotline or number.
        XCTAssertNil(MoodCheckView.selfHarmAdvice.rangeOfCharacter(from: .decimalDigits))
        XCTAssertNil(CrisisLine.guidance.rangeOfCharacter(from: .decimalDigits))
    }
}
