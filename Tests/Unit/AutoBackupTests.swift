import XCTest
@testable import HolySteps

/// Backup by itself about every hour (AutoBackup.swift): when it's due, when it sends nothing, and that it never waits
/// past its deadline.
final class AutoBackupTests: XCTestCase {
    private let now: TimeInterval = 1_800_000_000
    private let minute: TimeInterval = 60

    // MARK: Is a backup due

    func testNeverBackedUpIsDue() {
        XCTAssertTrue(Backup.isDue(lastAt: 0, now: now))
    }

    func testRecentBackupIsNotDue() {
        XCTAssertFalse(Backup.isDue(lastAt: now - 1 * minute, now: now))
        XCTAssertFalse(Backup.isDue(lastAt: now - 30 * minute, now: now))
        XCTAssertFalse(Backup.isDue(lastAt: now - 50 * minute, now: now))
    }

    func testAnHourLaterIsDue() {
        XCTAssertTrue(Backup.isDue(lastAt: now - 61 * minute, now: now))
        XCTAssertTrue(Backup.isDue(lastAt: now - 60 * minute, now: now))
        XCTAssertTrue(Backup.isDue(lastAt: now - 5 * 60 * minute, now: now))
        // iOS wakes the hourly refresh when it chooses: a few minutes short of the hour still counts.
        XCTAssertTrue(Backup.isDue(lastAt: now - 57 * minute, now: now))
    }

    func testClockMovedBackIsDue() {
        XCTAssertTrue(Backup.isDue(lastAt: now + 2 * 60 * minute, now: now))
        // A clock nudged back a few seconds isn't a reason to back up again.
        XCTAssertFalse(Backup.isDue(lastAt: now + 30, now: now))
    }

    func testRunsByItselfOnlyWhileBackupIsOn() {
        XCTAssertTrue(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: 0, now: now))
        XCTAssertTrue(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: now - 2 * 60 * minute, now: now))
        // No recovery code on this phone: nothing to back up with.
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: false, offByChoice: false, lastAt: 0, now: now))
        // Turned off by the person: stays off.
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: true, offByChoice: true, lastAt: 0, now: now))
        // Backed up a few minutes ago.
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: now - 10 * minute, now: now))
    }

    // MARK: Skip when nothing changed

    func testSkipsUploadWhenNothingChanged() {
        XCTAssertFalse(Backup.shouldUpload(stored: "abc", current: "abc", force: false))
        XCTAssertTrue(Backup.shouldUpload(stored: "abc", current: "abd", force: false))
        XCTAssertTrue(Backup.shouldUpload(stored: nil, current: "abc", force: false))
        // "Back up now" and a new account's first backup always send.
        XCTAssertTrue(Backup.shouldUpload(stored: "abc", current: "abc", force: true))
    }

    func testContentHashLeavesOutCreatedAt() {
        let a = body(createdAt: 1_700_000_000_000)
        let b = body(createdAt: 1_800_000_000_000)
        XCTAssertEqual(Backup.contentHash(a), Backup.contentHash(b))
        var c = a
        c.removeValue(forKey: "createdAt")
        XCTAssertEqual(Backup.contentHash(a), Backup.contentHash(c))
    }

    func testContentHashSeesEveryChange() {
        let base = Backup.contentHash(body(createdAt: 1))
        var name = body(createdAt: 1)
        name["defaults"] = ["name": "Ruth", "streak": 3, "dark": true] as [String: Any]
        XCTAssertNotEqual(base, Backup.contentHash(name))
        var streak = body(createdAt: 1)
        streak["defaults"] = ["name": "Ana", "streak": 4, "dark": true] as [String: Any]
        XCTAssertNotEqual(base, Backup.contentHash(streak))
        var file = body(createdAt: 1)
        file["files"] = ["walks.json": "W3t9XQ=="] as [String: String]
        XCTAssertNotEqual(base, Backup.contentHash(file))
        var pairing = body(createdAt: 1)
        pairing["keychain"] = ["partnerPair.x": "secret"] as [String: String]
        XCTAssertNotEqual(base, Backup.contentHash(pairing))
    }

    func testContentHashIgnoresKeyOrder() {
        let ns = NSMutableDictionary()
        ns["streak"] = 3
        ns["name"] = "Ana"
        ns["notes"] = Data([1, 2, 3])
        ns["list"] = ["a", "b"]
        let swift: [String: Any] = ["list": ["a", "b"], "notes": Data([1, 2, 3]), "name": "Ana", "streak": 3]
        let fromFoundation: [String: Any] = ns as? [String: Any] ?? [:]
        XCTAssertEqual(fromFoundation.count, 4)
        XCTAssertEqual(Backup.contentHash(["defaults": fromFoundation]), Backup.contentHash(["defaults": swift]))
        // A list's order does matter.
        let swapped: [String: Any] = ["list": ["b", "a"], "notes": Data([1, 2, 3]), "name": "Ana", "streak": 3]
        XCTAssertNotEqual(Backup.contentHash(["defaults": swift]), Backup.contentHash(["defaults": swapped]))
    }

    func testSameDataUnderAnotherCodeIsAnotherBackup() {
        let h = Backup.contentHash(body(createdAt: 1))
        XCTAssertEqual(Backup.fingerprint(lookup: "aa", contentHash: h), Backup.fingerprint(lookup: "aa", contentHash: h))
        XCTAssertNotEqual(Backup.fingerprint(lookup: "aa", contentHash: h), Backup.fingerprint(lookup: "bb", contentHash: h))
    }

    func testEncodedSnapshotStillHasItsTimeAndSettings() throws {
        let created = Date(timeIntervalSince1970: 1_750_000_000)
        let json = try Backup.encode(body(createdAt: 0), createdAt: created)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        XCTAssertEqual((obj["createdAt"] as? NSNumber)?.int64Value, 1_750_000_000_000)
        let b64 = try XCTUnwrap(obj["defaults"] as? String)
        let plist = try XCTUnwrap(Data(base64Encoded: b64))
        let defaults = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])
        XCTAssertEqual(defaults["name"] as? String, "Ana")
    }

    // MARK: State that stays on this phone

    func testBackupStateIsNeverInABackup() {
        for k in ["lastBackupAt", "lastBackupError", Backup.hashKey, Backup.offKey] {
            XCTAssertTrue(Backup.isDeviceKey(k), k)
        }
    }

    // MARK: Never stuck

    func testNetworkProblemsSayCouldntReach() {
        let expected = "Couldn't reach HolySteps. Check your connection and try again."
        XCTAssertEqual(Backup.offlineMessage, expected)
        for code in [URLError.Code.notConnectedToInternet, .timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost] {
            XCTAssertEqual(Backup.failureMessage(URLError(code)), expected)
        }
        XCTAssertEqual(Backup.failureMessage(Backup.Failure.message("Couldn't seal the backup.")), "Couldn't seal the backup.")
    }

    func testDeadlineEndsWorkThatHangs() async {
        let stuck = Task<Int, Never> {
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return 1
        }
        let start = Date()
        let v = await Backup.value(of: stuck, within: 0.2, otherwise: -1)
        XCTAssertEqual(v, -1)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
        XCTAssertTrue(stuck.isCancelled)
    }

    func testDeadlineKeepsAQuickResult() async {
        let quick = Task<Int, Never> { 7 }
        let v = await Backup.value(of: quick, within: 5, otherwise: -1)
        XCTAssertEqual(v, 7)
    }

    // MARK: Helpers

    private func body(createdAt: Int64) -> [String: Any] {
        let defaults: [String: Any] = ["name": "Ana", "streak": 3, "dark": true]
        let files: [String: String] = ["walks.json": "W10="]
        let keychain: [String: String] = [:]
        return ["v": 1, "platform": "ios", "createdAt": createdAt, "defaults": defaults, "files": files, "keychain": keychain]
    }
}
