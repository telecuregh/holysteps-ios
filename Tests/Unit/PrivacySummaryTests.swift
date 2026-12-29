import XCTest
@testable import HolySteps

/// The first privacy words a new person reads (the Terms screen and setup's backup step) are a warm 2 to 3 sentence
/// summary that says nothing the full promise doesn't, with every full line one tap away ("Read more").
final class PrivacySummaryTests: XCTestCase {
    private static let testsDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    private static var repoRoot: URL { testsDir.deletingLastPathComponent().deletingLastPathComponent() }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    func testSummaryIsShortAndWarm() {
        let s = PrivacyPromise.summary
        let sentences: [String] = s.components(separatedBy: ". ").filter { !$0.isEmpty }
        XCTAssertTrue((2...3).contains(sentences.count), "\(sentences.count) sentences")
        let words = s.split(separator: " ").count
        XCTAssertLessThanOrEqual(words, 50)
        XCTAssertLessThan(words * 2, PrivacyPromise.text.split(separator: " ").count + PrivacyPromise.caveat.split(separator: " ").count)
        // Nothing frightening up front: no subpoena or old-version talk in the first read.
        for w in ["hand them over", "required", "older app versions", "legal"] { XCTAssertFalse(s.contains(w), w) }
        XCTAssertTrue(s.contains("Read more"))
    }

    /// Truthful: it promises nothing the full text doesn't, and still says some things are kept on our servers.
    func testSummarySaysOnlyWhatIsTrue() {
        let s = PrivacyPromise.summary
        XCTAssertTrue(PrivacyPromise.text.hasPrefix("We keep as little as we can."))
        XCTAssertTrue(s.contains("Teen Mode entries stay on this phone"))
        XCTAssertTrue(PrivacyPromise.text.contains("Teen Mode entries stay on this phone"))
        XCTAssertTrue(s.contains("backup files can include encrypted health logs, journals and prayers"))
        // Backup.upload writes a private file first. A second copy depends on the chosen folder.
        XCTAssertTrue(PrivacyPromise.text.contains("When you turn on backups, HolySteps saves an encrypted file on this phone"))
        XCTAssertTrue(PrivacyPromise.text.contains("can also save it in a folder you choose"))
        XCTAssertTrue(PrivacyPromise.text.contains("can include health logs, journals and prayers"))
        XCTAssertFalse(PrivacyPromise.text.contains("Signed-in adults sync encrypted backups"))
        XCTAssertTrue(s.contains("your purchases"), "names what is kept")
        XCTAssertTrue(PrivacyPromise.text.contains("your purchases"))
        XCTAssertFalse(s.contains("can't hand over"))
        XCTAssertFalse(s.contains("encrypted so only"), "the summary makes no encryption promise of its own")
    }

    func testReadMoreShowsEveryFullLine() {
        XCTAssertEqual(PrivacyPromise.firstRead(expanded: false, full: false), [PrivacyPromise.summary])
        XCTAssertEqual(PrivacyPromise.firstRead(expanded: true, full: false), [PrivacyPromise.text, PrivacyPromise.caveat, SafetyModel.switchOverPolicy])
        XCTAssertEqual(PrivacyPromise.firstRead(expanded: true, full: true), [PrivacyPromise.text])
        // The Terms screen's Read more: the whole promise, then what stays on the phone and what the account keeps.
        let consent = ConsentGateView.privacyLines(PrivacyPromise.lines(full: false))
        XCTAssertEqual(Array(consent.prefix(3)), PrivacyPromise.lines(full: false))
        XCTAssertTrue(consent.contains { $0.contains("Earlier server copies may still be available") })
        XCTAssertTrue(consent.contains(ConsentText.activity))
    }

    func testFirstReadPlacesUseTheSummary() throws {
        let gate = try source("Sources/Screens/ConsentGate.swift")
        XCTAssertTrue(gate.contains("T(PrivacyPromise.summary)"))
        XCTAssertTrue(gate.contains("if more {"))
        XCTAssertFalse(gate.contains("ForEach(PrivacyPromise.lines + ["), "the full promise is no longer the first thing shown")
        let backup = try source("Sources/Screens/BackupOnboarding.swift")
        XCTAssertTrue(backup.contains("PrivacyPromiseText(size: 15, center: true, summary: true)"))
        // Profile links to the dedicated privacy page instead of repeating its explanation.
        XCTAssertFalse(try source("Sources/Screens/ProfileView.swift").contains("PrivacyPromiseText(size: 13)"))
    }

    func testSummaryHasSpanish() throws {
        let data = try XCTUnwrap(Bundle.main.resourceData("ios_es_cx.json"))
        let es = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        let spanish = try XCTUnwrap(es[PrivacyPromise.summary])
        XCTAssertTrue(spanish.contains("«Leer más»"))
        let table = I18n.Table.parse(I18n.spanishEntries())
        XCTAssertEqual(table.translate("Read more", depth: 0), "Leer más")
        XCTAssertNotEqual(table.translate("Show less", depth: 0), "Show less")
    }
}
