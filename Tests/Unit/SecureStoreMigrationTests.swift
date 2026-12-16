import XCTest
import CryptoKit
@testable import HolySteps

/// LOCAL-ONLY-CONTRACT 2.1 / owner decision 3: personal data lives only in the sealed files, never in the plain plist,
/// and moving it there never loses a value.
final class SecureStoreMigrationTests: XCTestCase {
    private var dir: URL!
    private var suite: String!
    private var plain: UserDefaults!
    private let key = SymmetricKey(size: .bits256)

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("sealed-\(UUID().uuidString)", isDirectory: true)
        suite = "sealed-test-\(UUID().uuidString)"
        plain = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        plain.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    private func make(keyAvailable: Bool = true) -> SealedDefaults {
        let k = key
        return SealedDefaults(directory: dir, plain: plain, plainDomain: suite, keyFor: { _ in keyAvailable ? k : nil })!
    }

    func testPersonalValuesAreSealedAndNeverInThePlainPlist() throws {
        let s = make()
        s.set("Pray for Mom's surgery", forKey: "prayerNote")
        s.set(["2026-12-01": "heavy"], forKey: "periodDays")
        s.set(42, forKey: "stepsToday")
        s.set("es", forKey: "hs_lang")
        s.flush()
        let domain = plain.persistentDomain(forName: suite) ?? [:]
        XCTAssertNil(domain["prayerNote"]); XCTAssertNil(domain["periodDays"]); XCTAssertNil(domain["stepsToday"])
        XCTAssertEqual(domain["hs_lang"] as? String, "es", "UI settings may stay plain")
        // The file on disk carries no readable text.
        for c in SealedDefaults.DataClass.allCases {
            if let bytes = try? Data(contentsOf: s.fileURL(c)) {
                XCTAssertNil(bytes.range(of: Data("surgery".utf8)))
                XCTAssertNil(bytes.range(of: Data("heavy".utf8)))
            }
        }
        // A fresh instance (the next launch) reads everything back.
        let again = make()
        XCTAssertEqual(again.string(forKey: "prayerNote"), "Pray for Mom's surgery")
        XCTAssertEqual(again.dictionary(forKey: "periodDays") as? [String: String], ["2026-12-01": "heavy"])
        XCTAssertEqual(again.integer(forKey: "stepsToday"), 42)
    }

    func testMigrationMovesEveryPlainValueWithoutLoss() {
        let journal = try! JSONEncoder().encode(["Thank you, Lord"])
        let before: [String: Any] = ["name": "Ruth", "readDays": ["2026-12-01", "2026-12-02"], "stepGoal": 9000,
                                     "journal": journal, "prayerLog": ["2026-12-01": [true, false, true, false]],
                                     "cycleLength": 29, "onboarded": true, "AppleLanguages": ["en"], "themeMode": "dark"]
        for (k, v) in before { plain.set(v, forKey: k) }
        let s = make()
        XCTAssertTrue(s.migrateIfNeeded())
        let domain = plain.persistentDomain(forName: suite) ?? [:]
        for k in ["name", "readDays", "stepGoal", "journal", "prayerLog", "cycleLength", "onboarded"] {
            XCTAssertNil(domain[k], "\(k) must leave the plain plist")
        }
        XCTAssertNotNil(domain["AppleLanguages"], "system keys stay where iOS expects them")
        XCTAssertEqual(domain["themeMode"] as? String, "dark")
        let again = make()
        XCTAssertEqual(again.string(forKey: "name"), "Ruth")
        XCTAssertEqual(again.stringArray(forKey: "readDays"), ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(again.integer(forKey: "stepGoal"), 9000)
        XCTAssertEqual(again.data(forKey: "journal"), journal)
        XCTAssertEqual(again.dictionary(forKey: "prayerLog") as? [String: [Bool]], ["2026-12-01": [true, false, true, false]])
        XCTAssertTrue(again.bool(forKey: "onboarded"))
        // Idempotent.
        XCTAssertTrue(again.migrateIfNeeded())
        XCTAssertEqual(again.string(forKey: "name"), "Ruth")
    }

    func testMigrationKeepsPlainCopyWhenItCannotWrite() {
        plain.set("Ruth", forKey: "name")
        let locked = make(keyAvailable: false)
        XCTAssertFalse(locked.migrateIfNeeded())
        XCTAssertEqual(plain.string(forKey: "name"), "Ruth", "never remove the plain copy before the sealed one is safe")
        XCTAssertEqual(locked.string(forKey: "name"), "Ruth", "still readable meanwhile")
        let unlocked = make()
        XCTAssertTrue(unlocked.migrateIfNeeded())
        XCTAssertNil(plain.object(forKey: "name"))
        XCTAssertEqual(unlocked.string(forKey: "name"), "Ruth")
    }

    func testWritesWhileLockedNeverReplaceSavedData() {
        let s = make()
        let saved = try! JSONEncoder().encode(["Entry one", "Entry two"])
        s.set(saved, forKey: "journal")
        s.flush()
        // A start while the phone is locked: the file can't be opened, and a model saves an empty list it worked out.
        let locked = make(keyAvailable: false)
        locked.set(try! JSONEncoder().encode([String]()), forKey: "journal")
        locked.set(7, forKey: "newCounter")
        XCTAssertFalse(locked.isOpen(.fg))
        // Unlocked: the saved journal wins, the new key is kept.
        let open = make()
        XCTAssertEqual(open.data(forKey: "journal"), saved)
        XCTAssertNil(open.object(forKey: "newCounter"), "a separate instance never saw the locked write")
    }

    func testRemovePersistentDomainErasesSealedValues() {
        let s = make()
        s.set("Ruth", forKey: "name")
        s.flush()
        s.removePersistentDomain(forName: suite)
        XCTAssertNil(s.object(forKey: "name"))
        XCTAssertNil(make().object(forKey: "name"))
    }

    func testAnotherKeyCannotOpenTheFile() {
        let s = make()
        s.set("secret", forKey: "freedom.note")
        s.flush()
        let other = SealedDefaults(directory: dir, plain: plain, plainDomain: suite, keyFor: { _ in SymmetricKey(size: .bits256) })!
        XCTAssertNil(other.object(forKey: "freedom.note"))
        // The unreadable file is kept aside, never deleted.
        let aside = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        XCTAssertTrue(aside.contains { $0.contains("unreadable") })
    }

    func testForegroundClassUsesItsOwnFile() {
        XCTAssertEqual(SealedDefaults.dataClass(for: "journal"), .fg)
        XCTAssertEqual(SealedDefaults.dataClass(for: "prayers"), .fg)
        XCTAssertEqual(SealedDefaults.dataClass(for: "stepsByDay"), .bg)
    }

    func testAppleFrameworkKeysStayPlain() {
        plain.set(["x": 1], forKey: "com.apple.content-rating.ExplicitMusicPodcastsAllowed")
        plain.set("Ruth", forKey: "name")
        XCTAssertTrue(make().migrateIfNeeded())
        XCTAssertNotNil(plain.object(forKey: "com.apple.content-rating.ExplicitMusicPodcastsAllowed"), "Apple's keys stay where Apple reads them")
        XCTAssertNil(plain.object(forKey: "name"))
        XCTAssertFalse(SealedDefaults.isPlain("com.holysteps.walks"), "only Apple's own prefix is left plain")
    }

    func testAnUnopenableKeyIsReplacedOnlyAfterThreeLaunches() {
        let d = UserDefaults(suiteName: "unwrap-\(UUID().uuidString)")!
        SealedKeys.countedThisLaunch = []
        XCTAssertFalse(SealedKeys.shouldReplaceUnopenableKey(.bg, defaults: d))
        XCTAssertFalse(SealedKeys.shouldReplaceUnopenableKey(.bg, defaults: d), "counted once per launch")
        SealedKeys.countedThisLaunch = []   // the next launch
        XCTAssertFalse(SealedKeys.shouldReplaceUnopenableKey(.bg, defaults: d))
        SealedKeys.countedThisLaunch = []   // the third
        XCTAssertTrue(SealedKeys.shouldReplaceUnopenableKey(.bg, defaults: d))
        XCTAssertFalse(SealedKeys.shouldReplaceUnopenableKey(.fg, defaults: d), "each class counts on its own")
        SealedKeys.countedThisLaunch = []
    }

    func testOpenNowReportsWhetherAClassCanBeRead() {
        make().set("x", forKey: "journal")
        let locked = make(keyAvailable: false)
        XCTAssertFalse(locked.openNow(.fg), "a store loaded now must count as loaded locked")
        XCTAssertTrue(make().openNow(.fg))
        XCTAssertTrue(SealedDefaults.fgReadable, "the app's own store is readable in tests")
    }

    func testLaunchArgumentsAreReadLikeUserDefaults() {
        let a = SealedDefaults.launchArguments(["/path/HolySteps", "-onboarded", "YES", "-AppleLanguages", "(en)",
                                                "-uiTestReset", "-stepGoal", "9000", "-gender", "male", "--flag"])
        // "YES"/numeric strings become an NSNumber, the value @SealedStorage's Bool/Int need from `object(forKey:)`
        // (a typed accessor like `.bool(forKey:)` already parses either form itself).
        XCTAssertEqual(a["onboarded"] as? Bool, true)
        XCTAssertEqual(a["AppleLanguages"] as? [String], ["en"])
        XCTAssertNil(a["uiTestReset"], "a bare flag has no value")
        XCTAssertEqual(a["stepGoal"] as? Int, 9000)
        XCTAssertEqual(a["gender"] as? String, "male", "a non-numeric, non-bool value stays a string")
        XCTAssertNil(a["flag"])
    }

    func testArgumentBoolAndNumberReachASealedStorageProperty() {
        let s = make()
        s.flush()
        // @SealedStorage reads through `object(forKey:)`: without the NSNumber conversion the stock "YES"/"9000"
        // argument strings never matched Bool/Int's `fromPlist` and the property silently kept its default.
        XCTAssertEqual(SealedDefaults.parseArgValue("YES") as? Bool, true)
        XCTAssertEqual(SealedDefaults.parseArgValue("NO") as? Bool, false)
        XCTAssertEqual(SealedDefaults.parseArgValue("9000") as? Int, 9000)
        XCTAssertEqual(SealedDefaults.parseArgValue("male") as? String, "male")
    }

    func testAppStoreIsSealed() {
        XCTAssertTrue(UserDefaults.hs is SealedDefaults)
    }
}

/// Owner decision 3: no personal data in plain UserDefaults. The shipped code reaches settings only through
/// UserDefaults.hs (sealed) and @SealedStorage; the plain store is used only by the sealed store itself and by the
/// widget's own app-group container (which carries only what the widget shows).
final class NoPersonalUserDefaultsTests: XCTestCase {
    private static func root() -> URL? {
        var r = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        while r.path != "/", !FileManager.default.fileExists(atPath: r.appendingPathComponent("Sources").path) { r.deleteLastPathComponent() }
        return r.path == "/" ? nil : r
    }

    func testNoPlainUserDefaultsInTheApp() throws {
        let root = try XCTUnwrap(Self.root())
        let dir = root.appendingPathComponent("Sources")
        let allowed: Set<String> = ["Core/SealedDefaults.swift", "Shared/SharedState.swift"]
        var offenders: [String] = []
        for path in try FileManager.default.subpathsOfDirectory(atPath: dir.path) where path.hasSuffix(".swift") && !allowed.contains(path) {
            let text = try String(contentsOf: dir.appendingPathComponent(path), encoding: .utf8)
            for (n, line) in text.components(separatedBy: "\n").enumerated() {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("//") || t.hasPrefix("///") { continue }
                if line.contains("UserDefaults.standard") || line.contains("@AppStorage(") || line.contains("UserDefaults = .standard") {
                    offenders.append("\(path):\(n + 1)")
                }
            }
        }
        XCTAssertEqual(offenders, [], "personal data must go through UserDefaults.hs / @SealedStorage")
    }

    func testOnlyUiSettingsArePlain() {
        XCTAssertEqual(SealedDefaults.plainKeys, Set(["hs_lang", "themeMode", SealedDefaults.migratedKey, "hs.sealed.lastMigration", "hs.identityMade", "hs.appLock.on"])
            .union(SealedDefaults.DataClass.allCases.map { SealedKeys.unwrapFailKey($0) }))
        for personal in ["name", "journal", "prayers", "periodDays", "ageBand", "readDays", "walks", "faithFamily.v1"] {
            XCTAssertFalse(SealedDefaults.isPlain(personal), personal)
        }
    }
}
