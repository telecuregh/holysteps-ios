import XCTest
@testable import HolySteps

/// AI is off by default and gets only typed text; steps, faith practice and health details only with the person's
/// explicit "Use my data" (and "Use my health info") choice (owner decision; legal audit L-03; iOS audit S2).
final class AIDataScopeTests: XCTestCase {
    func testNothingIsSentByDefault() {
        let s = AIDataScope.stored(smartFeatures: nil, useMyData: nil, healthInfo: nil)
        XCTAssertFalse(s.typedChat)
        XCTAssertFalse(s.personal)
        XCTAssertFalse(s.health)
        XCTAssertFalse(s.adaptiveCoach)
    }

    func testSmartFeaturesAloneSendOnlyWhatIsTyped() {
        let s = AIDataScope.stored(smartFeatures: true, useMyData: nil, healthInfo: nil)
        XCTAssertTrue(s.typedChat)
        XCTAssertFalse(s.personal, "no steps, name, faith walk or practice")
        XCTAssertFalse(s.health)
        XCTAssertFalse(s.adaptiveCoach, "the coach has nothing typed to go on: plain note on the phone")
    }

    func testEachLevelNeedsItsOwnYes() {
        let data = AIDataScope.stored(smartFeatures: true, useMyData: true, healthInfo: nil)
        XCTAssertTrue(data.personal && data.adaptiveCoach)
        XCTAssertFalse(data.health, "health details need their own switch")
        XCTAssertTrue(AIDataScope.stored(smartFeatures: true, useMyData: true, healthInfo: true).health)
        // Health info never goes without "Use my data", and nothing goes with smart features off.
        XCTAssertFalse(AIDataScope.stored(smartFeatures: true, useMyData: false, healthInfo: true).health)
        XCTAssertFalse(AIDataScope.stored(smartFeatures: false, useMyData: true, healthInfo: true).personal)
        XCTAssertFalse(AIDataScope.stored(smartFeatures: false, useMyData: true, healthInfo: true).health)
    }

    func testPeopleWhoAlreadyAllowedHealthInfoKeepTheirChoice() {
        // They agreed to a screen that listed steps and today's workout as sent; "Use my data" follows that.
        let s = AIDataScope.stored(smartFeatures: true, useMyData: nil, healthInfo: true)
        XCTAssertTrue(s.personal && s.health)
        XCTAssertFalse(AIDataScope.stored(smartFeatures: true, useMyData: nil, healthInfo: false).personal)
    }
}
