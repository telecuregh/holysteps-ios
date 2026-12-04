import XCTest
@testable import HolySteps

/// The server's answers to POST /recovery/verify (srv vault.ts), read by Recovery.verifyResult.
final class RecoveryVerifyTests: XCTestCase {
    func testOk() {
        XCTAssertEqual(Recovery.verifyResult(status: 200, body: ["ok": true]), .ok)
    }

    func testEmailInUseCanMove() {
        let body: [String: Any] = ["error": "This email is already used by another HolySteps account.", "code": "email_in_use", "canMove": true]
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: body),
                       .emailInUse(message: "This email is already used by another HolySteps account.", canMove: true))
    }

    func testEmailInUseDefaults() {
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: ["code": "email_in_use"]),
                       .emailInUse(message: Recovery.emailInUseDefault, canMove: false))
    }

    func testOther409IsAPlainError() {
        XCTAssertEqual(Recovery.verifyResult(status: 409, body: ["error": "Something else."]), .failed("Something else."))
    }

    func testExpiredAndOffline() {
        XCTAssertEqual(Recovery.verifyResult(status: 404, body: [:]), .failed("That code has expired. Send a new one."))
        XCTAssertEqual(Recovery.verifyResult(status: 0, body: [:]), .failed("Couldn't reach HolySteps. Check your connection and try again."))
    }
}
