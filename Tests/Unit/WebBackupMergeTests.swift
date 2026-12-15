import XCTest
@testable import HolySteps

/// The web app's backup files ("HSB1 web", WEBAPP-LOCAL-ONLY.md R-W2) open on iPhone and are merged, never put in
/// place of this phone's data.
final class WebBackupMergeTests: XCTestCase {
    private static var testsDir: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent() }
    private var suite = ""
    private var d: UserDefaults!

    override func setUp() { super.setUp(); suite = "web-merge-\(UUID().uuidString)"; d = UserDefaults(suiteName: suite) }
    override func tearDown() { d.removePersistentDomain(forName: suite); super.tearDown() }

    private func vector() throws -> (file: Data, code: String) {
        let data: Data
        if let u = Bundle(for: Self.self).url(forResource: "web_backup_vector", withExtension: "json"), let x = try? Data(contentsOf: u) { data = x }
        else { data = try Data(contentsOf: Self.testsDir.appendingPathComponent("web_backup_vector.json")) }
        let v = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return (try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(v["fileBase64"] as? String))), try XCTUnwrap(v["recoveryCode"] as? String))
    }

    func testWebFileOpensAsAMerge() throws {
        let v = try vector()
        let p = try XCTUnwrap(OwnBackup.parse(v.file))
        XCTAssertEqual(p.platform, "web")
        guard case .found(let f) = OwnBackup.open(file: v.file, code: v.code) else { return XCTFail("the web file must open") }
        let model = try XCTUnwrap(f.web, "a web file is merged, not restored over this phone")
        XCTAssertEqual(model["name"] as? String, "Ruth")
    }

    func testMergeAddsAndKeepsWhatIsHere() throws {
        let mine = PrayerItem(text: "For my job")
        d.set(try JSONEncoder().encode([mine]), forKey: "prayers")
        d.set("Naomi", forKey: "name")
        d.set(["2026-11-30"], forKey: "readDays")
        let v = try vector()
        guard case .found(let f) = OwnBackup.open(file: v.file, code: v.code), let model = f.web else { return XCTFail() }
        let r = WebBackupMerge.merge(model, into: d)
        XCTAssertEqual(r.prayers, 1); XCTAssertEqual(r.journal, 1)
        let prayers = try JSONDecoder().decode([PrayerItem].self, from: try XCTUnwrap(d.data(forKey: "prayers")))
        XCTAssertEqual(Set(prayers.map(\.text)), ["For my job", "For Mom's healing"])
        XCTAssertEqual(d.string(forKey: "name"), "Naomi", "this phone's name is kept")
        XCTAssertEqual(Set(d.stringArray(forKey: "readDays") ?? []), ["2026-11-30", "2026-12-01", "2026-12-02"])
        // Merging the same file again adds nothing.
        let again = WebBackupMerge.merge(model, into: d)
        XCTAssertEqual(again.prayers, 0); XCTAssertEqual(again.journal, 0)
    }
}
