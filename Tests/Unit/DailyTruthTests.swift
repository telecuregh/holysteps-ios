import XCTest
@testable import HolySteps

final class DailyTruthTests: XCTestCase {
    func testMissingCheckInIsNamedNotGuessed() {
        let r = DailyTruth.build(.init(steps: 3_200, hasTrustedSteps: true))
        XCTAssertEqual(r.tone, .needsContext)
        XCTAssertEqual(r.action, .checkIn)
        XCTAssertTrue(r.mind.contains("will not guess"))
    }

    func testHeavyCheckInGetsCalmBeforePressure() {
        let r = DailyTruth.build(.init(mood: 2, energy: 3, peace: 1, faith: true))
        XCTAssertEqual(r.tone, .heavy)
        XCTAssertEqual(r.action, .calm)
        XCTAssertTrue(r.actionDetail.contains("God"))
    }

    func testShortMeasuredSleepMakesTheDayGentler() {
        let r = DailyTruth.build(.init(sleepMinutes: 315, mood: 4, energy: 4, peace: 4))
        XCTAssertEqual(r.tone, .recovery)
        XCTAssertEqual(r.action, .walk)
        XCTAssertTrue(r.body.contains("5h 15m"))
    }

    func testHighEnergyAndMovementBecomeMomentumWithoutAHealthClaim() {
        let r = DailyTruth.build(.init(steps: 5_000, stepGoal: 8_000, hasTrustedSteps: true,
                                       sleepMinutes: 450, mood: 4, energy: 5, peace: 4))
        XCTAssertEqual(r.tone, .momentum)
        XCTAssertEqual(r.action, .walk)
        XCTAssertFalse(r.body.lowercased().contains("caused"))
    }

    func testConfidenceReflectsOnlySignalsActuallyPresent() {
        let empty = DailyTruth.build(.init())
        let full = DailyTruth.build(.init(steps: 1, hasTrustedSteps: true, sleepMinutes: 420,
                                          mood: 3, energy: 3, peace: 3, heartAvailable: true))
        XCTAssertEqual(empty.evidenceCount, 0)
        XCTAssertEqual(empty.confidence, "Starting point")
        XCTAssertEqual(full.evidenceCount, 4)
        XCTAssertEqual(full.confidence, "Strong picture")
    }

    func testPhoneAndWearableAreNeverDescribedAsAdded() {
        let r = DailyTruth.build(.init(steps: 8_400, hasTrustedSteps: true))
        XCTAssertTrue(r.body.contains("not phone and wearable totals added together"))
    }

    func testEveryGeneratedSentenceTranslatesInEveryReleasedPack() {
        let cases: [DailyTruth.Input] = [
            .init(),
            .init(mood: 1, energy: 2, peace: 1, faith: true, calmRmssd: 55),
            .init(mood: 2, energy: 3, peace: 2, faith: false, calmRmssd: 30),
            .init(sleepMinutes: 315, mood: 3, energy: 4, peace: 3, calmRmssd: 10, heartOffUsual: true),
            .init(steps: 5_000, hasTrustedSteps: true, sleepMinutes: 450, mood: 4, energy: 5, peace: 4, calmRmssd: 0, heartBetterUsual: true),
            .init(sleepRating: "great", mood: 5, energy: 3, peace: 5),
            .init(sleepRating: "okay", mood: 3, energy: 3, peace: 3, faith: false, practiceDone: true),
            .init(sleepRating: "poor", mood: 3, energy: 3, peace: 3, morningLight: true),
            .init(steps: 8_000, hasTrustedSteps: true, mood: 3, energy: 3, peace: 3, practiceDone: true, morningLight: true),
        ]
        // Durations ("45 min", "2h 15m") are written the same way in every released language, so they are
        // checked inside the sleep sentences above rather than required to change on their own.
        let english = cases.map(DailyTruth.build).flatMap {
            [$0.headline, $0.body, $0.mind, $0.spirit, $0.actionTitle, $0.actionDetail, $0.confidence]
        }
        // Durations ("45 min", "2h", "2h 15m") are written the same way in German, Spanish and Italian, so they aren't
        // required to change here.
        let old = I18n.shared.choice
        defer { I18n.shared.setChoice(old) }
        for choice in [I18n.Choice.de, .es419, .esES, .it] {
            I18n.shared.setChoice(choice)
            XCTAssertEqual(tr(DailyTruth.minutes(135)), "2h 15m", "\(choice.rawValue) mangled a duration")
            for line in english {
                XCTAssertNotEqual(line, tr(line), "\(choice.rawValue) left generated Daily Truth in English: \(line)")
            }
        }
    }
}
