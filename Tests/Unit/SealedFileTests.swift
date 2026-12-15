import XCTest
import CryptoKit
@testable import HolySteps

/// Personal files (walks, baby log, sermon notes, skin journal, profile photo, legacy archive) are sealed with this
/// phone's own key, and an older plain file is sealed in place without losing a byte.
final class SealedFileTests: XCTestCase {
    private var dir: URL!
    private let bg = SymmetricKey(size: .bits256)
    private let fg = SymmetricKey(size: .bits256)
    private func keys(_ c: SealedDefaults.DataClass) -> SymmetricKey? { c == .fg ? fg : bg }

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("sealed-file-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir); super.tearDown() }

    func testRoundTripHoldsNoReadableText() throws {
        let url = dir.appendingPathComponent("walks.json")
        let plain = Data("[{\"route\":\"Main Street\"}]".utf8)
        try SealedFile.write(plain, to: url, .fg, key: keys)
        let disk = try Data(contentsOf: url)
        XCTAssertNil(disk.range(of: Data("Main Street".utf8)))
        XCTAssertEqual(SealedFile.sealedClass(disk), .fg)
        XCTAssertEqual(SealedFile.read(url, key: keys), plain)
    }

    func testAPlainFileIsSealedInPlaceWithoutLoss() throws {
        let url = dir.appendingPathComponent("baby.json")
        let plain = Data("{\"babies\":[{\"name\":\"Eli\"}]}".utf8)
        try plain.write(to: url)
        XCTAssertEqual(SealedFile.read(url, migrateAs: .fg, key: keys), plain, "the older plain save still reads")
        let disk = try Data(contentsOf: url)
        XCTAssertNotNil(SealedFile.sealedClass(disk), "and is sealed now")
        XCTAssertNil(disk.range(of: Data("Eli".utf8)))
        XCTAssertEqual(SealedFile.read(url, migrateAs: .fg, key: keys), plain, "idempotent")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(leftovers, ["baby.json"], "no temporary file left behind")
    }

    func testWithoutAKeyNothingIsWrittenAndThePlainFileStays() throws {
        let url = dir.appendingPathComponent("sermon-notes.json")
        let plain = Data("[\"note\"]".utf8)
        try plain.write(to: url)
        XCTAssertEqual(SealedFile.read(url, migrateAs: .fg, key: { _ in nil }), plain)
        XCTAssertEqual(try Data(contentsOf: url), plain, "never replaced unless the sealed copy is safe")
        XCTAssertThrowsError(try SealedFile.write(Data("x".utf8), to: dir.appendingPathComponent("new.json"), .fg, key: { _ in nil }))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("new.json").path))
    }

    func testAFileCantBePassedOffAsAnother() throws {
        let a = dir.appendingPathComponent("walks.json"), b = dir.appendingPathComponent("baby.json")
        try SealedFile.write(Data("walks".utf8), to: a, .fg, key: keys)
        try FileManager.default.copyItem(at: a, to: b)
        XCTAssertNil(SealedFile.read(b, key: keys))
        XCTAssertNil(SealedFile.read(a, key: { _ in SymmetricKey(size: .bits256) }), "another phone's key opens nothing")
    }
}
