import XCTest
@testable import HolySteps

/// Signing in to an account that already existed skips setup's new-person questions; creating an account still asks
/// them. A restored backup brings the answers back; without one, setup's defaults (Faith mode, the account's name).
final class ExistingAccountSetupTests: XCTestCase {

    // MARK: When setup is skipped

    func testSigningInToAnExistingAccountSkipsTheQuestions() {
        XCTAssertTrue(ExistingAccountSetup.skipsQuestions(legalAccepted: true, onboarded: false, signedIn: true, existingAccount: true))
    }

    func testANewAccountStillGetsTheQuestions() {
        // Created on this phone (Account.create marks it as not an existing account).
        XCTAssertFalse(ExistingAccountSetup.skipsQuestions(legalAccepted: true, onboarded: false, signedIn: true, existingAccount: false))
        // No account at all.
        XCTAssertFalse(ExistingAccountSetup.skipsQuestions(legalAccepted: true, onboarded: false, signedIn: false, existingAccount: false))
        // Signed in once, but not any more (signed out, or the sign-in didn't finish).
        XCTAssertFalse(ExistingAccountSetup.skipsQuestions(legalAccepted: true, onboarded: false, signedIn: false, existingAccount: true))
    }

    func testTermsComeFirstAndFinishedSetupIsLeftAlone() {
        XCTAssertFalse(ExistingAccountSetup.skipsQuestions(legalAccepted: false, onboarded: false, signedIn: true, existingAccount: true))
        // A restored backup already finished setup (it carries "onboarded"): nothing to do.
        XCTAssertFalse(ExistingAccountSetup.skipsQuestions(legalAccepted: true, onboarded: true, signedIn: true, existingAccount: true))
    }

    // MARK: Defaults

    func testDefaultsAreFaithModeAndSetupsOwnChoices() {
        let all = ExistingAccountSetup.missingAnswers { _ in false }
        XCTAssertEqual(all[ContentMode.key] as? String, "FAITH")
        XCTAssertEqual(all["lifeStage"] as? String, "CYCLING")
        XCTAssertEqual(all["faithStage"] as? String, "GROWING")
        XCTAssertEqual(all["faithTradition"] as? String, "NON_DENOMINATIONAL")
        XCTAssertEqual(all["cycleGoal"] as? String, "WELLNESS")
        XCTAssertEqual(all["cycleRegularity"] as? String, "REGULAR")
        XCTAssertEqual(all["reminderTime"] as? String, "MORNING")
        XCTAssertEqual(all["goals"] as? [String], [])
        XCTAssertEqual(all["stepGoal"] as? Int, 8000)
        XCTAssertEqual(all["cycleLength"] as? Int, 28)
        XCTAssertEqual(all["periodLength"] as? Int, 5)
    }

    func testAnswersAlreadyOnThePhoneAreKept() {
        let have: Set<String> = [ContentMode.key, "faithTradition", "stepGoal"]
        let missing = ExistingAccountSetup.missingAnswers { have.contains($0) }
        for k in have { XCTAssertNil(missing[k], k) }
        XCTAssertEqual(missing["faithStage"] as? String, "GROWING")
        XCTAssertEqual(missing.count, ExistingAccountSetup.defaultAnswers.count - have.count)
    }

    // MARK: Name

    func testNameComesFromThePhoneThenSetupThenTheAccount() {
        XCTAssertEqual(ExistingAccountSetup.name(current: "Ama", typed: "Kofi", displayName: "Samuel", username: "sam_d"), "Ama")
        XCTAssertEqual(ExistingAccountSetup.name(current: "", typed: " Kofi ", displayName: "Samuel", username: "sam_d"), "Kofi")
        XCTAssertEqual(ExistingAccountSetup.name(current: "", typed: "", displayName: "Samuel", username: "sam_d"), "Samuel")
        XCTAssertEqual(ExistingAccountSetup.name(current: "", typed: "", displayName: nil, username: "sam_d"), "sam_d")
        XCTAssertEqual(ExistingAccountSetup.name(current: " ", typed: "", displayName: "  ", username: "sam_d"), "sam_d")
    }

    func testTheMadeUpProfileNameIsNotUsed() {
        XCTAssertTrue(ExistingAccountSetup.isMadeUpName("BelieverX7Q2"))
        XCTAssertTrue(ExistingAccountSetup.isMadeUpName("Believer4821"))
        XCTAssertTrue(ExistingAccountSetup.isMadeUpName("MemberAB12"))
        XCTAssertTrue(ExistingAccountSetup.isMadeUpName("Walker 4821"), "the neutral nickname (D4) is made up too")
        XCTAssertFalse(ExistingAccountSetup.isMadeUpName("Walker Grace"))
        XCTAssertTrue(ExistingAccountSetup.isMadeUpName("Believer"))
        XCTAssertFalse(ExistingAccountSetup.isMadeUpName("Believer Grace"))
        XCTAssertFalse(ExistingAccountSetup.isMadeUpName("Samuel"))
        XCTAssertEqual(ExistingAccountSetup.name(current: "", typed: "", displayName: "BelieverX7Q2", username: "sam_d"), "sam_d")
    }

    func testNameIsAtMostThirtyCharacters() {
        let long = String(repeating: "a", count: 40)
        XCTAssertEqual(ExistingAccountSetup.name(current: "", typed: "", displayName: long, username: nil).count, 30)
    }

    // MARK: Backups carry setup; the sign-in marker stays on the phone

    func testBackupsCarrySetupAndItsAnswers() {
        // A restored backup finishes setup: "onboarded" and everything setup writes are in it (not device keys).
        let setupKeys = ["onboarded", "name", "gender", "periodStarts", "hsPersonas", "hsPersona"] + Array(ExistingAccountSetup.defaultAnswers.keys)
        for k in setupKeys { XCTAssertFalse(Backup.isDeviceKey(k), k) }
        // Which account this phone signed in to (and whether it existed before) is never in a backup or wiped by a restore.
        XCTAssertTrue(Backup.isDeviceKey("usernameAccountExisting"))
    }

    // MARK: What brings you here?

    @MainActor func testWhatBringsYouHereOffersOnlyRealChoices() {
        let choices = EngagementStore.Persona.choices
        XCTAssertFalse(choices.contains(.unset))
        XCTAssertEqual(choices, [.cycle, .mensHealth, .faith, .fitness])
        for p in choices {
            XCTAssertFalse(p.card.emoji.isEmpty, p.rawValue)
            XCTAssertFalse(p.card.title.isEmpty, p.rawValue)
            XCTAssertFalse(p.card.description.isEmpty, p.rawValue)
        }
        XCTAssertEqual(Set(choices.map { $0.card.title }).count, choices.count)
    }
}

extension ExistingAccountSetupTests {
    @MainActor func testOnlyFailedRestoreOffersRetryForItsOwner() {
        typealias Outcome = Account.SignInOutcome
        XCTAssertTrue(Backup.isDeviceKey(Account.retryKey))
        let failure = Outcome.restored(error: "Offline")
        XCTAssertEqual(failure.retryOwner("one"), "one")
        XCTAssertNil(failure.retryOwner(nil))
        for result in [Outcome.ready, .restored(error: nil), .noBackupYet(code: "new"),
                       .needsRecoveryCode, .failed("Login failed")] {
            XCTAssertNil(result.retryOwner("one"))
        }
    }
}
