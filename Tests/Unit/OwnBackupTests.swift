import XCTest
import CryptoKit
@testable import HolySteps

/// The person's own backup (OWN-BACKUP-CONTRACT.md, OwnBackup.swift): the file's header, sealing and opening it with the
/// recovery code, the shared cross-platform test vector, no backup ever saved to the server again, the folder, and
/// the one-time sheet that never shows in UI tests.
final class OwnBackupTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }

    // MARK: The file's header

    func testHeaderAndFileRoundTrip() throws {
        let at = Date(timeIntervalSince1970: 1_765_497_600)
        XCTAssertEqual(String(decoding: OwnBackup.header(at: at), as: UTF8.self), "HSB1 ios 1765497600\n")
        let sealed = Data((0..<48).map { UInt8($0) })
        let file = OwnBackup.file(sealed: sealed, at: at)
        XCTAssertEqual(file.prefix(20), Data("HSB1 ios 1765497600\n".utf8))
        let p = try XCTUnwrap(OwnBackup.parse(file))
        XCTAssertEqual(p, OwnBackup.Parsed(platform: "ios", createdAt: at, sealed: sealed))
        let android = try XCTUnwrap(OwnBackup.parse(OwnBackup.file(sealed: sealed, at: at, platform: "android")))
        XCTAssertEqual(android.platform, "android")
        XCTAssertEqual(OwnBackup.fileName, "HolySteps-backup.hsb")
    }

    func testParseRejectsWhatIsntABackupFile() {
        let sealed = Data(repeating: 1, count: 40)
        XCTAssertNil(OwnBackup.parse(Data()))
        XCTAssertNil(OwnBackup.parse(sealed))
        XCTAssertNil(OwnBackup.parse(Data("HSB2 ios 1\n".utf8) + sealed))
        XCTAssertNil(OwnBackup.parse(Data("HSB1 windows 1\n".utf8) + sealed))
        XCTAssertNil(OwnBackup.parse(Data("HSB1 ios -5\n".utf8) + sealed))
        XCTAssertNil(OwnBackup.parse(Data("HSB1 ios 1\n".utf8) + Data(repeating: 1, count: 8)), "too short to be sealed")
        XCTAssertNil(OwnBackup.parse(Data("HOLYSTEPS-BACKUP-1\n".utf8) + sealed))
    }

    // MARK: Sealing and opening

    private func body(_ name: String) -> [String: Any] {
        ["v": 1, "platform": "ios", "defaults": ["name": name, "stepGoal": 6000], "files": [String: String](), "keychain": [String: String]()]
    }

    func testSealedFileOpensWithItsCode() throws {
        let code = Backup.newCode()
        let k = Backup.keys(code)
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let sealed = try XCTUnwrap(try Backup.sealedBlob(k, body: body("Ruth"), createdAt: at))
        // The bytes after the header are exactly what a server restore opened.
        XCTAssertNotNil(Backup.open(k.key, sealed, context: "holysteps-backup-ios-v1:\(k.lookup)"))
        let file = OwnBackup.file(sealed: sealed, at: at)
        guard case .found(let f) = OwnBackup.open(file: file, code: Backup.grouped(code).lowercased()) else { return XCTFail("should open") }
        XCTAssertEqual(f.defaults["name"] as? String, "Ruth")
        XCTAssertEqual(f.code, code)
        XCTAssertEqual(f.createdAt, at)
        // Another code opens nothing.
        guard case .failed = OwnBackup.open(file: file, code: Backup.newCode()) else { return XCTFail("wrong code must fail") }
        guard case .failed = OwnBackup.open(file: file, code: "ABC") else { return XCTFail("short code must fail") }
    }

    /// The shared vector (Tests/Unit/own_backup_vector.json, a copy of audit/backup/test-vector.json, made by
    /// tools/own_backup_vector.py the way the iPhone writes a file). Android restores the same file.
    func testSharedTestVectorRestores() throws {
        let data: Data
        if let u = Bundle(for: Self.self).url(forResource: "own_backup_vector", withExtension: "json"), let d = try? Data(contentsOf: u) { data = d }
        else { data = try Data(contentsOf: Self.testsDir.appendingPathComponent("own_backup_vector.json")) }
        let v = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let file = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(v["fileBase64"] as? String)))
        let code = try XCTUnwrap(v["recoveryCode"] as? String)
        let p = try XCTUnwrap(OwnBackup.parse(file))
        XCTAssertEqual(String(decoding: OwnBackup.header(platform: p.platform, at: p.createdAt), as: UTF8.self), v["header"] as? String)
        XCTAssertEqual(Backup.keys(code).lookup, v["lookup"] as? String)
        XCTAssertEqual(Backup.keys(code).secret, v["backupAuth"] as? String)
        guard case .found(let f) = OwnBackup.open(file: file, code: try XCTUnwrap(v["recoveryCodeGrouped"] as? String)) else {
            return XCTFail("the shared vector must restore")
        }
        let expected = try XCTUnwrap(v["expectedDefaults"] as? [String: Any])
        XCTAssertEqual(f.defaults["name"] as? String, expected["name"] as? String)
        XCTAssertEqual((f.defaults["stepGoal"] as? NSNumber)?.intValue, (expected["stepGoal"] as? NSNumber)?.intValue)
        XCTAssertEqual(f.defaults["readDays"] as? [String], expected["readDays"] as? [String])
        XCTAssertEqual(f.createdAt, p.createdAt)
    }

    /// A file an Android phone wrote (gzip, Android's context) is recognized with its code and explained.
    func testAndroidFileIsRecognized() throws {
        let code = Backup.newCode()
        let k = Backup.keys(code)
        let json = Data(#"{"v":1,"createdAt":1800000000000,"main":{}}"#.utf8)
        let sealed = try XCTUnwrap(Backup.seal(k.key, try gzip(json), context: "holysteps-backup-v1:\(k.lookup)"))
        let file = OwnBackup.file(sealed: sealed, at: Date(timeIntervalSince1970: 1_800_000_000), platform: "android")
        guard case .failed(let m) = OwnBackup.open(file: file, code: code) else { return XCTFail("not an iPhone backup") }
        XCTAssertEqual(m, Backup.androidMessage)
    }

    private func gzip(_ d: Data) throws -> Data {
        let deflate = try (d as NSData).compressed(using: .zlib) as Data
        var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 0xff]) + deflate
        let crc = CRC32.checksum(d), size = UInt32(d.count)
        for v in [crc, size] { for i in 0..<4 { out.append(UInt8((v >> (8 * UInt32(i))) & 0xFF)) } }
        XCTAssertEqual(try out.gunzipped(), d)
        return out
    }

    // MARK: No server backup again

    func testNoServerPutRemains() throws {
        XCTAssertEqual(Backup.Method.allCases.map(\.rawValue), ["GET", "DELETE"])
        for path in ["Sources/Screens/Backup.swift", "Sources/Core/AutoBackup.swift", "Sources/Core/OwnBackup.swift",
                     "Sources/Screens/OwnBackupViews.swift", "Sources/Screens/BackupOnboarding.swift"] {
            let src = try String(contentsOf: Self.repoRoot.appendingPathComponent(path), encoding: .utf8)
            XCTAssertFalse(src.contains("\"PUT\""), path)
            XCTAssertFalse(src.contains("httpBody"), path)
        }
    }

    func testOwnBackupStateStaysOnThisPhone() {
        for k in [OwnBackup.bookmarkKey, OwnBackup.folderNameKey, OwnBackup.accessLostKey, OwnBackup.serverDeletedKey,
                  OwnBackup.locationKey, OwnBackup.providerKey, OwnBackupIntro.stateKey] {
            XCTAssertTrue(Backup.isDeviceKey(k), k)
        }
    }

    func testAutoBackupNeedsAFolderAndRunsWhenLeaving() {
        let now: TimeInterval = 1_800_000_000
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: 0, now: now, hasFolder: false))
        XCTAssertTrue(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: 0, now: now, hasFolder: true))
        // Within the hour: only when the app goes to the background.
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: now - 60, now: now))
        XCTAssertTrue(Backup.shouldAutoBackUp(hasCode: true, offByChoice: false, lastAt: now - 60, now: now, leaving: true))
        XCTAssertFalse(Backup.shouldAutoBackUp(hasCode: true, offByChoice: true, lastAt: 0, now: now, leaving: true))
    }

    // MARK: The folder

    func testLocationKind() {
        XCTAssertEqual(OwnBackup.locationKind(path: "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs/Backups", ubiquitous: true, containerName: "iCloud Drive").kind, "icloud")
        let g = OwnBackup.locationKind(path: "/private/var/mobile/Containers/Shared/AppGroup/X/File Provider Storage/Backups", ubiquitous: true, containerName: "Google Drive")
        XCTAssertEqual(g.kind, "cloud"); XCTAssertEqual(g.provider, "Google Drive")
        XCTAssertEqual(OwnBackup.locationKind(path: "/private/var/mobile/Containers/Shared/AppGroup/Y/File Provider Storage/HolySteps", ubiquitous: false, containerName: nil).kind, "phone")
        XCTAssertEqual(OwnBackupCopy.place(kind: "phone", provider: nil), "On My iPhone")
        XCTAssertEqual(OwnBackupCopy.place(kind: "cloud", provider: nil), "A cloud drive")
        XCTAssertNil(OwnBackupCopy.place(kind: nil, provider: nil))
    }

    func testWritesIntoTheChosenFolderAndNoticesWhenItsGone() throws {
        let d = UserDefaults.standard
        let keys = [OwnBackup.bookmarkKey, OwnBackup.folderNameKey, OwnBackup.accessLostKey, OwnBackup.locationKey, OwnBackup.providerKey, Backup.hashKey, "lastBackupError"]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } } }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("own-backup-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(OwnBackup.setFolder(folder))
        XCTAssertEqual(OwnBackup.folderName, folder.lastPathComponent)
        XCTAssertTrue(OwnBackup.hasFolder)
        let file = OwnBackup.file(sealed: Data(repeating: 9, count: 64), at: Date())
        XCTAssertEqual(OwnBackup.write(file), .written)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(OwnBackup.fileName)), file)
        // Written again over the old one; no temporary file is left behind.
        let second = OwnBackup.file(sealed: Data(repeating: 8, count: 64), at: Date())
        XCTAssertEqual(OwnBackup.write(second), .written)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(OwnBackup.fileName)), second)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [OwnBackup.fileName])
        XCTAssertEqual(OwnBackup.existingFile(in: folder), second)

        try FileManager.default.removeItem(at: folder)
        XCTAssertEqual(OwnBackup.write(file), .accessLost)
        XCTAssertTrue(OwnBackup.accessLost, "Settings shows Choose folder again")
        OwnBackup.forgetFolder()
        XCTAssertEqual(OwnBackup.write(file), .noFolder)
    }

    func testPrivateCopyIsKeptOutOfDeviceBackups() throws {
        let url = OwnBackup.privateURL
        let had = try? Data(contentsOf: url)
        defer { if let had { try? had.write(to: url) } else { try? FileManager.default.removeItem(at: url) } }
        XCTAssertTrue(OwnBackup.writePrivate(Data("HSB1 ios 1\n".utf8) + Data(repeating: 3, count: 40)))
        XCTAssertTrue(DeviceBackupExclusion.isExcluded(url.deletingLastPathComponent()))
    }

    // MARK: The one-time sheet

    func testIntroSheetNeverShowsInUITests() throws {
        let suite = "own-backup-intro-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        // A UI test run (-uiTestReset), even for someone set up long ago.
        d.set(true, forKey: "onboarded")
        OwnBackupIntro.decide(defaults: d, uiTest: true)
        XCTAssertEqual(d.string(forKey: OwnBackupIntro.stateKey), "skip")
        XCTAssertFalse(OwnBackupIntro.shows(defaults: d, uiTest: true))
        // Even if a test forced it due, it stays closed under -uiTestReset.
        d.set("due", forKey: OwnBackupIntro.stateKey)
        XCTAssertFalse(OwnBackupIntro.shows(defaults: d, uiTest: true))
        XCTAssertTrue(OwnBackupIntro.shows(defaults: d, uiTest: false))
        OwnBackupIntro.markSeen(defaults: d)
        XCTAssertFalse(OwnBackupIntro.shows(defaults: d, uiTest: false))
    }

    func testIntroSheetOnlyForEarlierUsers() throws {
        let suite = "own-backup-intro2-\(UUID().uuidString)"
        let d = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { d.removePersistentDomain(forName: suite) }
        OwnBackupIntro.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: OwnBackupIntro.stateKey), "skip", "a new install: setup asks instead")
        d.removeObject(forKey: OwnBackupIntro.stateKey)
        d.set("Ruth", forKey: "name")
        OwnBackupIntro.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: OwnBackupIntro.stateKey), "due")
        OwnBackupIntro.markSeen(defaults: d)
        OwnBackupIntro.decide(defaults: d, uiTest: false)
        XCTAssertEqual(d.string(forKey: OwnBackupIntro.stateKey), "seen", "once")
    }

    /// The running app under UI tests decided "skip" at launch: the sheet never covers the tabs.
    func testIntroSkippedInThisRunWhenUITestReset() {
        if ProcessInfo.processInfo.arguments.contains("-uiTestReset") { XCTAssertFalse(OwnBackupIntro.shows()) }
        XCTAssertFalse(OwnBackupIntro.shows(uiTest: true))
    }
}
