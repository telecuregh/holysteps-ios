import XCTest
@testable import HolySteps

/// "Delete my account" is instant and permanent (owner decision, Dec 10 2026): what each server answer means, that the
/// phone signs out only once the request is on record, and that no copy promises a waiting period or an undo.
final class AccountDeletionTests: XCTestCase {
    override func tearDown() { I18n.shared.setChoice(.system); super.tearDown() }

    func testServerAnswers() {
        XCTAssertEqual(AccountDeletion.outcome(code: 200, body: ["status": "deleted"]), .deleted)
        XCTAssertEqual(AccountDeletion.outcome(code: 202, body: ["status": "finishing"]), .finishing)
        XCTAssertEqual(AccountDeletion.outcome(code: 202, body: ["status": "recorded"]), .recorded)
        // A 2xx this version doesn't know yet: the server took it, so it's being finished.
        XCTAssertEqual(AccountDeletion.outcome(code: 200, body: nil), .finishing)
    }

    /// The server records the request itself (userDeletion.ts): without its answer nothing changed, so the person can
    /// try again and this iPhone keeps the account.
    func testNoAnswerOrRefusalChangesNothing() {
        XCTAssertEqual(AccountDeletion.outcome(code: nil, body: nil), .failed)
        XCTAssertEqual(AccountDeletion.outcome(code: 401, body: nil), .failed)
        XCTAssertEqual(AccountDeletion.outcome(code: 410, body: ["code": "retired"]), .failed)
        XCTAssertEqual(AccountDeletion.outcome(code: 503, body: ["error": "x"]), .failed)
    }

    func testSignsOutOnlyOnceTheRequestIsOnRecord() {
        XCTAssertTrue(AccountDeletion.signsOut(.deleted))
        XCTAssertTrue(AccountDeletion.signsOut(.finishing))
        XCTAssertTrue(AccountDeletion.signsOut(.recorded))
        XCTAssertTrue(AccountDeletion.signsOut(.noAccount))
        XCTAssertFalse(AccountDeletion.signsOut(.failed))
    }

    @MainActor func testAsksForImmediateDeletion() {
        XCTAssertEqual(AccountDeletion.requestBody()["immediate"] as? Bool, true)
        XCTAssertEqual(AccountDeletion.url.absoluteString, "https://holysteps.org/holysteps/api/account/delete")
    }

    /// Signed in with the HolySteps account's own Firebase ID token (ServerAccount), as the server's route requires.
    func testRequestCarriesTheAccountToken() throws {
        let r = AccountDeletion.request(token: "tok123", appVersion: "iOS 3.1")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.url, AccountDeletion.url)
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer tok123")
        XCTAssertEqual(r.value(forHTTPHeaderField: "X-App-Version"), "iOS 3.1")
        let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any])
        XCTAssertEqual(body["immediate"] as? Bool, true)
    }

    /// Deleting forgets the HolySteps account on this iPhone (ServerAccount sign-in, id and account pass).
    @MainActor func testForgettingTheAccountClearsSignInAndAccountPass() throws {
        Keychain.set("r", for: ServerAccount.refreshKey)
        // The test runner on some machines has no Keychain; the sign-in lives there, so there is nothing to check.
        guard Keychain.get(ServerAccount.refreshKey) == "r" else { throw XCTSkip("no Keychain in this test run") }
        UserDefaults.hs.set("uid1", forKey: ServerAccount.uidKey)
        UserDefaults.hs.set(Data([1]), forKey: AccountPass.key)
        XCTAssertTrue(AccountDeletion.hasAccount)
        AccountStore.shared.forgetDeletedAccount(account: true)
        XCTAssertFalse(AccountDeletion.hasAccount)
        XCTAssertNil(UserDefaults.hs.object(forKey: ServerAccount.uidKey))
        XCTAssertNil(UserDefaults.hs.object(forKey: AccountPass.key))
    }

    func testMessagesHaveSpanishAndPromiseNoWait() {
        I18n.shared.setChoice(.es)
        for o in [AccountDeletion.Outcome.deleted, .finishing, .recorded, .noAccount, .failed] {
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
        // After the delete, erasing this iPhone's data is offered, not forced.
        XCTAssertTrue(text.contains("Also erase this iPhone's data?"))
        XCTAssertTrue(text.contains("Keep it on this iPhone"))
        // Reachable: listed in Profile's Your data, never in a Kids Profile.
        XCTAssertTrue(src.contains("if !KidsMode.active && ServerAccount.shared.available {\n                                DeleteAccountRow("))
        // No forbidden words in the copy.
        for w in ["trial", "tracking", " ads"] { XCTAssertFalse(text.lowercased().contains(w), w) }
    }

    func testConfirmationAndOfferHaveSpanish() {
        I18n.shared.setChoice(.es)
        for en in ["Also erase this iPhone's data?", "Keep it on this iPhone", "The HolySteps data on this iPhone was erased."] {
            XCTAssertNotEqual(I18n.shared.tr(en), en, en)
        }
    }
}
