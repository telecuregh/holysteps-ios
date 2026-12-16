import XCTest
@testable import HolySteps

/// Owner, Dec 15: unpaid users never get paid features, even with everything on the phone; a cracked app that comes
/// online locks again. EntitlementGate is the one gate; these are its rules.
final class EntitlementGateTests: XCTestCase {
    private let day: Int64 = 86_400_000
    private let end: Int64 = 1_000 * 86_400_000

    private func inputs(now: Int64, lastOnline: Int64, denied: Set<Plan> = [], revoked: Set<Plan> = [],
                        locked: Bool = false) -> EntitlementGate.Inputs {
        .init(ends: [.faith: end], now: now, lastOnline: lastOnline, denied: denied, revoked: revoked, configLocked: locked)
    }

    func testActivePlanIsOpenAndOthersAreNot() {
        let i = inputs(now: end - day, lastOnline: end - day)
        XCTAssertTrue(EntitlementGate.open(.faith, i))
        XCTAssertFalse(EntitlementGate.open(.fitness, i), "no end, no plan")
        XCTAssertEqual(EntitlementGate.running(i), [.faith])
    }

    func testExpiredLocksOnceThePhoneWasOnlineAfterTheEnd() {
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end + 1, lastOnline: end + 1)), "online after the end: locked at once")
        XCTAssertFalse(EntitlementGate.keepsCachedEnd(end, now: end + 1, lastOnline: end + 1, revoked: false))
    }

    func testOfflineGraceIsThreeDaysThenLocks() {
        XCTAssertTrue(EntitlementGate.open(.faith, inputs(now: end + 2 * day, lastOnline: end - day)), "offline: 3 days of grace")
        XCTAssertEqual(EntitlementGate.inGrace(inputs(now: end + 2 * day, lastOnline: end - day)), [.faith])
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end + 3 * day, lastOnline: end - day)), "then locked")
        XCTAssertTrue(EntitlementGate.keepsCachedEnd(end, now: end + day, lastOnline: end - day, revoked: false))
        XCTAssertFalse(EntitlementGate.keepsCachedEnd(end, now: end + 4 * day, lastOnline: end - day, revoked: false))
        XCTAssertEqual(EntitlementGate.openUntil(.faith, inputs(now: end + day, lastOnline: end - day)), end + 3 * day)
    }

    func testRefundedOrRevokedLocksAtOnceWithoutGrace() {
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end - 10 * day, lastOnline: end - 10 * day, revoked: [.faith])))
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end + day, lastOnline: end - day, revoked: [.faith])))
        XCTAssertFalse(EntitlementGate.keepsCachedEnd(end, now: end + day, lastOnline: end - day, revoked: true))
        // StoreKit dropping a plan before its end means a refund: the cached end is never kept.
        XCTAssertFalse(EntitlementGate.keepsCachedEnd(end, now: end - day, lastOnline: end - 2 * day, revoked: false))
    }

    func testServerNotEntitledOverridesTheCache() {
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end - 10 * day, lastOnline: end - 10 * day, denied: [.faith])))
        XCTAssertEqual(EntPass.verdict(code: 200, json: ["entitled": false, "status": "revoked"]), .notEntitled)
        XCTAssertEqual(EntPass.verdict(code: 200, json: ["entitled": false, "status": "unknown"]), .notEntitled)
        XCTAssertEqual(EntPass.verdict(code: 400, json: ["code": "not_verified"]), .notEntitled, "a forged transaction")
        XCTAssertEqual(EntPass.verdict(code: 200, json: ["entitled": true]), .entitled)
        // No answer leaves StoreKit on the phone in charge.
        XCTAssertEqual(EntPass.verdict(code: 503, json: ["code": "not_configured"]), .unknown)
        XCTAssertEqual(EntPass.verdict(code: 429, json: nil), .unknown)
        XCTAssertEqual(EntPass.verdict(code: 403, json: ["code": "sandbox_not_allowed"]), .unknown, "TestFlight stays open")
        XCTAssertEqual(EntPass.verdict(code: 0, json: nil), .unknown, "offline")
    }

    func testClockRolledBackNeverMovesNowBackwards() {
        // The plan clock uses the newest trusted time seen (Apple-signed dates, server Date headers): setting the
        // phone's clock back doesn't reopen an ended plan.
        let seen = end + 5 * day
        let now = PlanClock.anchored(wallMs: end - 30 * day, lastSeenMs: seen)
        XCTAssertEqual(now, seen)
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: now, lastOnline: end - day)))
        XCTAssertEqual(PlanClock.anchored(wallMs: seen + 1, lastSeenMs: seen), seen + 1, "forward is fine")
    }

    func testRemoteConfigLocksPaidFeatures() {
        XCTAssertFalse(EntitlementGate.open(.faith, inputs(now: end - day, lastOnline: end - day, locked: true)))
        let server: [String: Any] = ["v": 1, "min_version": ["android": "1.5.0", "ios": "1.4.10"],
                                     "blocked_builds": [["platform": "ios", "version": "1.4.12"], ["platform": "android", "version": "1.4.13"],
                                                        ["platform": "ios", "version_code": 412]]]
        XCTAssertTrue(ConfigGate.mustUpdate(version: "1.4.9", build: "1", json: server), "below the minimum")
        XCTAssertFalse(ConfigGate.mustUpdate(version: "1.4.10", build: "1", json: server))
        XCTAssertTrue(ConfigGate.mustUpdate(version: "1.4.12", build: "1", json: server), "a blocked build")
        XCTAssertFalse(ConfigGate.mustUpdate(version: "1.4.13", build: "1", json: server), "an Android block isn't ours")
        XCTAssertTrue(ConfigGate.mustUpdate(version: "1.4.11", build: "412", json: server))
        XCTAssertFalse(ConfigGate.mustUpdate(version: "2.0", build: "1", json: ["v": 1, "min_version": ["android": "", "ios": ""], "blocked_builds": []]))
        XCTAssertTrue(ConfigGate.below("1.4.9", min: "1.4.10"))
        XCTAssertFalse(ConfigGate.below("1.10", min: "1.9.9"))
        XCTAssertEqual(ConfigGate.message, "Please update HolySteps from the App Store.")
    }

    /// Every paid check goes through the gate: no other place reads plan ends to open a feature.
    func testOneGateForPaidChecks() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        root.deleteLastPathComponent(); root.deleteLastPathComponent()
        let account = try String(contentsOf: root.appendingPathComponent("Sources/Account/Account.swift"), encoding: .utf8)
        XCTAssertTrue(account.contains("var runningPlans: Set<Plan> { EntitlementGate.running(gateInputs) }"))
        XCTAssertFalse(account.contains("guard let doc, !PlanClock.needsCheckIn else { return false }"))
        XCTAssertFalse(account.contains("doc.runningTier(now: now) >= f.minTier"), "no server-era grants open features")
    }
}

/// Paid content: encrypted files open only with keys from /v2/content/keys, and only while the plan is open.
final class ContentKeysTests: XCTestCase {
    /// Made with the server's sealFile (contentKeys.ts): key = 32 × 0x07, kid c202612, plan faith.
    private let keyB64url = "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc"
    private let file = "SFNFMWMyMDI2MTIDAwMDAwMDAwMDAwNyn89oel83NhJgBDOPe99ojEXA3rJyMvQ22A13Lii4+uEfwSc="

    func testOpensTheServersVector() throws {
        let f = try XCTUnwrap(Data(base64Encoded: file))
        XCTAssertEqual(ContentKeys.kid(of: f), "c202612")
        let set = try XCTUnwrap(ContentKeys.parse(["v": 1, "keys": [["kid": "c202612", "plan": "faith", "key": keyB64url]],
                                                   "current": "c202612", "rotatesAt": 5]))
        let key = try XCTUnwrap(set.keys["c202612|faith"])
        let plain = try ContentKeys.decrypt(f, key: key, plan: "faith", path: "programs/day1.json")
        XCTAssertEqual(String(data: plain, encoding: .utf8), "Walk with God, day 1")
        // Bound to its plan and path: another plan's key slot or another file name doesn't open it.
        XCTAssertThrowsError(try ContentKeys.decrypt(f, key: key, plan: "fitness", path: "programs/day1.json"))
        XCTAssertThrowsError(try ContentKeys.decrypt(f, key: key, plan: "faith", path: "programs/day2.json"))
        XCTAssertThrowsError(try ContentKeys.decrypt(f, key: Data(repeating: 8, count: 32), plan: "faith", path: "programs/day1.json"))
    }

    func testKeysAreFetchedAgainWhenTheyRotateOrPlansChange() {
        let set = ContentKeys.KeySet(keys: ["c202612|faith": Data(count: 32)], current: "c202612", rotatesAt: 100)
        XCTAssertFalse(ContentKeys.needsFetch(set, now: 50, running: [.faith]))
        XCTAssertTrue(ContentKeys.needsFetch(set, now: 100, running: [.faith]), "a new month")
        XCTAssertTrue(ContentKeys.needsFetch(set, now: 50, running: [.faith, .fitness]), "a new plan")
        XCTAssertTrue(ContentKeys.needsFetch(nil, now: 50, running: [.faith]))
        XCTAssertFalse(ContentKeys.needsFetch(nil, now: 50, running: []), "no plan: nothing asked")
    }

    func testKeysOfAPlanThatEndedAreDropped() {
        let d = UserDefaults.hs, before = d.object(forKey: ContentKeys.storeKey)
        defer { d.set(before, forKey: ContentKeys.storeKey) }
        d.set(["keys": ["c202612|faith": Data(count: 32), "c202612|fitness": Data(count: 32)], "current": "c202612",
               "rotatesAt": NSNumber(value: 100)], forKey: ContentKeys.storeKey)
        ContentKeys.keepOnly([.fitness])
        XCTAssertEqual(ContentKeys.stored?.plans, ["fitness"])
        ContentKeys.keepOnly([])
        XCTAssertNil(ContentKeys.stored, "plan ended: no keys left")
        // Kept sealed, never in plain UserDefaults.
        XCTAssertNil(UserDefaults.standard.object(forKey: ContentKeys.storeKey))
    }

    func testTheKeyRequestCarriesNoIdentifier() throws {
        var root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        root.deleteLastPathComponent(); root.deleteLastPathComponent()
        let src = try String(contentsOf: root.appendingPathComponent("Sources/Core/ContentKeys.swift"), encoding: .utf8)
        let headers = src.components(separatedBy: "forHTTPHeaderField: ").dropFirst().map { String($0.prefix(while: { $0 != ")" })) }
        XCTAssertEqual(Set(headers), ["EntPass.header", "versionHeader", "Integrity.header"])
        XCTAssertFalse(src.contains("identifierForVendor"))
    }
}
