import XCTest
@testable import HolySteps

/// Fixes from the Dec 10 2026 whole-app QA pass (audit/qa/IOS-QA.md).
final class QAFixesTests: XCTestCase {

    // MARK: SOS countdown (QA-SOS-1)

    func testCancelledSosCountdownNeverSends() {
        // A countdown run is still on only while it is the newest run and nobody cancelled it.
        XCTAssertTrue(SafetyModel.sosStillOn(run: 3, current: 3, countdown: 4))
        XCTAssertFalse(SafetyModel.sosStillOn(run: 3, current: 3, countdown: nil), "cancelled")
        // Cancelled, then SOS tapped again within the second: the new run's countdown must not keep the old one alive.
        XCTAssertFalse(SafetyModel.sosStillOn(run: 3, current: 5, countdown: 5), "an older run")
    }

    // MARK: Duel first-launch question (QA-DUEL-2)

    @MainActor func testDuelLinkAnswersTheFirstLaunchQuestion() {
        let d = UserDefaults.standard, k = DuelChallengeFirstLaunch.shownKey
        let was = d.object(forKey: k)
        d.removeObject(forKey: k)
        defer {
            if let was { d.set(was, forKey: k) } else { d.removeObject(forKey: k) }
            TabRouter.shared.quick = nil
        }
        XCTAssertTrue(DeepLinks.open(URL(string: "https://holysteps.org/duel#d=K7M2QX9HTW4P")!))
        XCTAssertTrue(d.bool(forKey: k), "a new install opened from a duel link is never asked to paste one")
    }

    // MARK: Spanish for the paywall, SOS and duels (QA-ES-1)

    func testPaywallAndSosLinesHaveSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es.json"))
        let table = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        for en in ["Subscribe", "Restore purchases", "Manage subscriptions", "Loading the App Store price…",
                   "Auto-renews until canceled. Cancel anytime in Settings at least 24 hours before renewal.",
                   "No HolySteps purchases were found for this Apple ID.", "Sending SOS in {0}… tap to cancel",
                   "I'm safe now", "I've arrived, stop sharing", "Make or join a circle first, so someone gets your SOS.",
                   "Tell me when someone wants a duel"] {
            let es = try XCTUnwrap(table[en], en)
            XCTAssertFalse(es.isEmpty, en)
            XCTAssertNotEqual(es, en, en)
        }
    }

    // MARK: Backup leaves out the age gate and Kids Profiles (QA-BK-1, QA-KIDS-2)

    func testAgeGateAndKidsProfilesStayOnThisPhone() {
        for k in ["ageBand", "ageGateDay", "ageBandSource", "ageGateBlockedUntil", "ageBandSent",
                  "kidsProfiles", "kidsPinHash", "kidsPinSalt"] {
            XCTAssertTrue(Backup.isDeviceKey(k), k)
        }
        XCTAssertFalse(Backup.isDeviceKey("prayers"), "ordinary data still travels")
    }

    // MARK: Nothing opens over Kids mode (QA-KIDS-3)

    func testLinksOpenNothingWhileKidsModeIsOpen() {
        let router = TabRouter.shared
        KidsMode.active = true
        defer { KidsMode.active = false; router.quick = nil }
        router.quick = .feature("Read the Bible")
        XCTAssertNil(router.quick, "a link or reminder can't open the grown-up app over a child's space")
        KidsMode.active = false
        router.quick = .feature("Read the Bible")
        XCTAssertNotNil(router.quick)
    }
}
