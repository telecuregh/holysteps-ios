import XCTest
@testable import HolySteps

/// The second independent review's app fixes (REVIEW-2 M1-M4), Dec 9 2026. Same rules as Android's SubpoenaReview2Test.
final class SubpoenaReview2Tests: XCTestCase {
    private func spanish() throws -> [String: String] {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_subpoena.json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    // M1: the promise follows the server's flag and fails closed.
    func testPromiseShowsTheCaveatUntilTheServerSaysFull() throws {
        XCTAssertEqual(PrivacyPromise.lines(full: false), [PrivacyPromise.text, PrivacyPromise.caveat, SafetyModel.switchOverPolicy])
        XCTAssertTrue(SafetyModel.switchOverPolicy.hasPrefix("During the switch-over, an SOS or live walk shared with someone on an older version"))
        XCTAssertNotNil(try spanish()[SafetyModel.switchOverPolicy])
        XCTAssertEqual(PrivacyPromise.lines(full: true), [PrivacyPromise.text])
        XCTAssertTrue(PrivacyPromise.caveat.hasPrefix("Until every phone has updated to the current app version (we will then require the update)"))
        XCTAssertEqual(PrivacyPromise.url.absoluteString, "https://holysteps.org/holysteps/api/privacy/promise")
        XCTAssertNotNil(try spanish()[PrivacyPromise.caveat])
    }

    func testPromiseFlagFailsClosed() {
        XCTAssertTrue(PrivacyPromise.fullFrom(Data(#"{"full":true,"since":1}"#.utf8)))
        for b in [#"{"full":false}"#, #"{"full":"true"}"#, #"{"full":1}"#, "{}", "", "<html>"] {
            XCTAssertFalse(PrivacyPromise.fullFrom(Data(b.utf8)), b)
        }
        XCTAssertFalse(PrivacyPromise.fullFrom(nil))
        let day = PrivacyPromise.cacheMs
        XCTAssertTrue(PrivacyPromise.cachedFull(true, checkedAt: 1_000, now: 1_000 + day - 1))
        XCTAssertFalse(PrivacyPromise.cachedFull(true, checkedAt: 1_000, now: 1_000 + day))
        XCTAssertFalse(PrivacyPromise.cachedFull(true, checkedAt: 0, now: 5))
        XCTAssertFalse(PrivacyPromise.cachedFull(true, checkedAt: 10_000, now: 5_000))
        XCTAssertFalse(PrivacyPromise.cachedFull(false, checkedAt: 1_000, now: 2_000))
    }

    // M2: no claim about sign-in on the computer.
    func testLinkSaysNothingAboutSignIn() throws {
        let table = try spanish()
        XCTAssertNil(table.keys.first { $0.contains("No sign-in on the computer") })
        XCTAssertNotNil(table["See everything HolySteps keeps on this phone on a bigger screen. On your computer, open holysteps.org/app and choose to link your phone, then scan the code it shows. Only the two devices that share the code can read what's sent."])
    }

    // M3: an SOS and a walk always reach everyone.
    func testReadableCopyOnlyWhenSomeoneNeedsIt() {
        typealias C = SafetyModel.BridgeCard
        let m = ["me", "a", "b"]
        XCTAssertFalse(SafetyModel.bridgeNeeded(me: "me", myKid: 2, members: m, cards: ["a": C(kid: 2, hasBox: true), "b": C(kid: 3, hasBox: true)]))
        XCTAssertTrue(SafetyModel.bridgeNeeded(me: "me", myKid: nil, members: m, cards: ["a": C(kid: 2, hasBox: true), "b": C(kid: 2, hasBox: true)]))
        XCTAssertTrue(SafetyModel.bridgeNeeded(me: "me", myKid: 2, members: m, cards: ["a": C(kid: 2, hasBox: true)]))
        XCTAssertTrue(SafetyModel.bridgeNeeded(me: "me", myKid: 2, members: m, cards: ["a": C(kid: 2, hasBox: true), "b": C(kid: nil, hasBox: false)]))
        XCTAssertTrue(SafetyModel.bridgeNeeded(me: "me", myKid: 2, members: m, cards: ["a": C(kid: 1, hasBox: true), "b": C(kid: 2, hasBox: true)]))
        XCTAssertFalse(SafetyModel.bridgeNeeded(me: "me", myKid: nil, members: ["me"], cards: [:]))
    }

    func testReadableAlertAndWalk() throws {
        let b = SafetyModel.legacyFields(name: " " + String(repeating: "A", count: 60) + " ", lat: 5.6000049, lng: -0.1900051)
        XCTAssertEqual(b["legacy"] as? Bool, true); XCTAssertEqual(b["name"] as? String, String(repeating: "A", count: 40))
        XCTAssertEqual(try XCTUnwrap(b["lat"] as? Double), 5.6, accuracy: 1e-9)
        XCTAssertNil(b["box"]); XCTAssertNil(b["kid"])
        XCTAssertNil(SafetyModel.legacyFields(name: "Ama", lat: nil, lng: nil)["lat"])
        XCTAssertNil(SafetyModel.legacyFields(name: "Ama", lat: 0, lng: 0)["lat"])
        let keys: Set<String> = ["displayName", "activity", "lat", "lng", "accuracy", "speedMps", "distanceM", "startedAt", "updatedAt", "shareUntil", "dueAt", "sos"]
        let now: Int64 = 1_000_000_000_000
        let plain = SafetyModel.bridgedWalk(name: "Ama", lat: 5.6, lng: -0.19, accuracy: 8, speed: 1.2, distance: 900, startedAt: now, updatedAt: now,
                                            shareUntil: now + 7_200_000, dueAt: 0, sos: false, sealed: nil, ttl: 7_200, now: now)
        XCTAssertEqual(Set(plain.keys), keys.union(["exp", "legacy"]))
        XCTAssertEqual(plain["legacy"], .bool(true))
        guard case .timestamp(let e) = plain["exp"] else { return XCTFail("exp must be a Timestamp") }
        XCTAssertLessThanOrEqual(e, now + 7_200_000)
        let sealed: [String: FSValue] = ["v": .int(2), "kid": .int(3), "box": .string("x"), "at": .int(now), "exp": .timestamp(now + 7_000_000)]
        let both = SafetyModel.bridgedWalk(name: "Ama", lat: 5.6, lng: -0.19, accuracy: 8, speed: 1.2, distance: 900, startedAt: now, updatedAt: now,
                                           shareUntil: now + 7_200_000, dueAt: 0, sos: false, sealed: sealed, ttl: 7_200, now: now)
        XCTAssertEqual(Set(both.keys), keys.union(["v", "kid", "box", "at", "exp", "legacy"]))
        XCTAssertEqual(both["exp"], .timestamp(now + 7_000_000))
    }

    func testOneLineInBothLanguages() throws {
        XCTAssertEqual(SafetyModel.bridgeNotice, "Some of your circle use an older version, so this alert is also sent in a form HolySteps could read, deleted within 72 hours.")
        let table = try spanish()
        for k in [SafetyModel.bridgeNotice, SafetyModel.unopenedTitle, SafetyModel.unopenedHelp, SafetyModel.unopenedName] { XCTAssertNotNil(table[k], k) }
    }

    // M4: a new key number, and no SOS is ever dropped.
    func testLostKeyGetsANewKeyNumber() {
        XCTAssertEqual(SafetyModel.freshKid([]), 0)
        XCTAssertEqual(SafetyModel.freshKid([0, 0]), 1)
        XCTAssertEqual(SafetyModel.freshKid([2, 5, 0]), 6)
        XCTAssertEqual(SafetyModel.cardKid(FSDoc(path: "c/x", fields: [:])), nil)
        XCTAssertEqual(SafetyModel.cardKid(FSDoc(path: "c/x", fields: ["kid": .int(0)])), 0)
    }

    func testTwinsShowOnceAndUnopenableSosStays() {
        XCTAssertTrue(SafetyModel.skipTwin(sealed: false, opened: false, id: "uidA_R1", openedRids: ["R1"], plainRids: ["R1"]))
        XCTAssertTrue(SafetyModel.skipTwin(sealed: true, opened: false, id: "abc_R1", openedRids: [], plainRids: ["R1"]))
        XCTAssertFalse(SafetyModel.skipTwin(sealed: true, opened: false, id: "abc_R2", openedRids: [], plainRids: ["R1"]))
        XCTAssertFalse(SafetyModel.skipTwin(sealed: true, opened: true, id: "abc_R1", openedRids: ["R1"], plainRids: ["R1"]))
        XCTAssertFalse(SafetyModel.skipTwin(sealed: false, opened: false, id: "noUnderscore", openedRids: ["noUnderscore"], plainRids: []))
        XCTAssertEqual(SafetyModel.ridOf("p_ABC-DEF"), "ABC-DEF")
        XCTAssertTrue(SafetyModel.unopenedHelp.contains("latest version of HolySteps"))
    }
}

/// "Used the app today": one date on the server, at most one call a day, and no more lastActiveAt from iPhones.
final class AppActiveTests: XCTestCase {
    func testOnceADay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
        let d = Date(timeIntervalSince1970: 1_765_324_800)   // 2025-12-10 00:00 UTC = Dec 9 evening in New York
        XCTAssertEqual(AppActive.day(d, calendar: cal), "2025-12-09")
        XCTAssertTrue(AppActive.due(lastSentDay: nil, today: "2026-12-09"))
        XCTAssertTrue(AppActive.due(lastSentDay: "2026-12-08", today: "2026-12-09"))
        XCTAssertFalse(AppActive.due(lastSentDay: "2026-12-09", today: "2026-12-09"))
        XCTAssertEqual(AppActive.url.absoluteString, "https://holysteps.org/holysteps/api/app/active")
    }
}
