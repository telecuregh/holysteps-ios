import XCTest
import CryptoKit
@testable import HolySteps

/// The King James Version and the Reina-Valera 1909 ship inside the app (Resources, the same files as Android's
/// assets/bible), so the Bible opens with no connection from the very first launch; newer editions from holysteps.org
/// still replace them.
final class BibleBundledTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }

    /// A bundled file: from the app bundle the tests run in, or from Resources in the repository.
    private let resource: (String) -> URL? = { (name: String) -> URL? in
        if let u = Bundle.main.url(forResource: name, withExtension: nil) { return u }
        let f = BibleBundledTests.repoRoot.appendingPathComponent("Resources").appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("bible-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func sha256(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// A small stand-in for a newer KJV edition from the server.
    private func newerKjv(_ marker: String) throws -> (Bible.Translation, Data) {
        let bytes = try Data(#"{"id":"KJV","name":"King James Version","books":[{"n":"John","c":[["\#(marker)"]]}]}"#.utf8).gzipped()
        let sha = sha256(bytes)
        return (Bible.Translation(id: "KJV", name: "King James Version", file: "kjv.\(sha.prefix(12)).json.gz", bytes: bytes.count, sha256: sha), bytes)
    }

    private func local(_ id: String, _ listed: Bible.Translation?) -> (text: Bible.Text, plan: BibleRepository.OpenPlan)? {
        BibleRepository.readLocal(dir: dir, id: id, listed: listed, resource: resource)
    }

    func testBundledFilesAreTheServersPublicDomainEditions() throws {
        XCTAssertEqual(Bible.bundled.map(\.id), ["KJV", "RVES"])
        // The default Bible for English and for Spanish (and for any language HolySteps has no Bible in).
        XCTAssertEqual(Bible.defaultId(phoneLang: "en"), "KJV")
        XCTAssertEqual(Bible.defaultId(phoneLang: "es"), "RVES")
        for b in Bible.bundled {
            let url = try XCTUnwrap(resource(b.file), "\(b.file) is bundled")
            let bytes = try Data(contentsOf: url)
            XCTAssertEqual(sha256(bytes), b.sha256, "\(b.file): the hash the server's index lists")
            XCTAssertEqual(b.file, "\(b.id.lowercased()).\(b.sha256.prefix(12)).json.gz")
            // Public domain: no credit line is required (openly licensed texts carry one in `known`).
            let known = Bible.known.first(where: { (t: Bible.Translation) -> Bool in t.id == b.id })
            XCTAssertEqual(known?.attribution, "")
            let t = try Bible.parse(try bytes.gunzipped())
            XCTAssertEqual(t.id, b.id)
            XCTAssertEqual(t.books.count, 66)
            XCTAssertEqual(t.chapters("John"), 21)
        }
    }

    /// project.yml copies everything in Resources into the app, so the two Bible files ship without a rule of their own.
    func testProjectCopiesTheBibleFilesIntoTheApp() throws {
        let yml = try String(contentsOf: Self.repoRoot.appendingPathComponent("project.yml"), encoding: .utf8)
        XCTAssertTrue(yml.contains("      - path: Resources\n        buildPhase: resources"))
        for b in Bible.bundled {
            XCTAssertTrue(FileManager.default.fileExists(atPath: Self.repoRoot.appendingPathComponent("Resources/\(b.file)").path), b.file)
        }
    }

    func testFirstOpenWorksOfflineFromTheBundledCopy() throws {
        // A fresh install (or cleared data): nothing downloaded, the server's list never fetched.
        let kb = try XCTUnwrap(Bible.bundledCopy("KJV"))
        let kjv = try XCTUnwrap(local("KJV", nil))
        XCTAssertEqual(kjv.plan.open, BibleRepository.CopySource.bundled(kb))
        XCTAssertNil(kjv.plan.fetch, "nothing to download before reading")
        XCTAssertTrue(kjv.text.chapter("John", 3)[15].hasPrefix("For God so loved the world"))
        let rves = try XCTUnwrap(local("RVES", nil))
        XCTAssertEqual(rves.text.display("John"), "San Juan")
        XCTAssertTrue(rves.text.chapter("John", 3)[15].contains("de tal manera amó Dios al mundo"))
        // The built-in list (server unreachable, nothing saved) has no file names: the bundled copy still opens.
        let offline = try XCTUnwrap(local("KJV", Bible.known.first { $0.id == "KJV" }))
        XCTAssertEqual(offline.plan.open, BibleRepository.CopySource.bundled(kb))
        XCTAssertNil(offline.plan.fetch)
        // A translation that isn't bundled still needs one download.
        XCTAssertNil(local("ASV", nil))
        XCTAssertNil(BibleRepository.plan(id: "ASV", listed: nil, files: []).open)
    }

    func testTheBundledEditionIsNeverDownloadedAgain() throws {
        for b in Bible.bundled {
            let listed = Bible.Translation(id: b.id, name: b.id, file: b.file, sha256: b.sha256)
            XCTAssertEqual(BibleRepository.plan(id: b.id, listed: listed, files: []), BibleRepository.OpenPlan(open: BibleRepository.CopySource.bundled(b), fetch: nil))
        }
        // A copy of the same edition downloaded before this version is cleared: the bundled one is read instead.
        let b = try XCTUnwrap(Bible.bundledCopy("KJV"))
        let listed = Bible.Translation(id: "KJV", name: "King James Version", file: b.file, sha256: b.sha256)
        let src = try XCTUnwrap(resource(b.file))
        try Data(contentsOf: src).write(to: dir.appendingPathComponent(b.file))
        let first = try XCTUnwrap(local("KJV", listed))
        XCTAssertEqual(first.plan, BibleRepository.OpenPlan(open: BibleRepository.CopySource.bundled(b), fetch: nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(b.file).path))
        // So is an older download, once the server lists the bundled edition.
        try Data(#"{"id":"KJV","name":"old","books":[]}"#.utf8).gzipped().write(to: dir.appendingPathComponent("kjv.0123456789ab.json.gz"))
        let again = try XCTUnwrap(local("KJV", listed))
        XCTAssertEqual(again.plan.open, BibleRepository.CopySource.bundled(b))
        XCTAssertNil(again.plan.fetch)
        XCTAssertTrue(BibleRepository.copies(id: "KJV", in: dir).isEmpty, "an older download is removed")
    }

    func testANewerServerEditionReplacesTheBundledOne() throws {
        let kb = try XCTUnwrap(Bible.bundledCopy("KJV"))
        let (listed, bytes) = try newerKjv("a newer edition")
        // The bundled copy opens now; the newer edition is fetched (in the background).
        let before = BibleRepository.plan(id: "KJV", listed: listed, files: BibleRepository.copies(id: "KJV", in: dir))
        XCTAssertEqual(before.open, BibleRepository.CopySource.bundled(kb))
        XCTAssertEqual(before.fetch, listed.file)
        // A damaged download is refused and nothing is kept.
        var wrong = listed
        wrong.sha256 = String(repeating: "0", count: 64)
        XCTAssertThrowsError(try BibleRepository.save(dir: dir, translation: wrong, bytes: bytes))
        XCTAssertTrue(BibleRepository.copies(id: "KJV", in: dir).isEmpty)
        // Once saved, the newer edition is what opens, and nothing more is fetched.
        try BibleRepository.save(dir: dir, translation: listed, bytes: bytes)
        let after = try XCTUnwrap(local("KJV", listed))
        XCTAssertEqual(after.plan, BibleRepository.OpenPlan(open: BibleRepository.CopySource.downloaded(listed.file), fetch: nil))
        XCTAssertEqual(after.text.chapter("John", 1).first, "a newer edition")
        // Offline later (no list): the download still wins over the bundled copy.
        let offline = try XCTUnwrap(local("KJV", nil))
        XCTAssertEqual(offline.plan.open, BibleRepository.CopySource.downloaded(listed.file))
        // A still newer edition replaces it, and the older download is removed.
        let (next, nextBytes) = try newerKjv("newer still")
        try BibleRepository.save(dir: dir, translation: next, bytes: nextBytes)
        XCTAssertEqual(BibleRepository.copies(id: "KJV", in: dir), [next.file])
        let latest = try XCTUnwrap(local("KJV", next))
        XCTAssertEqual(latest.text.chapter("John", 1).first, "newer still")
    }

    func testADamagedDownloadFallsBackToTheBundledCopy() throws {
        try Data("not a Bible".utf8).write(to: dir.appendingPathComponent("kjv.0123456789ab.json.gz"))
        let kb = try XCTUnwrap(Bible.bundledCopy("KJV"))
        let found = try XCTUnwrap(local("KJV", nil))
        XCTAssertEqual(found.plan.open, BibleRepository.CopySource.bundled(kb))
        XCTAssertEqual(found.text.books.count, 66)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("kjv.0123456789ab.json.gz").path))
        // Only real Bible files count as copies (not another translation that starts the same way).
        try Data("x".utf8).write(to: dir.appendingPathComponent("kjva.0123456789ab.json.gz"))
        try Data("x".utf8).write(to: dir.appendingPathComponent("kjv.partial"))
        XCTAssertTrue(BibleRepository.copies(id: "KJV", in: dir).isEmpty)
    }

    func testTeenModeIsUnaffected() throws {
        // The store has no Teen Mode branch: a teen gets the bundled Bible offline exactly like everyone else, from the
        // same Bible tab.
        let store = try String(contentsOf: Self.repoRoot.appendingPathComponent("Sources/Bible/Bible.swift"), encoding: .utf8)
        XCTAssertFalse(store.contains("TeenMode") || store.contains("TeenProfile") || store.contains("isTeen"))
        XCTAssertNotNil(local(Bible.defaultId(phoneLang: "es"), nil))
        // The teen packs are still bundled beside it, in both languages.
        XCTAssertEqual(TeenContent.allPackNames.count, 13)
        for pack in TeenContent.allPackNames {
            for lang in ["en", "es"] { XCTAssertNotNil(resource(TeenContent.fileName(pack, lang)), "\(pack)_\(lang)") }
        }
    }
}
