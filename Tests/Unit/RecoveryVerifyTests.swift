import XCTest
@testable import HolySteps

/// The server's answers to POST /recovery/verify (srv vault.ts), read by Recovery.verifyResult.
final class RecoveryVerifyTests: XCTestCase {
    /// A recovery code as the server stores it (upper-case, no dashes), and the same code as a person might type it.
    private let code = "0123456789ABCDEFGHJKMNPQ"
    private let typed = "0123-4567-89ab-cdef-ghjk-mnpq"

    func testOk() {
        XCTAssertEqual(Recovery.verifyResult(status: 200, body: ["ok": true]), .ok)
    }

    func testEmailInUseCanMove() {
        let body: [String: Any] = ["error": "This email is already used by another HolySteps account.", "code": "email_in_use", "canMove": true]
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: body),
                       .emailInUse(message: "This email is already used by another HolySteps account.", canMove: true, recoveryCode: nil))
    }

    func testEmailInUseDefaults() {
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: ["code": "email_in_use"]),
                       .emailInUse(message: Recovery.emailInUseDefault, canMove: false, recoveryCode: nil))
    }

    // MARK: The backup's recovery code in the 409 answer (newer servers), so "Restore my backup" can open it

    func testEmailInUseCarriesTheBackupsRecoveryCode() {
        let body: [String: Any] = ["error": "This email already has a HolySteps backup.", "code": "email_in_use", "canMove": true,
                                   "recoveryCode": code]
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: body),
                       .emailInUse(message: "This email already has a HolySteps backup.", canMove: true, recoveryCode: code))
    }

    func testEmailInUseRecoveryCodeIsNormalized() {
        let body: [String: Any] = ["code": "email_in_use", "canMove": true, "recoveryCode": typed]
        guard case .emailInUse(_, _, let rc) = Recovery.verifyResult(status: 409, body: body) else { return XCTFail("not email_in_use") }
        XCTAssertEqual(rc, code)
    }

    func testEmailInUseWithoutAReadableRecoveryCode() {
        // An older server sends none: "Restore my backup" then gets the code by email.
        for bad in ["", "not a code", "0123", 42, NSNull()] as [Any] {
            let body: [String: Any] = ["code": "email_in_use", "canMove": true, "recoveryCode": bad]
            XCTAssertEqual(Recovery.verifyResult(status: 409, body: body),
                           .emailInUse(message: Recovery.emailInUseDefault, canMove: true, recoveryCode: nil), "\(bad)")
        }
    }

    func testOther409IsAPlainError() {
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: ["error": "Something else."]), .failed("Something else."))
        // Only the email_in_use answer carries a code to restore with.
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: ["error": "Something else.", "recoveryCode": code]), .failed("Something else."))
    }

    func testExpiredAndOffline() {
        XCTAssertEqual(Recovery.verifyResult(status: 404, body: [:]), .failed("That code has expired. Send a new one."))
        XCTAssertEqual(Recovery.verifyResult(status: 0, body: [:]), .failed("Couldn't reach HolySteps. Check your connection and try again."))
    }
}

/// After restoring the backup an email proved it owns (Restore my backup, or the code redeemed by email), that email
/// counts as set up for the restored code: "Email recovery is on", and nothing asks to verify it again.
final class RecoveryMarkRestoredTests: XCTestCase {
    private let keys = ["recoveryEmail", "recoveryVerified", "recoveryCodeFp", "recoverySent", Recovery.askedKey]
    private var saved: [String: Any] = [:]
    private let code = "0123456789ABCDEFGHJKMNPQ"

    override func setUp() {
        super.setUp()
        let d = UserDefaults.standard
        saved = [:]
        for k in keys { if let v = d.object(forKey: k) { saved[k] = v } }
        for k in keys { d.removeObject(forKey: k) }
    }

    override func tearDown() {
        let d = UserDefaults.standard
        for k in keys { d.removeObject(forKey: k) }
        for (k, v) in saved { d.set(v, forKey: k) }
        super.tearDown()
    }

    func testMarkedAsSetUpForTheRestoredCode() {
        XCTAssertNil(Recovery.state(code: code).email)
        Recovery.markRestored(email: "  Her.Name@Example.COM ", code: code)
        let s = Recovery.state(code: code)
        XCTAssertEqual(s.email, "her.name@example.com")
        XCTAssertTrue(s.verified)
        XCTAssertFalse(s.stale)
        XCTAssertTrue(s.sent)
        XCTAssertTrue(s.on, "the Recovery card shows Email recovery is on")
        XCTAssertFalse(s.pending, "no reminder to verify the email again")
        // The one-time "Add your email" step counts as done.
        XCTAssertTrue(UserDefaults.standard.bool(forKey: Recovery.askedKey))
    }

    func testCodeAsTypedMatchesTheStoredCode() {
        Recovery.markRestored(email: "her@example.com", code: "0123-4567-89ab-cdef-ghjk-mnpq")
        XCTAssertTrue(Recovery.state(code: code).on)
    }

    func testAnotherCodeNeedsTheEmailConfirmedAgain() {
        Recovery.markRestored(email: "her@example.com", code: code)
        let other = Recovery.state(code: "ZYXWVTSRQPNMKJHGFEDCBA98")
        XCTAssertTrue(other.stale)
        XCTAssertFalse(other.on)
        XCTAssertTrue(other.pending)
    }
}

/// The recovery email (and every other sealed value) goes through SecureStore. On the test simulator the Keychain
/// can't keep a key (unsigned build), so the run's own key must still seal and open; otherwise nothing is saved.
final class SecureStoreRoundTripTests: XCTestCase {
    private let k = "secureStoreRoundTripTest"

    override func tearDown() { UserDefaults.standard.removeObject(forKey: k); super.tearDown() }

    func testSealsAndOpensOnThisDevice() {
        XCTAssertTrue(SecureStore.keyAvailable)
        SecureStore.set("her.name@example.com", forKey: k)
        XCTAssertNotNil(UserDefaults.standard.data(forKey: k), "stored sealed")
        XCTAssertNil(UserDefaults.standard.string(forKey: k), "never as plain text")
        XCTAssertEqual(SecureStore.get(String.self, forKey: k), "her.name@example.com")
        SecureStore.set(String?.none, forKey: k)
        XCTAssertNil(SecureStore.get(String.self, forKey: k))
    }
}
