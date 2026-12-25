import XCTest
@testable import HolySteps

final class PhoneProfilesTests: XCTestCase {
    func testOnlyMatchingSignedInProfileCanReuseAgeCheck() throws {
        let uid = UUID().uuidString, name = UUID().uuidString
        let root = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("PrivateProfiles")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let saved = root.appendingPathComponent(PhoneProfiles.slot("age-v1|" + name.lowercased()) + ".age")
        let copy = root.appendingPathComponent(PhoneProfiles.slot(uid) + ".hsb")
        let keys = [AgeGate.bandKey, AgeGate.sourceKey, AgeGate.checkedKey, AgeGate.blockedUntilKey, "ageBandSent"]
        let old = keys.map { UserDefaults.hs.object(forKey: $0) }
        defer {
            try? FileManager.default.removeItem(at: saved)
            try? FileManager.default.removeItem(at: copy)
            for (key, value) in zip(keys, old) { UserDefaults.hs.set(value, forKey: key) }
        }
        for key in keys { UserDefaults.hs.removeObject(forKey: key) }
        try Data(PhoneProfiles.slot(uid).utf8).write(to: saved)
        try Data([1]).write(to: copy)
        XCTAssertTrue(PhoneProfiles.returningAdult(name))
        XCTAssertFalse(PhoneProfiles.returningAdult(name + "other"))
        PhoneProfiles.restoreAge(name: name, uid: "other")
        XCTAssertNil(AgeGate.band)
        PhoneProfiles.restoreAge(name: name, uid: uid)
        XCTAssertEqual(AgeGate.band, .adult)
        UserDefaults.hs.set(AgeBand.teen.rawValue, forKey: AgeGate.bandKey)
        PhoneProfiles.restoreAge(name: name, uid: uid)
        XCTAssertEqual(AgeGate.band, .teen)
    }
    func testInterruptedSwitchKeepsSystemFilesAndPriorCopies() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        let previous = home.appendingPathComponent("Library/PrivateProfiles/a.previous")
        let files = ["Library/HolyStepsSealed/bg.hsv", "Library/Application Support/avatar.jpg",
                     "Library/Caches/com.apple.example", "Library/Application Support/system.sqlite"]
        for name in files {
            let file = home.appendingPathComponent(name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("first".utf8).write(to: file)
        }
        try PhoneProfiles.isolate(home: home, previous: previous)
        try PhoneProfiles.isolate(home: home, previous: previous)
        for name in files.prefix(2) {
            XCTAssertFalse(fm.fileExists(atPath: home.appendingPathComponent(name).path))
            XCTAssertEqual(try Data(contentsOf: previous.appendingPathComponent(name)), Data("first".utf8))
        }
        for name in files.suffix(2) { XCTAssertTrue(fm.fileExists(atPath: home.appendingPathComponent(name).path)) }
    }

    func testPrivacyAcceptanceIsScopedToLocalAccountAndVersion() {
        let code = Backup.newCode()
        func saved(_ version: String?, legacy: Bool = false) -> Backup.Fetched {
            var body: [String: Any] = ["localProfile": PhoneProfiles.slot("alpha")]
            var defaults: [String: Any] = [:]
            if legacy { defaults["legalAcceptedVersion"] = version } else { body["localTerms"] = version }
            return Backup.Fetched(code: code, keys: Backup.keys(code), body: body, defaults: defaults)
        }
        XCTAssertTrue(PhoneProfiles.hasCurrentTerms(saved(Legal.version), uid: "alpha"))
        XCTAssertTrue(PhoneProfiles.hasCurrentTerms(saved(Legal.version, legacy: true), uid: "alpha"))
        XCTAssertFalse(PhoneProfiles.hasCurrentTerms(saved(Legal.version), uid: "beta"))
        XCTAssertFalse(PhoneProfiles.hasCurrentTerms(saved("old"), uid: "alpha"))
        XCTAssertFalse(PhoneProfiles.hasCurrentTerms(saved(nil), uid: "alpha"))
    }

    func testAccountAndKeyMustBothMatch() throws {
        let code = Backup.newCode()
        let now = Date()
        let body: [String: Any] = ["v": 1, "localProfile": PhoneProfiles.slot("alpha"), "defaults": ["name": "Alice"]]
        let blob = try XCTUnwrap(Backup.sealedBlob(Backup.keys(code), body: body, createdAt: now))
        let data = OwnBackup.file(sealed: blob, at: now)
        guard case .found(let copy) = PhoneProfiles.validate(data, uid: "alpha", code: code) else { return XCTFail() }
        XCTAssertEqual(copy.defaults["name"] as? String, "Alice")
        if case .found = PhoneProfiles.validate(data, uid: "beta", code: code) { XCTFail() }
        if case .found = PhoneProfiles.validate(data, uid: "alpha", code: Backup.newCode()) { XCTFail() }
        if case .found = PhoneProfiles.validate(Data(), uid: "alpha", code: code) { XCTFail() }
    }
}

extension PhoneProfilesTests {
    @MainActor
    func testProfileLockDoesNotRequireOptionalBackup() async {
        let mine = Backup.newCode(), other = Backup.newCode()
        let fp = AccountRules.codeFingerprint(mine)
        XCTAssertEqual(Account.matchingProfileCode(mine, backup: nil, fingerprint: fp), mine)
        XCTAssertEqual(Account.matchingProfileCode(nil, backup: mine, fingerprint: fp), mine)
        XCTAssertNil(Account.matchingProfileCode(other, backup: other, fingerprint: fp))
        XCTAssertNil(Account.matchingProfileCode(nil, backup: nil, fingerprint: fp))
        XCTAssertNil(Account.matchingProfileCode(mine, backup: mine, fingerprint: nil))
    }
}
