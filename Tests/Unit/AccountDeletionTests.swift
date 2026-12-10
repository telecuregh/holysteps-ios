import XCTest
@testable import HolySteps

/// "Delete my account" is instant and permanent (owner decision, Dec 10 2026): what each server answer means, that the
/// phone signs out only once the request is on record, and that no copy promises a waiting period or an undo.
final class AccountDeletionTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    func testServerAnswers() {
        XCTAssertEqual(AccountDeletion.outcome(code: 200, body: ["status": "deleted"], filed: true), .deleted)
        XCTAssertEqual(AccountDeletion.outcome(code: 202, body: ["status": "finishing"], filed: true), .finishing)
        XCTAssertEqual(AccountDeletion.outcome(code: 202, body: ["status": "recorded"], filed: true), .recorded)
        // A 2xx this version doesn't know yet: the server took it, so it's being finished.
        XCTAssertEqual(AccountDeletion.outcome(code: 200, body: nil, filed: true), .finishing)
    }

    func testOlderServerOrNoAnswerFallsBackToTheFiledRequest() {
        // A server without the new endpoint (404), an error, or no answer at all: the filed request is carried out there.
        XCTAssertEqual(AccountDeletion.outcome(code: 404, body: nil, filed: true), .recorded)
        XCTAssertEqual(AccountDeletion.outcome(code: 500, body: ["error": "x"], filed: true), .recorded)
        XCTAssertEqual(AccountDeletion.outcome(code: nil, body: nil, filed: true), .recorded)
        // Nothing filed and no answer: nothing changed, so the person can try again.
        XCTAssertEqual(AccountDeletion.outcome(code: nil, body: nil, filed: false), .failed)
        XCTAssertEqual(AccountDeletion.outcome(code: 401, body: nil, filed: false), .failed)
    }

    func testSignsOutOnlyOnceTheRequestIsOnRecord() {
        XCTAssertTrue(AccountDeletion.signsOut(.deleted))
        XCTAssertTrue(AccountDeletion.signsOut(.finishing))
        XCTAssertTrue(AccountDeletion.signsOut(.recorded))
        XCTAssertFalse(AccountDeletion.signsOut(.failed))
    }

    @MainActor func testAsksForImmediateDeletion() {
        XCTAssertEqual(AccountDeletion.requestBody()["immediate"] as? Bool, true)
        XCTAssertEqual(AccountDeletion.url.absoluteString, "https://holysteps.org/holysteps/api/account/delete")
    }

    func testMessagesHaveSpanishAndPromiseNoWait() {
        I18n.shared.setChoice(.es)
        for o in [AccountDeletion.Outcome.deleted, .finishing, .recorded, .failed] {
            let en = AccountDeletion.message(o)
            XCTAssertNotEqual(I18n.shared.tr(en), en, en)
            XCTAssertFalse(en.contains("30 days"), en)
        }
    }

    /// The deletion screen no longer says "within 30 days" or offers an undo, and reminds about App Store subscriptions.
    func testDeletionScreenCopy() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) {
            root.deleteLastPathComponent()
        }
        let src = try String(contentsOf: root.appendingPathComponent("Sources/Screens/ProfileView.swift"), encoding: .utf8)
        let row = try XCTUnwrap(src.range(of: "struct DeleteAccountRow")).lowerBound
        let text = String(src[row...])
        XCTAssertFalse(text.contains("30 days"))
        XCTAssertFalse(text.contains("Request deletion"))
        XCTAssertTrue(text.contains("can't be undone"))
        XCTAssertTrue(text.contains("showManageSubscriptions"))
        XCTAssertTrue(text.contains("App Store subscription"))
    }
}
