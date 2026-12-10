import XCTest
@testable import HolySteps

/// The full-screen plan lock for screens that used to be free (Android's PlanLockScreen in Navigation.kt): open with
/// the plan or with records from before, the whole-screen lock otherwise, and never a baby lock in Teen Mode.
final class PlanLockTests: XCTestCase {
    func testOpenWithThePlanOrEarlierRecords() {
        XCTAssertEqual(PlanLock.decide(canUse: true, granted: [], legacyKey: "baby", teen: false), .content)
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: ["baby"], legacyKey: "baby", teen: false), .content)
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: ["body"], legacyKey: "body", teen: true), .content)
        // Records for one tracker don't open the other.
        XCTAssertNotEqual(PlanLock.decide(canUse: false, granted: ["body"], legacyKey: "baby", teen: false), .content)
    }

    func testLockedTrackersGetTheWholeScreenLock() throws {
        let baby = try XCTUnwrap(PlanLock.info("baby"))
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: [], legacyKey: "baby", teen: false), .lock(baby))
        let body = try XCTUnwrap(PlanLock.info("body"))
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: [], legacyKey: "body", teen: false), .lock(body))
        XCTAssertEqual(body.title, "Body & energy")
        XCTAssertEqual(baby.planLine, "Comes with the Cycle or Wellness plan")
        // Both promise that what was logged stays on the phone, as on Android.
        for i in [baby, body] { XCTAssertEqual(i.points.last, "Anything you've already logged is saved on this phone") }
        // Other paid features keep the usual lock card.
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: [], legacyKey: nil, teen: false), .card)
        XCTAssertNil(PlanLock.info("hymns"))
    }

    func testTeensNeverSeeTheBabyLock() {
        XCTAssertEqual(PlanLock.decide(canUse: false, granted: [], legacyKey: "baby", teen: true), .teenHidden)
        if case .lock = PlanLock.decide(canUse: false, granted: [], legacyKey: "body", teen: true) {} else { XCTFail("body lock for teens") }
    }

    func testLockWordsHaveSpanishAndNoEmoji() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_parity.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for k in ["body", "baby"] {
            let i = try XCTUnwrap(PlanLock.info(k))
            for line in [i.title, i.planLine] + i.points + ["included with a plan", "See plans"] {
                XCTAssertNotNil(es[line], line)
                XCTAssertEqual(Emoji.strip(line), line)
            }
        }
    }
}
