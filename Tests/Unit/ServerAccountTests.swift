import XCTest
@testable import HolySteps

/// Owner decision, Dec 17: server user accounts are back. Every install signs in anonymously; the admin console gives
/// access to the account; codes redeem onto it; the account pass (/v2/sub/account) is kept apart from the App Store pass.
final class ServerAccountTests: XCTestCase {
    private let day: Int64 = 86_400_000
    private let now: Int64 = 1_800_000_000_000

    private func source(_ path: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while root.path != "/", !FileManager.default.fileExists(atPath: root.appendingPathComponent("Sources").path) { root.deleteLastPathComponent() }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    // MARK: Bodies and requests

    func testSignUpBodyCarriesNothingAboutThePerson() {
        let b = ServerAccount.signUpBody()
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b["returnSecureToken"] as? Bool, true)
    }

    func testRedeemBodyIsOnlyTheCode() {
        let b = LicenseCode.body(code: "GIFT-2027")
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(b["code"] as? String, "GIFT-2027")
        XCTAssertEqual(LicenseCode.url.absoluteString, "https://holysteps.org/holysteps/api/license/redeem")
    }

    func testAccountPassRequestSendsTheIdTokenOnly() throws {
        let r = AccountPass.request(token: "tok123")
        XCTAssertEqual(r.url?.absoluteString, "https://holysteps.org/holysteps/api/v2/sub/account")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer tok123")
        XCTAssertNil(r.value(forHTTPHeaderField: EntPass.header), "the App Store pass never goes with it")
        let body = try XCTUnwrap(r.httpBody)
        let obj = try XCTUnwrap(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertTrue(obj.isEmpty, "the token says whose plans; nothing else is sent")
    }

    func testAccountKeysAreNotTheOlderSignIn() {
        // LegacyAccountMigration moves and deletes the older "refreshToken" sign-in; this account must never be it.
        XCTAssertNotEqual(ServerAccount.refreshKey, "refreshToken")
        XCTAssertNotEqual(ServerAccount.uidKey, "accountUid")
        XCTAssertNotEqual(AccountPass.key, EntPass.key)
    }

    // MARK: Parsing

    func testParsesAFullAnswer() throws {
        let j: [String: Any] = ["pass": "P1", "passes": ["P1", "P2"], "exp": now + day, "plans": ["faith", "fitness"], "until": now + 30 * day]
        let s = try XCTUnwrap(AccountPass.parse(j))
        XCTAssertEqual(s.pass, "P1")
        XCTAssertEqual(s.passes, ["P1", "P2"])
        XCTAssertEqual(s.exp, now + day)
        XCTAssertEqual(s.until, now + 30 * day)
        XCTAssertEqual(s.planSet, [.faith, .fitness])
        XCTAssertEqual(AccountPass.ends(of: s), [.faith: now + 30 * day, .fitness: now + 30 * day])
    }

    func testCompleteOpensEveryPlanAndUnknownPlansAreIgnored() throws {
        let all = try XCTUnwrap(AccountPass.parse(["pass": "P", "exp": now, "plans": ["complete"], "until": now]))
        XCTAssertEqual(all.planSet, Set(Plan.allCases))
        let one = try XCTUnwrap(AccountPass.parse(["pass": "P", "exp": now, "plans": ["Cycle", "rocket"], "until": now]))
        XCTAssertEqual(one.planSet, [.cycle])
        XCTAssertNil(AccountPass.parse(["pass": "P", "exp": now, "plans": ["rocket"]]), "no known plan, no pass")
    }

    func testEmptyOrPasslessAnswersHoldNoPass() {
        XCTAssertNil(AccountPass.parse(["plans": [String]()]))
        XCTAssertNil(AccountPass.parse(["plans": ["faith"]]), "plans without a pass")
        XCTAssertNil(AccountPass.parse(["pass": "", "plans": ["faith"]]))
    }

    func testTimesInSecondsMillisecondsOrISO() {
        XCTAssertEqual(AccountPass.ms(NSNumber(value: 1_800_000_000)), 1_800_000_000_000, "seconds")
        XCTAssertEqual(AccountPass.ms(NSNumber(value: 1_800_000_000_000)), 1_800_000_000_000, "ms")
        XCTAssertEqual(AccountPass.ms("2027-01-01T00:00:00Z"), 1_798_761_600_000)
        XCTAssertEqual(AccountPass.ms("2027-01-01T00:00:00.000Z"), 1_798_761_600_000)
        XCTAssertEqual(AccountPass.ms(nil), 0)
        XCTAssertEqual(AccountPass.ms("soon"), 0)
    }

    func testUntilFallsBackToThePassExpiry() throws {
        let s = try XCTUnwrap(AccountPass.parse(["pass": "P", "exp": now + day, "plans": ["faith"]]))
        XCTAssertEqual(s.endMs, now + day)
    }

    // MARK: Outcomes (error mapping)

    func testOutcomeMapping() throws {
        let full: [String: Any] = ["pass": "P", "exp": now + day, "plans": ["faith"], "until": now + day]
        guard case .granted(let s) = AccountPass.outcome(code: 200, json: full) else { return XCTFail("granted") }
        XCTAssertEqual(s.planSet, [.faith])
        XCTAssertEqual(AccountPass.outcome(code: 200, json: ["plans": [String]()]), .empty, "nothing on the account")
        XCTAssertEqual(AccountPass.outcome(code: 401, json: ["code": "auth"]), .empty)
        XCTAssertEqual(AccountPass.outcome(code: 403, json: ["code": "banned"]), .empty)
        XCTAssertEqual(AccountPass.outcome(code: 200, json: ["hello": 1]), .keep, "an unknown reply changes nothing")
        XCTAssertEqual(AccountPass.outcome(code: 200, json: nil), .keep)
        for code in [0, 429, 500, 502, 503] {
            XCTAssertEqual(AccountPass.outcome(code: code, json: nil), .keep, "offline or busy: the current pass stays (\(code))")
        }
    }

    func testRedeemResultMapping() {
        XCTAssertEqual(LicenseCode.result(code: 200, json: ["applied": true, "already": false, "activeUntil": now, "sponsorName": "Grace Church"]),
                       .applied(activeUntil: now, sponsor: "Grace Church", already: false))
        XCTAssertEqual(LicenseCode.result(code: 200, json: ["applied": true, "already": true, "activeUntil": 0]),
                       .applied(activeUntil: 0, sponsor: "", already: true), "already on this account still counts")
        XCTAssertEqual(LicenseCode.result(code: 404, json: ["reason": "not_found"]), .refused("not_found"))
        XCTAssertEqual(LicenseCode.result(code: 400, json: ["reason": "not_found"]), .refused("not_found"))
        XCTAssertEqual(LicenseCode.result(code: 409, json: ["applied": false, "reason": "expired"]), .refused("expired"))
        XCTAssertEqual(LicenseCode.result(code: 409, json: ["applied": false, "reason": "full"]), .refused("full"))
        XCTAssertEqual(LicenseCode.result(code: 409, json: ["applied": false, "reason": "not_for_teens"]), .refused("not_for_teens"))
        XCTAssertEqual(LicenseCode.result(code: 403, json: ["reason": "banned"]), .refused("banned"))
        XCTAssertEqual(LicenseCode.result(code: 401, json: ["error": "Sign in again and try once more."]), .refused("auth"))
        XCTAssertEqual(LicenseCode.result(code: 429, json: nil), .refused("rate"))
        XCTAssertEqual(LicenseCode.result(code: 502, json: ["error": "x"]), .failed)
        XCTAssertEqual(LicenseCode.result(code: 200, json: ["applied": false]), .failed)
    }

    func testEveryReasonHasItsOwnWordsAndNoneSellsOrUsesRetiredWords() {
        let reasons = ["not_found", "expired", "revoked", "full", "wrong_account", "lifetime", "higher_plan", "no_plans",
                       "not_for_teens", "banned", "auth", "rate", "offline"]
        let lines = reasons.map(LicenseCode.message(for:))
        XCTAssertEqual(Set(lines).count, lines.count, "each reason says something different")
        XCTAssertEqual(LicenseCode.message(for: "something_new"), LicenseCode.message(for: "server"))
        XCTAssertEqual(LicenseCode.message(for: "no_account"), LicenseCode.message(for: "auth"))
        for line in lines + [LicenseCode.message(for: "server")] {
            let l = line.lowercased()
            for word in ["trial", "tracking", " ads", "paid", "website", "holysteps.org", "price", "buy", "purchase", "$",
                         "god", "prayer", "faith", "church", "bible", "scripture"] {
                XCTAssertFalse(l.contains(word), "\(line) contains \(word)")
            }
        }
    }

    // MARK: Code normalization

    func testCodesAreUppercasedAndTrimmed() {
        XCTAssertEqual(LicenseCode.normalize("  gift-2027 \n"), "GIFT-2027")
        XCTAssertEqual(LicenseCode.normalize("abcd 1234"), "ABCD1234", "spaces inside are dropped")
        XCTAssertEqual(LicenseCode.normalize("HS2027ABC"), "HS2027ABC")
    }

    func testPastedLinksWithACode() {
        XCTAssertEqual(LicenseCode.normalize("https://holysteps.org/redeem?code=gift-2027"), "GIFT-2027")
        XCTAssertEqual(LicenseCode.normalize("https://holysteps.org/r?ref=x&code=abcd1234&utm=1"), "ABCD1234")
        XCTAssertEqual(LicenseCode.normalize("HTTPS://HOLYSTEPS.ORG/R?CODE=ABCD1234#top"), "ABCD1234")
        XCTAssertEqual(LicenseCode.normalize("holysteps.org/redeem?code=ab%2Dcd12"), "AB-CD12")
    }

    func testThingsThatCantBeCodes() {
        XCTAssertNil(LicenseCode.normalize(""))
        XCTAssertNil(LicenseCode.normalize("abc"), "too short")
        XCTAssertNil(LicenseCode.normalize("-ABCD"), "starts with a dash")
        XCTAssertNil(LicenseCode.normalize("ABCD!123"))
        XCTAssertNil(LicenseCode.normalize(String(repeating: "A", count: 41)), "too long")
        XCTAssertNil(LicenseCode.normalize("https://holysteps.org/redeem?code="))
    }

    /// What a camera read: only a gift code (the console's QR is the bare code) opens the code sheet from Home.
    func testScannedGiftCodes() {
        XCTAssertEqual(LicenseCode.giftCode(scanned: "GIFT-ABCDEFGH2345"), "GIFT-ABCDEFGH2345")
        XCTAssertEqual(LicenseCode.giftCode(scanned: "  gift-abcdefgh2345\n"), "GIFT-ABCDEFGH2345")
        XCTAssertEqual(LicenseCode.giftCode(scanned: "https://holysteps.org/redeem?code=gift-abcdefgh2345"), "GIFT-ABCDEFGH2345")
        // Anything else stays what it was: an invite, another address, plain words, a code of another kind.
        XCTAssertNil(LicenseCode.giftCode(scanned: ""))
        XCTAssertNil(LicenseCode.giftCode(scanned: "GIFT-"), "no letters after the dash")
        XCTAssertNil(LicenseCode.giftCode(scanned: "HS2027ABC"))
        XCTAssertNil(LicenseCode.giftCode(scanned: "https://holysteps.org/invite/abc123"))
        XCTAssertNil(LicenseCode.giftCode(scanned: "https://example.com/gift-cards"))
        XCTAssertNil(LicenseCode.giftCode(scanned: "A GIFT-ABCD for you!"))
        XCTAssertNil(LicenseCode.giftCode(scanned: "XGIFT-ABCD1234"))
    }

    /// The code sheet scans with the app's own scanner, Home hands it a gift code, and Profile opens the same sheet
    /// (never in a Kids Profile).
    func testCodeSheetScanAndEntryWiring() throws {
        let plans = try source("Sources/Account/PlansView.swift")
        let start = try XCTUnwrap(plans.range(of: "struct RedeemCodeSheet"))
        let end = try XCTUnwrap(plans.range(of: "struct AccountView"))
        let sheet = String(plans[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(sheet.contains("QRScanSheet(linkCodes: false, onFound:"))
        XCTAssertTrue(sheet.contains("guard let code = LicenseCode.normalize(found) else {"))
        XCTAssertTrue(sheet.contains("redeem(code)"), "a scanned code is redeemed the way the button does it")
        let home = try source("Sources/Screens/HomeView.swift")
        XCTAssertTrue(home.contains("if !KidsMode.active, let code = LicenseCode.giftCode(scanned: text) {"))
        XCTAssertTrue(home.contains(".sheet(item: $giftShown) { box in RedeemCodeSheet(prefill: box.code) }"))
        let profile = try source("Sources/Screens/ProfileView.swift")
        XCTAssertTrue(profile.contains("if !KidsMode.active {\n                                item(\"ticket\", \"Redeem a code\", tr(\"Gift or access code\")"))
        XCTAssertTrue(profile.contains("case .redeem: RedeemCodeSheet()"))
        let table = I18n.Table.parse(I18n.spanishEntries())
        for line in ["Scan QR code", "Redeem a code", "Gift or access code",
                     "That QR code isn't a code for HolySteps. You can type your code instead."] {
            XCTAssertNotEqual(table.translate(line, depth: 0), line, line)
            for word in ["buy", "purchase", "price", "website", "holysteps.org", "$"] {
                XCTAssertFalse(line.lowercased().contains(word), "\(word) in \(line)")
            }
        }
    }

    // MARK: Pass separation

    func testAccountPlansJoinTheGateWithoutTouchingTheAppStoreEnds() {
        let i = AccountStore.mergedInputs(storeEnds: [.faith: now + 10 * day], accountEnds: [.fitness: now + 5 * day],
                                          now: now, lastOnline: now, denied: [], revoked: [], configLocked: false)
        XCTAssertEqual(i.ends[.faith], now + 10 * day)
        XCTAssertEqual(i.ends[.fitness], now + 5 * day)
        XCTAssertEqual(EntitlementGate.running(i), [.faith, .fitness])
        // The later end wins for a plan held both ways; an account end never shortens an App Store one.
        let both = AccountStore.mergedInputs(storeEnds: [.faith: now + 10 * day], accountEnds: [.faith: now + 2 * day],
                                             now: now, lastOnline: now, denied: [], revoked: [], configLocked: false)
        XCTAssertEqual(both.ends[.faith], now + 10 * day)
    }

    func testAppStoreVerdictsDontReachTheAccountsPlans() {
        let i = AccountStore.mergedInputs(storeEnds: [.faith: now + day, .cycle: now + day], accountEnds: [.faith: now + 30 * day],
                                          now: now, lastOnline: now, denied: [.faith, .cycle], revoked: [.faith], configLocked: false)
        XCTAssertTrue(EntitlementGate.open(.faith, i), "the gift stays open when an App Store purchase is refused")
        XCTAssertFalse(EntitlementGate.open(.cycle, i), "an App Store-only plan still locks on a refusal")
        let locked = AccountStore.mergedInputs(storeEnds: [:], accountEnds: [.faith: now + 30 * day], now: now, lastOnline: now,
                                               denied: [], revoked: [], configLocked: true)
        XCTAssertFalse(EntitlementGate.open(.faith, locked), "a build that must update locks gifts too")
    }

    func testAnEmptyOrRefusedAnswerEndsOnlyTheAccountPass() throws {
        let old = AccountPass.Stored(pass: "P", passes: [], exp: now + day, plans: ["faith"], until: now + 30 * day)
        XCTAssertNil(AccountPass.applied(.empty, to: old), "empty or refused: the account pass ends")
        XCTAssertEqual(AccountPass.applied(.keep, to: old), old, "offline: the current pass stays")
        let fresh = AccountPass.Stored(pass: "Q", passes: [], exp: now + 2 * day, plans: ["cycle"], until: now + 60 * day)
        XCTAssertEqual(AccountPass.applied(.granted(fresh), to: old), fresh)
    }

    func testOfflineKeepsTheCurrentPassUntilItExpires() {
        let s = AccountPass.Stored(pass: "P", passes: [], exp: now + day, plans: ["faith"], until: now + 2 * day)
        let ends = AccountPass.ends(of: AccountPass.applied(.keep, to: s))
        let open = AccountStore.mergedInputs(storeEnds: [:], accountEnds: ends, now: now + day, lastOnline: now + day,
                                             denied: [], revoked: [], configLocked: false)
        XCTAssertTrue(EntitlementGate.open(.faith, open))
        let after = AccountStore.mergedInputs(storeEnds: [:], accountEnds: ends, now: now + 2 * day + 1, lastOnline: now + 2 * day + 1,
                                              denied: [], revoked: [], configLocked: false)
        XCTAssertFalse(EntitlementGate.open(.faith, after), "then it lapses")
    }

    func testClearingTheAccountPassLeavesTheAppStorePass() throws {
        let d = UserDefaults.hs
        let appleBefore = d.dictionary(forKey: EntPass.key), accountBefore = d.dictionary(forKey: AccountPass.key)
        defer {
            if let appleBefore { d.set(appleBefore, forKey: EntPass.key) } else { d.removeObject(forKey: EntPass.key) }
            if let accountBefore { d.set(accountBefore, forKey: AccountPass.key) } else { d.removeObject(forKey: AccountPass.key) }
        }
        d.set(["pass": "APPLE", "exp": NSNumber(value: Int64.max / 2), "day": "x"], forKey: EntPass.key)
        AccountPass.save(.init(pass: "ACCT", passes: [], exp: Int64.max / 2, plans: ["faith"], until: Int64.max / 2))
        XCTAssertEqual(AccountPass.stored?.pass, "ACCT")
        AccountPass.clear()
        XCTAssertNil(AccountPass.stored)
        XCTAssertEqual(d.dictionary(forKey: EntPass.key)?["pass"] as? String, "APPLE", "the App Store pass is untouched")
        XCTAssertEqual(EntPass.applePass, "APPLE")
    }

    func testAnEditedAccountPassOpensNothing() throws {
        let d = UserDefaults.hs
        let before = d.dictionary(forKey: AccountPass.key)
        defer { if let before { d.set(before, forKey: AccountPass.key) } else { d.removeObject(forKey: AccountPass.key) } }
        AccountPass.save(.init(pass: "ACCT", passes: [], exp: now, plans: ["faith"], until: now))
        var stored = try XCTUnwrap(d.dictionary(forKey: AccountPass.key))
        let forged = AccountPass.Stored(pass: "ACCT", passes: [], exp: now, plans: ["complete"], until: Int64.max / 2)
        stored["data"] = try JSONEncoder().encode(forged)
        d.set(stored, forKey: AccountPass.key)
        XCTAssertNil(AccountPass.stored, "the MAC no longer matches")
    }

    // MARK: Wiring

    func testWiring() throws {
        let ent = try source("Sources/Core/EntPass.swift")
        XCTAssertTrue(ent.contains("await AccountPass.refresh(force: force)"), "the account pass on the App Store pass's schedule")
        XCTAssertTrue(ent.contains("static var current: String? { applePass ?? AccountPass.current }"))
        let acct = try source("Sources/Account/ServerAccount.swift")
        XCTAssertTrue(acct.contains("if case .applied = out { await AccountPass.refresh(force: true) }"), "asked again after a code")
        XCTAssertFalse(acct.contains("EntPass.key"), "the account code never touches the App Store pass")
        let store = try source("Sources/Account/Account.swift")
        XCTAssertTrue(store.contains("await ServerAccount.shared.ensureSignedIn()"), "every install has an account")
        XCTAssertFalse(try source("Sources/Account/StoreKitManager.swift").contains("AccountPass"))
    }

    func testCodeSheetNeverPointsToBuyingElsewhere() throws {
        let plans = try source("Sources/Account/PlansView.swift")
        let start = try XCTUnwrap(plans.range(of: "struct RedeemCodeSheet"))
        let end = try XCTUnwrap(plans.range(of: "struct AccountView"))
        let sheet = String(plans[start.lowerBound..<end.lowerBound])
        for word in ["http", "Link(", "openURL", "website", "price", "Paid", "trial", "tracking"] {
            XCTAssertFalse(sheet.contains(word), word)
        }
        XCTAssertTrue(plans.contains("if !KidsMode.active { codeLink }"), "hidden in a Kids Profile")
    }
}
